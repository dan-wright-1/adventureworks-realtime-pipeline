# AdventureWorks pipeline: one-pager

New orders (PostgreSQL) and support chats (MongoDB) flow through a Python processor into Snowflake, where a load task copies them into raw tables and dbt models them into a 30-day sales-by-territory table. Rebuilt in December 2026; moved to its current Snowflake account on 2026-12-24.

## Start, check, stop

```powershell
docker compose up --build -d     # start: databases, generator, processor
.\verify.ps1                      # check every stage (PASS / WAIT / FAIL)
cd dbt; dbt build; cd ..          # refresh the models and run their 9 tests
.\deploy-dashboard.ps1            # create or update the Snowflake dashboard
.\stop.ps1                        # stop the containers and pause the load task
```

Before starting, resume the load task if `stop.ps1` paused it, as ADVENTURE_ROLE: `alter task adventure_db.raw_ext.load_raw_tables resume;`. The generator stops itself after an hour (`GENERATION_MAX_RUNTIME_SEC` in `.env`). Don't rely on `Ctrl+C`: it can leave the containers running.

## Checks at each stage

`verify.ps1` runs all of these and compares each stage with the one before it. To check by hand, or to dig into a failure:

| # | Stage | What to run | What correct looks like |
|---|---|---|---|
| 1 | Generator writes to PostgreSQL and MongoDB | `docker logs generator --tail 5` | `Inserted 50 orders and ~210 order_details` plus one support log, every 10 s |
| 2 | Processor extracts and uploads | `docker logs processor --tail 20` and `docker exec postgres psql -U postgres -d transactions -c "select * from processor_metadata"` | `Uploaded … successfully` for each new batch; the three watermarks keep moving forward; no tracebacks |
| 3 | Files wait in Snowflake stages | `list @adventure_db.raw_ext.orders_stage;` (and `order_details_stage`, `chat_stage`) | Empty, or only files from the last minute: the task purges what it loads |
| 4 | Load task copies stages into raw tables | Task runs query in [`snowflake/checks.sql`](../snowflake/checks.sql) | Runs are `SUCCEEDED` when files arrived and `SKIPPED` otherwise; never `FAILED` |
| 5 | Raw tables hold every row once | Row counts in `checks.sql`, compared with `select count(*) from orders` in PostgreSQL | Distinct ids equal the source counts; order totals match to the cent; median lag about a minute |
| 6 | dbt models | `dbt build` | `PASS=15`: unique and not-null ids, valid ticket priorities, one row per day and territory |
| 7 | Dashboard table | `select * from adventure_db.analytics.sales_by_territory_30d order by 1 desc;` | Its order count equals the modeled orders dated in the last 30 days |

**Reading a WAIT.** Data is in flight: the processor exports every 10 s, the task loads every minute, and dbt only runs when you run it. Run `verify.ps1` again a minute later. A WAIT that never clears while the task is running is a problem.

**Last full run (2026-12-24, after the move).** 6,150 orders, 24,234 line items and 123 chats matched between source and Snowflake with no duplicates, and all 15 dbt steps passed. The lag check reads very high for that reload because the orders were 13 days old. A five-minute live test on 2026-12-11 measured a median of 58 s from a new order to Snowflake.

## Moving to another Snowflake account

The source databases keep every row in local Docker volumes, so a new account can be refilled without reading the old one:

1. Create a new key pair (one per account) and run `snowflake/00_admin.sql` with its public key, as ACCOUNTADMIN.
2. Set `SNOWFLAKE_ACCOUNT` in `processor/.env.docker` and `SNOWFLAKE_KEY_DIR` in `.env`, then run `01_setup.sql` and `02_tasks.sql`.
3. With only the databases running (`docker compose up -d postgres mongo`), clear the watermarks: `docker exec postgres psql -U postgres -d transactions -c "delete from processor_metadata"`.
4. Export everything once: `docker compose run --rm --no-deps -e PROCESSOR_INTERVAL_SEC=0 processor`.
5. After the next load, run `dbt build` and `verify.ps1`.

## Where things live

- **Code:** this repo. `processor/` (Python), `snowflake/` (setup, task, stop and check SQL), `dbt/`, `stop.ps1`, `verify.ps1`.
- **Snowflake:** database `ADVENTURE_DB` (`RAW_EXT` for raw tables and stages, `ANALYTICS` for dbt), warehouse `ADVENTURE_WH` (X-Small, suspends after 60 s), role `ADVENTURE_ROLE`, key-pair user `ADVENTURE_SVC`, resource monitor `ADVENTURE_RM` (5 credits a month), GitHub connection `ADVENTURE_GIT` for a Snowsight Git workspace (see the README).
- **Dashboard:** Streamlit in Snowflake app `ADVENTURE_DB.ANALYTICS.SALES_DASHBOARD`, from `dashboard/`. In Snowsight: Projects » Streamlit. It shows the last `dbt build`; nothing rebuilds the models on a schedule. It runs on `ADVENTURE_WH`, which stays awake while the page is open, so close the tab when you're done.
- **Settings and secrets (not committed):** `processor/.env.docker`, `.env` (`SNOWFLAKE_KEY_DIR`), and the private key in that folder.

## Known gaps

- **Orders and their line items are read one after the other.** If a batch lands in between, its line items reach Snowflake one run (10 s) before its orders, and the models leave them out until then. If the processor stops in that gap, the orders follow on its next start. `verify.ps1` shows this as WAIT.
- **The spending cap is unconfirmed.** As ACCOUNTADMIN, `show warehouses like 'ADVENTURE_WH';` should list `ADVENTURE_RM` under `resource_monitor`.
- **The generator image is outside my control.** `davidwilson175/adventure-generator` belongs to the course's Docker Hub account. If it disappears, the pipeline needs a replacement generator.
- **The historical models are switched off.** They need the retired course database; see the README.
- **dbt shows deprecation warnings** for test arguments in `models.yml`; they don't affect results.
