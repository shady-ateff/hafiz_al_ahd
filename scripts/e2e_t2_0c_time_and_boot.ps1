<#
.SYNOPSIS
  Automated Android emulator end-to-end verification for T2.0C fixes:
    Test 1 - ACTION_TIME_SET clears scheduled_until_date & sets adhan_needs_reschedule = true
    Test 2 - Stale notification pruning removes now - 3h entry while retaining now + 2h entry
    Test 3 - BOOT_COMPLETED restores notification 8888 when enabled and cancels/skips when disabled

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
$LogFile = Join-Path $LogDir "${Timestamp}_e2e_t2_0c_time_and_boot.txt"
$WorkTempDir = Join-Path ([System.IO.Path]::GetTempPath()) "e2e_t2_0c_$Timestamp"
New-Item -ItemType Directory -Path $WorkTempDir -Force | Out-Null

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

function Pull-SharedPrefsXml {
    param(
        [string]$RemoteXmlPath,
        [string]$LocalXmlPath
    )
    if (Test-Path $LocalXmlPath) {
        Remove-Item $LocalXmlPath -Force
    }
    $checkRes = Invoke-AdbShellScript -ScriptBody "if [ -f '$RemoteXmlPath' ]; then echo EXISTS; else echo MISSING; fi"
    $doc = New-Object System.Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    if ($checkRes.Text -match "EXISTS") {
        $pullRes = Invoke-Adb -AdbArgs @("pull", $RemoteXmlPath, $LocalXmlPath)
        if ($pullRes.ExitCode -eq 0 -and (Test-Path $LocalXmlPath)) {
            $rawXml = [System.IO.File]::ReadAllText($LocalXmlPath, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($rawXml)) {
                $doc.LoadXml($rawXml)
                return $doc
            }
        }
    }
    $doc.LoadXml("<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map />")
    return $doc
}

