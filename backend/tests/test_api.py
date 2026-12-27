import asyncio

from src.app import app, get_stops, save_stops, submit_reading, username_from_truck_name
from src.models import ReadingPayload, StopListPayload


class FakeAuth:
    def __init__(self, user: dict) -> None:
        self.user = user

    async def verify_access_token(self, access_token: str) -> dict:
        assert access_token == "access"
        return self.user


class FakeDatabase:
    def __init__(self) -> None:
        self.reading_inserted = True

    async def find_truck_by_account_id(self, account_id: str) -> dict:
        assert account_id == "truck-account"
        return {
            "device_id": "1CDBD443ED20",
            "name": "Truck",
            "active": True,
        }

    async def find_truck_by_device_id(self, device_id: str) -> dict:
        assert device_id == "1CDBD443ED20"
        return {
            "device_id": device_id,
            "name": "Truck",
            "active": True,
        }

    async def store_reading(self, payload: ReadingPayload) -> bool:
        return self.reading_inserted

    async def get_stops(self, device_id: str, stop_date) -> list[dict]:
        assert device_id == "1CDBD443ED20"
        return [
            {
                "stop_id": "stop-1",
                "name": "stop-1",
                "lat": 0.0,
                "lon": 0.0,
                "radius_m": 50,
                "status": "pending",
            }
        ]

    async def save_stops(
        self,
        device_id: str,
        payload: StopListPayload,
    ) -> None:
        assert device_id == "1CDBD443ED20"
        assert payload.date == "2026-12-27"


def reading() -> ReadingPayload:
    return ReadingPayload.model_validate(
        {
            "device_id": "1CDBD443ED20",
            "ts": 1_760_000_000,
            "lat": 12.34,
            "lon": 56.78,
            "bins": {
                "dry": {"weight_kg": 182.336, "status": 0},
                "wet": {"weight_kg": 10.5, "status": 0},
            },
            "inspection": {"gas_raw": [1, 2, 3], "mixed": False},
            "stop_id": "stop-1",
            "gps_accuracy_m": 4.2,
        }
    )


def stop_payload() -> StopListPayload:
    return StopListPayload.model_validate(
        {
            "date": "2026-12-27",
            "stops": [
                {
                    "stop_id": "stop-1",
                    "lat": 0.0,
                    "lon": 0.0,
                    "radius_m": 50,
                    "status": "pending",
                }
            ],
        }
    )


def test_reading_endpoint_returns_success_for_duplicate() -> None:
    app.state.auth = FakeAuth(
        {"id": "truck-account", "role": "truck"}
    )
    database = FakeDatabase()
    database.reading_inserted = False
    app.state.database = database

    result = asyncio.run(
        submit_reading(reading(), "Bearer access")
    )

    assert result == {"status": "accepted", "duplicate": True}


def test_stops_endpoint_returns_signed_in_truck_stops() -> None:
    app.state.auth = FakeAuth(
        {"id": "truck-account", "role": "truck"}
    )
    app.state.database = FakeDatabase()

    result = asyncio.run(get_stops("Bearer access"))

    assert result["stops"][0]["stop_id"] == "stop-1"


def test_admin_stop_save_accepts_admin_role() -> None:
    app.state.auth = FakeAuth(
        {"id": "admin-account", "role": "admin"}
    )
    app.state.database = FakeDatabase()

    result = asyncio.run(
        save_stops(
            "1CDBD443ED20",
            stop_payload(),
            "Bearer access",
        )
    )

    assert result == {"status": "saved"}


def test_truck_username_is_derived_from_name() -> None:
    assert username_from_truck_name("Truck Étoile 7") == "truck-etoile-7"
    assert username_from_truck_name("   ") == "truck"
