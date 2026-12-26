import asyncio
import logging
import ssl

import paho.mqtt.client as mqtt
from paho.mqtt.enums import CallbackAPIVersion
from paho.mqtt.reasoncodes import ReasonCode

from .config import Config
from .db import Database
from .models import ReadingPayload
from .validation import (
    RejectedPayload,
    haversine_distance_m,
    parse_data_topic,
    timestamp_date,
    validate_topic_device_id,
)


LOGGER = logging.getLogger(__name__)


class MqttConsumer:
    def __init__(
        self,
        config: Config,
        database: Database,
        loop: asyncio.AbstractEventLoop,
    ) -> None:
        self._config = config
        self._database = database
        self._loop = loop
        self._client = mqtt.Client(
            CallbackAPIVersion.VERSION2,
            client_id=config.mqtt_client_id,
            protocol=mqtt.MQTTv311,
        )
        self._client.username_pw_set(
            config.mqtt_username,
            config.mqtt_password,
        )
        self._client.tls_set(
            ca_certs=config.mqtt_ca_cert,
            cert_reqs=ssl.CERT_REQUIRED,
            tls_version=ssl.PROTOCOL_TLS_CLIENT,
        )
        self._client.tls_insecure_set(False)
        self._client.on_connect = self._on_connect
        self._client.on_disconnect = self._on_disconnect
        self._client.on_message = self._on_message

    def start(self) -> None:
        self._client.connect_async(
            self._config.mqtt_host,
            self._config.mqtt_port,
            keepalive=30,
        )
        self._client.loop_start()

    def stop(self) -> None:
        self._client.disconnect()
        self._client.loop_stop()

    def _on_connect(
        self,
        client: mqtt.Client,
        userdata: object,
        flags: dict[str, object],
        reason_code: ReasonCode,
        properties: object,
    ) -> None:
        del userdata, flags, properties
        if reason_code != 0:
            LOGGER.error("MQTT connection rejected: %s", reason_code)
            return
        client.subscribe("WasteKMC/truck/+/data", qos=1)

    def _on_disconnect(
        self,
        client: mqtt.Client,
        userdata: object,
        disconnect_flags: object,
        reason_code: ReasonCode,
        properties: object,
    ) -> None:
        del client, userdata, disconnect_flags, properties
        LOGGER.warning("MQTT disconnected: %s", reason_code)

    def _on_message(
        self,
        client: mqtt.Client,
        userdata: object,
        message: mqtt.MQTTMessage,
    ) -> None:
        del client, userdata
        future = asyncio.run_coroutine_threadsafe(
            self._handle_publish(message.topic, message.payload),
            self._loop,
        )
        future.add_done_callback(self._log_future_error)

    async def _handle_publish(self, topic: str, payload_bytes: bytes) -> None:
        topic_device_id = parse_data_topic(topic)
        try:
            payload = ReadingPayload.model_validate_json(payload_bytes)
        except Exception as error:
            raise RejectedPayload("payload is not valid JSON or schema") from error
        validate_topic_device_id(topic_device_id, payload)

        stop_date = timestamp_date(payload.ts)
        stop = await self._database.find_stop(
            payload.device_id,
            stop_date,
            payload.stop_id,
        )
        if stop is None:
            raise RejectedPayload(
                "stop_id is not assigned for this truck and date"
            )

        distance_m = haversine_distance_m(
            payload.lat,
            payload.lon,
            float(stop["lat"]),
            float(stop["lon"]),
        )
        radius_m = float(stop["radius_m"])
        if distance_m > radius_m:
            raise RejectedPayload(
                f"GPS reading is {distance_m:.1f} m from stop; "
                f"radius is {radius_m:.1f} m"
            )

        inserted = await self._database.store_reading(payload)
        if inserted:
            LOGGER.info("Stored reading for %s", payload.device_id)

    @staticmethod
    def _log_future_error(future: asyncio.Future[None]) -> None:
        try:
            future.result()
        except RejectedPayload as error:
            LOGGER.warning("Rejected MQTT publish: %s", error)
        except Exception:
            LOGGER.exception("MQTT publish handler failed")
