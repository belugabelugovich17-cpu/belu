# Game Assistant - PC Auto Optimizer
# Conservative Windows 10/11 maintenance. No security/update/service disabling.
$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'Game Assistant - Automatic PC Optimization'

function Write-Step([string]$Message) {
    Write-Host "`n[>] $Message" -ForegroundColor Cyan
}
function Write-OK([string]$Message) { Write-Host "    [OK] $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "    [!] $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { Write-Host "    [X] $Message" -ForegroundColor Red }
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Elevate through the normal Windows UAC prompt; never bypass it.
if (-not (Test-Admin)) {
    Write-Host 'Requesting administrator permission through Windows UAC...' -ForegroundColor Yellow
    try {
        $arg = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
        Start-Process -FilePath 'powershell.exe' -ArgumentList $arg -Verb RunAs
    } catch { Write-Fail "Could not request administrator permission: $($_.Exception.Message)" }
    exit
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$base = Join-Path $env:LOCALAPPDATA 'GameAssistant\PCOptimizer'
$logDir = Join-Path $base 'Logs'
$backupDir = Join-Path $base 'Backups'
New-Item -ItemType Directory -Force -Path $logDir,$backupDir | Out-Null
$log = Join-Path $logDir "Optimization-$stamp.log"
Start-Transcript -Path $log -Force | Out-Null

try {
    Clear-Host
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host '          GAME ASSISTANT - PC AUTO OPTIMIZER' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host 'Safe automatic maintenance for Windows 10 / 11' -ForegroundColor Gray
    Write-Host 'No disabling of Defender, Windows Update, security or core services.' -ForegroundColor Gray

    $os = Get-CimInstance Win32_OperatingSystem
    Write-Step "Detected $($os.Caption) (build $($os.BuildNumber))"
    if ([int]$os.BuildNumber -lt 17763) {
        Write-Warn 'This Windows build is older than Windows 10 1809. Some operations may be unavailable.'
    }

    # Capture baseline and backup values before changing anything.
    Write-Step 'Recording system information and current settings'
    $sys = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpu = Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name
    $drivesBefore = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID,Size,FreeSpace
    [pscustomobject]@{
        Date = (Get-Date).ToString('o'); Windows = $os.Caption; Build = $os.BuildNumber
        Computer = $sys.Manufacturer + ' ' + $sys.Model; CPU = $cpu.Name
        RAM_GB = [math]::Round($sys.TotalPhysicalMemory / 1GB, 1); GPU = @($gpu)
        Drives = @($drivesBefore)
    } | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 (Join-Path $base "System-$stamp.json")
    Write-OK 'System profile saved.'

    $gameBarPath = 'HKCU:\Software\Microsoft\GameBar'
    $old = Get-ItemProperty -Path $gameBarPath -ErrorAction SilentlyContinue
    $backup = [ordered]@{
        GameBarKeyExisted = [bool](Test-Path $gameBarPath)
        AllowAutoGameModeExisted = ($null -ne $old -and $old.PSObject.Properties.Name -contains 'AllowAutoGameMode')
        AllowAutoGameMode = if ($null -ne $old) { $old.AllowAutoGameMode } else { $null }
        AutoGameModeEnabledExisted = ($null -ne $old -and $old.PSObject.Properties.Name -contains 'AutoGameModeEnabled')
        AutoGameModeEnabled = if ($null -ne $old) { $old.AutoGameModeEnabled } else { $null }
    }
    $backup | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $backupDir "GameMode-before-$stamp.json")

    # Best-effort restore point. Windows may have System Protection disabled.
    Write-Step 'Creating a Windows restore point (if System Protection allows it)'
    try {
        Checkpoint-Computer -Description "GameAssistant before optimization $stamp" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-OK 'Restore point created.'
    } catch { Write-Warn "Restore point unavailable: $($_.Exception.Message)" }

    # Enable built-in Windows Game Mode; only current user's preferences are touched.
    Write-Step 'Enabling Windows Game Mode'
    try {
        New-Item -Path $gameBarPath -Force | Out-Null
        New-ItemProperty -Path $gameBarPath -Name 'AllowAutoGameMode' -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $gameBarPath -Name 'AutoGameModeEnabled' -PropertyType DWord -Value 1 -Force | Out-Null
        Write-OK 'Windows Game Mode preference enabled.'
    } catch { Write-Warn "Could not change Game Mode: $($_.Exception.Message)" }

    # Clean only temporary files older than 3 days, preserving recently used/in-use files.
    Write-Step 'Cleaning old temporary files (older than 3 days)'
    $cutoff = (Get-Date).AddDays(-3)
    $targets = @($env:TEMP, (Join-Path $env:windir 'Temp')) | Select-Object -Unique
    $deleted = 0; $freed = [int64]0
    foreach ($folder in $targets) {
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        Get-ChildItem -LiteralPath $folder -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | ForEach-Object {
            try { $len = $_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $deleted++; $freed += $len } catch { }
        }
        Get-ChildItem -LiteralPath $folder -Directory -Recurse -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
            try { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } } catch { }
        }
    }
    Write-OK ("Removed {0} old temp files; approx. {1:N1} MB freed." -f $deleted,($freed/1MB))

    # Flush cached DNS records; does not change DNS provider or network configuration.
    Write-Step 'Refreshing the DNS cache'
    try { Clear-DnsClientCache -ErrorAction Stop; Write-OK 'DNS cache cleared.' }
    catch { try { ipconfig.exe /flushdns | Out-Null; Write-OK 'DNS cache refresh requested.' } catch { Write-Warn 'DNS cache could not be refreshed.' } }

    # Use Windows' media-aware optimization mode (/O chooses retrim for SSD and defrag for HDD).
    Write-Step 'Running Windows drive optimization'
    $fixed = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Where-Object { $_.DeviceID -match '^[A-Z]:' }
    foreach ($d in $fixed) {
        $letter = $d.DeviceID
        try {
            Write-Host "    Optimizing $letter ..." -ForegroundColor Gray
            $p = Start-Process -FilePath "$env:windir\System32\defrag.exe" -ArgumentList @($letter,'/O','/U') -Wait -PassThru -WindowStyle Hidden
            if ($p.ExitCode -eq 0) { Write-OK "$letter optimization completed." } else { Write-Warn "$letter returned exit code $($p.ExitCode)." }
        } catch { Write-Warn "Could not optimize $letter : $($_.Exception.Message)" }
    }

    # Report startup items, but do not disable anything automatically.
    Write-Step 'Auditing startup applications (no apps will be disabled)'
    $startup = @()
    $runKeys = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')
    foreach ($key in $runKeys) {
        if (Test-Path $key) {
            $props = Get-ItemProperty $key -ErrorAction SilentlyContinue
            if ($props) { foreach ($prop in $props.PSObject.Properties) { if ($prop.Name -notmatch '^PS') { $startup += [pscustomobject]@{ Location=$key; Name=$prop.Name; Command=[string]$prop.Value } } } }
        }
    }
    $startup | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $base "Startup-audit-$stamp.csv")
    Write-OK ("Saved startup audit: {0} entries. Nothing was disabled." -f $startup.Count)

    # Final report
    Write-Step 'Final system status'
    $drivesAfter = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID,Size,FreeSpace
    foreach ($d in $drivesAfter) {
        $gb = [math]::Round($d.FreeSpace/1GB,1); $total = [math]::Round($d.Size/1GB,1)
        Write-Host ("    {0}  {1:N1} GB free / {2:N1} GB" -f $d.DeviceID,$gb,$total) -ForegroundColor Gray
    }
    Write-Host "`n============================================================" -ForegroundColor DarkCyan
    Write-Host 'Optimization pass completed.' -ForegroundColor Green
    Write-Host "Log: $log" -ForegroundColor Gray
    Write-Host "Backups: $backupDir" -ForegroundColor Gray
    Write-Host 'A restart is not forced. Restart when convenient to let Windows settle.' -ForegroundColor Yellow
    Write-Host '============================================================' -ForegroundColor DarkCyan
} catch {
    Write-Fail $_.Exception.Message
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
} finally {
    try { Stop-Transcript | Out-Null } catch { }
}

Write-Host "`nPress any key to close..." -ForegroundColor Gray
$null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
