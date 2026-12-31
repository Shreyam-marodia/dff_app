from datetime import UTC, datetime

import pytest
from pydantic import ValidationError

from src.models import ReadingPayload
from src.validation import geofence_accepts, haversine_distance_m, timestamp_date


def payload() -> ReadingPayload:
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


def test_rejects_invalid_payload_schema() -> None:
    value = payload().model_dump()
    value["inspection"]["gas_raw"] = []
    with pytest.raises(ValidationError):
        ReadingPayload.model_validate(value)

    value = payload().model_dump()
    value["bins"]["dry"]["status"] = True
    with pytest.raises(ValidationError):
        ReadingPayload.model_validate(value)

    value = payload().model_dump()
    value["inspection"]["mixed"] = 1
    with pytest.raises(ValidationError):
        ReadingPayload.model_validate(value)

    value = payload().model_dump()
    value["device_id"] = "1cdbd443ed20"
    with pytest.raises(ValidationError):
        ReadingPayload.model_validate(value)


def test_haversine_distance_is_reasonable() -> None:
    distance = haversine_distance_m(0.0, 0.0, 0.0, 0.001)
    assert abs(distance - 111.0) < 1.0


def test_timestamp_date_is_utc() -> None:
    timestamp = int(datetime(2026, 1, 2, tzinfo=UTC).timestamp())
    assert timestamp_date(timestamp).isoformat() == "2026-01-02"


def test_accuracy_adjusted_geofence_accepts_and_rejects() -> None:
    assert geofence_accepts(60.0, 20.0, 50.0)
    assert not geofence_accepts(60.0, 5.0, 50.0)
    assert not geofence_accepts(10.0, 50.1, 50.0)
