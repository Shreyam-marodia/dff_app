import json
from datetime import date
import asyncpg

from .models import ReadingPayload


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

    async def find_stop(
        self,
        device_id: str,
        stop_date: date,
        stop_id: str,
    ) -> asyncpg.Record | None:
        return await self._pool.fetchrow(
            """
            SELECT lat, lon, radius_m
            FROM truck_stop_days
            WHERE truck_id = $1 AND date = $2 AND stop_id = $3
            """,
            device_id,
            stop_date,
            stop_id,
        )

    async def store_reading(self, payload: ReadingPayload) -> bool:
        async with self._pool.acquire() as connection:
            async with connection.transaction():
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
                    timestamp_date(payload.ts),
                    payload.stop_id,
                )
                return True


def timestamp_date(timestamp: int) -> date:
    from .validation import timestamp_date as to_date

    return to_date(timestamp)
