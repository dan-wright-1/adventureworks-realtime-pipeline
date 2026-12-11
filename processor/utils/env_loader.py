# utils/env_loader.py
import os
import argparse
from dotenv import load_dotenv

REQUIRED = [
    "POSTGRES_HOST", "POSTGRES_PORT", "POSTGRES_DB", "POSTGRES_USER", "POSTGRES_PASSWORD",
    "MONGO_HOST", "MONGO_PORT", "MONGO_DB", "MONGO_COLLECTION",
    "SNOWFLAKE_ACCOUNT", "SNOWFLAKE_USER", "SNOWFLAKE_WAREHOUSE", "SNOWFLAKE_DATABASE",
    "SNOWFLAKE_SCHEMA", "ORDERS_STAGE", "ORDER_DETAILS_STAGE", "CHAT_STAGE",
]

def load_environment():
    """
    Load settings from the --env file if it exists, then check they are complete.

    In Docker the file is never copied into the image: compose passes its
    values as environment variables (env_file), so a missing file is fine there.
    """
    parser = argparse.ArgumentParser(description="Run with a specific .env file.")
    parser.add_argument("--env", default=".env.dev", help="Path to the .env file to load")
    args, _ = parser.parse_known_args()

    load_dotenv(dotenv_path=args.env)

    missing = [name for name in REQUIRED if not os.getenv(name)]
    if missing:
        raise SystemExit(
            f"Missing settings: {', '.join(missing)}. Copy .env.sample to "
            "processor/.env.docker (Docker) or processor/.env.dev (local) and fill it in."
        )

