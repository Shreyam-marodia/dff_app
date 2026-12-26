import math
import re

from pydantic import BaseModel, ConfigDict, Field, StrictBool, StrictInt, field_validator


DEVICE_ID_PATTERN = re.compile(r"^[0-9A-F]{12}$")


class BinReading(BaseModel):
    model_config = ConfigDict(extra="forbid")

    weight_kg: float
    status: StrictInt = Field(ge=0, le=255)

    @field_validator("weight_kg")
    @classmethod
    def weight_must_be_finite(cls, value: float) -> float:
        if not math.isfinite(value):
            raise ValueError("weight_kg must be finite")
        return value


class Bins(BaseModel):
    model_config = ConfigDict(extra="forbid")

    dry: BinReading
    wet: BinReading


class Inspection(BaseModel):
    model_config = ConfigDict(extra="forbid")

    gas_raw: list[StrictInt] = Field(min_length=1, max_length=8)
    mixed: StrictBool

    @field_validator("gas_raw")
    @classmethod
    def gas_channels_must_be_uint16(cls, values: list[int]) -> list[int]:
        if any(value < 0 or value > 65535 for value in values):
            raise ValueError("gas_raw channels must be uint16 values")
        return values


class ReadingPayload(BaseModel):
    model_config = ConfigDict(extra="forbid")

    device_id: str
    ts: StrictInt = Field(gt=0)
    lat: float = Field(ge=-90.0, le=90.0)
    lon: float = Field(ge=-180.0, le=180.0)
    bins: Bins
    inspection: Inspection
    stop_id: str = Field(min_length=1)
    gps_accuracy_m: float = Field(ge=0.0)

    @field_validator("device_id")
    @classmethod
    def device_id_must_be_uppercase_hex(cls, value: str) -> str:
        if DEVICE_ID_PATTERN.fullmatch(value) is None:
            raise ValueError(
                "device_id must be 12 uppercase hexadecimal characters"
            )
        return value

    @field_validator("lat", "lon", "gps_accuracy_m")
    @classmethod
    def coordinates_must_be_finite(cls, value: float) -> float:
        if not math.isfinite(value):
            raise ValueError("coordinate and accuracy values must be finite")
        return value
