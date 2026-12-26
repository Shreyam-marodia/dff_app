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
