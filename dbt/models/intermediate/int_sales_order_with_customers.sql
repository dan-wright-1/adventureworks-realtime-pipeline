with sales_orders as (
    select *
    from {{ ref('stg_ecom__sales_orders') }}
),

customers as (
    select *
    from {{ ref('stg_adventure_db__customers') }}
),

joined as (
    select
        s.sales_order_id,
        s.order_date::timestamp as order_date,
        s.total_due,
        c.country_region as country
    from sales_orders s
    left join customers c
        on s.customer_id = c.customer_id
    where s.order_date >= dateadd(day, -30, current_date)
),

aggregated as (
    select
        country,
        order_date,
        count(distinct sales_order_id) as number_of_orders,
        sum(total_due) as total_sales
    from joined
    group by country, order_date
)

select * from aggregated 