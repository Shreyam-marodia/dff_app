import json
from datetime import UTC, date, datetime
from zoneinfo import ZoneInfo
from uuid import uuid4

import asyncpg

from .models import ReadingPayload, StopListPayload
from .validation import (
    RejectedPayload,
    geofence_accepts,
    haversine_distance_m,
    timestamp_date,
)


class Database:
    def __init__(self, pool: asyncpg.Pool) -> None:
        self._pool = pool

    @classmethod
    async def connect(cls, database_url: str) -> "Database":
        async def init(connection: asyncpg.Connection) -> None:
            await connection.set_type_codec(
                "jsonb",
                encoder=json.dumps,
                decoder=json.loads,
                schema="pg_catalog",
            )

        pool = await asyncpg.create_pool(
            database_url,
            min_size=1,
            max_size=5,
            init=init,
        )
        return cls(pool)

    async def close(self) -> None:
        await self._pool.close()

    async def find_account_by_username(
        self,
        username: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT id, username, password_hash, role, device_id, active
            FROM accounts
            WHERE username = $1
            """,
            username,
        )

    async def find_account_by_id(
        self,
        account_id: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT id, username, password_hash, role, device_id, active
            FROM accounts
            WHERE id = $1
            """,
            account_id,
        )

    async def create_account(
        self,
        username: str,
        password_hash: str,
        role: str,
        device_id: str | None,
    ) -> asyncpg.Record:
        return await self._pool.fetchrow(
            """
            INSERT INTO accounts (
                username, password_hash, role, device_id, active
            ) VALUES ($1, $2, $3, $4, TRUE)
            RETURNING id, username, password_hash, role, device_id, active
            """,
            username,
            password_hash,
            role,
            device_id,
        )

    async def create_refresh_token(
        self,
        account_id: str,
        token_hash: str,
        expires_at: datetime,
    ) -> None:
        await self._pool.execute(
            """
            INSERT INTO refresh_tokens (
                account_id, token_hash, expires_at
            ) VALUES ($1, $2, $3)
            """,
            account_id,
            token_hash,
            expires_at,
        )

    async def rotate_refresh_token(
        self,
        old_hash: str,
        new_hash: str,
        new_expires_at: datetime,
    ) -> asyncpg.Record | None:
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                row = await connection.fetchrow(
                    """
                    SELECT rt.id, rt.account_id AS refresh_account_id,
                           rt.expires_at, rt.revoked_at, a.id AS account_id,
                           a.username, a.password_hash, a.role,
                           a.device_id, a.active
                    FROM refresh_tokens rt
                    JOIN accounts a ON a.id = rt.account_id
                    WHERE rt.token_hash = $1
                    FOR UPDATE
                    """,
                    old_hash,
                )
                if (
                    row is None
                    or row["revoked_at"] is not None
                    or row["expires_at"] <= datetime.now(tz=row["expires_at"].tzinfo)
                    or not bool(row["active"])
                ):
                    return None
                new_id = await connection.fetchval(
                    """
                    INSERT INTO refresh_tokens (
                        account_id, token_hash, expires_at
                    ) VALUES ($1, $2, $3)
                    RETURNING id
                    """,
                    row["refresh_account_id"],
                    new_hash,
                    new_expires_at,
                )
                await connection.execute(
                    """
                    UPDATE refresh_tokens
                    SET revoked_at = now(), replaced_by = $2
                    WHERE id = $1
                    """,
                    row["id"],
                    new_id,
                )
                return row

    async def revoke_refresh_token(self, token_hash: str) -> None:
        await self._pool.execute(
            """
            UPDATE refresh_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE token_hash = $1
            """,
            token_hash,
        )

    async def find_truck_by_account_id(
        self,
        account_id: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT t.device_id, t.name, t.active
            FROM trucks t
            JOIN accounts a ON a.device_id = t.device_id
            WHERE a.id = $1
            """,
            account_id,
        )

    async def find_truck_by_device_id(
        self,
        device_id: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT device_id, name, active
            FROM trucks
            WHERE device_id = $1
            """,
            device_id,
        )

    async def list_trucks(self) -> list[asyncpg.Record]:
        return await self._pool.fetch(
            """
            SELECT t.device_id, t.name, t.active AS truck_active,
                   a.username, a.active AS account_active
            FROM trucks t
            LEFT JOIN accounts a ON a.device_id = t.device_id
            ORDER BY t.device_id
            """
        )

    async def create_truck_with_account(
        self,
        device_id: str,
        name: str,
        username: str,
        password_hash: str,
    ) -> None:
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                await connection.execute(
                    """
                    INSERT INTO trucks (device_id, name, active)
                    VALUES ($1, $2, TRUE)
                    """,
                    device_id,
                    name,
                )
                await connection.execute(
                    """
                    INSERT INTO accounts (
                        username, password_hash, role, device_id, active
                    ) VALUES ($1, $2, 'truck', $3, TRUE)
                    """,
                    username,
                    password_hash,
                    device_id,
                )

    async def deactivate_truck_account(self, device_id: str) -> bool:
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                account_id = await connection.fetchval(
                    """
                    UPDATE accounts
                    SET active = FALSE
                    WHERE device_id = $1 AND role = 'truck'
                    RETURNING id
                    """,
                    device_id,
                )
                if account_id is None:
                    return False
                await connection.execute(
                    """
                    UPDATE refresh_tokens
                    SET revoked_at = COALESCE(revoked_at, now())
                    WHERE account_id = $1
                    """,
                    account_id,
                )
                return True

    async def reset_truck_password(
        self,
        device_id: str,
        password_hash: str,
    ) -> bool:
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                account_id = await connection.fetchval(
                    """
                    UPDATE accounts
                    SET password_hash = $2
                    WHERE device_id = $1 AND role = 'truck'
                    RETURNING id
                    """,
                    device_id,
                    password_hash,
                )
                if account_id is None:
                    return False
                await connection.execute(
                    """
                    UPDATE refresh_tokens
                    SET revoked_at = COALESCE(revoked_at, now())
                    WHERE account_id = $1
                    """,
                    account_id,
                )
                return True

    async def store_reading(self, payload: ReadingPayload) -> bool:
        stop_date = timestamp_date(payload.ts)
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                stop = await connection.fetchrow(
                    """
                    SELECT lat, lon, radius_m
                    FROM truck_stop_days
                    WHERE truck_id = $1 AND date = $2 AND stop_id = $3
                    FOR UPDATE
                    """,
                    payload.device_id,
                    stop_date,
                    payload.stop_id,
                )
                if stop is None:
                    raise RejectedPayload(
                        "stop_id is not assigned for this truck and date"
                    )

                distance_m = haversine_distance_m(
                    payload.lat,
                    payload.lon,
                    float(stop["lat"]),
                    float(stop["lon"]),
                )
                radius_m = float(stop["radius_m"])
                accuracy_m = float(payload.gps_accuracy_m)
                if accuracy_m > 50.0:
                    raise RejectedPayload(
                        "GPS too weak, wait for a better fix."
                    )
                if not geofence_accepts(distance_m, accuracy_m, radius_m):
                    raise RejectedPayload(
                        f"GPS reading is {distance_m:.1f} m from stop; "
                        f"accuracy is {accuracy_m:.1f} m; "
                        f"radius is {radius_m:.1f} m"
                    )

                reading_id = await connection.fetchval(
                    """
                    INSERT INTO readings (
                        device_id, ts, stop_id, lat, lon, gps_accuracy_m,
                        dry_weight_kg, dry_status, wet_weight_kg, wet_status,
                        gas_raw, mixed
                    ) VALUES (
                        $1, $2, $3, $4, $5, $6,
                        $7, $8, $9, $10, $11, $12
                    )
                    ON CONFLICT (device_id, ts) DO NOTHING
                    RETURNING id
                    """,
                    payload.device_id,
                    payload.ts,
                    payload.stop_id,
                    payload.lat,
                    payload.lon,
                    payload.gps_accuracy_m,
                    payload.bins.dry.weight_kg,
                    payload.bins.dry.status,
                    payload.bins.wet.weight_kg,
                    payload.bins.wet.status,
                    json.dumps(payload.inspection.gas_raw),
                    payload.inspection.mixed,
                )
                if reading_id is None:
                    return False

                await connection.execute(
                    """
                    UPDATE truck_stop_days
                    SET status = 'done', completed_at = now()
                    WHERE truck_id = $1
                      AND date = $2
                      AND stop_id = $3
                    """,
                    payload.device_id,
                    stop_date,
                    payload.stop_id,
                )
                return True

    async def get_stops(
        self,
        device_id: str,
        stop_date: date,
    ) -> list[asyncpg.Record]:
        return await self._pool.fetch(
            """
            SELECT stop_id, name, lat, lon, radius_m, status
            FROM truck_stop_days
            WHERE truck_id = $1 AND date = $2
            ORDER BY stop_id
            """,
            device_id,
            stop_date,
        )

    async def save_stops(
        self,
        device_id: str,
        payload: StopListPayload,
    ) -> None:
        stop_date = date.fromisoformat(payload.date)
        async with self._pool.acquire() as connection:
            async with connection.transaction():
                version = await connection.fetchval(
                    """
                    SELECT COALESCE(MAX(version), 0) + 1
                    FROM truck_stop_days
                    WHERE truck_id = $1 AND date = $2
                    """,
                    device_id,
                    stop_date,
                )
                await connection.execute(
                    """
                    DELETE FROM truck_stop_days
                    WHERE truck_id = $1 AND date = $2
                    """,
                    device_id,
                    stop_date,
                )
                for stop in payload.stops:
                    await connection.execute(
                        """
                        INSERT INTO truck_stop_days (
                            truck_id, date, version, stop_id, name,
                            lat, lon, radius_m, status
                        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
                        """,
                        device_id,
                        stop_date,
                        version,
                        stop.stop_id,
                        stop.stop_id,
                        stop.lat,
                        stop.lon,
                        stop.radius_m,
                        stop.status,
                    )

    async def add_stop(
        self,
        device_id: str,
        stop_date: date,
        lat: float,
        lon: float,
        radius_m: float,
    ) -> str:
        for _ in range(5):
            stop_id = f"stop-{uuid4().hex}"
            try:
                async with self._pool.acquire() as connection:
                    async with connection.transaction():
                        version = await connection.fetchval(
                            """
                            SELECT COALESCE(MAX(version), 0) + 1
                            FROM truck_stop_days
                            WHERE truck_id = $1 AND date = $2
                            """,
                            device_id,
                            stop_date,
                        )
                        await connection.execute(
                            """
                            INSERT INTO truck_stop_days (
                                truck_id, date, version, stop_id, name,
                                lat, lon, radius_m, status
                            ) VALUES ($1, $2, $3, $4, $4, $5, $6, $7, 'pending')
                            """,
                            device_id,
                            stop_date,
                            version,
                            stop_id,
                            lat,
                            lon,
                            radius_m,
                        )
                return stop_id
            except asyncpg.UniqueViolationError:
                continue
        raise RuntimeError("Could not generate a unique stop ID")

    async def update_stop(
        self,
        device_id: str,
        stop_date: date,
        stop_id: str,
        lat: float,
        lon: float,
        radius_m: float,
    ) -> bool:
        result = await self._pool.execute(
            """
            UPDATE truck_stop_days
            SET lat = $4, lon = $5, radius_m = $6
            WHERE truck_id = $1 AND date = $2 AND stop_id = $3
              AND status <> 'done'
            """,
            device_id,
            stop_date,
            stop_id,
            lat,
            lon,
            radius_m,
        )
        return result != "UPDATE 0"

    async def find_stop_status(
        self,
        device_id: str,
        stop_date: date,
        stop_id: str,
    ) -> str | None:
        return await self._pool.fetchval(
            """
            SELECT status
            FROM truck_stop_days
            WHERE truck_id = $1 AND date = $2 AND stop_id = $3
            """,
            device_id,
            stop_date,
            stop_id,
        )

    async def delete_stop(
        self,
        device_id: str,
        stop_date: date,
        stop_id: str,
    ) -> bool:
        result = await self._pool.execute(
            """
            DELETE FROM truck_stop_days
            WHERE truck_id = $1 AND date = $2 AND stop_id = $3
              AND status <> 'done'
            """,
            device_id,
            stop_date,
            stop_id,
        )
        return result != "DELETE 0"

    async def get_readings(
        self,
        device_id: str,
        stop_date: date,
    ) -> list[asyncpg.Record]:
        ist = ZoneInfo("Asia/Kolkata")
        start = datetime.combine(
            stop_date,
            datetime.min.time(),
            tzinfo=ist,
        )
        end = datetime.combine(
            date.fromordinal(stop_date.toordinal() + 1),
            datetime.min.time(),
            tzinfo=ist,
        )
        return await self._pool.fetch(
            """
            SELECT ts, stop_id, dry_weight_kg, wet_weight_kg, mixed
            FROM readings
            WHERE device_id = $1
              AND ts >= EXTRACT(EPOCH FROM $2::timestamptz)::bigint
              AND ts < EXTRACT(EPOCH FROM $3::timestamptz)::bigint
            ORDER BY ts
            """,
            device_id,
            start,
            end,
        )
