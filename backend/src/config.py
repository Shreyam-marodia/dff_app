from dataclasses import dataclass
from os import environ

from dotenv import load_dotenv


load_dotenv()


class ConfigError(RuntimeError):
    pass


@dataclass(frozen=True)
class Config:
    database_url: str
    bind_host: str
    bind_port: int
    auth_signing_secret: str
    access_ttl_seconds: int
    refresh_ttl_seconds: int
    login_failure_limit: int
    login_window_seconds: int

    @classmethod
    def from_env(cls) -> "Config":
        bind_port = _integer("BIND_PORT", default=8080)
        return cls(
            database_url=_required("DATABASE_URL"),
            bind_host=environ.get("BIND_HOST", "0.0.0.0"),
            bind_port=bind_port,
            auth_signing_secret=_required("AUTH_SIGNING_SECRET"),
            access_ttl_seconds=_integer(
                "ACCESS_TOKEN_TTL_SECONDS",
                default=900,
            ),
            refresh_ttl_seconds=_integer(
                "REFRESH_TOKEN_TTL_SECONDS",
                default=2_592_000,
            ),
            login_failure_limit=_integer(
                "LOGIN_FAILURE_LIMIT",
                default=5,
            ),
            login_window_seconds=_integer(
                "LOGIN_WINDOW_SECONDS",
                default=900,
            ),
        )


def _required(name: str) -> str:
    value = environ.get(name)
    if value is None or not value.strip():
        raise ConfigError(f"{name} is required")
    return value


def _integer(name: str, default: int) -> int:
    value = environ.get(name)
    if value is None:
        return default
    try:
        return int(value)
    except ValueError as error:
        raise ConfigError(f"{name} must be an integer") from error
