-- Evidence queries for a demo run.
use role adventure_role;
use schema adventure_db.raw_ext;

-- Rows landed and how fresh they are.
select 'orders' as tbl, count(*) as row_count, max(loaded_at) as last_load from orders_raw
union all select 'order_details', count(*), max(loaded_at) from order_details_raw
union all select 'chat_logs', count(*), max(loaded_at) from chat_logs_raw;

-- Seconds from an order being modified in PostgreSQL to landing in Snowflake.
-- The generator writes last_modified in Denver time without an offset.
select
  count(*) as orders,
  round(median(datediff('second', last_modified, convert_timezone('America/Denver', loaded_at)::timestamp_ntz))) as median_lag_s,
  max(datediff('second', last_modified, convert_timezone('America/Denver', loaded_at)::timestamp_ntz)) as max_lag_s
from orders_raw;

-- Task runs: how many ran vs were skipped.
select state, count(*) as runs
from table(information_schema.task_history(task_name => 'LOAD_RAW_TABLES',
       scheduled_time_range_start => dateadd('hour', -24, current_timestamp())))
group by state;

-- Warehouse credits in the last day (ACCOUNT_USAGE lags up to ~3 hours).
-- Run this one as ACCOUNTADMIN: ADVENTURE_ROLE can't see account usage.
-- select warehouse_name, sum(credits_used) as credits
-- from snowflake.account_usage.warehouse_metering_history
-- where warehouse_name = 'ADVENTURE_WH' and start_time > dateadd('day', -1, current_timestamp())
-- group by warehouse_name;
