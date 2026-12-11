-- Creates the stages and raw tables. Safe to re-run. 00_admin.sql comes first.
use role adventure_role;
use warehouse adventure_wh;

create schema if not exists adventure_db.raw_ext;
use schema adventure_db.raw_ext;

create file format if not exists csv_format
  type = 'CSV'
  skip_header = 1
  field_optionally_enclosed_by = '"'
  null_if = ('NULL', 'null', 'NaN', '');

create file format if not exists json_format
  type = 'JSON'
  strip_outer_array = true
  null_if = ('NULL');

-- Directory tables let a stream notice new files without a warehouse.
create stage if not exists orders_stage        directory = (enable = true);
create stage if not exists order_details_stage directory = (enable = true);
create stage if not exists chat_stage          directory = (enable = true);

-- Money columns keep 4 decimal places. (Plain NUMERIC in Snowflake is
-- NUMBER(38,0), which rounded every price to whole dollars.)
create table if not exists orders_raw (
  sales_order_id string,
  revision_number integer,
  status integer,
  online_order_flag integer,
  sales_order_number string,
  purchase_order_number string,
  account_number string,
  customer_id integer,
  sales_person_id string,
  territory_id integer,
  bill_to_address_id integer,
  ship_to_address_id integer,
  ship_method_id integer,
  credit_card_id string,
  credit_card_approval_code string,
  currency_rate_id string,
  sub_total number(19,4),
  tax_amt number(19,4),
  freight number(19,4),
  total_due number(19,4),
  comment string,
  due_date timestamp_ntz,
  order_date timestamp_ntz,
  ship_date timestamp_ntz,
  last_modified timestamp_ntz,
  loaded_at timestamp_ltz default current_timestamp()
);

create table if not exists order_details_raw (
  sales_order_detail_id string,
  sales_order_id string,
  carrier_tracking_number string,
  order_qty integer,
  product_id integer,
  special_offer_id integer,
  unit_price number(19,4),
  unit_price_discount number(19,4),
  line_total number(19,4),
  last_modified timestamp_ntz,
  loaded_at timestamp_ltz default current_timestamp()
);

create table if not exists chat_logs_raw (
  raw variant,
  loaded_at timestamp_ltz default current_timestamp()
);

-- One row per file the load task picked up, so every load is auditable.
create table if not exists load_log (
  stage_name string,
  relative_path string,
  action string,
  logged_at timestamp_ltz default current_timestamp()
);
