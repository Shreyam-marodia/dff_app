import hmac
import re
import secrets
import unicodedata
from contextlib import asynccontextmanager
from datetime import UTC, date, datetime
from pathlib import Path
from typing import Annotated, Any

import asyncpg
from fastapi import FastAPI, Header, HTTPException, Path as PathParam, Request, Response
from fastapi.responses import FileResponse

from .auth import AuthenticationError, AuthService
from .config import Config
from .db import Database
from .models import (
    DEVICE_ID_PATTERN,
    AdminCreateTruckRequest,
    AdminResetPasswordRequest,
    LoginRequest,
    ReadingPayload,
    RefreshRequest,
    StopListPayload,
    StopMutation,
)
from .validation import RejectedPayload


@asynccontextmanager
async def lifespan(app: FastAPI):
    config = Config.from_env()
    database = await Database.connect(config.database_url)
    app.state.auth = AuthService(
        database=database,
        signing_secret=config.auth_signing_secret,
        access_ttl_seconds=config.access_ttl_seconds,
        refresh_ttl_seconds=config.refresh_ttl_seconds,
        login_failure_limit=config.login_failure_limit,
        login_window_seconds=config.login_window_seconds,
    )
    app.state.database = database
    app.state.config = config
    try:
        yield
    finally:
        await database.close()


app = FastAPI(title="WasteKMC backend", lifespan=lifespan)
ADMIN_DIRECTORY = Path(__file__).resolve().parents[1] / "admin"


@app.get("/healthz")
async def healthz() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/api/auth/login")
async def login(request: Request, payload: LoginRequest) -> dict[str, Any]:
    try:
        return await app.state.auth.login(
            payload.username,
            payload.password,
            client_ip(request),
            required_role="truck",
        )
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


@app.post("/api/auth/refresh")
async def refresh(payload: RefreshRequest) -> dict[str, Any]:
    try:
        return await app.state.auth.refresh(payload.refresh_token)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


@app.post("/api/auth/logout")
async def logout(payload: RefreshRequest) -> dict[str, str]:
    try:
        await app.state.auth.logout(payload.refresh_token)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error
    return {"status": "logged_out"}


@app.post("/api/readings")
async def submit_reading(
    payload: ReadingPayload,
    authorization: Annotated[str | None, Header()] = None,
) -> dict[str, Any]:
    user = await verify_access_token(authorization)
    require_truck(user)
    truck = await app.state.database.find_truck_by_account_id(user["id"])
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
    require_truck(user)
    truck = await app.state.database.find_truck_by_account_id(user["id"])
    if truck is None or not bool(truck["active"]):
        raise HTTPException(status_code=403, detail="Truck account is not active")

    today = datetime.now(tz=UTC).date()
    rows = await app.state.database.get_stops(truck["device_id"], today)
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
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    payload: StopListPayload,
    authorization: Annotated[str | None, Header()] = None,
) -> dict[str, str]:
    user = await verify_access_token(authorization)
    require_admin_role(user)
    truck = await app.state.database.find_truck_by_device_id(device_id)
    if truck is None:
        raise HTTPException(status_code=404, detail="Truck not found")
    await app.state.database.save_stops(device_id, payload)
    return {"status": "saved"}


@app.post("/api/admin/login")
async def admin_login(
    request: Request,
    response: Response,
    payload: LoginRequest,
) -> dict[str, Any]:
    try:
        result = await app.state.auth.admin_login(
            payload.username,
            payload.password,
            client_ip(request),
        )
    except AuthenticationError as error:
        raise authentication_http_error(error) from error
    response.set_cookie(
        "admin_session",
        result["access_token"],
        max_age=app.state.config.access_ttl_seconds,
        secure=True,
        httponly=True,
        samesite="strict",
        path="/api/admin",
    )
    return {
        "csrf_token": result["csrf_token"],
        "expires_at": result["expires_at"],
    }


