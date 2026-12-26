from typing import Any

import httpx


class SupabaseAuth:
    def __init__(self, url: str, anon_key: str) -> None:
        self._url = url
        self._anon_key = anon_key

    async def login(self, email: str, password: str) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.post(
                f"{self._url}/auth/v1/token",
                params={"grant_type": "password"},
                headers={
                    "apikey": self._anon_key,
                    "Content-Type": "application/json",
                },
                json={"email": email, "password": password},
            )
        if response.status_code != 200:
            raise AuthenticationError(
                "Supabase rejected the credentials",
                status_code=response.status_code,
            )
        result = response.json()
        if not isinstance(result, dict):
            raise AuthenticationError(
                "Supabase returned an invalid login response",
                status_code=502,
            )
        return result

    async def refresh(self, refresh_token: str) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.post(
                f"{self._url}/auth/v1/token",
                params={"grant_type": "refresh_token"},
                headers={
                    "apikey": self._anon_key,
                    "Content-Type": "application/json",
                },
                json={"refresh_token": refresh_token},
            )
        if response.status_code != 200:
            raise AuthenticationError(
                "Supabase rejected the refresh token",
                status_code=response.status_code,
            )
        result = response.json()
        if not isinstance(result, dict):
            raise AuthenticationError(
                "Supabase returned an invalid refresh response",
                status_code=502,
            )
        return result

    async def verify_access_token(self, access_token: str) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.get(
                f"{self._url}/auth/v1/user",
                headers={
                    "apikey": self._anon_key,
                    "Authorization": f"Bearer {access_token}",
                },
            )
        if response.status_code != 200:
            raise AuthenticationError(
                "Supabase rejected the access token",
                status_code=response.status_code,
            )
        result = response.json()
        if not isinstance(result, dict):
            raise AuthenticationError(
                "Supabase returned an invalid user response",
                status_code=502,
            )
        return result


class AuthenticationError(RuntimeError):
    def __init__(self, message: str, status_code: int) -> None:
        super().__init__(message)
        self.status_code = status_code
