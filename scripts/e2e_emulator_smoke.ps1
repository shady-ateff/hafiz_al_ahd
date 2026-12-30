<#
.SYNOPSIS
  Automated Android emulator end-to-end smoke verification for Focus Mode fixes:
    Test 1 - Active Ward & Native Session Adoption on App Launch
    Test 2 - Snooze Countdown Immunity to -48h System Clock Rollback
    Test 3 - Stale Alarm Broadcast Guard (+48h / expired trigger)

.PARAMETER Serial
  Target ADB device/emulator serial (default: "emulator-5554").

.PARAMETER SkipBuild
  Skip building and installing the debug APK; reuse existing device install.

.PARAMETER PackageName
  Target Android applicationId (default: "com.shadyatef.hafiz_alahd.debug").
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Serial = "emulator-5554",

    [Parameter(Mandatory = $false)]
    [switch]$SkipBuild,

    [Parameter(Mandatory = $false)]
    [string]$PackageName = "com.shadyatef.hafiz_alahd.debug"
)

$ErrorActionPreference = "Continue"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $RepoRoot

$LogDir = Join-Path $RepoRoot "adb_audit_logs"
if (-not (Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
}
$Timestamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
$LogFile = Join-Path $LogDir "${Timestamp}_e2e_emulator_smoke.txt"

function Write-Log {
    param(
        [string]$Message,
        [string]$Color = "White"
    )
    Write-Host $Message -ForegroundColor $Color
    Add-Content -Path $LogFile -Value $Message -Encoding UTF8
}

function Append-LinesToLog {
    param([string[]]$Lines)
    if ($null -ne $Lines -and $Lines.Count -gt 0) {
        Add-Content -Path $LogFile -Value $Lines -Encoding UTF8
    }
}

function Invoke-Adb {
    param([string[]]$AdbArgs)
    $allArgs = @("-s", $Serial) + $AdbArgs
    $out = & adb @allArgs 2>&1 | ForEach-Object { $_.ToString() }
    return [PSCustomObject]@{
        ExitCode = $LASTEXITCODE
        Lines    = @($out)
        Text     = ($out -join "`n")
    }
}

function Invoke-AdbShellScript {
    param([string]$ScriptBody)
    $normalized = ($ScriptBody -replace "`r`n", "`n").TrimEnd() + "`n"
    $out = $normalized | & adb -s $Serial shell sh 2>&1 | ForEach-Object { $_.ToString() }
    return [PSCustomObject]@{
        ExitCode = $LASTEXITCODE
        Lines    = @($out)
        Text     = ($out -join "`n")
    }
}

function ConvertTo-ShPrintfHex {
    param([string]$Text)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    return (($bytes | ForEach-Object { '\x{0:x2}' -f $_ }) -join '')
}

# --- Auto-detect JAVA_HOME ---
$ResolvedJavaHome = $null
if ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe"))) {
    $ResolvedJavaHome = $env:JAVA_HOME
} elseif (Test-Path "C:\Program Files\Android\Android Studio\jbr\bin\java.exe") {
    $ResolvedJavaHome = "C:\Program Files\Android\Android Studio\jbr"
}

if ($ResolvedJavaHome) {
    $env:JAVA_HOME = $ResolvedJavaHome
    $env:Path = "$ResolvedJavaHome\bin;$env:Path"
}

# Constants matching FocusPoCService.kt, FocusAlarmReceiver.kt & AndroidManifest.xml
$ServiceComponent = "$PackageName/com.shadyatef.hafiz_alahd.focus_poc.FocusPoCService"
$ReceiverComponent = "$PackageName/com.shadyatef.hafiz_alahd.focus_poc.FocusAlarmReceiver"
$MainActivityComponent = "$PackageName/com.shadyatef.hafiz_alahd.MainActivity"