function Push-SharedPrefsXml {
    param(
        [System.Xml.XmlDocument]$XmlDoc,
        [string]$LocalXmlPath,
        [string]$RemoteXmlPath,
        [string]$PrefsOwner
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $settings = New-Object System.Xml.XmlWriterSettings
    $settings.Encoding = $utf8NoBom
    $settings.Indent = $true
    $settings.OmitXmlDeclaration = $false
    $writer = [System.Xml.XmlWriter]::Create($LocalXmlPath, $settings)
    try {
        $XmlDoc.Save($writer)
    } finally {
        $writer.Dispose()
    }

    $pushRes = Invoke-Adb -AdbArgs @("push", $LocalXmlPath, $RemoteXmlPath)
    $permRes = Invoke-AdbShellScript -ScriptBody @"
chown $PrefsOwner '$RemoteXmlPath'
chmod 660 '$RemoteXmlPath'
"@
    if ($pushRes.ExitCode -ne 0 -or $permRes.ExitCode -ne 0) {
        throw "Failed writing $RemoteXmlPath (push=$($pushRes.ExitCode), perm=$($permRes.ExitCode)): $($pushRes.Text) $($permRes.Text)"
    }
}

function Set-XmlTypedPref {
    param(
        [System.Xml.XmlDocument]$XmlDoc,
        [string]$TagName,
        [string]$KeyName,
        [string]$Value
    )
    $mapNode = $XmlDoc.SelectSingleNode("/map")
    if ($null -eq $mapNode) {
        $mapNode = $XmlDoc.CreateElement("map")
        [void]$XmlDoc.AppendChild($mapNode)
    }

    # Remove any existing element with matching @name across types
    $existing = @($mapNode.SelectNodes("*[@name='$KeyName']"))
    foreach ($node in $existing) {
        [void]$mapNode.RemoveChild($node)
    }

    $elem = $XmlDoc.CreateElement($TagName)
    $nameAttr = $XmlDoc.CreateAttribute("name")
    $nameAttr.Value = $KeyName
    [void]$elem.Attributes.Append($nameAttr)

    if ($TagName -eq "string") {
        $elem.InnerText = $Value
    } else {
        $valAttr = $XmlDoc.CreateAttribute("value")
        $valAttr.Value = $Value
        [void]$elem.Attributes.Append($valAttr)
    }
    [void]$mapNode.AppendChild($elem)
}

function Remove-XmlPref {
    param(
        [System.Xml.XmlDocument]$XmlDoc,
        [string]$KeyName
    )
    $mapNode = $XmlDoc.SelectSingleNode("/map")
    if ($null -eq $mapNode) {
        return
    }
    $existing = @($mapNode.SelectNodes("*[@name='$KeyName']"))
    foreach ($node in $existing) {
        [void]$mapNode.RemoveChild($node)
    }
}

function Get-XmlPrefNode {
    param(
        [System.Xml.XmlDocument]$XmlDoc,
        [string]$KeyName
    )
    return $XmlDoc.SelectSingleNode("/map/*[@name='$KeyName']")
}

function Get-EmulatorEpochSeconds {
    $res = Invoke-Adb -AdbArgs @("shell", "date +%s")
    [long]$sec = 0
    if ([long]::TryParse($res.Text.Trim(), [ref]$sec)) {
        return $sec
    }
    return [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
}

function Test-ActiveStickyNotification8888 {
    $dumpRes = Invoke-Adb -AdbArgs @("shell", "dumpsys notification")
    Append-LinesToLog -Lines @("=== dumpsys notification (Notification List slice) ===")
    $inActiveList = $false
    $found = $false
    $matchedLine = ""
    foreach ($line in $dumpRes.Lines) {
        if ($line -match '^\s*Notification List:\s*$') {
            $inActiveList = $true
            Append-LinesToLog -Lines @($line)
            continue
        }
        if ($inActiveList -and $line -match '^\s*(mMaxPackageEnqueueRate=|mArchive=|Notification attention state:|Snoozed notifications:|Ranking Config:|Notification listeners:)') {
            break
        }
        if ($inActiveList) {
            if ($line -match '^\s*NotificationRecord\(') {
                Append-LinesToLog -Lines @($line)
            }
            if ($line -match "NotificationRecord\(.*pkg=$([regex]::Escape($PackageName))\b.*\bid=8888\b") {
                $found = $true
                $matchedLine = $line.Trim()
            }
        }
    }
    return [PSCustomObject]@{
        Active      = $found
        MatchedLine = $matchedLine
    }
}

function Stop-AppProcessPreservingNotifications {
    $killScript = @"
PIDS=`$(pidof $PackageName 2>/dev/null)
if [ -n "`$PIDS" ]; then
  kill -9 `$PIDS 2>/dev/null || true
fi
"@
    Invoke-AdbShellScript -ScriptBody $killScript | Out-Null
}

# --- Auto-detect JAVA_HOME ---
if (-not ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe")))) {
    if (Test-Path "C:\Program Files\Android\Android Studio\jbr\bin\java.exe") {
        $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
        $env:Path = "$($env:JAVA_HOME)\bin;$env:Path"
    }
}

$ReceiverComponent = "$PackageName/com.shadyatef.hafiz_alahd.PrayerTimeChangeAndBootReceiver"
$SharedPrefsDir = "/data/data/$PackageName/shared_prefs"
$FlutterPrefsRemote = "$SharedPrefsDir/FlutterSharedPreferences.xml"
$HomeWidgetPrefsRemote = "$SharedPrefsDir/HomeWidgetPreferences.xml"
$ScheduledNotifsRemote = "$SharedPrefsDir/scheduled_notifications.xml"
$BackupDirRemote = "/data/local/tmp/e2e_t2_0c_backup_$Timestamp"
$PrefsOwner = $null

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
Write-Log "  E2E T2.0C TIME-CHANGE & BOOT SUITE | $Timestamp" "Cyan"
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

# Build & install latest debug APK unless -SkipBuild is set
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

# Require ADB root to inspect/seed shared_prefs cleanly
Write-Log "`n[Setup] Checking ADB root capability on $Serial..." "Yellow"
$rootRes = Invoke-Adb -AdbArgs @("root")
Append-LinesToLog -Lines $rootRes.Lines
Start-Sleep -Seconds 2
& adb -s $Serial wait-for-device | Out-Null
$idRes = Invoke-Adb -AdbArgs @("shell", "id")
Append-LinesToLog -Lines $idRes.Lines
$HasRoot = ($idRes.Text -match "uid=0\(root\)")
if (-not $HasRoot) {
    Write-Log "ERROR: adb root is required to seed/inspect $PackageName shared_prefs on $Serial." "Red"
    exit 1
}

try {
    Invoke-Adb -AdbArgs @("shell", "settings put global auto_time 1") | Out-Null
    Invoke-Adb -AdbArgs @("shell", "pm grant $PackageName android.permission.POST_NOTIFICATIONS") | Out-Null
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null

    # Ensure shared_prefs dir exists (e.g. fresh install never opened) and capture owner
    $setupScript = @"
if [ ! -d '$SharedPrefsDir' ]; then
  APP_UID=`$(dumpsys package $PackageName | grep -m1 'uid=' | sed -n 's/.*uid=\([0-9]*\).*/\1/p')
  mkdir -p '$SharedPrefsDir'
  if [ -n "`$APP_UID" ]; then
    chown "`$APP_UID:`$APP_UID" "/data/data/$PackageName" '$SharedPrefsDir'
  fi
  chmod 771 '$SharedPrefsDir'
fi
stat -c '%u:%g' '$SharedPrefsDir'
"@
    $ownerRes = Invoke-AdbShellScript -ScriptBody $setupScript
    $PrefsOwner = ($ownerRes.Lines | Select-Object -Last 1).Trim()
    if ($PrefsOwner -notmatch '^\d+:\d+$') {
        $PrefsOwner = "0:0"
    }
    Write-Log "  SharedPrefs owner = $PrefsOwner" "Gray"

    # Back up existing prefs on-device so finally restores exact pre-test state
    $backupScript = @"
mkdir -p '$BackupDirRemote'
for name in FlutterSharedPreferences.xml HomeWidgetPreferences.xml scheduled_notifications.xml; do
  src="$SharedPrefsDir/`$name"
  if [ -f "`$src" ]; then
    cp -p "`$src" "$BackupDirRemote/`$name"
    echo "EXISTED" > "$BackupDirRemote/`$name.state"
  else
    echo "ABSENT" > "$BackupDirRemote/`$name.state"
  fi
done
"@
    $backupRes = Invoke-AdbShellScript -ScriptBody $backupScript
    Append-LinesToLog -Lines (@("=== Backup SharedPrefs ===") + $backupRes.Lines)

    # =====================================================================
    # TEST 1: ACTION_TIME_SET Clears scheduled_until_date & Sets adhan_needs_reschedule
    # =====================================================================
    Write-Log "`n[Test 1] ACTION_TIME_SET Clears scheduled_until_date & Sets adhan_needs_reschedule..." "Yellow"
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null

    $fiveDaysAheadIso = [DateTime]::Now.AddDays(5).ToString("yyyy-MM-dd'T'HH:mm:ss.000", [System.Globalization.CultureInfo]::InvariantCulture)
    $t1LocalFlutterXml = Join-Path $WorkTempDir "t1_flutter.xml"
    $t1Doc = Pull-SharedPrefsXml -RemoteXmlPath $FlutterPrefsRemote -LocalXmlPath $t1LocalFlutterXml
    Set-XmlTypedPref -XmlDoc $t1Doc -TagName "string" -KeyName "flutter.scheduled_until_date" -Value $fiveDaysAheadIso
    Set-XmlTypedPref -XmlDoc $t1Doc -TagName "boolean" -KeyName "flutter.adhan_needs_reschedule" -Value "false"
    Push-SharedPrefsXml -XmlDoc $t1Doc -LocalXmlPath $t1LocalFlutterXml -RemoteXmlPath $FlutterPrefsRemote -PrefsOwner $PrefsOwner

    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null
    $t1Bcast = Invoke-Adb -AdbArgs @("shell", "am broadcast --user 0 -f 0x00000020 -n $ReceiverComponent -a android.intent.action.TIME_SET")
    Start-Sleep -Seconds 2

    $t1AfterXml = Pull-SharedPrefsXml -RemoteXmlPath $FlutterPrefsRemote -LocalXmlPath (Join-Path $WorkTempDir "t1_flutter_after.xml")
    $t1Log = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s PrayerTimeBootReceiver:V PrayerUpdateReceiver:V")
    Append-LinesToLog -Lines (@("=== Test 1 Broadcast ===") + $t1Bcast.Lines + @("=== Test 1 Logcat ===") + $t1Log.Lines)

    $schedUntilNode = Get-XmlPrefNode -XmlDoc $t1AfterXml -KeyName "flutter.scheduled_until_date"
    $needsReschedNode = Get-XmlPrefNode -XmlDoc $t1AfterXml -KeyName "flutter.adhan_needs_reschedule"
    $needsReschedVal = if ($null -ne $needsReschedNode) { $needsReschedNode.GetAttribute("value") } else { $null }

    if ($t1Bcast.ExitCode -eq 0 -and $null -eq $schedUntilNode -and $needsReschedVal -eq "true") {
        Add-TestResult -TestName "Test 1: ACTION_TIME_SET Flag & Horizon Reset" -Status "PASS" -Details "scheduled_until_date removed; adhan_needs_reschedule=true"
        Write-Log "  PASS: scheduled_until_date removed and adhan_needs_reschedule=true." "Green"
    } else {
        Add-TestResult -TestName "Test 1: ACTION_TIME_SET Flag & Horizon Reset" -Status "FAIL" -Details "bcastExit=$($t1Bcast.ExitCode), schedUntilExists=$($null -ne $schedUntilNode), needsResched=$needsReschedVal"
        Write-Log "  FAIL: schedUntilExists=$($null -ne $schedUntilNode), needsResched=$needsReschedVal" "Red"
    }

    # =====================================================================
    # TEST 2: Stale Notification Pruning (No Burst)
    # =====================================================================
    Write-Log "`n[Test 2] Stale Notification Pruning (No Burst)..." "Yellow"
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null

    $emuNowSec = Get-EmulatorEpochSeconds
    $staleMs = ($emuNowSec - (3L * 3600L)) * 1000L
    $futureMs = ($emuNowSec + (2L * 3600L)) * 1000L

    $staleIsoUtc = [DateTimeOffset]::FromUnixTimeMilliseconds($staleMs).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture)
    $futureIsoUtc = [DateTimeOffset]::FromUnixTimeMilliseconds($futureMs).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture)

    $staleId = 992001
    $futureId = 992002

    $seededArray = @(
        [ordered]@{
            id                     = $staleId
            title                  = "E2E Stale Prayer (3h ago)"
            body                   = "Should be pruned"
            channelId              = "prayer_channel_v10_iqama_sound"
            channelName            = "Prayer Alerts"
            scheduleMode           = "exactAllowWhileIdle"
            scheduledDateTime      = $staleIsoUtc
            timeZoneName           = "UTC"
            millisecondsSinceEpoch = $staleMs
            payload                = "iqama_${staleId}_Dhuhr"
        },
        [ordered]@{
            id                     = $futureId
            title                  = "E2E Future Prayer (+2h)"
            body                   = "Should stay"
            channelId              = "prayer_channel_v10_iqama_sound"
            channelName            = "Prayer Alerts"
            scheduleMode           = "exactAllowWhileIdle"
            scheduledDateTime      = $futureIsoUtc
            timeZoneName           = "UTC"
            millisecondsSinceEpoch = $futureMs
            payload                = "iqama_${futureId}_Asr"
        }
    )
    $seededJson = ConvertTo-Json -InputObject $seededArray -Compress -Depth 5

    $t2LocalXml = Join-Path $WorkTempDir "t2_sched.xml"
    $t2Doc = New-Object System.Xml.XmlDocument
    $t2Doc.LoadXml("<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map />")
    Set-XmlTypedPref -XmlDoc $t2Doc -TagName "string" -KeyName "scheduled_notifications" -Value $seededJson
    Push-SharedPrefsXml -XmlDoc $t2Doc -LocalXmlPath $t2LocalXml -RemoteXmlPath $ScheduledNotifsRemote -PrefsOwner $PrefsOwner

    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null
    $t2Bcast = Invoke-Adb -AdbArgs @("shell", "am broadcast --user 0 -f 0x00000020 -n $ReceiverComponent -a android.intent.action.TIME_SET")
    Start-Sleep -Seconds 2

    $t2AfterXml = Pull-SharedPrefsXml -RemoteXmlPath $ScheduledNotifsRemote -LocalXmlPath (Join-Path $WorkTempDir "t2_sched_after.xml")
    $t2Log = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s PrayerTimeBootReceiver:V PrayerUpdateReceiver:V")
    Append-LinesToLog -Lines (@("=== Test 2 Broadcast ===") + $t2Bcast.Lines + @("=== Test 2 Logcat ===") + $t2Log.Lines)

    $afterNode = Get-XmlPrefNode -XmlDoc $t2AfterXml -KeyName "scheduled_notifications"
    $retainedIds = @()
    if ($null -ne $afterNode -and -not [string]::IsNullOrWhiteSpace($afterNode.InnerText)) {
        $parsedAfter = ConvertFrom-Json -InputObject $afterNode.InnerText
        $retainedIds = @($parsedAfter | ForEach-Object { [int]$_.id })
    }
    $stalePruned = ($retainedIds -notcontains $staleId)
    $futureKept = ($retainedIds -contains $futureId)

    if ($t2Bcast.ExitCode -eq 0 -and $stalePruned -and $futureKept) {
        Add-TestResult -TestName "Test 2: Stale Notification Pruning" -Status "PASS" -Details "Stale id=$staleId pruned; future id=$futureId retained (count=$($retainedIds.Count))"
        Write-Log "  PASS: Stale notification ($staleId) pruned and future notification ($futureId) retained." "Green"
    } else {
        Add-TestResult -TestName "Test 2: Stale Notification Pruning" -Status "FAIL" -Details "bcastExit=$($t2Bcast.ExitCode), stalePruned=$stalePruned, futureKept=$futureKept, retained=[$($retainedIds -join ',')]"
        Write-Log "  FAIL: stalePruned=$stalePruned, futureKept=$futureKept, retained=[$($retainedIds -join ',')]" "Red"
    }

    # =====================================================================
    # TEST 3: Persistent Notification 8888 on BOOT_COMPLETED (Enabled vs Disabled)
    # =====================================================================
    Write-Log "`n[Test 3] Persistent Notification 8888 on BOOT_COMPLETED (Enabled vs Disabled)..." "Yellow"
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null

    $emuNowSec3 = Get-EmulatorEpochSeconds
    $futurePrayerMs = ($emuNowSec3 + 3600L) * 1000L

    # 3a: Seed next_prayer_millis (+1h) and flutter.sticky_notification_enabled = true
    $t3WidgetDoc = Pull-SharedPrefsXml -RemoteXmlPath $HomeWidgetPrefsRemote -LocalXmlPath (Join-Path $WorkTempDir "t3_widget.xml")
    Set-XmlTypedPref -XmlDoc $t3WidgetDoc -TagName "string" -KeyName "next_prayer_name" -Value "العصر"
    Set-XmlTypedPref -XmlDoc $t3WidgetDoc -TagName "string" -KeyName "next_prayer_time" -Value "03:15 م"
    Set-XmlTypedPref -XmlDoc $t3WidgetDoc -TagName "long" -KeyName "next_prayer_millis" -Value "$futurePrayerMs"
    Set-XmlTypedPref -XmlDoc $t3WidgetDoc -TagName "boolean" -KeyName "sticky_notification_enabled" -Value "true"
    Push-SharedPrefsXml -XmlDoc $t3WidgetDoc -LocalXmlPath (Join-Path $WorkTempDir "t3_widget_seed.xml") -RemoteXmlPath $HomeWidgetPrefsRemote -PrefsOwner $PrefsOwner

    $t3FlutterDoc = Pull-SharedPrefsXml -RemoteXmlPath $FlutterPrefsRemote -LocalXmlPath (Join-Path $WorkTempDir "t3_flutter.xml")
    Set-XmlTypedPref -XmlDoc $t3FlutterDoc -TagName "boolean" -KeyName "flutter.sticky_notification_enabled" -Value "true"
    Push-SharedPrefsXml -XmlDoc $t3FlutterDoc -LocalXmlPath (Join-Path $WorkTempDir "t3_flutter_seed.xml") -RemoteXmlPath $FlutterPrefsRemote -PrefsOwner $PrefsOwner

    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null
    $t3aBcast = Invoke-Adb -AdbArgs @("shell", "am broadcast --user 0 -f 0x00000020 -n $ReceiverComponent -a android.intent.action.BOOT_COMPLETED")
    Start-Sleep -Seconds 2

    $t3aDump = Test-ActiveStickyNotification8888
    $t3aLog = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s PrayerTimeBootReceiver:V PrayerUpdateReceiver:V")
    Append-LinesToLog -Lines (@("=== Test 3a (enabled=true) Broadcast ===") + $t3aBcast.Lines + @("=== Test 3a Logcat ===") + $t3aLog.Lines)

    # 3b: Kill app process (so SharedPreferences reloads from disk without wiping 8888 via force-stop),
    # flip sticky_notification_enabled = false, and broadcast BOOT_COMPLETED again
    Stop-AppProcessPreservingNotifications

    Set-XmlTypedPref -XmlDoc $t3WidgetDoc -TagName "boolean" -KeyName "sticky_notification_enabled" -Value "false"
    Push-SharedPrefsXml -XmlDoc $t3WidgetDoc -LocalXmlPath (Join-Path $WorkTempDir "t3b_widget_seed.xml") -RemoteXmlPath $HomeWidgetPrefsRemote -PrefsOwner $PrefsOwner

    Set-XmlTypedPref -XmlDoc $t3FlutterDoc -TagName "boolean" -KeyName "flutter.sticky_notification_enabled" -Value "false"
    Push-SharedPrefsXml -XmlDoc $t3FlutterDoc -LocalXmlPath (Join-Path $WorkTempDir "t3b_flutter_seed.xml") -RemoteXmlPath $FlutterPrefsRemote -PrefsOwner $PrefsOwner

    Invoke-Adb -AdbArgs @("logcat", "-c") | Out-Null
    $t3bBcast = Invoke-Adb -AdbArgs @("shell", "am broadcast --user 0 -f 0x00000020 -n $ReceiverComponent -a android.intent.action.BOOT_COMPLETED")
    Start-Sleep -Seconds 2

    $t3bDump = Test-ActiveStickyNotification8888
    $t3bLog = Invoke-Adb -AdbArgs @("shell", "logcat -d -v time -s PrayerTimeBootReceiver:V PrayerUpdateReceiver:V")
    Append-LinesToLog -Lines (@("=== Test 3b (enabled=false) Broadcast ===") + $t3bBcast.Lines + @("=== Test 3b Logcat ===") + $t3bLog.Lines)

    if ($t3aBcast.ExitCode -eq 0 -and $t3bBcast.ExitCode -eq 0 -and $t3aDump.Active -and -not $t3bDump.Active) {
        Add-TestResult -TestName "Test 3: BOOT_COMPLETED Sticky 8888 Toggle" -Status "PASS" -Details "enabled=true posted id=8888; enabled=false cancelled/absent"
        Write-Log "  PASS: Notification 8888 posted on boot when enabled and cancelled when disabled." "Green"
    } else {
        Add-TestResult -TestName "Test 3: BOOT_COMPLETED Sticky 8888 Toggle" -Status "FAIL" -Details "enabledActive=$($t3aDump.Active), disabledStillActive=$($t3bDump.Active)"
        Write-Log "  FAIL: enabledActive=$($t3aDump.Active), disabledStillActive=$($t3bDump.Active)" "Red"
    }
}
finally {
    Write-Log "`n[Cleanup] Restoring auto_time=1, force-stopping $PackageName, and restoring original shared_prefs..." "Gray"
    Invoke-Adb -AdbArgs @("shell", "settings put global auto_time 1") | Out-Null
    Invoke-Adb -AdbArgs @("shell", "am force-stop $PackageName") | Out-Null

    if ($HasRoot -and -not [string]::IsNullOrWhiteSpace($PrefsOwner)) {
        $restoreScript = @"
if [ -d '$BackupDirRemote' ]; then
  for name in FlutterSharedPreferences.xml HomeWidgetPreferences.xml scheduled_notifications.xml; do
    dst="$SharedPrefsDir/`$name"
    stateFile="$BackupDirRemote/`$name.state"
    bak="$BackupDirRemote/`$name"
    state=`$(cat "`$stateFile" 2>/dev/null || echo "")
    if [ "`$state" = "EXISTED" ] && [ -f "`$bak" ]; then
      cp -p "`$bak" "`$dst"
      chown $PrefsOwner "`$dst"
      chmod 660 "`$dst"
    elif [ "`$state" = "ABSENT" ]; then
      rm -f "`$dst"
    fi
  done
  rm -rf '$BackupDirRemote'
fi
"@
        Invoke-AdbShellScript -ScriptBody $restoreScript | Out-Null
    }

    if (Test-Path $WorkTempDir) {
        Remove-Item $WorkTempDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    $postDump = Test-ActiveStickyNotification8888
    Write-Log ("  Post-cleanup checks: sticky8888Active={0}" -f $postDump.Active) "Gray"
}

# =====================================================================
# SUMMARY TABLE
# =====================================================================
Write-Log "`n=====================================================================" "Cyan"
Write-Log "  E2E T2.0C SUMMARY | $Serial | $PackageName" "Cyan"
Write-Log "=====================================================================" "Cyan"

$tableLines = ($Results | Format-Table -AutoSize | Out-String).TrimEnd() -split "`r?`n"
foreach ($line in $tableLines) {
    Write-Log $line "White"
}

$failedCount = @($Results | Where-Object { $_.Status -ne "PASS" }).Count
if ($failedCount -eq 0 -and $Results.Count -eq 3) {
    Write-Log "`nRESULT: E2E T2.0C PASSED (3/3)." "Green"
    exit 0
} else {
    Write-Log "`nRESULT: E2E T2.0C FAILED (failures=$failedCount, total=$($Results.Count))." "Red"
    exit 1
}
