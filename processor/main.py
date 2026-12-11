# Entry point: main.py
from utils.env_loader import load_environment
from etl.load import upload_dataframe_to_stage
from utils.watermark import get_watermark, update_watermark
from utils.connections import get_postgres_connection, get_mongo_collection
from etl.extract import extract_table_data, extract_chat_logs
import pandas as pd
import snowflake.connector
from datetime import datetime, timezone
import time
import os

load_environment()

INTERVAL = int(os.getenv("PROCESSOR_INTERVAL_SEC", "0"))

global orders_since
orders_since = None

global order_details_since
order_details_since = None

# You are in charge of this run_once() function:
def run_once():

    # Get database connections
    pg_conn = get_postgres_connection()
    mongo_collection = get_mongo_collection()

    # --- Extract from PostgreSQL source ---
    
    # -- Orders -- 
    orders_source = "orders"
    orders_since = get_watermark(orders_source, pg_conn)
    df_orders = extract_table_data(orders_source, orders_since)

    if not df_orders.empty:
        print(f"Extracted {len(df_orders)} rows from orders since {orders_since}.")
        orders_max_ts = df_orders["last_modified"].max()
        stage = os.getenv("ORDERS_STAGE")
        upload_dataframe_to_stage(df_orders, "orders", stage, orders_max_ts, file_format="csv")
        update_watermark(orders_source, orders_max_ts, pg_conn)
    else:
        print("No new orders data found.")

    # -- Order Details -- 
    details_source = "order_details"
    details_since = get_watermark(details_source, pg_conn)
    df_details = extract_table_data("order_details", details_since)

    if not df_details.empty:
        print(f"Extracted {len(df_details)} rows from order details.")
        details_max_ts = df_details["last_modified"].max()
        stage = os.getenv("ORDER_DETAILS_STAGE")
        upload_dataframe_to_stage(df_details, "order_details", stage, details_max_ts, file_format="csv")
        update_watermark(details_source, details_max_ts, pg_conn)
    else:
        print("No new order_details data found.")    

    # --- Extract from MongoDB source ---

    # --- CHAT LOGS ---
    chat_source = "chat_logs"
    chat_since = get_watermark(chat_source, pg_conn)
    df_chat = extract_chat_logs(chat_since, mongo_collection)

    if df_chat is not None and not df_chat.empty:
        print(f"Extracted {len(df_chat)} chat logs.")
        chat_max_ts = df_chat["last_modified"].max()
        stage = os.getenv("CHAT_STAGE")
        upload_dataframe_to_stage(df_chat, "chat_logs", stage, chat_max_ts, file_format="json")
        update_watermark(chat_source, chat_max_ts, pg_conn)
    else:
        print("No new chat logs found.")


def main():
    if INTERVAL > 0:
        print(f"Running processor every {INTERVAL} seconds...")
        while True:
            print(".") # printing a dot so you can see it running even if empty
            run_once()
            time.sleep(INTERVAL)
    else:
        run_once()


if __name__ == "__main__":
    main()