$ActionStart = "com.shadyatef.hafiz_alahd.focus_poc.START"
$ActionStop = "com.shadyatef.hafiz_alahd.focus_poc.STOP"
$ActionSnooze = "com.shadyatef.hafiz_alahd.focus_poc.SNOOZE"
$ActionFireAlarm = "com.shadyatef.hafiz_alahd.focus_poc.ACTION_FIRE_ALARM"

$TestSessionId = "sched_default_quran_reading_e2e"
$TestWardType = "quranReading"
$WardTitleHex = ConvertTo-ShPrintfHex -Text "ورد القرآن الكريم"

$Results = [System.Collections.Generic.List[PSCustomObject]]::new()

function Add-TestResult {
    param(
        [string]$TestName,
        [string]$Status,
        [string]$Details
    )
    $Results.Add([PSCustomObject]@{
        Test    = $TestName
        Status  = $Status
        Details = $Details
    })
}

Write-Log "=====================================================================" "Cyan"
Write-Log "  E2E EMULATOR SMOKE SUITE | $Timestamp" "Cyan"
Write-Log "  Serial      : $Serial" "Cyan"
Write-Log "  Package     : $PackageName" "Cyan"
Write-Log "  SkipBuild   : $($SkipBuild.IsPresent)" "Cyan"
Write-Log "  JAVA_HOME   : $($env:JAVA_HOME)" "Cyan"
Write-Log "  Log File    : $LogFile" "Cyan"
Write-Log "=====================================================================" "Cyan"

# Verify target emulator is connected
$devicesOut = & adb devices 2>&1 | ForEach-Object { $_.ToString() }
Append-LinesToLog -Lines $devicesOut
$isConnected = ($devicesOut | Where-Object { $_ -match "^$([regex]::Escape($Serial))\s+device$" }).Count -gt 0
if (-not $isConnected) {
    Write-Log "ERROR: Target device '$Serial' is not connected/ready in 'adb devices'." "Red"
    exit 1
}

# Build and install latest debug APK unless -SkipBuild is set
if (-not $SkipBuild) {
    Write-Log "`n[Build] Building debug APK (flutter build apk --debug)..." "Yellow"
    $buildOut = & flutter build apk --debug 2>&1 | ForEach-Object { $_.ToString() }
    $buildExit = $LASTEXITCODE
    $buildOut | ForEach-Object { Write-Host $_ }
    Append-LinesToLog -Lines $buildOut

    $apkPath = Join-Path $RepoRoot "build\app\outputs\flutter-apk\app-debug.apk"
    if ($buildExit -ne 0 -or -not (Test-Path $apkPath)) {
        Write-Log "ERROR: Debug APK build failed (exit=$buildExit, apkExists=$(Test-Path $apkPath))." "Red"
        exit 1
    }

    Write-Log "`n[Install] Installing debug APK to $Serial..." "Yellow"
    $installRes = Invoke-Adb -AdbArgs @("install", "-r", $apkPath)
    $installRes.Lines | ForEach-Object { Write-Host $_ }
    Append-LinesToLog -Lines $installRes.Lines
    if ($installRes.ExitCode -ne 0 -or $installRes.Text -notmatch "Success") {
        Write-Log "ERROR: adb install -r failed (exit=$($installRes.ExitCode))." "Red"
        exit 1
    }
}

# Probe ADB root capability
Write-Log "`n[Setup] Checking ADB root capability on $Serial..." "Yellow"
$rootRes = Invoke-Adb -AdbArgs @("root")
Append-LinesToLog -Lines $rootRes.Lines
Start-Sleep -Seconds 2
& adb -s $Serial wait-for-device | Out-Null
$idRes = Invoke-Adb -AdbArgs @("shell", "id")
Append-LinesToLog -Lines $idRes.Lines
$HasRoot = ($idRes.Text -match "uid=0\(root\)")
Write-Log "  HasRoot = $HasRoot ($($idRes.Text.Trim()))" "Gray"

if (-not $HasRoot) {
    Write-Log "WARNING: $Serial is non-root; starting exported=false FocusPoCService/FocusAlarmReceiver requires debuggable run-as or root." "Yellow"
}

