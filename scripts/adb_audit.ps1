param(
    [string]$Tag = "snapshot",
    [string]$Device = "",
    [switch]$ColdStart,
    [switch]$ResetStats,
    [switch]$WatchFocus
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Continue"

$Package = "com.shadyatef.hafiz_alahd"
$Activity = "$Package/.MainActivity"
$LogDir = Join-Path (Get-Location) "adb_audit_logs"
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile = Join-Path $LogDir "${Timestamp}_${Tag}.txt"

function Write-Section([string]$Title) {
    $line = "`n==================== $Title ===================="
    Write-Host $line -ForegroundColor Cyan
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

function Write-Log([string]$Text, [string]$Color = "White") {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    Write-Host $Text -ForegroundColor $Color
    Add-Content -Path $LogFile -Value $Text -Encoding UTF8
}

# 0. Verify ADB & Select Target Device
if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] adb is not in PATH." -ForegroundColor Red
    exit 1
}

$rawDevices = @(adb devices -l | Where-Object { $_ -match "^\S+\s+device(\s|$)" })
if ($rawDevices.Count -eq 0) {
    Write-Host "[ERROR] No authorized Android device connected. Check USB debugging." -ForegroundColor Red
    adb devices
    exit 1
}

$deviceList = @()
foreach ($line in $rawDevices) {
    $serial = ($line -split "\s+")[0].Trim()
    $modelName = "Unknown"
    if ($line -match "model:(\S+)") {
        $modelName = $Matches[1] -replace "_", " "
    }
    $deviceList += [PSCustomObject]@{
        Serial = $serial
        Model  = $modelName
    }
}

$SelectedDevice = ""
if (-not [string]::IsNullOrWhiteSpace($Device)) {
    $match = $deviceList | Where-Object { $_.Serial -eq $Device }
    if (-not $match) {
        Write-Host "[ERROR] Specified device '$Device' is not connected." -ForegroundColor Red
        exit 1
    }
    $SelectedDevice = $match.Serial
    Write-Host "Using specified device: $($match.Serial) ($($match.Model))" -ForegroundColor Green
} elseif ($deviceList.Count -eq 1) {
    $SelectedDevice = $deviceList[0].Serial
    Write-Host "Auto-selected single device: $($deviceList[0].Serial) ($($deviceList[0].Model))" -ForegroundColor Green
} else {
    Write-Host "`nConnected Android devices:" -ForegroundColor Cyan
    for ($i = 0; $i -lt $deviceList.Count; $i++) {
        $num = $i + 1
        Write-Host "  [$num] $($deviceList[$i].Serial)  ($($deviceList[$i].Model))" -ForegroundColor Yellow
    }
    while ([string]::IsNullOrWhiteSpace($SelectedDevice)) {
        $choice = Read-Host "`nChoose device number (1-$($deviceList.Count))"
        $parsed = 0
        if ([int]::TryParse($choice, [ref]$parsed) -and $parsed -ge 1 -and $parsed -le $deviceList.Count) {
            $chosen = $deviceList[$parsed - 1]
            $SelectedDevice = $chosen.Serial
            Write-Host "Selected: $($chosen.Serial) ($($chosen.Model))`n" -ForegroundColor Green
        } else {
            Write-Host "Invalid choice. Enter a number between 1 and $($deviceList.Count)." -ForegroundColor Red
        }
    }
}

function Invoke-Adb {
    & adb -s $SelectedDevice @args
}

# Optional Mode: Reset Battery & Frame Stats before a clean test session
if ($ResetStats) {
    Write-Host "Resetting batterystats & gfxinfo for $Package on $SelectedDevice..." -ForegroundColor Yellow
    Invoke-Adb shell dumpsys batterystats --reset | Out-Null
    Invoke-Adb shell dumpsys gfxinfo $Package reset | Out-Null
    Write-Host "[DONE] Stats reset. Use the app, then run the script normally." -ForegroundColor Green
    exit 0
}

# Optional Mode: Live Monitor for Focus Mode + Screen Off (Phase T1.2)
if ($WatchFocus) {
    Write-Host "Watching FocusPoCService, WakeLocks & Screen State on $SelectedDevice (Ctrl+C to stop)..." -ForegroundColor Yellow
    while ($true) {
        $now = Get-Date -Format "HH:mm:ss"
        $power = Invoke-Adb shell dumpsys power
        $interactive = ($power | Select-String "mWakefulness=|Display Power: state=") -join " | "
        $locks = ($power | Select-String -Pattern "HafizAlAhd|FocusPoC|BackgroundService|AlarmWakelock") -join "`n"
        $svc = Invoke-Adb shell dumpsys activity services $Package | Select-String "ServiceRecord|isForeground="
        Write-Host "`n[$now] $interactive" -ForegroundColor Cyan
        Write-Host "WakeLocks: $(if ($locks) { $locks } else { 'NONE' })" -ForegroundColor $(if ($locks) { "Yellow" } else { "Green" })
        Write-Host "Services : $(if ($svc) { ($svc -join ' ; ') } else { 'NONE' })"
        Start-Sleep -Seconds 2
    }
}

