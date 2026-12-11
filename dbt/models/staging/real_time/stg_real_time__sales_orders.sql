-- Live orders only, in the same columns as the combined stg_ecom__sales_orders
-- (which also unions in the historical orders when course_data is on).
with

base as (
    select * from {{ ref('base_real_time__sales_orders') }}
),

ship_methods as (
    select * from {{ ref('ship_method') }}
)

select
    b.sales_order_id,
    b.customer_id,
    b.account_number,
    b.bill_to_address_id,
    b.comment,
    b.credit_card_approval_code,
    b.credit_card_id,
    b.currency_rate_id,
    b.due_date,
    b.freight,
    b.modified_date,
    b.online_order_flag,
    b.order_date,
    b.order_details,
    array_size(b.order_details) as line_item_count,
    b.purchase_order_number,
    b.revision_number,
    b.sales_order_number,
    b.sales_person_id,
    b.ship_date,
    s.name as shipping_method,
    b.ship_to_address_id,
    b.status,
    b.sub_total,
    b.tax_amt,
    b.territory_id,
    b.total_due
from base b
left join ship_methods s
    on b.ship_method_id = s.ship_method_id
