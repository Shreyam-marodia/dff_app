import asyncio
from datetime import UTC, datetime

import pytest

from src.auth import AuthService, AuthenticationError, _hash_refresh_token


class FakeDatabase:
    def __init__(self) -> None:
        self.account = {
            "id": "account-id", "username": "truck-one",
            "password_hash": "", "role": "truck",
            "device_id": "1CDBD443ED20", "active": True,
        }
        self.refreshes = []

    async def find_account_by_username(self, username):
        return self.account if username == self.account["username"] else None

    async def find_account_by_id(self, account_id):
        return self.account if account_id == self.account["id"] else None

    async def create_refresh_token(self, account_id, token_hash, expires_at):
        self.refreshes.append((account_id, token_hash, expires_at))

    async def rotate_refresh_token(self, old_hash, new_hash, new_expires_at):
        for index, (account_id, token_hash, expires_at) in enumerate(self.refreshes):
            if token_hash == old_hash and expires_at > datetime.now(tz=UTC):
                self.refreshes.pop(index)
                self.refreshes.append((account_id, new_hash, new_expires_at))
                return self.account
        return None

    async def revoke_refresh_token(self, token_hash):
        self.refreshes = [row for row in self.refreshes if row[1] != token_hash]


def service(database):
    auth = AuthService(database, "test-signing-secret", 900, 3600, 2, 60)
    database.account["password_hash"] = auth.hash_password("correct password")
    return auth


def test_login_hashes_password_and_returns_rotating_tokens() -> None:
    database = FakeDatabase()
    result = asyncio.run(service(database).login("truck-one", "correct password", "127.0.0.1"))
    assert result["access_token"] and result["refresh_token"]
    assert result["role"] == "truck"
    assert database.refreshes[0][1] == _hash_refresh_token(result["refresh_token"])


def test_refresh_rotates_old_token() -> None:
    database = FakeDatabase()
    auth = service(database)
    first = asyncio.run(auth.login("truck-one", "correct password", "127.0.0.1"))
    second = asyncio.run(auth.refresh(first["refresh_token"]))
    assert second["refresh_token"] != first["refresh_token"]
    with pytest.raises(AuthenticationError) as error:
        asyncio.run(auth.refresh(first["refresh_token"]))
    assert error.value.status_code == 401


def test_deactivated_account_cannot_use_existing_access_token() -> None:
    database = FakeDatabase()
    auth = service(database)
    result = asyncio.run(auth.login("truck-one", "correct password", "127.0.0.1"))
    database.account["active"] = False
    with pytest.raises(AuthenticationError) as error:
        asyncio.run(auth.verify_access_token(result["access_token"]))
    assert error.value.status_code == 401


def test_failed_logins_are_rate_limited() -> None:
    database = FakeDatabase()
    auth = service(database)
    for _ in range(2):
        with pytest.raises(AuthenticationError) as error:
            asyncio.run(auth.login("truck-one", "wrong", "127.0.0.1"))
        assert error.value.status_code == 401
    with pytest.raises(AuthenticationError) as error:
        asyncio.run(auth.login("truck-one", "wrong", "127.0.0.1"))
    assert error.value.status_code == 429
