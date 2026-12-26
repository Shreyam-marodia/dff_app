import json
from datetime import date

import asyncpg

from .models import ReadingPayload, StopListPayload
from .validation import RejectedPayload, haversine_distance_m, timestamp_date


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

    async def find_truck_by_auth_user(
        self,
        auth_user_id: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT device_id, name, active
            FROM trucks
            WHERE auth_user_id = $1
            """,
            auth_user_id,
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
                if distance_m > radius_m:
                    raise RejectedPayload(
                        f"GPS reading is {distance_m:.1f} m from stop; "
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
