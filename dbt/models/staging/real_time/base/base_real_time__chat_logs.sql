with 
source as (
    select * from {{ source('raw_ext', 'chat_logs_raw') }}
),

renamed as (
    select
        raw:_id::string as chat_id,
        raw:chat_completion_time::timestamp as chat_completion_time,
        raw:chat_start_time::timestamp as chat_start_time,
        raw:customer_id::integer as customer_id,
        raw:customer_satisfaction_rating::integer as customer_satisfaction_rating,
        -- Epoch milliseconds of a local (Denver) time, like the other columns.
        to_timestamp_ntz(raw:last_modified::number, 3) as last_modified,
        raw:order_date::timestamp as order_date,
        raw:product_id::integer as product_id,
        raw:resolution::string as resolution,
        raw:sales_order_id::string as sales_order_id,
        raw:ticket_channel::string as ticket_channel,
        raw:ticket_description::string as ticket_description,
        raw:ticket_priority::string as ticket_priority,
        raw:ticket_status::string as ticket_status,
        raw:ticket_subject::string as ticket_subject,
        raw:ticket_type::string as ticket_type
    from source
    -- A chat edited after export is exported again; keep its latest version.
    qualify row_number() over (partition by raw:_id::string order by raw:last_modified::number desc) = 1
)

select * from renamed
