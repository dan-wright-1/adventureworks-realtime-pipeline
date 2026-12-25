"""Sales dashboard over the pipeline's dbt models. Runs inside Snowflake.

Deploy it with .\\deploy-dashboard.ps1, then open it in Snowsight. It shows
what the last `dbt build` modeled.
"""
import altair as alt
import pandas as pd
import streamlit as st

# The live data carries only ids; these are the standard AdventureWorks names.
TERRITORIES = {
    1: "Northwest", 2: "Northeast", 3: "Central", 4: "Southwest", 5: "Southeast",
    6: "Canada", 7: "France", 8: "Germany", 9: "Australia", 10: "United Kingdom",
}
CHANNELS = ["Reseller", "Online"]

QUERIES = {
    "daily": """
        select order_date, territory_id, orders, total_sales
        from adventure_db.analytics.sales_by_territory_30d""",
    # The dashboard table has no channel, so this repeats its 30-day window.
    "channels": """
        select order_date::date as order_date, territory_id,
               iff(online_order_flag = 1, 'Online', 'Reseller') as channel,
               count(*) as orders, sum(total_due) as total_sales
        from adventure_db.analytics.stg_real_time__sales_orders
        where order_date >= dateadd(day, -30, current_date)
        group by 1, 2, 3""",
    "chats": """
        select ticket_type, count(*) as chats,
               avg(customer_satisfaction_rating) as avg_rating
        from adventure_db.analytics.stg_real_time__chat_logs
        group by 1""",
    "status": """
        select
          (select count(*) from adventure_db.analytics.stg_real_time__sales_orders) as modeled,
          (select count(distinct sales_order_id) from adventure_db.raw_ext.orders_raw) as loaded,
          (select convert_timezone('America/Denver', max(last_altered))::timestamp_ntz
             from adventure_db.information_schema.tables
            where table_schema = 'ANALYTICS' and table_name = 'SALES_BY_TERRITORY_30D') as built_at""",
}


# Cached so that changing a filter does not run the queries again.
@st.cache_data(ttl=600, show_spinner="Loading from Snowflake...")
def load() -> dict:
    session = st.connection("snowflake").session()
    frames = {name: session.sql(sql).to_pandas() for name, sql in QUERIES.items()}
    for df in frames.values():
        df.columns = df.columns.str.lower()
    for name in ("daily", "channels"):
        df = frames[name]
        df["order_date"] = pd.to_datetime(df["order_date"])
        df["total_sales"] = df["total_sales"].astype(float)
        df["orders"] = df["orders"].astype(int)
        df["territory"] = df["territory_id"].map(TERRITORIES).fillna("Territory " + df["territory_id"].astype(str))
    frames["chats"]["avg_rating"] = frames["chats"]["avg_rating"].astype(float)
    return frames


def money(value: float) -> str:
    for size, suffix in ((1e6, "M"), (1e3, "K")):
        if abs(value) >= size:
            return f"${value / size:,.1f}{suffix}"
    return f"${value:,.0f}"


st.set_page_config(page_title="Adventure Works sales", page_icon=":material/monitoring:", layout="wide")

DARK = st.context.theme.type == "dark"
INK, MUTED, GRID, AXIS, SURFACE = (
    ("#efefef", "#9c9c9c", "#303030", "#474747", "#18191e") if DARK
    else ("#191919", "#666666", "#e7e7e7", "#c2c2c2", "#ffffff")
)
BLUE, ORANGE = ("#338ced", "#e76624") if DARK else ("#257de0", "#f47230")


def show(chart, height: int):
    chart = (
        chart.properties(height=height, background="transparent")
        .configure_view(stroke=None)
        .configure_axis(
            gridColor=GRID, domainColor=AXIS, tickColor=AXIS, labelColor=MUTED,
            titleColor=MUTED, labelFontSize=12, titleFontSize=12, titleFontWeight="normal",
        )
        .configure_legend(labelColor=MUTED, labelFontSize=12, orient="top", title=None, symbolType="square")
    )
    st.altair_chart(chart, width="stretch", theme=None)