$ClockShifted = $false
$SavedMasterWasFalse = $false

function Cleanup-SyntheticDbRows {
    param([switch]$DeactivateStaleActive)
    if ($HasRoot) {
        $dbPath = "/data/data/$PackageName/databases/focus_mode.db"
        $staleClause = if ($DeactivateStaleActive) {
            " UPDATE focus_sessions SET is_active=0, status='cancelled' WHERE is_active=1;"
        } else {
            ""
        }
        $sqlScript = @"
if [ -f '$dbPath' ]; then
  sqlite3 '$dbPath' "DELETE FROM focus_session_progress WHERE session_id='$TestSessionId'; DELETE FROM focus_enforcement_operations WHERE session_id='$TestSessionId'; DELETE FROM focus_sessions WHERE session_id='$TestSessionId';$staleClause"
fi
"@
        Invoke-AdbShellScript -ScriptBody $sqlScript | Out-Null
    }
}

function Restore-EmulatorWallClock {
    param([switch]$ForceHostSync)
    Invoke-Adb -AdbArgs @("shell", "settings put global auto_time 1") | Out-Null
    if ($HasRoot -and ($ClockShifted -or $ForceHostSync)) {
        $hostNowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        Invoke-Adb -AdbArgs @("shell", "cmd alarm set-time $hostNowMs") | Out-Null
    }
}

function Stop-FocusPoCServiceClean {
    $svcCheck = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
    if ($svcCheck.Text -match "ServiceRecord\{.*FocusPoCService") {
        Invoke-Adb -AdbArgs @("shell", "am start-foreground-service -n $ServiceComponent -a $ActionStop") | Out-Null
        Start-Sleep -Seconds 2
    }
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null
}

