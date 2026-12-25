# Real-Time Sales Data Pipeline

A full data pipeline that moves live order and customer-support data from operational databases into a Snowflake warehouse, then uses dbt to combine it with historical sales data for reporting.

**Stack:** Python · Docker Compose · PostgreSQL · MongoDB · Snowflake · dbt · Streamlit · SQL

> Built as the final project (Milestone 1) for IS 566: Data Engineering at BYU. The course supplied the starter code (project scaffolding and parts of the processor) and the data generator image.

---

## The problem

The fictional retailer **Adventure Works** had its sales data in two places:

- **Historical orders** from an old e-commerce export, already in the Snowflake warehouse as nested JSON.
- **New orders and support chats** being written constantly to operational databases: orders go to PostgreSQL and chat logs go to MongoDB.

Analysts could only see the old data. This project builds the pipeline that brings new activity into the warehouse within about a minute, converts it to the same shape as the historical data, and merges the two. The result is one sales table covering both old and new orders, with a sales dashboard built on top of it.

## Architecture

```mermaid
flowchart LR
    G[Data generator] --> PG[(PostgreSQL<br/>orders, order_details)]
    G --> MG[(MongoDB<br/>chat logs)]

    subgraph Docker Compose
        PG
        MG
        P[Python processor<br/>incremental extract]
    end

    PG --> P
    MG --> P
    P -- CSV / JSON --> S[Snowflake stages]
    S -- scheduled COPY INTO tasks --> R[(RAW_EXT tables)]
    R --> D[dbt models]
    H[(Historical e-commerce<br/>orders)] --> D
    D --> O[Unified sales orders<br/>+ 30-day sales dashboard]
```

1. **Extract:** a Python service in Docker checks PostgreSQL and MongoDB every 10 seconds and pulls only the rows added or changed since its last run. It records that point in a `processor_metadata` table, so a restart doesn't re-send old data.
2. **Stage:** each new batch is written to a CSV or JSON file and uploaded to a Snowflake stage.
3. **Load:** a Snowflake task checks every minute and, only when new files have arrived, copies them into raw tables and purges them from the stage.
4. **Transform:** dbt models clean the raw data and rebuild each order's line items as a nested array that matches the historical format. The real-time orders are then combined with the historical ones, so the existing models, tests and reports work on both without changes.

## Dashboard

A Streamlit app that runs inside Snowflake, on the tables dbt builds:

![Sales dashboard: total sales, orders and average order, sales by order date, sales by territory and channel, and support chats](screenshots/dashboard.png)

## Technical highlights

- **Incremental extraction.** Each source keeps its own record of the last row it exported, so every run moves only new or changed data.
- **Matching the old format.** New orders arrive as separate order and line-item tables. The pipeline rebuilds them into the nested structure the historical data uses (`ARRAY_AGG(OBJECT_CONSTRUCT(...))`), so nothing downstream had to be rewritten.
- **Deduplicated updates.** An order or chat that changes is exported again; dbt keeps only the latest version, and a `unique` test on `sales_order_id` checks it.
- **Semi-structured data.** Chat logs land as raw JSON (`VARIANT`) and are parsed and standardized in dbt.
- **Least-privilege access.** The pipeline signs in with a key pair as a service user whose role can only reach its own database and warehouse.
- **Automated, cost-aware loading.** One Snowflake task loads all three stages with `COPY INTO ... PURGE = TRUE`, and skips the run without waking the warehouse when nothing new has landed.
- **Layered dbt project.** Raw sources feed base models, then staging, then intermediate models, with data tests on keys, relationships and business rules.
- **Local setup in Docker.** One `docker compose up` starts both databases, the data generator and the processor.

## Repository layout

| Path | What's there |
|---|---|
| [`processor/`](processor/) | Python service: extraction (`etl/extract.py`), Snowflake upload (`etl/load.py`), run tracking (`utils/watermark.py`) and the main loop (`main.py`) |
| [`compose.yml`](compose.yml) | Local environment: PostgreSQL, MongoDB, Adminer, data generator and processor |
| [`snowflake/`](snowflake/) | Setup, the load task, stop script and evidence queries |
| [`verify.ps1`](verify.ps1), [`stop.ps1`](stop.ps1) | Check every stage end to end; stop the containers and the load task |
| [`docs/one-pager.md`](docs/one-pager.md) | How to run, check and stop the pipeline, and its known gaps |
| [`dbt/models/staging/real_time/`](dbt/models/staging/real_time/) | New models for real-time orders and chat logs |
| [`dbt/models/staging/ecom/stg_ecom__sales_orders.sql`](dbt/models/staging/ecom/stg_ecom__sales_orders.sql) | Combines historical and real-time orders into one table |
| [`dbt/models/marts/sales_by_territory_30d.sql`](dbt/models/marts/sales_by_territory_30d.sql) | 30-day daily sales by territory, the dashboard table |
| [`dashboard/`](dashboard/), [`deploy-dashboard.ps1`](deploy-dashboard.ps1) | Sales dashboard (Streamlit in Snowflake) over the dbt models, and the script that deploys it |
| [`dbt/models/intermediate/`](dbt/models/intermediate/) | Downstream models over the historical data (need the course database) |
| [`dbt/tests/generic/`](dbt/tests/generic/) | Custom dbt data tests |