# 1. Device & App Metadata
Write-Section "1. DEVICE & APP INFO ($Tag)"
$model = ("$(Invoke-Adb shell getprop ro.product.model)").Trim()
$brand = ("$(Invoke-Adb shell getprop ro.product.manufacturer)").Trim()
$sdk   = ("$(Invoke-Adb shell getprop ro.build.version.sdk)").Trim()
$rel   = ("$(Invoke-Adb shell getprop ro.build.version.release)").Trim()
$pkgInfo = Invoke-Adb shell dumpsys package $Package | Select-String "versionCode=|versionName="
Write-Log "Serial  : $SelectedDevice"
Write-Log "Device  : $brand $model (Android $rel / SDK $sdk)"
Write-Log "App     : $(($pkgInfo | ForEach-Object { $_.Line.Trim() }) -join ' | ')"

# 2. Active WakeLocks & BatteryStats (T1.1 / T1.2)
Write-Section "2. ACTIVE WAKELOCKS (dumpsys power)"
$powerDump = Invoke-Adb shell dumpsys power
$wakeLocks = $powerDump | Select-String -Pattern "hafiz_alahd|HafizAlAhd|BackgroundService|AlarmWakelock|FocusPoC|AudioService"
if ($wakeLocks) {
    $wakeLocks | ForEach-Object { Write-Log $_.Line.Trim() "Yellow" }
} else {
    Write-Log "No matching active WakeLocks found." "Green"
}

Write-Section "2b. BATTERYSTATS WAKELOCK HISTORY"
$batteryDump = Invoke-Adb shell dumpsys batterystats $Package
$batteryLocks = $batteryDump | Select-String -Pattern "Wake lock|Foreground for:|Total cpu time"
if ($batteryLocks) {
    $batteryLocks | Select-Object -First 25 | ForEach-Object { Write-Log $_.Line.Trim() }
} else {
    Write-Log "No batterystats wake lock history yet."
}

# 3. Running Services (T1.1 / T1.2)
Write-Section "3. RUNNING SERVICES (dumpsys activity services)"
$svcDump = Invoke-Adb shell dumpsys activity services $Package
$svcMatches = $svcDump | Select-String -Pattern "ServiceRecord|app=ProcessRecord|isForeground=|foregroundId=|createTime="
if ($svcMatches) {
    $svcMatches | ForEach-Object { Write-Log $_.Line.Trim() "Yellow" }
} else {
    Write-Log "No running services for $Package." "Green"
}

# 4. Scheduled Alarms (T1.1 / T2.2)
Write-Section "4. SCHEDULED ALARMS (dumpsys alarm)"
$alarmDump = Invoke-Adb shell dumpsys alarm
$alarmMatches = $alarmDump | Select-String -Pattern "hafiz_alahd|WatchdogReceiver|PrayerUpdateReceiver|AlarmReceiver|FocusAlarmReceiver|androidalarmmanager"
if ($alarmMatches) {
    $alarmMatches | Select-Object -First 40 | ForEach-Object { Write-Log $_.Line.Trim() }
} else {
    Write-Log "No matching alarms found." "Yellow"
}

# 5. Active Notifications & Sticky ID Check (T1.1)
Write-Section "5. NOTIFICATIONS (sticky 8888 vs legacy 999)"
$notifDump = Invoke-Adb shell dumpsys notification --noredact
$pkgNotifs = $notifDump | Select-String -Pattern "NotificationRecord.*$Package"
if ($pkgNotifs) {
    $pkgNotifs | ForEach-Object { Write-Log $_.Line.Trim() }
    $stickyDetails = $notifDump | Select-String -Pattern "sticky_countdown_channel_v1" -Context 1,3
    if ($stickyDetails) { Write-Log ($stickyDetails | Out-String) }
} else {
    Write-Log "No active notifications for $Package." "Yellow"
}