@app.post("/api/admin/logout")
async def admin_logout(
    request: Request,
    response: Response,
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    response.delete_cookie("admin_session", path="/api/admin")
    return {"status": "logged_out"}


@app.get("/api/admin/trucks")
async def admin_trucks(
    request: Request,
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> list[dict[str, Any]]:
    await require_admin(request, csrf_token)
    rows = await app.state.database.list_trucks()
    return [dict(row) for row in rows]


@app.post("/api/admin/trucks")
async def admin_add_truck(
    request: Request,
    payload: AdminCreateTruckRequest,
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    password_hash = app.state.auth.hash_password(payload.password)
    username_base = username_from_truck_name(payload.name)
    for attempt in range(10):
        device_id = secrets.token_hex(6).upper()
        username = username_base if attempt == 0 else f"{username_base}-{attempt + 1}"
        try:
            await app.state.database.create_truck_with_account(
                device_id,
                payload.name.strip(),
                username,
                password_hash,
            )
            return {
                "status": "created",
                "device_id": device_id,
                "username": username,
            }
        except asyncpg.UniqueViolationError:
            continue
    raise HTTPException(
        status_code=409,
        detail="Could not generate a unique truck ID and username",
    )


@app.post("/api/admin/trucks/{device_id}/deactivate")
async def admin_deactivate_truck(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    if not await app.state.database.deactivate_truck_account(device_id):
        raise HTTPException(status_code=404, detail="Truck account not found")
    return {"status": "deactivated"}


@app.post("/api/admin/trucks/{device_id}/reset-password")
async def admin_reset_password(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    payload: AdminResetPasswordRequest,
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    password_hash = app.state.auth.hash_password(payload.password)
    if not await app.state.database.reset_truck_password(
        device_id,
        password_hash,
    ):
        raise HTTPException(status_code=404, detail="Truck account not found")
    return {"status": "password_reset"}


@app.get("/api/admin/trucks/{device_id}/stops")
async def admin_get_stops(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    date_value: Annotated[str, Header(alias="X-Date")] = "",
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, Any]:
    await require_admin(request, csrf_token)
    stop_date = parse_date(date_value)
    rows = await app.state.database.get_stops(device_id, stop_date)
    return {
        "date": stop_date.isoformat(),
        "stops": [dict(row) for row in rows],
    }


@app.post("/api/admin/trucks/{device_id}/stops")
async def admin_add_stop(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    payload: StopMutation,
    date_value: Annotated[str, Header(alias="X-Date")] = "",
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    stop_date = parse_date(date_value)
    stop_id = await app.state.database.add_stop(
        device_id,
        stop_date,
        payload.lat,
        payload.lon,
        payload.radius_m,
    )
    return {"stop_id": stop_id}


@app.put("/api/admin/trucks/{device_id}/stops/{stop_id}")
async def admin_update_stop(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    stop_id: str,
    payload: StopMutation,
    date_value: Annotated[str, Header(alias="X-Date")] = "",
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    stop_date = parse_date(date_value)
    status = await app.state.database.find_stop_status(
        device_id,
        stop_date,
        stop_id,
    )
    if status is None:
        raise HTTPException(status_code=404, detail="Stop not found")
    if status == "done":
        raise HTTPException(status_code=409, detail="Completed stops are locked")
    if not await app.state.database.update_stop(
        device_id,
        stop_date,
        stop_id,
        payload.lat,
        payload.lon,
        payload.radius_m,
    ):
        raise HTTPException(status_code=404, detail="Stop not found")
    return {"status": "updated"}


@app.delete("/api/admin/trucks/{device_id}/stops/{stop_id}")
async def admin_delete_stop(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    stop_id: str,
    date_value: Annotated[str, Header(alias="X-Date")] = "",
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, str]:
    await require_admin(request, csrf_token)
    stop_date = parse_date(date_value)
    status = await app.state.database.find_stop_status(
        device_id,
        stop_date,
        stop_id,
    )
    if status is None:
        raise HTTPException(status_code=404, detail="Stop not found")
    if status == "done":
        raise HTTPException(status_code=409, detail="Completed stops are locked")
    if not await app.state.database.delete_stop(
        device_id,
        stop_date,
        stop_id,
    ):
        raise HTTPException(status_code=404, detail="Stop not found")
    return {"status": "deleted"}


@app.get("/api/admin/trucks/{device_id}/readings")
async def admin_get_readings(
    request: Request,
    device_id: Annotated[
        str,
        PathParam(pattern=DEVICE_ID_PATTERN.pattern),
    ],
    date_value: Annotated[str, Header(alias="X-Date")] = "",
    csrf_token: Annotated[
        str | None,
        Header(alias="X-CSRF-Token"),
    ] = None,
) -> dict[str, Any]:
    await require_admin(request, csrf_token)
    stop_date = parse_date(date_value)
    rows = await app.state.database.get_readings(device_id, stop_date)
    return {
        "date": stop_date.isoformat(),
        "readings": [dict(row) for row in rows],
    }


@app.get("/admin", include_in_schema=False)
@app.get("/admin/", include_in_schema=False)
async def admin_page() -> FileResponse:
    return FileResponse(ADMIN_DIRECTORY / "index.html")


@app.get("/admin/app.js", include_in_schema=False)
async def admin_script() -> FileResponse:
    return FileResponse(ADMIN_DIRECTORY / "app.js", media_type="text/javascript")


@app.get("/admin/style.css", include_in_schema=False)
async def admin_style() -> FileResponse:
    return FileResponse(ADMIN_DIRECTORY / "style.css", media_type="text/css")


async def verify_access_token(authorization: str | None) -> dict[str, Any]:
    access_token = parse_bearer_token(authorization)
    try:
        return await app.state.auth.verify_access_token(access_token)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error


async def require_admin(
    request: Request,
    csrf_token: str | None,
) -> dict[str, Any]:
    session = request.cookies.get("admin_session")
    if session is None:
        raise HTTPException(status_code=401, detail="Admin login required")
    try:
        user = await app.state.auth.verify_access_token(session)
    except AuthenticationError as error:
        raise authentication_http_error(error) from error
    require_admin_role(user)
    if (
        csrf_token is None
        or user.get("csrf_token") is None
        or not hmac.compare_digest(csrf_token, str(user["csrf_token"]))
    ):
        raise HTTPException(status_code=403, detail="CSRF validation failed")
    return user


def require_truck(user: dict[str, Any]) -> None:
    if user.get("role") != "truck":
        raise HTTPException(status_code=403, detail="Truck role required")


def require_admin_role(user: dict[str, Any]) -> None:
    if user.get("role") != "admin":
        raise HTTPException(status_code=403, detail="Admin role required")


def parse_bearer_token(authorization: str | None) -> str:
    if authorization is None:
        raise HTTPException(status_code=401, detail="Missing access token")
    scheme, separator, token = authorization.partition(" ")
    if separator != " " or scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(status_code=401, detail="Invalid authorization header")
    return token.strip()


def parse_date(value: str) -> date:
    try:
        return date.fromisoformat(value)
    except ValueError as error:
        raise HTTPException(
            status_code=400,
            detail="date must use YYYY-MM-DD",
        ) from error


def client_ip(request: Request) -> str:
    if request.client is None:
        return "unknown"
    return request.client.host


def username_from_truck_name(name: str) -> str:
    normalized = unicodedata.normalize("NFKD", name)
    ascii_name = normalized.encode("ascii", "ignore").decode("ascii")
    username = re.sub(r"[^a-zA-Z0-9]+", "-", ascii_name).strip("-").lower()
    return (username or "truck")[:40]


def authentication_http_error(error: AuthenticationError) -> HTTPException:
    if error.status_code == 429:
        return HTTPException(status_code=429, detail=str(error))
    if error.status_code in (400, 401, 403):
        return HTTPException(status_code=401, detail="Invalid credentials")
    return HTTPException(status_code=502, detail=str(error))
