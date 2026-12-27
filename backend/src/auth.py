import hashlib
import secrets
from collections import defaultdict, deque
from datetime import UTC, datetime, timedelta
from typing import Any, Literal

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError

from .db import Database


class AuthenticationError(RuntimeError):
    def __init__(self, message: str, status_code: int) -> None:
        super().__init__(message)
        self.status_code = status_code


class AuthService:
    def __init__(
        self,
        database: Database,
        signing_secret: str,
        access_ttl_seconds: int,
        refresh_ttl_seconds: int,
        login_failure_limit: int,
        login_window_seconds: int,
    ) -> None:
        self._database = database
        self._signing_secret = signing_secret
        self._access_ttl_seconds = access_ttl_seconds
        self._refresh_ttl_seconds = refresh_ttl_seconds
        self._login_failure_limit = login_failure_limit
        self._login_window_seconds = login_window_seconds
        self._passwords = PasswordHasher()
        self._failed_logins: defaultdict[str, deque[datetime]] = defaultdict(deque)

    async def login(
        self,
        username: str,
        password: str,
        client_ip: str,
        *,
        required_role: Literal["truck", "admin"] = "truck",
    ) -> dict[str, Any]:
        rate_key = f"{client_ip}:{username.casefold()}"
        now = datetime.now(tz=UTC)
        attempts = self._failed_logins[rate_key]
        cutoff = now - timedelta(seconds=self._login_window_seconds)
        while attempts and attempts[0] < cutoff:
            attempts.popleft()
        if len(attempts) >= self._login_failure_limit:
            raise AuthenticationError(
                "Too many failed login attempts",
                status_code=429,
            )

        account = await self._database.find_account_by_username(username)
        valid = (
            account is not None
            and bool(account["active"])
            and account["role"] == required_role
            and self._verify_password(password, str(account["password_hash"]))
        )
        if not valid:
            attempts.append(now)
            raise AuthenticationError(
                "Invalid credentials",
                status_code=401,
            )

        attempts.clear()
        access_token, expires_at = self._create_access_token(
            account,
            csrf_token=None,
        )
        refresh_token = secrets.token_urlsafe(48)
        refresh_expires_at = now + timedelta(
            seconds=self._refresh_ttl_seconds
        )
        await self._database.create_refresh_token(
            str(account["id"]),
            _hash_refresh_token(refresh_token),
            refresh_expires_at,
        )
        return {
            "access_token": access_token,
            "refresh_token": refresh_token,
            "expires_at": expires_at,
            "expires_in": self._access_ttl_seconds,
            "role": account["role"],
            "device_id": account["device_id"],
        }

    async def admin_login(
        self,
        username: str,
        password: str,
        client_ip: str,
    ) -> dict[str, Any]:
        rate_key = f"{client_ip}:{username.casefold()}"
        now = datetime.now(tz=UTC)
        attempts = self._failed_logins[rate_key]
        cutoff = now - timedelta(seconds=self._login_window_seconds)
        while attempts and attempts[0] < cutoff:
            attempts.popleft()
        if len(attempts) >= self._login_failure_limit:
            raise AuthenticationError(
                "Too many failed login attempts",
                status_code=429,
            )

        account = await self._database.find_account_by_username(username)
        valid = (
            account is not None
            and bool(account["active"])
            and account["role"] == "admin"
            and self._verify_password(password, str(account["password_hash"]))
        )
        if not valid:
            attempts.append(now)
            raise AuthenticationError(
                "Invalid credentials",
                status_code=401,
            )

        attempts.clear()
        csrf_token = secrets.token_urlsafe(32)
        access_token, expires_at = self._create_access_token(
            account,
            csrf_token=csrf_token,
        )
        return {
            "access_token": access_token,
            "csrf_token": csrf_token,
            "expires_at": expires_at,
        }

    async def refresh(self, refresh_token: str) -> dict[str, Any]:
        now = datetime.now(tz=UTC)
        old_hash = _hash_refresh_token(refresh_token)
        new_refresh_token = secrets.token_urlsafe(48)
        new_hash = _hash_refresh_token(new_refresh_token)
        new_expires_at = now + timedelta(seconds=self._refresh_ttl_seconds)
        account = await self._database.rotate_refresh_token(
            old_hash,
            new_hash,
            new_expires_at,
        )
        if account is None:
            raise AuthenticationError(
                "Invalid refresh token",
                status_code=401,
            )
        access_token, expires_at = self._create_access_token(
            account,
            csrf_token=None,
        )
        return {
            "access_token": access_token,
            "refresh_token": new_refresh_token,
            "expires_at": expires_at,
            "expires_in": self._access_ttl_seconds,
            "role": account["role"],
            "device_id": account["device_id"],
        }

    async def logout(self, refresh_token: str) -> None:
        await self._database.revoke_refresh_token(
            _hash_refresh_token(refresh_token)
        )

    async def verify_access_token(self, access_token: str) -> dict[str, Any]:
        try:
            payload = jwt.decode(
                access_token,
                self._signing_secret,
                algorithms=["HS256"],
                options={"require": ["exp", "iat", "sub", "role"]},
            )
        except jwt.PyJWTError as error:
            raise AuthenticationError(
                "Invalid access token",
                status_code=401,
            ) from error
        if payload.get("type") != "access":
            raise AuthenticationError(
                "Invalid access token",
                status_code=401,
            )
        account = await self._database.find_account_by_id(str(payload["sub"]))
        if (
            account is None
            or not bool(account["active"])
            or account["role"] != payload["role"]
        ):
            raise AuthenticationError(
                "Account is not active",
                status_code=401,
            )
        return {
            "id": str(account["id"]),
            "role": account["role"],
            "device_id": account["device_id"],
            "csrf_token": payload.get("csrf"),
        }

    def hash_password(self, password: str) -> str:
        return self._passwords.hash(password)

    def _verify_password(self, password: str, password_hash: str) -> bool:
        try:
            return self._passwords.verify(password_hash, password)
        except VerifyMismatchError:
            return False

    def _create_access_token(
        self,
        account: Any,
        *,
        csrf_token: str | None,
    ) -> tuple[str, int]:
        now = datetime.now(tz=UTC)
        expires_at = now + timedelta(seconds=self._access_ttl_seconds)
        payload: dict[str, Any] = {
            "sub": str(account["id"]),
            "role": account["role"],
            "device_id": account["device_id"],
            "type": "access",
            "iat": now,
            "exp": expires_at,
        }
        if csrf_token is not None:
            payload["csrf"] = csrf_token
        token = jwt.encode(payload, self._signing_secret, algorithm="HS256")
        return token, int(expires_at.timestamp())


def _hash_refresh_token(refresh_token: str) -> str:
    return hashlib.sha256(refresh_token.encode("utf-8")).hexdigest()
