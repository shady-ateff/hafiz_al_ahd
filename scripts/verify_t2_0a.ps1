<#
.SYNOPSIS
  Unified Before (RED) and After (GREEN) verification runner for Task T2.0A
  (Focus Mode spontaneous startup / missed-alarm / null-intent / recovery guards).

.PARAMETER Phase
  "before" expects T2.0A unit tests to compile cleanly and FAIL (bugs reproduced)
  while existing Focus Mode regression tests PASS.
  "after" expects ALL tests (and optional emulator checks) to PASS.

.PARAMETER WithEmulator
  Runs live ADB checks (Null-Intent Service Guard + Timezone Broadcast Guard)
  against a connected Android emulator/device.

.PARAMETER Device
  Optional ADB device serial (e.g. "emulator-5554"). Auto-detected if omitted.

.PARAMETER PackageName
  Android applicationId under test (default: "com.shadyatef.hafiz_alahd.debug").
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet("before", "after")]
    [string]$Phase = "after",

    [Parameter(Mandatory = $false)]
    [switch]$WithEmulator,

    [Parameter(Mandatory = $false)]
    [string]$Device = "",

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
$LogFile = Join-Path $LogDir "${Timestamp}_verify_t2_0a_${Phase}.txt"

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

Write-Log "=====================================================================" "Cyan"
Write-Log "  T2.0A VERIFICATION RUNNER | Phase: $($Phase.ToUpper()) | $Timestamp" "Cyan"
Write-Log "  Repo Root : $RepoRoot" "Cyan"
Write-Log "  JAVA_HOME : $($env:JAVA_HOME)" "Cyan"
Write-Log "  Log File  : $LogFile" "Cyan"
Write-Log "=====================================================================" "Cyan"

$Results = [System.Collections.Generic.List[PSCustomObject]]::new()

function Add-SuiteResult {
    param(
        [string]$Suite,
        [string]$ActualStatus,
        [string]$ExpectedStatus,
        [string]$Details
    )
    $matchesExpectation = ($ActualStatus -eq $ExpectedStatus)
    $Results.Add([PSCustomObject]@{
        Suite    = $Suite
        Actual   = $ActualStatus
        Expected = $ExpectedStatus
        Match    = if ($matchesExpectation) { "YES" } else { "NO" }
        Details  = $Details
    })
}

# ---------------------------------------------------------------------
# 1. Dart T2.0A Guard Tests
# ---------------------------------------------------------------------
Write-Log "`n[1/3] Running Dart T2.0A Guard Tests..." "Yellow"
$dartT20AOut = & flutter test --reporter expanded "test/features/focus_mode/t2_0a_recovery_guard_test.dart" 2>&1 | ForEach-Object { $_.ToString() }
$dartT20AExit = $LASTEXITCODE
$dartT20AOut | ForEach-Object { Write-Host $_ }
Append-LinesToLog -Lines $dartT20AOut

$dartCompiled = -not (($dartT20AOut -join "`n") -match "Error: Compilation failed|Could not resolve|Expected .* but found|The getter .* isn't defined|isn't a function|Too many positional arguments|No named parameter with the name")
$dartT20AStatus = if (-not $dartCompiled) {
    "COMPILE_ERROR"
} elseif ($dartT20AExit -eq 0) {
    "PASS"
} else {
    "FAIL"
}
$expectedT20A = if ($Phase -eq "before") { "FAIL" } else { "PASS" }
Add-SuiteResult -Suite "Dart T2.0A Guard Tests" -ActualStatus $dartT20AStatus -ExpectedStatus $expectedT20A -Details "exit=$dartT20AExit, compiled=$dartCompiled"

# ---------------------------------------------------------------------
# 2. Existing Focus Mode Regression Suite (excluding T2.0A file)
# ---------------------------------------------------------------------
Write-Log "`n[2/3] Running Existing Focus Mode Regression Suite..." "Yellow"
$focusTestFiles = @(
    Get-ChildItem -Path "test\features\focus_mode" -Recurse -Filter "*_test.dart" |
        Where-Object { $_.Name -ne "t2_0a_recovery_guard_test.dart" } |
        ForEach-Object { $_.FullName }
)
$focusTestFiles += @(
    Get-ChildItem -Path "test\features\focus_mode_poc" -Recurse -Filter "*_test.dart" |
        ForEach-Object { $_.FullName }
)

$regOut = & flutter test --reporter compact $focusTestFiles 2>&1 | ForEach-Object { $_.ToString() }
$regExit = $LASTEXITCODE
$regOut | ForEach-Object { Write-Host $_ }
Append-LinesToLog -Lines $regOut

