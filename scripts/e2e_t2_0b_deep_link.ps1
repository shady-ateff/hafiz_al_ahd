<#
.SYNOPSIS
  Automated Android emulator E2E verification for T2.0B deep link routing & cold-start SplashScreen fix:
    Test 1 - Cold-Start quranReading Deep Link (survives SplashScreen -> opens QuranScreen)
    Test 2 - Warm-Start morningAzkar Deep Link (opens AzkarListScreen 'أذكار الصباح', not MisbahaScreen)
    Test 3 - Warm-Start eveningAzkar Deep Link (opens AzkarListScreen 'أذكار المساء', not MisbahaScreen)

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
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $RepoRoot

$LogDir = Join-Path $RepoRoot "adb_audit_logs"
if (-not (Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
}
$Timestamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
$LogFile = Join-Path $LogDir "${Timestamp}_e2e_t2_0b_deep_link.txt"

$ShotColdQuran = Join-Path $LogDir "t2_0b_cold_quran.png"
$ShotWarmMorning = Join-Path $LogDir "t2_0b_warm_morning_azkar.png"
$ShotWarmEvening = Join-Path $LogDir "t2_0b_warm_evening_azkar.png"

function Write-Log {
    param(
        [string]$Message,
        [string]$Color = "White"
    )
    Write-Host $Message -ForegroundColor $Color
    [System.IO.File]::AppendAllText($LogFile, "$Message`r`n", [System.Text.Encoding]::UTF8)
}

function Append-LinesToLog {
    param([string[]]$Lines)
    if ($null -ne $Lines -and $Lines.Count -gt 0) {
        [System.IO.File]::AppendAllLines($LogFile, $Lines, [System.Text.Encoding]::UTF8)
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

function Capture-Screenshot {
    param([string]$LocalPath)
    if (Test-Path $LocalPath) {
        Remove-Item $LocalPath -Force
    }
    $remotePath = "/sdcard/t2_0b_screen.png"
    $capRes = Invoke-Adb -AdbArgs @("shell", "screencap", "-p", $remotePath)
    $pullRes = Invoke-Adb -AdbArgs @("pull", $remotePath, $LocalPath)
    Invoke-Adb -AdbArgs @("shell", "rm", "-f", $remotePath) | Out-Null
    $exists = (Test-Path $LocalPath) -and ((Get-Item $LocalPath).Length -gt 0)
    return [PSCustomObject]@{
        Success  = ($capRes.ExitCode -eq 0 -and $pullRes.ExitCode -eq 0 -and $exists)
        Bytes    = if ($exists) { (Get-Item $LocalPath).Length } else { 0 }
        Details  = ($capRes.Lines + $pullRes.Lines) -join " | "
    }
}

function Capture-UiDump {
    param([string]$Tag)
    $remoteXml = "/sdcard/t2_0b_uidump.xml"
    $localXml = Join-Path $LogDir "t2_0b_uidump_${Tag}.xml"
    if (Test-Path $localXml) {
        Remove-Item $localXml -Force
    }
    $dumpRes = Invoke-Adb -AdbArgs @("shell", "uiautomator", "dump", "--compressed", $remoteXml)
    $pullRes = Invoke-Adb -AdbArgs @("pull", $remoteXml, $localXml)
    Invoke-Adb -AdbArgs @("shell", "rm", "-f", $remoteXml) | Out-Null

    $xmlContent = ""
    if (Test-Path $localXml) {
        $xmlContent = [System.IO.File]::ReadAllText($localXml, [System.Text.Encoding]::UTF8)
    }
    return [PSCustomObject]@{
        Success = ($dumpRes.ExitCode -eq 0 -and $pullRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($xmlContent))
        Xml     = $xmlContent
        XmlPath = $localXml
        Details = ($dumpRes.Lines + $pullRes.Lines) -join " | "
    }
}

function Launch-MainActivityWithWard {
    param(
        [string]$WardTitle,
        [string]$WardType,
        [switch]$WarmSingleTop
    )
    $wardHex = ConvertTo-ShPrintfHex -Text $WardTitle
    $singleTopFlag = if ($WarmSingleTop) { "--activity-single-top" } else { "" }
    $script = @"
WARD_TITLE=`$(printf '$wardHex')
am start -n "$MainActivityComponent" $singleTopFlag --es focus_ward_target "`$WARD_TITLE" --es extra_ward_type "$WardType"
"@
    return Invoke-AdbShellScript -ScriptBody $script
}

# --- Auto-detect JAVA_HOME ---
if (-not ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe")))) {
    if (Test-Path "C:\Program Files\Android\Android Studio\jbr\bin\java.exe") {
        $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
        $env:Path = "$($env:JAVA_HOME)\bin;$env:Path"
    }
}

$MainActivityComponent = "$PackageName/com.shadyatef.hafiz_alahd.MainActivity"
$ServiceComponent = "$PackageName/com.shadyatef.hafiz_alahd.focus_poc.FocusPoCService"
$ActionStop = "com.shadyatef.hafiz_alahd.focus_poc.STOP"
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
Write-Log "  E2E T2.0B DEEP LINK SUITE | $Timestamp" "Cyan"
Write-Log "  Serial      : $Serial" "Cyan"
Write-Log "  Package     : $PackageName" "Cyan"
Write-Log "  SkipBuild   : $($SkipBuild.IsPresent)" "Cyan"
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

# Build & install debug APK unless -SkipBuild is set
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

function Stop-FocusPoCServiceClean {
    $svcCheck = Invoke-Adb -AdbArgs @("shell", "dumpsys activity services $ServiceComponent")
    if ($svcCheck.Text -match "ServiceRecord\{.*FocusPoCService") {
        Invoke-Adb -AdbArgs @("shell", "am start-foreground-service -n $ServiceComponent -a $ActionStop") | Out-Null
        Start-Sleep -Seconds 2
    }
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null
}

try {
    # Wake device & unlock keyguard
    Invoke-Adb -AdbArgs @("shell", "input", "keyevent", "KEYCODE_WAKEUP") | Out-Null
    Invoke-Adb -AdbArgs @("shell", "wm", "dismiss-keyguard") | Out-Null

    # Ensure no leftover active focus session from prior tests overlays MainActivity during UI checks
    Invoke-Adb -AdbArgs @("root") | Out-Null
    Start-Sleep -Seconds 1
    & adb -s $Serial wait-for-device | Out-Null
    $idRes = Invoke-Adb -AdbArgs @("shell", "id")
    if ($idRes.Text -match "uid=0\(root\)") {
        $dbPath = "/data/data/$PackageName/databases/focus_mode.db"
        Invoke-AdbShellScript -ScriptBody "if [ -f '$dbPath' ]; then sqlite3 '$dbPath' ""UPDATE focus_sessions SET is_active=0, status='cancelled' WHERE is_active=1;""; fi" | Out-Null
    }
    Stop-FocusPoCServiceClean

    # =====================================================================
    # TEST 1: Cold-Start quranReading Deep Link (Survives SplashScreen)
    # =====================================================================
    Write-Log "`n[Test 1] Cold-Start quranReading Deep Link (Survives SplashScreen)..." "Yellow"
    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null

    $t1Launch = Launch-MainActivityWithWard -WardTitle "ورد القرآن الكريم" -WardType "quranReading"
    Append-LinesToLog -Lines (@("=== Test 1 am start ===") + $t1Launch.Lines)

    # Probe mid-Splash (~3s) to confirm Flutter engine attached while Splash is still running
    Start-Sleep -Seconds 3
    $t1MidLog = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    Append-LinesToLog -Lines (@("=== Test 1 Mid-Splash Logcat (~3s) ===") + $t1MidLog.Lines)

    # Wait remaining 9s (12s total minimum past am start)
    Start-Sleep -Seconds 9

    # In debug mode, cold engine startup + ~8.67s Lottie + 400ms transition finishes ~15-19s.
    # Poll logcat (without running uiautomator during Lottie) until MainScreen Svg loader mounts or max +8s.
    $t1PostLog = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    for ($waitStep = 0; $waitStep -lt 4; $waitStep++) {
        if ($t1PostLog.Text -match "Svg loader") {
            break
        }
        Start-Sleep -Seconds 2
        $t1PostLog = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    }

    # Allow 2s for post-Splash markHomeReady() -> QuranScreen route push & render settle
    Start-Sleep -Seconds 2
    $t1Ui = Capture-UiDump -Tag "cold_quran"
    $t1Shot = Capture-Screenshot -LocalPath $ShotColdQuran
    $t1PostLog = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    Append-LinesToLog -Lines @(
        "=== Test 1 Screenshot: success=$($t1Shot.Success) bytes=$($t1Shot.Bytes) ===",
        "=== Test 1 UI Dump: success=$($t1Ui.Success) ==="
    )
    Append-LinesToLog -Lines $t1PostLog.Lines

    $hasQuranTitle = $t1Ui.Xml.Contains("المصحف الشريف") -or $t1Ui.Xml.Contains("الفواصل المحفوظة")
    $hasMisbahaMarker = $t1Ui.Xml.Contains("الذكر الحالي") -or $t1Ui.Xml.Contains("المسبحة")
    $channelRegistered = ($t1PostLog.Text -match "Focus PoC Channels successfully registered")
    $eventListenerAttached = ($t1PostLog.Text -match "Event channel listener attached")

    if ($t1Launch.ExitCode -eq 0 -and $t1Shot.Success -and $hasQuranTitle -and -not $hasMisbahaMarker) {
        Add-TestResult -TestName "Test 1: Cold-Start quranReading" -Status "PASS" -Details "QuranScreen visible ('المصحف الشريف') after Splash; not MisbahaScreen; chReg=$channelRegistered; evt=$eventListenerAttached; shot=$($t1Shot.Bytes)B"
        Write-Log "  PASS: Cold-start quranReading survived SplashScreen and opened QuranScreen." "Green"
    } else {
        Add-TestResult -TestName "Test 1: Cold-Start quranReading" -Status "FAIL" -Details "shot=$($t1Shot.Success), hasQuran=$hasQuranTitle, hasMisbaha=$hasMisbahaMarker, chReg=$channelRegistered"
        Write-Log "  FAIL: shot=$($t1Shot.Success), hasQuran=$hasQuranTitle, hasMisbaha=$hasMisbahaMarker, chReg=$channelRegistered" "Red"
    }

    # =====================================================================
    # TEST 2: Warm-Start morningAzkar Deep Link (AzkarListScreen)
    # =====================================================================
    Write-Log "`n[Test 2] Warm-Start morningAzkar Deep Link (AzkarListScreen)..." "Yellow"
    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null

    $t2Launch = Launch-MainActivityWithWard -WardTitle "أذكار الصباح" -WardType "morningAzkar" -WarmSingleTop
    Append-LinesToLog -Lines (@("=== Test 2 am start ===") + $t2Launch.Lines)
    Start-Sleep -Seconds 3

    $t2Shot = Capture-Screenshot -LocalPath $ShotWarmMorning
    $t2Ui = Capture-UiDump -Tag "warm_morning_azkar"
    $t2Log = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    Append-LinesToLog -Lines @(
        "=== Test 2 Screenshot: success=$($t2Shot.Success) bytes=$($t2Shot.Bytes) ===",
        "=== Test 2 UI Dump: success=$($t2Ui.Success) ==="
    )
    Append-LinesToLog -Lines $t2Log.Lines

    $hasMorningTitle = $t2Ui.Xml.Contains("أذكار الصباح")
    $hasAzkarListMarker = $t2Ui.Xml.Contains("الفتح في المسبحة")
    $isMisbahaScreenT2 = $t2Ui.Xml.Contains("الذكر الحالي")

    if ($t2Launch.ExitCode -eq 0 -and $t2Shot.Success -and $hasMorningTitle -and $hasAzkarListMarker -and -not $isMisbahaScreenT2) {
        Add-TestResult -TestName "Test 2: Warm-Start morningAzkar" -Status "PASS" -Details "AzkarListScreen visible ('أذكار الصباح' + 'الفتح في المسبحة'); not MisbahaScreen; shot=$($t2Shot.Bytes)B"
        Write-Log "  PASS: Warm-start morningAzkar opened AzkarListScreen for 'أذكار الصباح'." "Green"
    } else {
        Add-TestResult -TestName "Test 2: Warm-Start morningAzkar" -Status "FAIL" -Details "shot=$($t2Shot.Success), morningTitle=$hasMorningTitle, azkarListBtn=$hasAzkarListMarker, misbahaScreen=$isMisbahaScreenT2"
        Write-Log "  FAIL: shot=$($t2Shot.Success), morningTitle=$hasMorningTitle, azkarListBtn=$hasAzkarListMarker, misbahaScreen=$isMisbahaScreenT2" "Red"
    }

    # =====================================================================
    # TEST 3: Warm-Start eveningAzkar Deep Link (AzkarListScreen)
    # =====================================================================
    Write-Log "`n[Test 3] Warm-Start eveningAzkar Deep Link (AzkarListScreen)..." "Yellow"
    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null

    $t3Launch = Launch-MainActivityWithWard -WardTitle "أذكار المساء" -WardType "eveningAzkar" -WarmSingleTop
    Append-LinesToLog -Lines (@("=== Test 3 am start ===") + $t3Launch.Lines)
    Start-Sleep -Seconds 3

    $t3Shot = Capture-Screenshot -LocalPath $ShotWarmEvening
    $t3Ui = Capture-UiDump -Tag "warm_evening_azkar"
    $t3Log = Invoke-Adb -AdbArgs @("shell", "logcat", "-d", "-v", "time", "-s", "flutter:V", "FocusPoCChannel:V", "ActivityTaskManager:I")
    Append-LinesToLog -Lines @(
        "=== Test 3 Screenshot: success=$($t3Shot.Success) bytes=$($t3Shot.Bytes) ===",
        "=== Test 3 UI Dump: success=$($t3Ui.Success) ==="
    )
    Append-LinesToLog -Lines $t3Log.Lines

    $hasEveningTitle = $t3Ui.Xml.Contains("أذكار المساء")
    $hasAzkarListMarkerT3 = $t3Ui.Xml.Contains("الفتح في المسبحة")
    $isMisbahaScreenT3 = $t3Ui.Xml.Contains("الذكر الحالي")

    if ($t3Launch.ExitCode -eq 0 -and $t3Shot.Success -and $hasEveningTitle -and $hasAzkarListMarkerT3 -and -not $isMisbahaScreenT3) {
        Add-TestResult -TestName "Test 3: Warm-Start eveningAzkar" -Status "PASS" -Details "AzkarListScreen visible ('أذكار المساء' + 'الفتح في المسبحة'); not MisbahaScreen; shot=$($t3Shot.Bytes)B"
        Write-Log "  PASS: Warm-start eveningAzkar opened AzkarListScreen for 'أذكار المساء'." "Green"
    } else {
        Add-TestResult -TestName "Test 3: Warm-Start eveningAzkar" -Status "FAIL" -Details "shot=$($t3Shot.Success), eveningTitle=$hasEveningTitle, azkarListBtn=$hasAzkarListMarkerT3, misbahaScreen=$isMisbahaScreenT3"
        Write-Log "  FAIL: shot=$($t3Shot.Success), eveningTitle=$hasEveningTitle, azkarListBtn=$hasAzkarListMarkerT3, misbahaScreen=$isMisbahaScreenT3" "Red"
    }
}
finally {
    Write-Log "`n[Cleanup] Stopping any FocusPoCService and force-stopping $PackageName..." "Gray"
    Stop-FocusPoCServiceClean
}

# =====================================================================
# SUMMARY TABLE
# =====================================================================
Write-Log "`n=====================================================================" "Cyan"
Write-Log "  E2E T2.0B DEEP LINK SUMMARY | $Serial | $PackageName" "Cyan"
Write-Log "=====================================================================" "Cyan"

$tableLines = ($Results | Format-Table -AutoSize | Out-String).TrimEnd() -split "`r?`n"
foreach ($line in $tableLines) {
    Write-Log $line "White"
}

Write-Log "`nScreenshots:" "Cyan"
foreach ($shot in @($ShotColdQuran, $ShotWarmMorning, $ShotWarmEvening)) {
    $exists = Test-Path $shot
    $len = if ($exists) { (Get-Item $shot).Length } else { 0 }
    Write-Log ("  {0} (exists={1}, bytes={2})" -f $shot, $exists, $len) "Gray"
}

$failedCount = @($Results | Where-Object { $_.Status -ne "PASS" }).Count
if ($failedCount -eq 0) {
    Write-Log "`nRESULT: E2E T2.0B DEEP LINK PASSED (3/3)." "Green"
    exit 0
} else {
    Write-Log "`nRESULT: E2E T2.0B DEEP LINK FAILED (failures=$failedCount)." "Red"
    exit 1
}
