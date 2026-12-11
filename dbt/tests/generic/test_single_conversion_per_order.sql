--to test number of invoices
{% test single_conversion_per_order(model) %}

with conversion_events as (
    
    select 
        event_type,
        order_id
    from {{ model }}
    where event_type = 'conversion'

),
count_per_order as (

    Select 
        count(*) as event_count
    from conversion_events 
    group by order_id

)
select * from count_per_order where event_count > 1

{% endtest %}
