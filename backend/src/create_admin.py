import asyncio
from getpass import getpass

import asyncpg
from argon2 import PasswordHasher

from .config import Config
from .db import Database


async def create_admin() -> None:
    username = input("Admin username: ").strip()
    password = getpass("Admin password: ")
    confirmation = getpass("Confirm admin password: ")
    if not username:
        raise SystemExit("Admin username is required")
    if not password or password != confirmation:
        raise SystemExit("Passwords must match and cannot be empty")

    config = Config.from_env()
    database = await Database.connect(config.database_url)
    try:
        password_hash = PasswordHasher().hash(password)
        await database.create_account(
            username,
            password_hash,
            "admin",
            None,
        )
    except asyncpg.UniqueViolationError as error:
        raise SystemExit("An account with that username already exists") from error
    finally:
        await database.close()
    print("Admin account created")


def main() -> None:
    asyncio.run(create_admin())


if __name__ == "__main__":
    main()
