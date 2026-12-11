# utils/connections.py
import os
import pymongo
import psycopg2
from cryptography.hazmat.primitives import serialization
from snowflake.connector import connect


def get_postgres_connection():
    return psycopg2.connect(
        host=os.getenv("POSTGRES_HOST"),
        port=os.getenv("POSTGRES_PORT"),
        dbname=os.getenv("POSTGRES_DB"),
        user=os.getenv("POSTGRES_USER"),
        password=os.getenv("POSTGRES_PASSWORD")
    )

def load_private_key(path, password=None):
    """Read a PEM private key and return it in the DER form the connector takes.

    The connector can read the file itself, but it rejects one that looks
    writable by others, and Docker Desktop on Windows shows every mounted file
    that way. Keep the key readable only by you on the host.
    """
    with open(path, "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password.encode() if password else None)
    return key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )

def get_snowflake_connection():
    """Connect with key-pair auth when a private key file is set, else a password.

    Snowflake no longer allows password-only sign-in for most users, so a
    service user with a key pair is the supported way to run this unattended.
    """
    params = dict(
        user=os.getenv("SNOWFLAKE_USER"),
        account=os.getenv("SNOWFLAKE_ACCOUNT"),
        warehouse=os.getenv("SNOWFLAKE_WAREHOUSE"),
        database=os.getenv("SNOWFLAKE_DATABASE"),
        schema=os.getenv("SNOWFLAKE_SCHEMA"),
        # We run no async queries, so always log out when the connection closes.
        enable_server_session_keep_alive_auto_detection=False,
    )
    if os.getenv("SNOWFLAKE_ROLE"):
        params["role"] = os.getenv("SNOWFLAKE_ROLE")
    key_file = os.getenv("SNOWFLAKE_PRIVATE_KEY_FILE")
    if key_file:
        params["authenticator"] = "SNOWFLAKE_JWT"
        params["private_key"] = load_private_key(key_file, os.getenv("SNOWFLAKE_PRIVATE_KEY_FILE_PWD"))
    else:
        params["password"] = os.getenv("SNOWFLAKE_PASSWORD")
    return connect(**params)

def get_mongo_collection():
    client = pymongo.MongoClient(
        host=os.getenv("MONGO_HOST"),
        port=int(os.getenv("MONGO_PORT"))
    )
    db = client[os.getenv("MONGO_DB")]
    return db[os.getenv("MONGO_COLLECTION")]
