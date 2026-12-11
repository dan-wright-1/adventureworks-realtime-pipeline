# Shared by stop.ps1 and verify.ps1: reads the processor's settings and runs
# Snowflake CLI (`snow`) commands with its key pair. Works in Windows
# PowerShell 5.1 and PowerShell 7.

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

# Returns the settings, or $null after printing what is missing.
function Get-SnowflakeSettings([string]$root) {
    $cfg = Read-EnvFile (Join-Path $root 'processor\.env.docker')
    $keyDir = (Read-EnvFile (Join-Path $root '.env'))['SNOWFLAKE_KEY_DIR']
    $keyFile = $null
    if ($keyDir -and $cfg['SNOWFLAKE_PRIVATE_KEY_FILE']) {
        $keyFile = Join-Path $keyDir (Split-Path $cfg['SNOWFLAKE_PRIVATE_KEY_FILE'] -Leaf)
    }
    $missing = @()
    if (-not (Get-Command snow -ErrorAction SilentlyContinue)) { $missing += 'the snow CLI' }
    if (-not $cfg['SNOWFLAKE_ACCOUNT']) { $missing += 'processor/.env.docker' }
    if (-not $keyFile -or -not (Test-Path $keyFile)) { $missing += 'the private key (SNOWFLAKE_KEY_DIR in .env)' }
    if ($missing.Count -gt 0) {
        Write-Warning ("Can't reach Snowflake: missing " + ($missing -join ', ') + '.')
        return $null
    }
    return @{
        Account   = $cfg['SNOWFLAKE_ACCOUNT']
        User      = $cfg['SNOWFLAKE_USER']
        Role      = $cfg['SNOWFLAKE_ROLE']
        Warehouse = $cfg['SNOWFLAKE_WAREHOUSE']
        Database  = $cfg['SNOWFLAKE_DATABASE']
        KeyFile   = $keyFile
    }
}

# Runs `snow sql` with the given extra arguments. Returns the output lines, or
# $null if the command failed.
function Invoke-SnowSql($settings, [string[]]$arguments) {
    # Hides snow's harmless "Encoding mismatch" warning on Windows.
    $env:PYTHONWARNINGS = 'ignore::UserWarning'
    $out = & snow sql --temporary-connection `
        --account $settings.Account `
        --user $settings.User `
        --authenticator SNOWFLAKE_JWT `
        --private-key-file $settings.KeyFile `
        --role $settings.Role `
        --warehouse $settings.Warehouse `
        --database $settings.Database `
        @arguments 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return $out
}
