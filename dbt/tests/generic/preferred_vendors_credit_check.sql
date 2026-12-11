-- Test to ensure preferred vendors have credit ratings >=1
--
-- This is a model-level test, and so only receives the `model`
-- parameter from the configuration in models.yml.

{% test preferred_vendors_credit_check(model) %}
   
select 
    *
from 
    {{ model }}
where 
    preferred_vendor_status = true 
and 
    credit_rating < 1
-- Test will fail if the result of the query above produces any rows

{% endtest %}