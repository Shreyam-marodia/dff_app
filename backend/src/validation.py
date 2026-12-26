import math
import re
from datetime import UTC, date, datetime

from .models import ReadingPayload


DATA_TOPIC_PATTERN = re.compile(
    r"^WasteKMC/truck/(?P<device_id>[0-9A-F]{12})/data$"
)


class RejectedPayload(ValueError):
    pass


def parse_data_topic(topic: str) -> str:
    match = DATA_TOPIC_PATTERN.fullmatch(topic)
    if match is None:
        raise RejectedPayload("topic must be WasteKMC/truck/<device_id>/data")
    return match.group("device_id")


def validate_topic_device_id(topic_device_id: str, payload: ReadingPayload) -> None:
    if topic_device_id != payload.device_id:
        raise RejectedPayload(
            "topic device_id does not match payload device_id"
        )


def timestamp_date(timestamp: int) -> date:
    try:
        return datetime.fromtimestamp(timestamp, tz=UTC).date()
    except (OverflowError, OSError, ValueError) as error:
        raise RejectedPayload("ts is outside the supported date range") from error


def haversine_distance_m(
    lat_a: float,
    lon_a: float,
    lat_b: float,
    lon_b: float,
) -> float:
    earth_radius_m = 6_371_000.0
    lat_a_radians = math.radians(lat_a)
    lat_b_radians = math.radians(lat_b)
    delta_lat = lat_b_radians - lat_a_radians
    delta_lon = math.radians(lon_b) - math.radians(lon_a)
    haversine = (
        math.sin(delta_lat / 2.0) ** 2
        + math.cos(lat_a_radians)
        * math.cos(lat_b_radians)
        * math.sin(delta_lon / 2.0) ** 2
    )
    return 2.0 * earth_radius_m * math.asin(math.sqrt(haversine))