try {
    # Ensure emulator screen is awake so FocusPoCService monitoring loop runs during snooze test
    Invoke-Adb -AdbArgs @("shell", "input keyevent KEYCODE_WAKEUP") | Out-Null
    Invoke-Adb -AdbArgs @("shell", "wm dismiss-keyguard") | Out-Null

    # Clean slate before starting smoke tests
    Stop-FocusPoCServiceClean
    Cleanup-SyntheticDbRows -DeactivateStaleActive

    # Ensure master switch is enabled for E2E smoke (save original value to restore in finally if needed)
    if ($HasRoot) {
        $prefsPath = "/data/data/$PackageName/shared_prefs/FlutterSharedPreferences.xml"
        $masterCheck = Invoke-AdbShellScript -ScriptBody "grep -F 'flutter.focus_mode_master_enabled' '$prefsPath' 2>/dev/null"
        Append-LinesToLog -Lines (@("=== Master Pref Check ===") + $masterCheck.Lines)
        if ($masterCheck.Text -match 'value="false"') {
            $SavedMasterWasFalse = $true
            Invoke-AdbShellScript -ScriptBody "sed -i 's/name=""flutter.focus_mode_master_enabled"" value=""false""/name=""flutter.focus_mode_master_enabled"" value=""true""/' '$prefsPath'" | Out-Null
        }
    }

    # =====================================================================
    # TEST 1: Active Ward & Adopt on App Launch
    # =====================================================================
    Write-Log "`n[Test 1] Active Ward & Adopt on App Launch..." "Yellow"
    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null

    $startScript = @"
WARD_TITLE=`$(printf '$WardTitleHex')
am start-foreground-service -n $ServiceComponent -a $ActionStart --es extra_ward_title "`$WARD_TITLE" --es extra_ward_type "$TestWardType" --es extra_session_id "$TestSessionId"
"@
    $startSvcRes = Invoke-AdbShellScript -ScriptBody $startScript
    Append-LinesToLog -Lines (@("=== Test 1 Start Service ===") + $startSvcRes.Lines)
    Start-Sleep -Seconds 2

    # Launch main app (prefer am start MainActivity; fallback to monkey)
    $launchRes = Invoke-Adb -AdbArgs @("shell", "am start -n $MainActivityComponent")
    if ($launchRes.ExitCode -ne 0 -or $launchRes.Text -match "Error") {
        $launchRes = Invoke-Adb -AdbArgs @("shell", "monkey -p $PackageName -c android.intent.category.LAUNCHER 1")
    }
    Append-LinesToLog -Lines (@("=== Test 1 App Launch ===") + $launchRes.Lines)

    # Wait for Flutter engine & _initFocusModeOnStartup reconciliation (up to 12s, min 5s)
    $elapsedWait = 0
    while ($elapsedWait -lt 10) {
        Start-Sleep -Seconds 2
        $elapsedWait += 2
        $probeLog = Invoke-Adb -AdbArgs @("shell", "logcat -d -s FocusPoCChannel:V")
        if ($probeLog.Text -match "Focus PoC Channels successfully registered" -and $elapsedWait -ge 4) {
            break
        }
    }
    Start-Sleep -Seconds 4

    $t1LogRes = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s FocusPoCService:V FocusPoCChannel:V flutter:V")
    $t1SvcDump = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
    Append-LinesToLog -Lines (@("=== Test 1 Logcat ===") + $t1LogRes.Lines + @("=== Test 1 Service Dump ===") + $t1SvcDump.Lines)

    $svcRunningT1 = ($t1SvcDump.Text -match "ServiceRecord\{.*FocusPoCService")
    $stoppedFromApp = ($t1LogRes.Text -match "USER_STOPPED_FROM_APP")

    if ($svcRunningT1 -and -not $stoppedFromApp) {
        Add-TestResult -TestName "Test 1: Active Ward & Adopt on App Launch" -Status "PASS" -Details "FocusPoCService active after 5s; no USER_STOPPED_FROM_APP"
        Write-Log "  PASS: FocusPoCService remained running and was not killed on app launch." "Green"
    } else {
        Add-TestResult -TestName "Test 1: Active Ward & Adopt on App Launch" -Status "FAIL" -Details "svcRunning=$svcRunningT1, userStoppedFromApp=$stoppedFromApp"
        Write-Log "  FAIL: svcRunning=$svcRunningT1, userStoppedFromApp=$stoppedFromApp" "Red"
    }

    # =====================================================================
    # TEST 2: Snooze Immune to -48h Clock Rollback
    # =====================================================================
    Write-Log "`n[Test 2] Snooze Immune to -48h Clock Rollback..." "Yellow"

    if (-not $HasRoot) {
        Add-TestResult -TestName "Test 2: Snooze Immune to -48h Rollback" -Status "SKIP (non-root emulator image)" -Details "adb root unavailable; cannot mutate system clock"
        Write-Log "  SKIP (non-root emulator image)" "Yellow"
    } else {
        # Ensure service screen is awake and trigger ACTION_SNOOZE
        Invoke-Adb -AdbArgs @("shell", "input keyevent KEYCODE_WAKEUP") | Out-Null
        $snoozeRes = Invoke-Adb -AdbArgs @("shell", "am start-foreground-service -n $ServiceComponent -a $ActionSnooze")
        Append-LinesToLog -Lines (@("=== Test 2 Start Snooze ===") + $snoozeRes.Lines)
        Start-Sleep -Seconds 2

        # Capture current epoch seconds, disable auto_time, roll clock -48 hours
        $epochBeforeRes = Invoke-Adb -AdbArgs @("shell", "date +%s")
        [long]$nowSec = 0
        if ([long]::TryParse($epochBeforeRes.Text.Trim(), [ref]$nowSec)) {
            $targetMillis = ($nowSec - (48L * 3600L)) * 1000L
        } else {
            $targetMillis = [DateTimeOffset]::UtcNow.AddHours(-48).ToUnixTimeMilliseconds()
        }

        $autoTimeOffRes = Invoke-Adb -AdbArgs @("shell", "settings put global auto_time 0")
        $setTimeRes = Invoke-Adb -AdbArgs @("shell", "cmd alarm set-time $targetMillis")
        $epochAfterRes = Invoke-Adb -AdbArgs @("shell", "date +%s")
        Append-LinesToLog -Lines (@("=== Test 2 Clock Rollback ===") + $autoTimeOffRes.Lines + $setTimeRes.Lines + @("epochBefore=$($epochBeforeRes.Text.Trim()), epochAfter=$($epochAfterRes.Text.Trim()), targetMillis=$targetMillis"))

        [long]$afterSec = 0
        $rollbackApplied = ($setTimeRes.ExitCode -eq 0) -and [long]::TryParse($epochAfterRes.Text.Trim(), [ref]$afterSec) -and (($nowSec - $afterSec) -gt 86400)
        if ($rollbackApplied) {
            $ClockShifted = $true
            # Clear logcat AFTER rollback so only post-rollback ticks are evaluated
            Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null
            Start-Sleep -Seconds 5

            $t2LogRes = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s FocusPoCService:V")
            $t2SvcDump = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
            Append-LinesToLog -Lines (@("=== Test 2 Post-Rollback Logcat ===") + $t2LogRes.Lines + @("=== Test 2 Service Dump ===") + $t2SvcDump.Lines)

            # Immediately restore clock and auto_time = 1
            Restore-EmulatorWallClock -ForceHostSync
            $ClockShifted = $false

            $snoozeMatches = [regex]::Matches($t2LogRes.Text, "In Snooze mode:\s*(-?\d+)s remaining")
            if ($snoozeMatches.Count -gt 0) {
                $observedValues = @($snoozeMatches | ForEach-Object { [int]$_.Groups[1].Value })
                $lastRemaining = $observedValues[-1]
                $allValid = ($observedValues | Where-Object { $_ -le 0 -or $_ -gt 300 }).Count -eq 0
                if ($allValid) {
                    Add-TestResult -TestName "Test 2: Snooze Immune to -48h Rollback" -Status "PASS" -Details "Observed remaining=${lastRemaining}s (in 1..300s)"
                    Write-Log "  PASS: Observed In Snooze mode: ${lastRemaining}s remaining (valid range 1..300s)." "Green"
                } else {
                    Add-TestResult -TestName "Test 2: Snooze Immune to -48h Rollback" -Status "FAIL" -Details "Out-of-range snooze values: $($observedValues -join ', ')"
                    Write-Log "  FAIL: Out-of-range snooze values: $($observedValues -join ', ')" "Red"
                }
            } else {
                Add-TestResult -TestName "Test 2: Snooze Immune to -48h Rollback" -Status "FAIL" -Details "No 'In Snooze mode: <N>s remaining' log observed in 5s"
                Write-Log "  FAIL: No 'In Snooze mode: <N>s remaining' log observed." "Red"
            }
        } else {
            Restore-EmulatorWallClock -ForceHostSync
            $ClockShifted = $false
            Add-TestResult -TestName "Test 2: Snooze Immune to -48h Rollback" -Status "SKIP (non-root emulator image)" -Details "Emulator refused clock rollback: $($setTimeRes.Text.Trim())"
            Write-Log "  SKIP (non-root emulator image): Clock rollback refused." "Yellow"
        }
    }

    # =====================================================================
    # TEST 3: Stale Broadcast Guard (+48h)
    # =====================================================================
    Write-Log "`n[Test 3] Stale Broadcast Guard (+48h)..." "Yellow"

    # Stop FocusPoCService cleanly and ensure master_enabled=true natively before testing stale guard
    Stop-FocusPoCServiceClean
    Cleanup-SyntheticDbRows
    Start-Sleep -Seconds 1

    # Verify service is stopped prior to broadcast
    $preDump = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
    if ($preDump.Text -match "ServiceRecord\{.*FocusPoCService") {
        Write-Log "  WARNING: FocusPoCService still listed before Test 3; forcing stop again." "Yellow"
        Stop-FocusPoCServiceClean
        Start-Sleep -Seconds 1
    }

    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null

    $emuNowRes = Invoke-Adb -AdbArgs @("shell", "date +%s")
    [long]$emuNowSec = 0
    if ([long]::TryParse($emuNowRes.Text.Trim(), [ref]$emuNowSec)) {
        $staleTriggerMs = ($emuNowSec - (48L * 3600L)) * 1000L
    } else {
        $staleTriggerMs = [DateTimeOffset]::UtcNow.AddHours(-48).ToUnixTimeMilliseconds()
    }

    $bcastScript = @"
WARD_TITLE=`$(printf '$WardTitleHex')
am broadcast -n $ReceiverComponent -a $ActionFireAlarm --es extra_schedule_id "sched_stale_e2e_test" --es extra_ward_title "`$WARD_TITLE" --es extra_ward_type "$TestWardType" --el extra_expected_trigger_millis $staleTriggerMs
"@
    $bcastRes = Invoke-AdbShellScript -ScriptBody $bcastScript
    Append-LinesToLog -Lines (@("=== Test 3 Broadcast ===") + $bcastRes.Lines)
    Start-Sleep -Seconds 2

    $t3LogRes = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s FocusAlarmReceiver:V FocusPoCService:V")
    $t3SvcDump = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
    Append-LinesToLog -Lines (@("=== Test 3 Logcat ===") + $t3LogRes.Lines + @("=== Test 3 Service Dump ===") + $t3SvcDump.Lines)

    $loggedStaleIgnore = ($t3LogRes.Text -match "Ignoring stale alarm broadcast")
    $svcStartedT3 = ($t3SvcDump.Text -match "ServiceRecord\{.*FocusPoCService") -or ($t3LogRes.Text -match "Started FocusPoCService from exact alarm")

    if ($loggedStaleIgnore -and -not $svcStartedT3) {
        Add-TestResult -TestName "Test 3: Stale Broadcast Guard (+48h)" -Status "PASS" -Details "Logged 'Ignoring stale alarm broadcast'; FocusPoCService not started"
        Write-Log "  PASS: Stale broadcast rejected and FocusPoCService was not started." "Green"
    } else {
        Add-TestResult -TestName "Test 3: Stale Broadcast Guard (+48h)" -Status "FAIL" -Details "loggedStaleIgnore=$loggedStaleIgnore, svcStarted=$svcStartedT3"
        Write-Log "  FAIL: loggedStaleIgnore=$loggedStaleIgnore, svcStarted=$svcStartedT3" "Red"
    }
}
finally {
    Write-Log "`n[Cleanup] Restoring emulator clock, auto_time=1, and stopping any test Focus session..." "Gray"
    Restore-EmulatorWallClock -ForceHostSync
    Stop-FocusPoCServiceClean
    Cleanup-SyntheticDbRows
    if ($HasRoot -and $SavedMasterWasFalse) {
        $prefsPath = "/data/data/$PackageName/shared_prefs/FlutterSharedPreferences.xml"
        Invoke-AdbShellScript -ScriptBody "sed -i 's/name=""flutter.focus_mode_master_enabled"" value=""true""/name=""flutter.focus_mode_master_enabled"" value=""false""/' '$prefsPath'" | Out-Null
    }
}

# =====================================================================
# SUMMARY TABLE
# =====================================================================
Write-Log "`n=====================================================================" "Cyan"
Write-Log "  E2E EMULATOR SMOKE SUMMARY | $Serial | $PackageName" "Cyan"
Write-Log "=====================================================================" "Cyan"

$tableLines = ($Results | Format-Table -AutoSize | Out-String).TrimEnd() -split "`r?`n"
foreach ($line in $tableLines) {
    Write-Log $line "White"
}

$failedCount = @($Results | Where-Object { $_.Status -eq "FAIL" }).Count
if ($failedCount -eq 0) {
    Write-Log "`nRESULT: E2E EMULATOR SMOKE PASSED (failures=$failedCount)." "Green"
    exit 0
} else {
    Write-Log "`nRESULT: E2E EMULATOR SMOKE FAILED (failures=$failedCount)." "Red"
    exit 1
}
