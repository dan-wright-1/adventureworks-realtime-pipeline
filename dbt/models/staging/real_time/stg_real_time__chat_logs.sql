with 

base as (
    select * from {{ ref('base_real_time__chat_logs') }}
),

cleaned as (
    select
        chat_id,
        chat_completion_time,
        chat_start_time,
        customer_id,
        customer_satisfaction_rating,
        last_modified,
        order_date,
        product_id,
        trim(resolution) as resolution,
        sales_order_id,
        initcap(ticket_channel) as ticket_channel,
        ticket_description,
        initcap(ticket_priority) as ticket_priority,
        initcap(ticket_status) as ticket_status,
        ticket_subject,
        initcap(ticket_type) as ticket_type
    from base
)

select * from cleaned
