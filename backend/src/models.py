import math
import re
from datetime import date
from typing import Literal

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StrictBool,
    StrictInt,
    field_validator,
)


DEVICE_ID_PATTERN = re.compile(r"^[0-9A-F]{12}$")
DATE_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")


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


class StopEntry(BaseModel):
    model_config = ConfigDict(extra="forbid")

    stop_id: str = Field(min_length=1)
    lat: float = Field(ge=-90.0, le=90.0)
    lon: float = Field(ge=-180.0, le=180.0)
    radius_m: float = Field(gt=0.0)
    status: Literal["pending", "done", "missed"]

    @field_validator("lat", "lon", "radius_m")
    @classmethod
    def values_must_be_finite(cls, value: float) -> float:
        if not math.isfinite(value):
            raise ValueError("stop values must be finite")
        return value


class StopListPayload(BaseModel):
    model_config = ConfigDict(extra="forbid")

    date: str
    stops: list[StopEntry]

    @field_validator("date")
    @classmethod
    def date_must_be_iso(cls, value: str) -> str:
        if DATE_PATTERN.fullmatch(value) is None:
            raise ValueError("date must use YYYY-MM-DD")
        try:
            date.fromisoformat(value)
        except ValueError as error:
            raise ValueError("date must be a valid YYYY-MM-DD date") from error
        return value


class LoginRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    username: str = Field(min_length=1)
    password: str = Field(min_length=1)


class RefreshRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    refresh_token: str = Field(min_length=1)


class AdminCreateTruckRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    device_id: str
    name: str = Field(min_length=1)
    username: str = Field(min_length=3)
    password: str = Field(min_length=8)

    @field_validator("device_id")
    @classmethod
    def device_id_must_be_uppercase_hex(cls, value: str) -> str:
        if DEVICE_ID_PATTERN.fullmatch(value) is None:
            raise ValueError(
                "device_id must be 12 uppercase hexadecimal characters"
            )
        return value


class AdminResetPasswordRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    password: str = Field(min_length=8)


class StopMutation(BaseModel):
    model_config = ConfigDict(extra="forbid")

    lat: float = Field(ge=-90.0, le=90.0)
    lon: float = Field(ge=-180.0, le=180.0)
    radius_m: float = Field(gt=0.0)

    @field_validator("lat", "lon", "radius_m")
    @classmethod
    def values_must_be_finite(cls, value: float) -> float:
        if not math.isfinite(value):
            raise ValueError("stop values must be finite")
        return value
