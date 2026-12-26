from contextlib import asynccontextmanager
from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import FastAPI, Header, HTTPException, Path
from pydantic import BaseModel

from .auth import AuthenticationError, SupabaseAuth
from .config import Config
from .db import Database
from .models import (
    DEVICE_ID_PATTERN,
    ReadingPayload,
    StopListPayload,
)
from .validation import RejectedPayload


class LoginRequest(BaseModel):
    email: str
    password: str


class RefreshRequest(BaseModel):
    refresh_token: str


@asynccontextmanager
async def lifespan(app: FastAPI):
    config = Config.from_env()
    database = await Database.connect(config.database_url)
    app.state.auth = SupabaseAuth(
        config.supabase_url,
        config.supabase_anon_key,
    )
    app.state.database = database
    try:
        yield
    finally:
        await database.close()


app = FastAPI(title="WasteKMC backend", lifespan=lifespan)


@app.get("/healthz")
async def healthz() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/api/auth/login")
async def login(request: LoginRequest) -> dict[str, Any]:
    try:
        return await app.state.auth.login(request.email, request.password)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


@app.post("/api/auth/refresh")
async def refresh(request: RefreshRequest) -> dict[str, Any]:
    try:
        return await app.state.auth.refresh(request.refresh_token)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


@app.post("/api/readings")
async def submit_reading(
    payload: ReadingPayload,
    authorization: Annotated[str | None, Header()] = None,
) -> dict[str, Any]:
    user = await verify_access_token(authorization)
    truck = await app.state.database.find_truck_by_auth_user(
        str(user["id"])
    )
    if truck is None or not bool(truck["active"]):
        raise HTTPException(status_code=403, detail="Truck account is not active")
    if payload.device_id != truck["device_id"]:
        raise HTTPException(
            status_code=403,
            detail="The signed-in truck cannot submit another device_id",
        )
    try:
        inserted = await app.state.database.store_reading(payload)
    except RejectedPayload as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
    return {
        "status": "accepted",
        "duplicate": not inserted,
    }


@app.get("/api/stops")
async def get_stops(
    authorization: Annotated[str | None, Header()] = None,
) -> dict[str, Any]:
    user = await verify_access_token(authorization)
    truck = await app.state.database.find_truck_by_auth_user(
        str(user["id"])
    )
    if truck is None or not bool(truck["active"]):
        raise HTTPException(status_code=403, detail="Truck account is not active")

    today = datetime.now(tz=UTC).date()
    rows = await app.state.database.get_stops(
        truck["device_id"],
        today,
    )
    return {
        "date": today.isoformat(),
        "stops": [
            {
                "stop_id": row["stop_id"],
                "lat": row["lat"],
                "lon": row["lon"],
                "radius_m": row["radius_m"],
                "status": row["status"],
            }
            for row in rows
        ],
    }


@app.post("/api/trucks/{device_id}/stops")
async def save_stops(
    device_id: Annotated[
        str,
        Path(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    payload: StopListPayload,
    authorization: Annotated[str | None, Header()] = None,
) -> dict[str, str]:
    user = await verify_access_token(authorization)
    app_metadata = user.get("app_metadata")
    if not isinstance(app_metadata, dict) or app_metadata.get("role") != "admin":
        raise HTTPException(status_code=403, detail="Admin role required")
    truck = await app.state.database.find_truck_by_device_id(device_id)
    if truck is None:
        raise HTTPException(status_code=404, detail="Truck not found")
    await app.state.database.save_stops(device_id, payload)
    return {"status": "saved"}


async def verify_access_token(authorization: str | None) -> dict[str, Any]:
    access_token = parse_bearer_token(authorization)
    try:
        return await app.state.auth.verify_access_token(access_token)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


def parse_bearer_token(authorization: str | None) -> str:
    if authorization is None:
        raise HTTPException(status_code=401, detail="Missing access token")
    scheme, separator, token = authorization.partition(" ")
    if separator != " " or scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(status_code=401, detail="Invalid authorization header")
    return token.strip()


def authentication_http_error(error: AuthenticationError) -> HTTPException:
    if error.status_code in (400, 401, 403):
        return HTTPException(status_code=401, detail="Invalid credentials")
    return HTTPException(status_code=502, detail=str(error))