# 6. Lock-Screen & Activity Stack State (T2.1 - Adhan behind lock screen)
Write-Section "6. ACTIVITY STACK & LOCK-SCREEN FLAGS"
$actDump = Invoke-Adb shell dumpsys activity activities
$actMatches = $actDump | Select-String -Pattern "mResumedActivity|topResumedActivity|$Package"
if ($actMatches) {
    $actMatches | Select-Object -First 15 | ForEach-Object { Write-Log $_.Line.Trim() }
}
$winDump = Invoke-Adb shell dumpsys window windows
$winFlags = $winDump | Select-String -Pattern "$Package|SHOW_WHEN_LOCKED|TURN_SCREEN_ON|KEEP_SCREEN_ON|isKeyguardLocked"
if ($winFlags) {
    $winFlags | Select-Object -First 15 | ForEach-Object { Write-Log $_.Line.Trim() }
}

# 7. Memory & Frame Jank (T1.3 R8 & T3.1 Redmi Note 13 Jank)
Write-Section "7. MEMORY (meminfo) & FRAME JANK (gfxinfo)"
$memDump = Invoke-Adb shell dumpsys meminfo $Package
$memSummary = $memDump | Select-String -Pattern "TOTAL PSS:|TOTAL RSS:|Native Heap|Dalvik Heap|Graphics"
if ($memSummary) {
    $memSummary | Select-Object -First 8 | ForEach-Object { Write-Log $_.Line.Trim() }
} else {
    Write-Log "App process is not currently in memory."
}

$gfxDump = Invoke-Adb shell dumpsys gfxinfo $Package
$gfxSummary = $gfxDump | Select-String -Pattern "Total frames rendered|Janky frames|50th percentile|90th percentile|95th percentile|99th percentile"
if ($gfxSummary) {
    $gfxSummary | ForEach-Object { Write-Log $_.Line.Trim() }
} else {
    Write-Log "No gfxinfo frame data yet."
}

# 8. Optional Cold Start Benchmark (T1.1 / T1.3)
if ($ColdStart) {
    Write-Section "8. COLD START BENCHMARK (3 runs)"
    $times = @()
    for ($i = 1; $i -le 3; $i++) {
        Invoke-Adb shell am force-stop $Package
        Start-Sleep -Seconds 2
        $res = Invoke-Adb shell am start -W -n $Activity
        $totalLine = ($res | Select-String "TotalTime:").Line
        Write-Log "Run ${i}: $totalLine"
        if ($totalLine -match "TotalTime:\s*(\d+)") { $times += [int]$Matches[1] }
        Start-Sleep -Seconds 2
    }
    if ($times.Count -gt 0) {
        $avg = [math]::Round(($times | Measure-Object -Average).Average, 0)
        Write-Log "Cold Start Average TotalTime: ${avg} ms" "Cyan"
    }
}

# 9. Quick Automated PASS / FAIL Summary
Write-Section "9. QUICK CHECKLIST SUMMARY"
$hasBgLock     = [bool]($powerDump | Select-String "BackgroundService\.Lock")
$hasBgSvc      = [bool]($svcDump   | Select-String "flutter_background_service\.BackgroundService")
$hasWatchdog   = [bool]($alarmDump | Select-String "WatchdogReceiver")
$hasLegacy999  = [bool]($pkgNotifs | Select-String "id=999\b")
$hasSticky8888 = [bool]($pkgNotifs | Select-String "id=8888\b")
$hasPrayerAlrm = [bool]($alarmDump | Select-String "AlarmReceiver|PrayerUpdateReceiver")

function Show-Check([string]$Label, [bool]$Passed, [string]$Detail) {
    $status = if ($Passed) { "[PASS]" } else { "[FAIL]" }
    $color  = if ($Passed) { "Green" } else { "Red" }
    Write-Log "$status $Label - $Detail" $color
}

Show-Check "No BackgroundService.Lock WakeLock" (-not $hasBgLock)   $(if ($hasBgLock) { "FOUND (still leaking!)" } else { "Clean" })
Show-Check "No 24/7 BackgroundService running"  (-not $hasBgSvc)    $(if ($hasBgSvc) { "RUNNING" } else { "Gone" })
Show-Check "No WatchdogReceiver 5s alarm"       (-not $hasWatchdog) $(if ($hasWatchdog) { "SCHEDULED" } else { "Gone" })
Show-Check "No legacy duplicate notif (id=999)" (-not $hasLegacy999)$(if ($hasLegacy999) { "FOUND id=999" } else { "Clean" })
Show-Check "Sticky notification active (8888)"  $hasSticky8888      $(if ($hasSticky8888) { "Active" } else { "Not visible right now" })
Show-Check "Prayer/Adhan alarms scheduled"      $hasPrayerAlrm      $(if ($hasPrayerAlrm) { "Scheduled" } else { "Check scheduling!" })

Write-Host "`nSaved full report to: $LogFile" -ForegroundColor Green