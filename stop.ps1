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

function Read-EnvFile([string]$path) {
    $values = @{}
    if (Test-Path $path) {
        foreach ($line in Get-Content $path) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([^#]*)') {
                $values[$Matches[1]] = $Matches[2].Trim().Trim('"', "'")
            }
        }
    }
    return $values
}

Write-Host '1. Stopping the Docker containers...'
docker compose --project-directory $root down
if ($LASTEXITCODE -ne 0) { throw 'docker compose down failed. Is Docker Desktop running?' }

Write-Host '2. Pausing the Snowflake load task...'
$stopSql = Join-Path $root 'snowflake\99_stop.sql'
$cfg = Read-EnvFile (Join-Path $root 'processor\.env.docker')
$keyDir = (Read-EnvFile (Join-Path $root '.env'))['SNOWFLAKE_KEY_DIR']
$keyName = if ($cfg['SNOWFLAKE_PRIVATE_KEY_FILE']) { Split-Path $cfg['SNOWFLAKE_PRIVATE_KEY_FILE'] -Leaf } else { $null }
$keyFile = if ($keyDir -and $keyName) { Join-Path $keyDir $keyName } else { $null }

if (-not (Get-Command snow -ErrorAction SilentlyContinue) -or -not $cfg['SNOWFLAKE_ACCOUNT'] -or -not $keyFile -or -not (Test-Path $keyFile)) {
    Write-Warning "Couldn't pause the load task here (needs the snow CLI, processor/.env.docker and the key in SNOWFLAKE_KEY_DIR)."
    Write-Warning "Run snowflake/99_stop.sql in a Snowsight worksheet instead."
    exit 1
}

# Hides snow's harmless "Encoding mismatch" warning on Windows.
$env:PYTHONWARNINGS = 'ignore::UserWarning'
snow sql --temporary-connection `
    --account $cfg['SNOWFLAKE_ACCOUNT'] `
    --user $cfg['SNOWFLAKE_USER'] `
    --authenticator SNOWFLAKE_JWT `
    --private-key-file $keyFile `
    --role $cfg['SNOWFLAKE_ROLE'] `
    --warehouse $cfg['SNOWFLAKE_WAREHOUSE'] `
    --filename $stopSql | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Warning 'The Snowflake step failed. Run snowflake/99_stop.sql in a Snowsight worksheet instead.'
    exit 1
}

Write-Host 'Done: containers stopped and the Snowflake load task paused.'
