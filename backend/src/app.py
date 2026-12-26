import asyncio
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from .auth import AuthenticationError, SupabaseAuth
from .config import Config
from .db import Database
from .mqtt import MqttConsumer


class LoginRequest(BaseModel):
    email: str
    password: str


@asynccontextmanager
async def lifespan(app: FastAPI):
    config = Config.from_env()
    database = await Database.connect(config.database_url)
    consumer = MqttConsumer(
        config,
        database,
        asyncio.get_running_loop(),
    )
    consumer.start()
    app.state.auth = SupabaseAuth(
        config.supabase_url,
        config.supabase_anon_key,
    )
    app.state.database = database
    app.state.mqtt = consumer
    try:
        yield
    finally:
        consumer.stop()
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
        if error.status_code in (400, 401, 403):
            raise HTTPException(status_code=401, detail="Invalid credentials") from error
        raise HTTPException(status_code=502, detail=str(error)) from error