$regLastLine = ($regOut | Where-Object { $_ -match "\+\d+|All tests passed|Some tests failed" } | Select-Object -Last 1)
if (-not $regLastLine) { $regLastLine = "exit=$regExit" }
$regStatus = if ($regExit -eq 0) { "PASS" } else { "FAIL" }
Add-SuiteResult -Suite "Focus Mode Regression Suite" -ActualStatus $regStatus -ExpectedStatus "PASS" -Details $regLastLine.Trim()

# ---------------------------------------------------------------------
# 3. Kotlin Robolectric T2.0A Tests
# ---------------------------------------------------------------------
Write-Log "`n[3/3] Running Kotlin Robolectric T2.0A Tests..." "Yellow"
if (-not $ResolvedJavaHome) {
    Write-Log "ERROR: Could not locate JAVA_HOME or Android Studio JBR." "Red"
    Add-SuiteResult -Suite "Kotlin Robolectric T2.0A" -ActualStatus "COMPILE_ERROR" -ExpectedStatus $expectedT20A -Details "JAVA_HOME not found"
} else {
    Push-Location (Join-Path $RepoRoot "android")
    try {
        $gradleOut = & .\gradlew.bat :app:testDebugUnitTest --tests "com.shadyatef.hafiz_alahd.focus_poc.FocusAlarmSchedulingT20ATest" --rerun-tasks --console=plain 2>&1 | ForEach-Object { $_.ToString() }
        $gradleExit = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    $gradleOut | ForEach-Object { Write-Host $_ }
    Append-LinesToLog -Lines $gradleOut

    $gradleJoined = $gradleOut -join "`n"
    $xmlPath = Join-Path $RepoRoot "build\app\test-results\testDebugUnitTest\TEST-com.shadyatef.hafiz_alahd.focus_poc.FocusAlarmSchedulingT20ATest.xml"
    $compileFailed = $gradleJoined -match "Execution failed for task ':app:compileDebugUnitTestKotlin'|Compilation error|Unresolved reference"

    if ($compileFailed -or (-not (Test-Path $xmlPath) -and $gradleExit -ne 0)) {
        Add-SuiteResult -Suite "Kotlin Robolectric T2.0A" -ActualStatus "COMPILE_ERROR" -ExpectedStatus $expectedT20A -Details "exit=$gradleExit (compilation/setup failed)"
    } else {
        [xml]$xml = Get-Content $xmlPath -Raw -Encoding UTF8
        $ts = $xml.testsuite
        $total = [int]$ts.tests
        $failures = [int]$ts.failures
        $errors = [int]$ts.errors
        $skipped = [int]$ts.skipped
        $passed = $total - $failures - $errors - $skipped

        Write-Log "  JUnit XML Summary: total=$total passed=$passed failures=$failures errors=$errors skipped=$skipped" "Gray"
        foreach ($tc in $ts.testcase) {
            $outcome = if ($tc.failure -or $tc.error) { "FAIL" } else { "PASS" }
            $color = if ($outcome -eq "PASS") { "Green" } else { "Red" }
            Write-Log ("    [{0}] {1}" -f $outcome, $tc.name) $color
        }

        $kotlinStatus = if ($gradleExit -eq 0 -and $failures -eq 0 -and $errors -eq 0 -and $total -gt 0) {
            "PASS"
        } else {
            "FAIL"
        }
        Add-SuiteResult -Suite "Kotlin Robolectric T2.0A" -ActualStatus $kotlinStatus -ExpectedStatus $expectedT20A -Details "passed=$passed/$total, failures=$failures, errors=$errors"
    }
}

# ---------------------------------------------------------------------
# 4. Optional Live ADB Emulator Checks (-WithEmulator)
# ---------------------------------------------------------------------
if ($WithEmulator) {
    Write-Log "`n[4] Running Live ADB Emulator Checks ($PackageName)..." "Yellow"

    if ([string]::IsNullOrWhiteSpace($Device)) {
        $adbLines = & adb devices | ForEach-Object { $_.ToString() } | Where-Object { $_ -match "^([^\s]+)\s+device$" }
        $connectedDevices = @($adbLines | ForEach-Object { ($_ -split "\s+")[0] })
        if ($connectedDevices.Count -eq 1) {
            $Device = $connectedDevices[0]
        } elseif ($connectedDevices.Count -gt 1) {
            $emulators = @($connectedDevices | Where-Object { $_ -like "emulator-*" })
            if ($emulators.Count -eq 1) {
                $Device = $emulators[0]
            } else {
                Write-Log "ERROR: Multiple ADB devices found ($($connectedDevices -join ', ')). Pass -Device explicitly." "Red"
                Add-SuiteResult -Suite "ADB Emulator Checks" -ActualStatus "ERROR" -ExpectedStatus $expectedT20A -Details "Ambiguous devices"
                $Device = ""
            }
        } else {
            Write-Log "ERROR: No connected ADB device/emulator found." "Red"
            Add-SuiteResult -Suite "ADB Emulator Checks" -ActualStatus "ERROR" -ExpectedStatus $expectedT20A -Details "No ADB device connected"
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Device)) {
        Write-Log "  Target Device: $Device" "Cyan"

        # Check 4A: Null-Intent Service Guard
        Write-Log "`n  [Check 4A] Null-intent guard (am startservice without action)..." "Yellow"
        & adb -s $Device shell am force-stop $PackageName | Out-Null
        Start-Sleep -Seconds 1
        & adb -s $Device logcat -c
        $startSvcOut = & adb -s $Device shell am startservice -n "$PackageName/com.shadyatef.hafiz_alahd.focus_poc.FocusPoCService" 2>&1 | ForEach-Object { $_.ToString() }
        Append-LinesToLog -Lines $startSvcOut
        Start-Sleep -Seconds 2

        $svcDump = & adb -s $Device shell dumpsys activity services "$PackageName/com.shadyatef.hafiz_alahd.focus_poc.FocusPoCService" 2>&1 | ForEach-Object { $_.ToString() }
        $notifDump = & adb -s $Device shell dumpsys notification --noredact 2>&1 | ForEach-Object { $_.ToString() }
        Append-LinesToLog -Lines @("=== Check 4A Service Dump ===") + $svcDump

        $svcRunning = ($svcDump -join "`n") -match "ServiceRecord\{.*FocusPoCService"
        $hasNotif9991 = ($notifDump -join "`n") -match "pkg=$([regex]::Escape($PackageName)).*id=9991|id=9991.*pkg=$([regex]::Escape($PackageName))"

        $check4AStatus = if (-not $svcRunning -and -not $hasNotif9991) { "PASS" } else { "FAIL" }
        Add-SuiteResult -Suite "ADB 4A Null-Intent Guard" -ActualStatus $check4AStatus -ExpectedStatus $expectedT20A -Details "svcRunning=$svcRunning, notif9991=$hasNotif9991"

        # Clean up if started during before-phase
        & adb -s $Device shell am force-stop $PackageName | Out-Null

        # Check 4B: Timezone Broadcast Guard
        Write-Log "`n  [Check 4B] Timezone change broadcast guard..." "Yellow"
        & adb -s $Device logcat -c
        & adb -s $Device shell service call alarm 3 s16 Asia/Riyadh | Out-Null
        Start-Sleep -Seconds 1
        & adb -s $Device shell service call alarm 3 s16 Africa/Cairo | Out-Null
        Start-Sleep -Seconds 2

        $tzLog = & adb -s $Device logcat -d -s FocusBootReceiver FocusAlarmScheduler FocusAlarmReceiver FocusPoCService 2>&1 | ForEach-Object { $_.ToString() }
        $tzLog | ForEach-Object { Write-Host "    $_" }
        Append-LinesToLog -Lines @("=== Check 4B Logcat ===") + $tzLog

        $rogueFire = ($tzLog -join "`n") -match "Triggering immediately|Alarm triggered for schedule|Started FocusPoCService from exact alarm|ACTION_FIRE_ALARM"
        $check4BStatus = if (-not $rogueFire) { "PASS" } else { "FAIL" }
        Add-SuiteResult -Suite "ADB 4B Timezone Guard" -ActualStatus $check4BStatus -ExpectedStatus "PASS" -Details "rogueFire=$rogueFire"
    }
}

# ---------------------------------------------------------------------
# Summary Table
# ---------------------------------------------------------------------
Write-Log "`n=====================================================================" "Cyan"
Write-Log "  VERIFICATION SUMMARY | Phase: $($Phase.ToUpper())" "Cyan"
Write-Log "=====================================================================" "Cyan"

$tableLines = ($Results | Format-Table -AutoSize | Out-String).TrimEnd() -split "`r?`n"
foreach ($line in $tableLines) {
    Write-Log $line "White"
}

$allMatched = ($Results | Where-Object { $_.Match -ne "YES" }).Count -eq 0
$anyCompileError = ($Results | Where-Object { $_.Actual -eq "COMPILE_ERROR" }).Count -gt 0

if ($anyCompileError) {
    Write-Log "`nRESULT: ERROR - One or more suites failed to compile." "Red"
    exit 2
} elseif ($allMatched) {
    if ($Phase -eq "before") {
        Write-Log "`nRESULT: RED PHASE CONFIRMED (T2.0A tests compiled cleanly and reproduced the bugs; existing regression suite passed)." "Green"
    } else {
        Write-Log "`nRESULT: GREEN PHASE CONFIRMED (all suites passed)." "Green"
    }
    exit 0
} else {
    Write-Log "`nRESULT: PHASE EXPECTATION MISMATCH - review table above." "Red"
    exit 1
}
