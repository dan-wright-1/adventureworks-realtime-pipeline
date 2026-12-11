-- An order (or line item) updated in PostgreSQL is exported again, so keep
-- only the latest version of each.
WITH orders AS (
    SELECT * FROM {{ source('raw_ext', 'orders_raw') }}
    QUALIFY ROW_NUMBER() OVER (PARTITION BY sales_order_id ORDER BY last_modified DESC, loaded_at DESC) = 1
),

order_details_source as (

    select
        sales_order_detail_id::string        as sales_order_detail_id,
        sales_order_id::string               as sales_order_id,
        carrier_tracking_number::string      as carrier_tracking_number,
        order_qty::integer                   as order_qty,
        product_id::integer                  as product_id,
        special_offer_id::integer            as special_offer_id,
        unit_price::number(19,4)                  as unit_price,
        unit_price_discount::number(19,4)         as unit_price_discount,
        line_total::number(19,4)                  as line_total,
        last_modified::timestamp             as modified_date

    from {{ source('raw_ext', 'order_details_raw') }}
    qualify row_number() over (partition by sales_order_detail_id order by last_modified desc, loaded_at desc) = 1

),

details AS (
    SELECT
        o.sales_order_id,
        ARRAY_AGG(OBJECT_CONSTRUCT(
            'SalesOrderDetailID', sales_order_detail_id,
            'CarrierTrackingNumber', carrier_tracking_number,
            'OrderQty', order_qty,
            'ProductID', product_id,
            'SpecialOfferID', special_offer_id,
            'UnitPrice', unit_price,
            'UnitPriceDiscount', unit_price_discount,
            'LineTotal', line_total,
            'ModifiedDate', d.modified_date
        )) AS order_details
    FROM orders o
    INNER JOIN order_details_source d on o.sales_order_id = d.sales_order_id
    GROUP BY o.sales_order_id, o.customer_id, o.order_date
),

final AS (
    SELECT
        o.sales_order_id::string                AS sales_order_id,
        o.customer_id::integer                  AS customer_id,
        o.account_number::string                AS account_number,
        o.bill_to_address_id::integer           AS bill_to_address_id,
        o.comment::string                       AS comment,
        o.credit_card_approval_code::string     AS credit_card_approval_code,
        o.credit_card_id::string                AS credit_card_id,
        o.currency_rate_id::string              AS currency_rate_id,
        null                                    AS delivery_estimate,
        o.due_date::timestamp                   AS due_date,
        o.freight::number(19,4)                      AS freight,
        o.last_modified::date                   AS modified_date,
        o.online_order_flag::integer            AS online_order_flag,
        o.order_date::timestamp                 AS order_date,
        d.order_details::variant                AS order_details,
        o.purchase_order_number::string         AS purchase_order_number,
        o.revision_number::integer              AS revision_number,
        o.sales_order_number::string            AS sales_order_number,
        o.sales_person_id::number               AS sales_person_id,
        o.ship_date::timestamp                  AS ship_date,
        o.ship_method_id::integer               AS ship_method_id,
        o.ship_to_address_id::integer           AS ship_to_address_id,
        o.status::integer                       AS status,
        o.sub_total::number(19,4)                    AS sub_total,
        o.tax_amt::number(19,4)                      AS tax_amt,
        o.territory_id::integer                 AS territory_id,
        o.total_due::number(19,4)                    AS total_due
    FROM orders o
    LEFT JOIN details d
        ON o.sales_order_id = d.sales_order_id
)

SELECT * FROM final