## Running it

Requires Docker, Python with `dbt-snowflake`, and a Snowflake account with a key-pair (service) user. Snowflake no longer allows password-only sign-in for most users.

1. Create a key pair, paste the public key into [`snowflake/00_admin.sql`](snowflake/00_admin.sql), and run it in Snowsight as ACCOUNTADMIN. It creates a dedicated role, service user, database and warehouse, capped at 5 credits a month.
2. As ADVENTURE_ROLE, run [`snowflake/01_setup.sql`](snowflake/01_setup.sql) (stages and raw tables) and [`snowflake/02_tasks.sql`](snowflake/02_tasks.sql) (the load task).
3. Copy `.env.sample` to `processor/.env.docker` and fill in the Snowflake values. Create a `.env` next to `compose.yml` with `SNOWFLAKE_KEY_DIR=<folder holding your .p8 key>`.
4. Start the stack: `docker compose up --build`
   - To try only the databases and the data generator, with no Snowflake account: `docker compose up -d generator`, then `docker logs -f generator`.
   - The generator stops itself after an hour so a forgotten stack doesn't use Snowflake credits. Set `GENERATION_MAX_RUNTIME_SEC` in `.env` to change that (`0` = never stop), or run `docker compose up -d generator` to start another hour.
5. Build and test the dbt models: copy `dbt/profiles.example.yml` to `~/.dbt/profiles.yml`, then `cd dbt && dbt build`
6. Check every stage with [`verify.ps1`](verify.ps1): it compares the source databases, the Snowflake stages and raw tables, and the dbt models, and reports PASS, WAIT or FAIL for each. [`docs/one-pager.md`](docs/one-pager.md) lists the same checks to run by hand.
7. Put the dashboard in Snowflake with [`deploy-dashboard.ps1`](deploy-dashboard.ps1), then open it in Snowsight under **Projects » Streamlit » Adventure Works sales** (as ADVENTURE_ROLE or a role above it). It shows what the last `dbt build` modeled: after another build, click **Refresh**. Run the script again only when the app itself changes.
8. When you're done, run [`stop.ps1`](stop.ps1). It stops the containers and pauses the load task, keeping the local data so the next run picks up where this one ended. `Ctrl+C` alone can leave the containers running in the background, still uploading. Without PowerShell or the [Snowflake CLI](https://docs.snowflake.com/en/developer-guide/snowflake-cli/index), run `docker compose down` and then [`snowflake/99_stop.sql`](snowflake/99_stop.sql) in Snowsight. [`snowflake/checks.sql`](snowflake/checks.sql) has the evidence queries (row counts, load lag, task runs, credits).

### Working from Snowsight

`00_admin.sql` also creates `ADVENTURE_GIT`, a connection that lets a Snowsight workspace open this repo. To set one up: **Projects » Workspaces**, open the Workspaces menu, choose **From Git repository**, paste the repo URL, pick `ADVENTURE_GIT`, and sign in to GitHub with **OAuth2**. A Git workspace belongs to the person who creates it, so each user makes their own.

### Keeping the warehouse asleep

The original task ran `COPY INTO` every minute whether or not anything had arrived, which kept an X-Small warehouse running around the clock (about 24 credits a day). Now the processor refreshes each stage's directory table after every upload, and the load task has a `WHEN SYSTEM$STREAM_HAS_DATA(...)` condition. Snowflake evaluates that check without a warehouse, so a minute with no new files costs nothing. The warehouse wakes only when there is data to load, and it suspends after 60 idle seconds.

### Historical data

The historical orders, customers, products, vendors and marketing tables lived in the BYU IS 566 course's shared Snowflake database, which has been retired. The models that read them are still in the repo but are disabled by default. They build only with `dbt build --vars '{course_data: true}'` against a copy of that database. Without it, the project loads and models the live orders and chats, and `sales_by_territory_30d` takes the place of the original sales-by-country dashboard query, which needed the course's customer table.

## What I'd improve next

- Reuse database connections across runs and retry failed uploads, so a temporary error doesn't stop the processor.
