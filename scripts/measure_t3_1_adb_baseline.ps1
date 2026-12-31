<#
.SYNOPSIS
  Collects quantitative Android + Flutter --profile idle-Home performance baseline:
    1) Flutter VM Service Frame Timeline (Total frames in 15s, Janky >16.67ms %, p50/p90/p95/p99 ms)
    2) adb shell dumpsys gfxinfo <pkg> reset -> 15s -> dumpsys gfxinfo <pkg>
    3) adb shell top -n 3 -b -d 2 | grep <pkg>
    4) adb shell dumpsys meminfo <pkg>

.PARAMETER Serial
  Target ADB serial (default: "emulator-5554").

.PARAMETER PackageName
  Target package (default: "com.shadyatef.hafiz_alahd", profile build).

.PARAMETER IdleSeconds
  Idle measurement window in seconds (default: 15).
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Serial = "emulator-5554",

    [Parameter(Mandatory = $false)]
    [string]$PackageName = "com.shadyatef.hafiz_alahd",

    [Parameter(Mandatory = $false)]
    [int]$IdleSeconds = 15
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
$LogFile = Join-Path $LogDir "${Timestamp}_t3_1_adb_baseline.txt"
$ProbeDartFile = Join-Path ([System.IO.Path]::GetTempPath()) "t3_1_vm_timeline_${Timestamp}.dart"
$LocalVmPort = 40998

function Write-Log {
    param([string]$Msg, [string]$Color = "White")
    Write-Host $Msg -ForegroundColor $Color
    [System.IO.File]::AppendAllText($LogFile, "$Msg`r`n", [System.Text.Encoding]::UTF8)
}

Write-Log "=====================================================================" "Cyan"
Write-Log "  T3.1 LIVE ADB BASELINE MEASUREMENT | $Timestamp" "Cyan"
Write-Log "  Serial      : $Serial" "Cyan"
Write-Log "  Package     : $PackageName" "Cyan"
Write-Log "  IdleWindow  : ${IdleSeconds}s" "Cyan"
Write-Log "  Log File    : $LogFile" "Cyan"
Write-Log "=====================================================================" "Cyan"

$vmDartScript = @'
import 'dart:async';
import 'dart:convert';
import 'dart:io';

double percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0.0;
  final idx = ((p / 100.0) * (sorted.length - 1)).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

