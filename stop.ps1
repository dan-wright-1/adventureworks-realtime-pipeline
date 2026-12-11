# Stops everything: the Docker containers, then the Snowflake load task.
#
#   .\stop.ps1
#
# Ctrl+C in the terminal running `docker compose up` can leave the containers
# running in the background, where the processor keeps uploading files. This
# script stops them, then runs snowflake/99_stop.sql to pause the load task.
# The databases' data is kept, so the next start picks up where this one ended.
#
# The Snowflake step needs the Snowflake CLI (`snow`) and reads the same
# settings as the processor: processor/.env.docker, plus SNOWFLAKE_KEY_DIR from
# .env. Without them, it prints what to run by hand instead.

# Each step checks the exit code itself: in Windows PowerShell 5.1, 'Stop' would
# turn harmless warnings that snow prints to stderr into errors.
$root = $PSScriptRoot
. (Join-Path $root 'scripts\common.ps1')

Write-Host '1. Stopping the Docker containers...'
docker compose --project-directory $root down
if ($LASTEXITCODE -ne 0) { throw 'docker compose down failed. Is Docker Desktop running?' }

Write-Host '2. Pausing the Snowflake load task...'
$sf = Get-SnowflakeSettings $root
$ok = $false
if ($sf) {
    $ok = $null -ne (Invoke-SnowSql $sf @('--filename', (Join-Path $root 'snowflake\99_stop.sql')))
}
if (-not $ok) {
    Write-Warning "Couldn't pause the load task. Run snowflake/99_stop.sql in a Snowsight worksheet instead."
    exit 1
}

Write-Host 'Done: containers stopped and the Snowflake load task paused.'
