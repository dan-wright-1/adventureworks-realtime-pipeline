# Creates or updates the sales dashboard in Snowflake (Streamlit in Snowflake).
#
#   .\deploy-dashboard.ps1
#
# Uploads dashboard/ to a stage and creates ADVENTURE_DB.ANALYTICS.SALES_DASHBOARD
# from it. Run it again after changing the app. Needs the Snowflake CLI (`snow`)
# and the same settings as verify.ps1.
#
# The warehouse runtime is set on purpose: the default can be a container runtime,
# whose compute pool isn't covered by the ADVENTURE_RM spending cap.

$root = $PSScriptRoot
. (Join-Path $root 'scripts\common.ps1')

$sf = Get-SnowflakeSettings $root
if (-not $sf) { exit 1 }

$dir = (Join-Path $root 'dashboard') -replace '\\', '/'
$sql = @"
create stage if not exists analytics.dashboard_files;
put 'file://$dir/streamlit_app.py' @analytics.dashboard_files auto_compress = false overwrite = true;
put 'file://$dir/environment.yml' @analytics.dashboard_files auto_compress = false overwrite = true;
create or replace streamlit analytics.sales_dashboard
  from @analytics.dashboard_files
  main_file = 'streamlit_app.py'
  runtime_name = 'SYSTEM`$WAREHOUSE_RUNTIME'
  query_warehouse = $($sf.Warehouse)
  title = 'Adventure Works sales';
alter streamlit analytics.sales_dashboard add live version from last;
"@
$out = Invoke-SnowSql $sf @('--query', $sql)
if (-not $out) {
    Write-Warning "Couldn't deploy the dashboard as $($sf.User)."
    exit 1
}
Write-Host 'Deployed. In Snowsight, open Projects > Streamlit > Adventure Works sales.'