void main(List<String> args) async {
  final wsUrl = args[0];
  final idleSeconds = int.parse(args[1]);
  final ws = await WebSocket.connect(wsUrl);
  final pending = <int, Completer<Map<String, dynamic>>>{};
  int nextId = 1;

  ws.listen((raw) {
    final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
    final id = decoded['id'];
    if (id is int && pending.containsKey(id)) {
      pending.remove(id)!.complete(decoded);
    }
  });

  Future<Map<String, dynamic>> rpc(String method, [Map<String, dynamic>? params]) async {
    final id = nextId++;
    final c = Completer<Map<String, dynamic>>();
    pending[id] = c;
    ws.add(jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params ?? <String, dynamic>{},
    }));
    final resp = await c.future.timeout(const Duration(seconds: 10));
    return (resp['result'] as Map<String, dynamic>?) ?? resp;
  }

  await rpc('setVMTimelineFlags', {'recordedStreams': ['Dart', 'Embedder', 'GC']});
  await rpc('clearVMTimeline');
  await Future.delayed(Duration(seconds: idleSeconds));
  final tl = await rpc('getVMTimeline');
  final events = (tl['traceEvents'] as List?)?.cast<Map<String, dynamic>>() ?? [];

  final catNameCounts = <String, int>{};
  final uiStack = <int, List<int>>{};
  final rasterStack = <int, List<int>>{};
  final asyncFrames = <String, int>{};
  final uiDurationsMs = <double>[];
  final rasterDoDrawMs = <double>[];
  final gpuDrawMs = <double>[];
  final gpuStack = <int, List<int>>{};
  final frameDurationsMs = <double>[];

  for (final e in events) {
    final cat = (e['cat'] ?? '').toString();
    final name = (e['name'] ?? '').toString();
    final ph = (e['ph'] ?? '').toString();
    final key = '$cat|$name|$ph';
    catNameCounts[key] = (catNameCounts[key] ?? 0) + 1;

    final ts = (e['ts'] as num?)?.toInt();
    final dur = (e['dur'] as num?)?.toInt();
    final tid = (e['tid'] as num?)?.toInt() ?? 0;

    if (name == 'Frame') {
      final fid = (e['id'] ?? '').toString();
      if (ph == 'b' || ph == 's') {
        if (ts != null) asyncFrames[fid] = ts;
      } else if (ph == 'e' || ph == 'f') {
        final start = asyncFrames.remove(fid);
        if (start != null && ts != null && ts >= start) {
          frameDurationsMs.add((ts - start) / 1000.0);
        }
      } else if (ph == 'X' && dur != null) {
        frameDurationsMs.add(dur / 1000.0);
      }
    }

    if (name == 'Animator::BeginFrame' || name == 'VSYNC' || name == 'PipelineProduce') {
      if (ph == 'X' && dur != null) {
        uiDurationsMs.add(dur / 1000.0);
      } else if (ph == 'B' && ts != null) {
        uiStack.putIfAbsent(tid, () => []).add(ts);
      } else if (ph == 'E' && ts != null) {
        final list = uiStack[tid];
        if (list != null && list.isNotEmpty) {
          final start = list.removeLast();
          if (ts >= start) uiDurationsMs.add((ts - start) / 1000.0);
        }
      }
    }

    if (name == 'Rasterizer::DoDraw') {
      if (ph == 'X' && dur != null) {
        rasterDoDrawMs.add(dur / 1000.0);
      } else if (ph == 'B' && ts != null) {
        rasterStack.putIfAbsent(tid, () => []).add(ts);
      } else if (ph == 'E' && ts != null) {
        final list = rasterStack[tid];
        if (list != null && list.isNotEmpty) {
          final start = list.removeLast();
          if (ts >= start) rasterDoDrawMs.add((ts - start) / 1000.0);
        }
      }
    }

    if (name == 'GPURasterizer::Draw') {
      if (ph == 'X' && dur != null) {
        gpuDrawMs.add(dur / 1000.0);
      } else if (ph == 'B' && ts != null) {
        gpuStack.putIfAbsent(tid, () => []).add(ts);
      } else if (ph == 'E' && ts != null) {
        final list = gpuStack[tid];
        if (list != null && list.isNotEmpty) {
          final start = list.removeLast();
          if (ts >= start) gpuDrawMs.add((ts - start) / 1000.0);
        }
      }
    }
  }

  void printStats(String label, List<double> values) {
    values.sort();
    if (values.isEmpty) {
      print('STAT|$label|count=0');
      return;
    }
    final jank = values.where((v) => v > 16.67).length;
    final jankPct = (jank * 100.0) / values.length;
    final avg = values.reduce((a, b) => a + b) / values.length;
    print(
      'STAT|$label|count=${values.length}|jank=$jank (${jankPct.toStringAsFixed(2)}%)|'
      'avg=${avg.toStringAsFixed(2)}ms|'
      'p50=${percentile(values, 50).toStringAsFixed(2)}ms|'
      'p90=${percentile(values, 90).toStringAsFixed(2)}ms|'
      'p95=${percentile(values, 95).toStringAsFixed(2)}ms|'
      'p99=${percentile(values, 99).toStringAsFixed(2)}ms|'
      'max=${values.last.toStringAsFixed(2)}ms',
    );
  }

  print('TOTAL_EVENTS=${events.length}');
  printStats('FrameTotal', frameDurationsMs);
  printStats('UI_BeginFrame', uiDurationsMs);
  printStats('Rasterizer_DoDraw', rasterDoDrawMs);
  printStats('GPURasterizer_Draw', gpuDrawMs);

  final topEvents = catNameCounts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final e in topEvents.take(20)) {
    print('EVENT|${e.key}|${e.value}');
  }

  await ws.close();
}
'@

