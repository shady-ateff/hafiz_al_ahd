<#
.SYNOPSIS
  Unified Before (RED) and After (GREEN) verification runner for the 4 Focus/Notification bugs
  (wardTitle Companion desync, wall-clock snooze inflation, and forward-jump stale alarm firing).

.PARAMETER Phase
  "before" expects FocusWardAndSnoozeRedTest to compile cleanly and FAIL (bugs reproduced).
  "after" expects all tests in FocusWardAndSnoozeRedTest to PASS.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet("before", "after")]
    [string]$Phase = "after"
)

$ErrorActionPreference = "Continue"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $RepoRoot

$LogDir = Join-Path $RepoRoot "adb_audit_logs"
if (-not (Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
}
$Timestamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
$LogFile = Join-Path $LogDir "${Timestamp}_verify_4bugs_${Phase}.txt"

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
Write-Log "  4-BUGS VERIFICATION RUNNER | Phase: $($Phase.ToUpper()) | $Timestamp" "Cyan"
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

$expectedTarget = if ($Phase -eq "before") { "FAIL" } else { "PASS" }

# ---------------------------------------------------------------------
# 1. Kotlin Robolectric FocusWardAndSnoozeRedTest
# ---------------------------------------------------------------------
Write-Log "`n[1/1] Running Kotlin Robolectric FocusWardAndSnoozeRedTest..." "Yellow"
if (-not $ResolvedJavaHome) {
    Write-Log "ERROR: Could not locate JAVA_HOME or Android Studio JBR." "Red"
    Add-SuiteResult -Suite "Kotlin FocusWardAndSnoozeRedTest" -ActualStatus "COMPILE_ERROR" -ExpectedStatus $expectedTarget -Details "JAVA_HOME not found"
} else {
    Push-Location (Join-Path $RepoRoot "android")
    try {
        $gradleOut = & .\gradlew.bat :app:testDebugUnitTest --tests "com.shadyatef.hafiz_alahd.focus_poc.FocusWardAndSnoozeRedTest" --rerun-tasks --console=plain 2>&1 | ForEach-Object { $_.ToString() }
        $gradleExit = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    $gradleOut | ForEach-Object { Write-Host $_ }
    Append-LinesToLog -Lines $gradleOut

    $gradleJoined = $gradleOut -join "`n"
    $xmlPath = Join-Path $RepoRoot "build\app\test-results\testDebugUnitTest\TEST-com.shadyatef.hafiz_alahd.focus_poc.FocusWardAndSnoozeRedTest.xml"
    $compileFailed = $gradleJoined -match "Execution failed for task ':app:compileDebugUnitTestKotlin'|Compilation error|Unresolved reference"

    if ($compileFailed -or (-not (Test-Path $xmlPath) -and $gradleExit -ne 0)) {
        Add-SuiteResult -Suite "Kotlin FocusWardAndSnoozeRedTest" -ActualStatus "COMPILE_ERROR" -ExpectedStatus $expectedTarget -Details "exit=$gradleExit (compilation/setup failed)"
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
        Add-SuiteResult -Suite "Kotlin FocusWardAndSnoozeRedTest" -ActualStatus $kotlinStatus -ExpectedStatus $expectedTarget -Details "passed=$passed/$total, failures=$failures, errors=$errors"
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
        Write-Log "`nRESULT: RED PHASE CONFIRMED (FocusWardAndSnoozeRedTest compiled cleanly and reproduced all target failures)." "Green"
    } else {
        Write-Log "`nRESULT: GREEN PHASE CONFIRMED (all suites passed)." "Green"
    }
    exit 0
} else {
    Write-Log "`nRESULT: PHASE EXPECTATION MISMATCH - review table above." "Red"
    exit 1
}