def ranked_bars(df, x, y, title, label, tooltip, domain=None):
    """Horizontal bars, largest first, with the value at each tip."""
    base = alt.Chart(df).encode(y=alt.Y(y, sort="-x", title=None, axis=alt.Axis(ticks=False, domain=False)))
    scale = alt.Scale(domain=domain) if domain else alt.Undefined
    bars = base.mark_bar(size=18, color=BLUE, cornerRadiusEnd=4).encode(
        x=alt.X(x, title=title, scale=scale, axis=alt.Axis(tickCount=5)), tooltip=tooltip
    )
    text = base.mark_text(align="left", dx=6, color=INK).encode(x=alt.X(x, scale=scale), text=label)
    return bars + text


try:
    data = load()
except Exception as err:  # Show the cause on the page instead of a traceback.
    st.error(f"Couldn't load the dashboard from Snowflake: {err}")
    st.stop()

status = data["status"].iloc[0]
head, button = st.columns([5, 1], vertical_alignment="bottom")
head.title("Adventure Works sales")
if button.button("Refresh", icon=":material/refresh:", width="stretch"):
    load.clear()
    st.rerun()
waiting = int(status["loaded"]) - int(status["modeled"])
note = f"Models built {status['built_at']:%b %d, %Y at %I:%M %p} Mountain time, {int(status['modeled']):,} orders."
if waiting > 0:
    note += f" {waiting:,} newer orders are in Snowflake: run `dbt build`, then Refresh."
st.caption(note)

daily, channels = data["daily"], data["channels"]
if daily.empty:
    st.info("No orders dated in the last 30 days. Start the generator, then run `dbt build`.")
    st.stop()

# ---------- Filters: these scope all the sales figures ----------
first, last = daily["order_date"].min().date(), daily["order_date"].max().date()
date_col, terr_col = st.columns([1, 2])
picked = date_col.date_input("Order dates", (first, last), min_value=first, max_value=last)
names = sorted(daily["territory"].unique())
territories = terr_col.multiselect("Territories", names, placeholder="All territories")
if len(picked) != 2:
    st.info("Pick an end date.")
    st.stop()


def scope(df):
    mask = df["order_date"].between(pd.Timestamp(picked[0]), pd.Timestamp(picked[1]))
    return df[mask & df["territory"].isin(territories or names)]


daily, channels = scope(daily), scope(channels)
if daily.empty:
    st.info("No orders match these filters.")
    st.stop()

# ---------- Headline numbers ----------
sales, orders = daily["total_sales"].sum(), int(daily["orders"].sum())
reseller = channels[channels["channel"] == "Reseller"]
tiles = st.columns(4)
tiles[0].metric("Total sales", money(sales))
tiles[1].metric("Orders", f"{orders:,}")
tiles[2].metric("Average order", f"${sales / orders:,.0f}")
tiles[3].metric(
    "Reseller share of sales",
    f"{reseller['total_sales'].sum() / channels['total_sales'].sum():.0%}",
    help=f"From {reseller['orders'].sum() / channels['orders'].sum():.0%} of orders.",
)

# ---------- Sales by day ----------
st.subheader("Sales by order date")
by_day = daily.groupby("order_date", as_index=False)[["total_sales", "orders"]].sum()
by_day["avg_order"] = by_day["total_sales"] / by_day["orders"]
show(
    alt.Chart(by_day).mark_bar(size=20, color=BLUE, cornerRadiusEnd=4).encode(
        x=alt.X(
            "order_date:T", title=None,
            scale=alt.Scale(domain=[
                (pd.Timestamp(picked[0]) - pd.Timedelta(days=1)).isoformat(),
                (pd.Timestamp(picked[1]) + pd.Timedelta(days=1)).isoformat(),
            ]),
            axis=alt.Axis(format="%b %d", grid=False, tickMinStep=86400000, labelOverlap=True),
        ),
        y=alt.Y("total_sales:Q", title=None, axis=alt.Axis(format="$~s", tickCount=5, domain=False, ticks=False)),
        tooltip=[
            alt.Tooltip("total_sales:Q", title="Sales", format="$,.0f"),
            alt.Tooltip("orders:Q", title="Orders", format=","),
            alt.Tooltip("avg_order:Q", title="Average order", format="$,.0f"),
            alt.Tooltip("order_date:T", title="Order date", format="%b %d, %Y"),
        ],
    ),
    280,
)
st.caption("The generator dates each order about 11 to 14 days before it is created, and days it never ran for are empty.")