try {
    & adb -s $Serial shell "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; svc power stayon usb; am force-stop $PackageName" | Out-Null
    & adb -s $Serial logcat -c | Out-Null
    & adb -s $Serial shell "am start -n $PackageName/com.shadyatef.hafiz_alahd.MainActivity" | Out-Null

    Start-Sleep -Seconds 14

    $vmLogOut = & adb -s $Serial logcat -d -s flutter 2>&1 | ForEach-Object { $_.ToString() }
    $vmMatchLine = ($vmLogOut | Select-String -Pattern "http://127\.0\.0\.1:(\d+)/([^/]+)/" | Select-Object -First 1)
    $vmWsUrl = $null
    if ($vmMatchLine -and $vmMatchLine.Line -match 'http://127\.0\.0\.1:(\d+)/([^/]+)/') {
        $devicePort = $matches[1]
        $token = $matches[2]
        & adb -s $Serial forward "tcp:$LocalVmPort" "tcp:$devicePort" | Out-Null
        $vmWsUrl = "ws://127.0.0.1:$LocalVmPort/$token/ws"
        Write-Log "VM Service forwarded: $vmWsUrl" "Gray"
    } else {
        Write-Log "WARNING: VM Service URL not found in logcat (non-profile or delayed)." "Yellow"
    }

    # Reset Android gfxinfo right as the 15s idle window begins
    & adb -s $Serial shell "dumpsys gfxinfo $PackageName reset" | Out-Null

    if ($vmWsUrl) {
        [System.IO.File]::WriteAllText($ProbeDartFile, $vmDartScript, [System.Text.UTF8Encoding]::new($false))
        $vmStatsOut = & dart run $ProbeDartFile $vmWsUrl "$IdleSeconds" 2>&1 | ForEach-Object { $_.ToString() }
        Write-Log "`n--- FLUTTER VM SERVICE TIMELINE (${IdleSeconds}s IDLE HOME) ---" "Yellow"
        foreach ($l in $vmStatsOut) { Write-Log $l "White" }
    } else {
        Start-Sleep -Seconds $IdleSeconds
    }

    $gfxOut = & adb -s $Serial shell "dumpsys gfxinfo $PackageName" 2>&1 | ForEach-Object { $_.ToString() }
    $topOut = & adb -s $Serial shell "top -n 3 -b -d 2 | grep -E 'PID|hafiz'" 2>&1 | ForEach-Object { $_.ToString() }
    $memOut = & adb -s $Serial shell "dumpsys meminfo $PackageName" 2>&1 | ForEach-Object { $_.ToString() }

    Write-Log "`n--- ADB DUMPSYS GFXINFO ($PackageName) ---" "Yellow"
    $gfxSummary = $gfxOut | Select-String -Pattern "Total frames|Janky frames|percentile|Number |HISTOGRAM|Pipeline=" | ForEach-Object { $_.Line }
    foreach ($l in $gfxSummary) { Write-Log $l "White" }

    Write-Log "`n--- ADB TOP -n 3 -b (IDLE HOME CPU %) ---" "Yellow"
    foreach ($l in $topOut) { Write-Log $l "White" }

    Write-Log "`n--- ADB DUMPSYS MEMINFO (PSS MEMORY) ---" "Yellow"
    $memSummary = $memOut | Select-String -Pattern "Native Heap|Dalvik Heap|Graphics:|TOTAL PSS:|TOTAL RSS:|Views:|ViewRootImpl:" | ForEach-Object { $_.Line }
    foreach ($l in $memSummary) { Write-Log $l "White" }

    [string[]]$rawLines = @("`n=== RAW GFXINFO ===") + @($gfxOut) + @("`n=== RAW MEMINFO ===") + @($memOut)
    [System.IO.File]::AppendAllLines($LogFile, $rawLines, [System.Text.Encoding]::UTF8)
}
finally {
    & adb -s $Serial forward --remove "tcp:$LocalVmPort" 2>$null | Out-Null
    & adb -s $Serial shell "am force-stop $PackageName" 2>$null | Out-Null
    if (Test-Path $ProbeDartFile) {
        Remove-Item $ProbeDartFile -Force -ErrorAction SilentlyContinue
    }
}
