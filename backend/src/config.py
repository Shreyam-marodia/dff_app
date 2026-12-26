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
    mqtt_host: str
    mqtt_port: int
    mqtt_username: str
    mqtt_password: str
    mqtt_client_id: str
    mqtt_ca_cert: str
    supabase_url: str
    supabase_anon_key: str

    @classmethod
    def from_env(cls) -> "Config":
        mqtt_port = _integer("MQTT_PORT", default=8883)
        bind_port = _integer("BIND_PORT", default=8080)
        return cls(
            database_url=_required("DATABASE_URL"),
            bind_host=environ.get("BIND_HOST", "0.0.0.0"),
            bind_port=bind_port,
            mqtt_host=_required("MQTT_HOST"),
            mqtt_port=mqtt_port,
            mqtt_username=_required("MQTT_USERNAME"),
            mqtt_password=_required("MQTT_PASSWORD"),
            mqtt_client_id=environ.get("MQTT_CLIENT_ID", "wastekmc-backend"),
            mqtt_ca_cert=_required("MQTT_CA_CERT"),
            supabase_url=_required("SUPABASE_URL").rstrip("/"),
            supabase_anon_key=_required("SUPABASE_ANON_KEY"),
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
