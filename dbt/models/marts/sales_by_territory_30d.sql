-- Daily sales by sales territory for the last 30 days: the dashboard table.
-- (The original version grouped by customer country, which needs the retired
-- course database's customer table.)
with orders as (
    select * from {{ ref('stg_real_time__sales_orders') }}
    where order_date >= dateadd(day, -30, current_date)
)

select
    order_date::date            as order_date,
    territory_id,
    count(*)                    as orders,
    sum(total_due)              as total_sales,
    round(avg(total_due), 2)    as avg_order_value
from orders
group by 1, 2
