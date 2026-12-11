-- Test to ensure provided column values are >= 0
--
-- Standard parameters `model` and `column_name` come from the
-- configuration in models.yml.
--

{% test no_negative_amounts(model, column_name) %}
   
select 
    {{ column_name }} as the_column
from 
    {{ model }}
where 
the_column < 0 
-- Test will fail if the result of the query above produces any rows

{% endtest %}