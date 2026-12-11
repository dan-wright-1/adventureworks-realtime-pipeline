# Checks every stage of the pipeline and reports PASS, WAIT or FAIL for each.
#
#   .\verify.ps1
#
# Run it while the pipeline is running, or after .\stop.ps1 with just the
# databases up (docker compose up -d postgres mongo), so the source counts can
# be compared with Snowflake. Exits with 1 if any check fails.
#
#   PASS  this stage holds exactly what it should
#   WAIT  data is still on its way (the next load or dbt build will catch up)
#   FAIL  something is wrong: data is missing, duplicated or the task failed
#   SKIP  the check couldn't run (the message says why)
#   INFO  a number to look at, not a pass/fail check

$root = $PSScriptRoot
. (Join-Path $root 'scripts\common.ps1')

$results = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$stage, [string]$check, [string]$result, [string]$detail) {
    $results.Add([pscustomobject]@{ Stage = $stage; Check = $check; Result = $result; Detail = $detail })
}
function Test-Equal($a, $b) { if ($a -eq $b) { 'PASS' } else { 'FAIL' } }
function Format-N($n) { '{0:N0}' -f [decimal]$n }

# ---------- 1. Sources: PostgreSQL and MongoDB in Docker ----------
$src = $null
$pg = docker exec postgres psql -U postgres -d transactions -AtF '|' -c "select (select count(*) from orders), (select coalesce(sum(total_due),0) from orders), (select count(*) from order_details), (select coalesce(sum(line_total),0) from order_details)" 2>$null
$chats = docker exec mongo mongosh support_logs --quiet --eval 'db.chats.countDocuments()' 2>$null
if ($LASTEXITCODE -eq 0 -and $pg) {
    $p = "$pg".Split('|')
    $src = @{ Orders = [long]$p[0]; OrdersTotal = [decimal]$p[1]; Details = [long]$p[2]; DetailsTotal = [decimal]$p[3]; Chats = [long]"$chats".Trim() }
    Add-Check '1 Sources' 'Rows generated' 'INFO' ("{0} orders, {1} line items, {2} chats" -f (Format-N $src.Orders), (Format-N $src.Details), (Format-N $src.Chats))
} else {
    Add-Check '1 Sources' 'Rows generated' 'SKIP' 'Databases not running: docker compose up -d postgres mongo'
}

# ---------- 2. Processor: extract and upload ----------
$state = docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' processor 2>$null
if (-not $state) { Add-Check '2 Processor' 'Container' 'INFO' 'Not running (fine after stop.ps1)' }
elseif ($state -like 'running*') { Add-Check '2 Processor' 'Container' 'PASS' 'Running' }
else { Add-Check '2 Processor' 'Container' 'FAIL' "Stopped ($state). See: docker logs processor --tail 30" }

if ($src) {
    $behind = docker exec postgres psql -U postgres -d transactions -AtF '|' -c "select m.id, case m.id when 'orders' then (select count(*) from orders o where o.last_modified > m.last_export) when 'order_details' then (select count(*) from order_details d where d.last_modified > m.last_export) else 0 end from processor_metadata m order by 1" 2>$null
    $ids = @()
    foreach ($row in @($behind)) {
        $id, $n = "$row".Split('|'); $ids += $id
        if ($id -eq 'chat_logs') { continue }
        if ([long]$n -eq 0) { Add-Check '2 Processor' "Watermark: $id" 'PASS' 'Every row has been exported' }
        else { Add-Check '2 Processor' "Watermark: $id" 'WAIT' "$n rows not exported yet (next run is within 10 s)" }
    }
    foreach ($id in 'orders', 'order_details', 'chat_logs') {
        if ($ids -notcontains $id) { Add-Check '2 Processor' "Watermark: $id" 'FAIL' 'No watermark: the processor has never exported this source' }
    }
}

