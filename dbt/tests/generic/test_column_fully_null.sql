--to test number of invoices
{% test column_fully_null(model, column_name) %}
   
select 
    {{column_name}} as the_column
from 
    {{ model }}
where 
the_column is not null

{% endtest %}