# ---------- Sales by territory and channel ----------
st.subheader("Sales by territory and channel")
by_terr = channels.groupby(["territory", "channel"], as_index=False)[["total_sales", "orders"]].sum()
totals = by_terr.groupby("territory", as_index=False)["total_sales"].sum().sort_values("total_sales", ascending=False)
totals["label"] = totals["total_sales"].map(money)
order = totals["territory"].tolist()
by_terr["stack"] = by_terr["channel"].map({c: i for i, c in enumerate(CHANNELS)})
y_terr = alt.Y("territory:N", sort=order, title=None, axis=alt.Axis(ticks=False, domain=False))
# Room past the longest bar for its label.
x_terr = alt.X(
    "total_sales:Q", title=None, axis=alt.Axis(format="$~s", tickCount=5),
    scale=alt.Scale(domain=[0, totals["total_sales"].max() * 1.1], nice=False),
)
bars = alt.Chart(by_terr).mark_bar(size=18, stroke=SURFACE, strokeWidth=2).encode(
    y=y_terr,
    x=x_terr,
    color=alt.Color("channel:N", scale=alt.Scale(domain=CHANNELS, range=[BLUE, ORANGE])),
    order=alt.Order("stack:Q"),
    tooltip=[
        alt.Tooltip("total_sales:Q", title="Sales", format="$,.0f"),
        alt.Tooltip("orders:Q", title="Orders", format=","),
        alt.Tooltip("channel:N", title="Channel"),
        alt.Tooltip("territory:N", title="Territory"),
    ],
)
labels = alt.Chart(totals).mark_text(align="left", dx=6, color=INK).encode(y=y_terr, x=x_terr, text="label:N")
show(bars + labels, 32 * len(order) + 60)

with st.expander("View sales as a table"):
    table = by_terr.pivot(index="territory", columns="channel", values=["total_sales", "orders"]).fillna(0)
    table.columns = [f"{c} {'sales' if m == 'total_sales' else 'orders'}" for m, c in table.columns]
    fmt = {c: "${:,.0f}" if c.endswith("sales") else "{:,.0f}" for c in table.columns}
    st.dataframe(table.loc[order].style.format(fmt), width="stretch")
    days = by_day.rename(columns={
        "order_date": "Order date", "total_sales": "Sales", "orders": "Orders", "avg_order": "Average order",
    })
    st.dataframe(
        days.style.format({"Order date": "{:%b %d, %Y}", "Sales": "${:,.0f}", "Orders": "{:,}", "Average order": "${:,.0f}"}),
        hide_index=True, width="stretch",
    )

# ---------- Support chats ----------
chats = data["chats"]
st.subheader("Support chats")
if chats.empty:
    st.info("No support chats loaded yet.")
else:
    total = int(chats["chats"].sum())
    rating = (chats["avg_rating"] * chats["chats"]).sum() / total
    st.caption(
        f"All {total:,} chats, average rating {rating:.1f} out of 5. The filters above don't apply: "
        "these chats are about historical orders, which aren't in the live data."
    )
    tips = [
        alt.Tooltip("chats:Q", title="Chats", format=","),
        alt.Tooltip("avg_rating:Q", title="Average rating", format=".2f"),
        alt.Tooltip("ticket_type:N", title="Type"),
    ]
    left, right = st.columns(2, gap="large")
    with left:
        st.markdown("**Chats by type**")
        show(ranked_bars(chats, "chats:Q", "ticket_type:N", None, "chats:Q", tips, [0, int(chats["chats"].max() * 1.15) + 1]), 220)
    with right:
        st.markdown("**Average rating by type (1 to 5)**")
        show(ranked_bars(chats, "avg_rating:Q", "ticket_type:N", None, alt.Text("avg_rating:Q", format=".1f"), tips, [0, 5]), 220)
