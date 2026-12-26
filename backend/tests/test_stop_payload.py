from pydantic import ValidationError

from src.models import StopListPayload


def test_stop_payload_matches_confirmed_shape() -> None:
    payload = StopListPayload.model_validate(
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
    assert payload.model_dump() == {
        "date": "2026-12-27",
        "stops": [
            {
                "stop_id": "stop-1",
                "lat": 0.0,
                "lon": 0.0,
                "radius_m": 50.0,
                "status": "pending",
            }
        ],
    }


def test_stop_payload_rejects_invalid_radius_and_status() -> None:
    base = {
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
    invalid_radius = {
        **base,
        "stops": [{**base["stops"][0], "radius_m": 0}],
    }
    invalid_status = {
        **base,
        "stops": [{**base["stops"][0], "status": "unknown"}],
    }

    for value in (invalid_radius, invalid_status):
        try:
            StopListPayload.model_validate(value)
        except ValidationError:
            pass
        else:
            raise AssertionError("invalid stop payload was accepted")
