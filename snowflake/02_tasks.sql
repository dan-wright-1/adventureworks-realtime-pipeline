-- The load task. It checks every minute, but the WHEN clause is evaluated
-- without a warehouse: if no new files have reached a stage, the run is
-- skipped and costs nothing. The processor refreshes each stage's directory
-- table after every upload, which is what the streams below watch.
use role adventure_role;
use schema adventure_db.raw_ext;

create or replace stream orders_stage_files        on stage orders_stage;
create or replace stream order_details_stage_files on stage order_details_stage;
create or replace stream chat_stage_files          on stage chat_stage;

create or replace task load_raw_tables
  warehouse = adventure_wh
  schedule = '1 MINUTE'
  when system$stream_has_data('orders_stage_files')
    or system$stream_has_data('order_details_stage_files')
    or system$stream_has_data('chat_stage_files')
as
-- The $$ quoting lets the Snowflake CLI run this file; without it the CLI
-- splits the block at every semicolon.
execute immediate $$
begin
  -- PURGE deletes each file only after it has loaded, so a file that lands
  -- mid-run is never removed unloaded (the old separate REMOVE task could).
  copy into orders_raw (
    sales_order_id, revision_number, status, online_order_flag, sales_order_number,
    purchase_order_number, account_number, customer_id, sales_person_id, territory_id,
    bill_to_address_id, ship_to_address_id, ship_method_id, credit_card_id,
    credit_card_approval_code, currency_rate_id, sub_total, tax_amt, freight, total_due,
    comment, due_date, order_date, ship_date, last_modified
  )
  from @orders_stage
  file_format = (format_name = csv_format)
  purge = true;

  copy into order_details_raw (
    sales_order_detail_id, sales_order_id, carrier_tracking_number, order_qty, product_id,
    special_offer_id, unit_price, unit_price_discount, line_total, last_modified
  )
  from @order_details_stage
  file_format = (format_name = csv_format)
  purge = true;

  copy into chat_logs_raw (raw)
  from (select $1 from @chat_stage)
  file_format = (format_name = json_format)
  purge = true;

  -- Reading the streams in DML advances them, so the next run is skipped
  -- until new files arrive.
  insert into load_log (stage_name, relative_path, action)
    select 'orders_stage', relative_path, metadata$action from orders_stage_files
    union all
    select 'order_details_stage', relative_path, metadata$action from order_details_stage_files
    union all
    select 'chat_stage', relative_path, metadata$action from chat_stage_files;
end;
$$;

alter task load_raw_tables resume;
