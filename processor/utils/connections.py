# utils/connections.py
import os
import pymongo
import psycopg2
from snowflake.connector import connect


def get_postgres_connection():
    return psycopg2.connect(
        host=os.getenv("POSTGRES_HOST"),
        port=os.getenv("POSTGRES_PORT"),
        dbname=os.getenv("POSTGRES_DB"),
        user=os.getenv("POSTGRES_USER"),
        password=os.getenv("POSTGRES_PASSWORD")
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
    )
    if os.getenv("SNOWFLAKE_ROLE"):
        params["role"] = os.getenv("SNOWFLAKE_ROLE")
    key_file = os.getenv("SNOWFLAKE_PRIVATE_KEY_FILE")
    if key_file:
        params["authenticator"] = "SNOWFLAKE_JWT"
        params["private_key_file"] = key_file
        if os.getenv("SNOWFLAKE_PRIVATE_KEY_FILE_PWD"):
            params["private_key_file_pwd"] = os.getenv("SNOWFLAKE_PRIVATE_KEY_FILE_PWD")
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
