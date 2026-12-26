import asyncio
from unittest.mock import AsyncMock, Mock, patch

import pytest

from src.auth import AuthenticationError, SupabaseAuth


def test_login_returns_supabase_session() -> None:
    response = Mock(status_code=200)
    response.json.return_value = {"access_token": "token"}
    client = AsyncMock()
    client.post.return_value = response
    client.__aenter__.return_value = client
    client.__aexit__.return_value = None

    with patch("src.auth.httpx.AsyncClient", return_value=client):
        result = asyncio.run(
            SupabaseAuth(
                "https://project.supabase.co",
                "anon-key",
            ).login("driver@example.com", "password")
        )

    assert result == {"access_token": "token"}


def test_login_rejects_bad_credentials() -> None:
    response = Mock(status_code=400)
    client = AsyncMock()
    client.post.return_value = response
    client.__aenter__.return_value = client
    client.__aexit__.return_value = None

    with patch("src.auth.httpx.AsyncClient", return_value=client):
        with pytest.raises(AuthenticationError) as error:
            asyncio.run(
                SupabaseAuth(
                    "https://project.supabase.co",
                    "anon-key",
                ).login("driver@example.com", "wrong")
            )

    assert error.value.status_code == 400


def test_verify_access_token_returns_supabase_user() -> None:
    response = Mock(status_code=200)
    response.json.return_value = {"id": "user-id"}
    client = AsyncMock()
    client.get.return_value = response
    client.__aenter__.return_value = client
    client.__aexit__.return_value = None

    with patch("src.auth.httpx.AsyncClient", return_value=client):
        result = asyncio.run(
            SupabaseAuth(
                "https://project.supabase.co",
                "anon-key",
            ).verify_access_token("access-token")
        )

    assert result == {"id": "user-id"}


def test_refresh_returns_new_supabase_session() -> None:
    response = Mock(status_code=200)
    response.json.return_value = {"access_token": "new-access"}
    client = AsyncMock()
    client.post.return_value = response
    client.__aenter__.return_value = client
    client.__aexit__.return_value = None

    with patch("src.auth.httpx.AsyncClient", return_value=client):
        result = asyncio.run(
            SupabaseAuth(
                "https://project.supabase.co",
                "anon-key",
            ).refresh("refresh-token")
        )

    assert result == {"access_token": "new-access"}