# ---------- 3-6. Snowflake ----------
$sf = Get-SnowflakeSettings $root
if (-not $sf) {
    Add-Check '3 Stages' 'Snowflake' 'SKIP' 'No Snowflake settings or key (see warning above)'
} else {
    $sql = @"
list @raw_ext.orders_stage;
list @raw_ext.order_details_stage;
list @raw_ext.chat_stage;
show tasks like 'LOAD_RAW_TABLES' in schema raw_ext;
select count_if(state = 'FAILED') as failed, count_if(state = 'SUCCEEDED') as succeeded, count_if(state = 'SKIPPED') as skipped,
       max(iff(state = 'SUCCEEDED', completed_time, null))::string as last_load
from table(information_schema.task_history(task_name => 'LOAD_RAW_TABLES', scheduled_time_range_start => dateadd('hour', -24, current_timestamp())));
select
  (select count(*) from raw_ext.orders_raw) as orders,
  (select count(distinct sales_order_id) from raw_ext.orders_raw) as orders_unique,
  (select coalesce(sum(total_due), 0) from (select distinct sales_order_id, total_due from raw_ext.orders_raw)) as orders_total,
  (select count(*) from raw_ext.order_details_raw) as details,
  (select count(distinct sales_order_detail_id) from raw_ext.order_details_raw) as details_unique,
  (select coalesce(sum(line_total), 0) from (select distinct sales_order_detail_id, line_total from raw_ext.order_details_raw)) as details_total,
  (select count(*) from raw_ext.chat_logs_raw) as chats,
  (select count(distinct raw:_id::string) from raw_ext.chat_logs_raw) as chats_unique,
  (select median(datediff('second', last_modified, convert_timezone('America/Denver', loaded_at)::timestamp_ntz))
     from (select * from raw_ext.orders_raw order by loaded_at desc limit 500)) as lag_s;
"@
    $out = Invoke-SnowSql $sf @('--format', 'json', '--query', $sql)
    if (-not $out) {
        Add-Check '3 Stages' 'Snowflake' 'FAIL' "Couldn't query Snowflake as $($sf.User). Is the account reachable and the key registered?"
    } else {
        $r = ($out -join "`n") | ConvertFrom-Json
        $task = @($r[3])[0]; $hist = @($r[4])[0]; $raw = @($r[5])[0]
        $taskOn = $task.state -eq 'started'

        # 3. Stages: files uploaded but not loaded yet
        $stageNames = 'orders_stage', 'order_details_stage', 'chat_stage'
        for ($i = 0; $i -lt 3; $i++) {
            $n = @($r[$i]).Count
            if ($n -eq 0) { Add-Check '3 Stages' "@$($stageNames[$i])" 'PASS' 'Empty: every uploaded file has been loaded' }
            elseif ($taskOn) { Add-Check '3 Stages' "@$($stageNames[$i])" 'WAIT' "$n files waiting for the next load (every minute)" }
            else { Add-Check '3 Stages' "@$($stageNames[$i])" 'WAIT' "$n files waiting, but the load task is paused: resume it to load them" }
        }

        # 4. Load task
        $taskState = 'INFO'; if (-not $task) { $taskState = 'FAIL' }
        Add-Check '4 Load task' 'State' $taskState ("{0} (paused is normal after stop.ps1)" -f $task.state)
        $taskResult = 'PASS'; if ([int]$hist.FAILED -gt 0) { $taskResult = 'FAIL' }
        Add-Check '4 Load task' 'Runs, last 24 h' $taskResult ("{0} loaded, {1} skipped (nothing new), {2} failed. Last load: {3}" -f $hist.SUCCEEDED, $hist.SKIPPED, $hist.FAILED, $hist.LAST_LOAD)

        # 5. Raw tables
        foreach ($t in @(@('orders', $raw.ORDERS, $raw.ORDERS_UNIQUE), @('order_details', $raw.DETAILS, $raw.DETAILS_UNIQUE), @('chat_logs', $raw.CHATS, $raw.CHATS_UNIQUE))) {
            $dupResult = 'PASS'; $dupDetail = "$(Format-N $t[1]) rows, no duplicates"
            if ($t[1] -ne $t[2]) { $dupResult = 'INFO'; $dupDetail = "$(Format-N $t[1]) rows for $(Format-N $t[2]) ids: re-exported versions, which dbt deduplicates" }
            Add-Check '5 Raw tables' "$($t[0])_raw duplicates" $dupResult $dupDetail
        }
        if ($src) {
            $pending = @($results | Where-Object { $_.Result -eq 'WAIT' }).Count -gt 0
            foreach ($t in @(@('orders', $src.Orders, $raw.ORDERS_UNIQUE), @('order lines', $src.Details, $raw.DETAILS_UNIQUE), @('chats', $src.Chats, $raw.CHATS_UNIQUE))) {
                $res = Test-Equal $t[1] $t[2]
                if ($res -eq 'FAIL' -and $pending -and $t[2] -lt $t[1]) { $res = 'WAIT' }
                Add-Check '5 Raw tables' "$($t[0]): source vs Snowflake" $res ("{0} in source, {1} in Snowflake" -f (Format-N $t[1]), (Format-N $t[2]))
            }
            $diff = [math]::Abs([decimal]$src.OrdersTotal - [decimal]$raw.ORDERS_TOTAL)
            $res = 'PASS'; if ($diff -gt 0.01) { $res = 'FAIL'; if ($pending) { $res = 'WAIT' } }
            Add-Check '5 Raw tables' 'Order totals match' $res ("source {0:N2}, Snowflake {1:N2}" -f [decimal]$src.OrdersTotal, [decimal]$raw.ORDERS_TOTAL)
        } else {
            Add-Check '5 Raw tables' 'Source vs Snowflake' 'SKIP' 'Databases not running: docker compose up -d postgres mongo'
        }
        Add-Check '5 Raw tables' 'Lag, last 500 orders' 'INFO' ("median {0:N0} s from order to Snowflake (includes any time the task was paused)" -f [decimal]$raw.LAG_S)

        # 6. dbt models
        $dbtSql = @"
select
  (select count(*) from analytics.stg_real_time__sales_orders) as orders,
  (select coalesce(sum(line_item_count), 0) from analytics.stg_real_time__sales_orders) as lines,
  (select count(*) from analytics.stg_real_time__chat_logs) as chats,
  (select coalesce(sum(orders), 0) from analytics.sales_by_territory_30d) as mart_orders,
  (select count(*) from analytics.stg_real_time__sales_orders where order_date >= dateadd(day, -30, current_date)) as orders_30d;
"@
        $dbtOut = Invoke-SnowSql $sf @('--format', 'json', '--query', $dbtSql)
        if (-not $dbtOut) {
            Add-Check '6 dbt models' 'Models built' 'SKIP' 'No models yet: cd dbt; dbt build'
        } else {
            $m = @(($dbtOut -join "`n") | ConvertFrom-Json)[0]
            foreach ($t in @(@('Orders modeled', $raw.ORDERS_UNIQUE, $m.ORDERS), @('Line items nested', $raw.DETAILS_UNIQUE, $m.LINES), @('Chats modeled', $raw.CHATS_UNIQUE, $m.CHATS))) {
                $res = Test-Equal $t[1] $t[2]; $hint = ''
                if ($t[2] -lt $t[1]) { $res = 'WAIT'; $hint = ' (built before the latest load: run dbt build)' }
                Add-Check '6 dbt models' $t[0] $res ("{0} raw, {1} in the model{2}" -f (Format-N $t[1]), (Format-N $t[2]), $hint)
            }
            Add-Check '6 dbt models' 'Dashboard covers 30 days' (Test-Equal $m.ORDERS_30D $m.MART_ORDERS) ("{0} orders in the last 30 days, {1} in sales_by_territory_30d" -f (Format-N $m.ORDERS_30D), (Format-N $m.MART_ORDERS))
        }
    }
}

$results | Format-Table -AutoSize -Wrap
$fails = @($results | Where-Object { $_.Result -eq 'FAIL' }).Count
$waits = @($results | Where-Object { $_.Result -eq 'WAIT' }).Count
if ($fails -gt 0) { Write-Host "$fails check(s) failed." -ForegroundColor Red; exit 1 }
elseif ($waits -gt 0) { Write-Host "No failures. $waits check(s) still catching up: run again in a minute." -ForegroundColor Yellow }
else { Write-Host 'All checks passed: every row made it through each stage exactly once.' -ForegroundColor Green }
