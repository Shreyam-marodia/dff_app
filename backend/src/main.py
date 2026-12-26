import uvicorn

from .config import Config


def main() -> None:
    config = Config.from_env()
    uvicorn.run(
        "src.app:app",
        host=config.bind_host,
        port=config.bind_port,
        reload=False,
    )


if __name__ == "__main__":
    main()
