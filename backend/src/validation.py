import math
from datetime import UTC, date, datetime

class RejectedPayload(ValueError):
    pass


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


MAX_GPS_ACCURACY_M = 50.0


def geofence_accepts(distance_m: float, accuracy_m: float, radius_m: float) -> bool:
    if accuracy_m > MAX_GPS_ACCURACY_M:
        return False
    return distance_m - accuracy_m <= radius_m
