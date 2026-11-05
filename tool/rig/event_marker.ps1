# Records valve movements and leak observations with PC timestamps into
# <run folder>\events.csv while serial_capture.ps1 is recording.
#
# usage: powershell -ExecutionPolicy Bypass -File tool\rig\event_marker.ps1 [-RunDir <folder>]
# Without -RunDir it uses the newest run folder that is still recording
# (no capture_meta.txt yet). The time is taken when the key is pressed.
# A status line counts down to the next allowed valve step; pressing a valve
# key early is still recorded, with a warning.
param(
  [string]$RunDir,
  [string]$BaseDir = 'C:\Users\rhonn\OneDrive\Desktop\Aidan\Tuberya\Testing(CSV)',
  [int]$BaselineS = 60,
  [int]$SettleS = 10,
  [int]$SteadyS = 90
)
$ErrorActionPreference = 'Stop'
if (-not $RunDir) {
  $RunDir = Get-ChildItem -Directory $BaseDir |
    Where-Object { -not (Test-Path (Join-Path $_.FullName 'capture_meta.txt')) } |
    Sort-Object Name | Select-Object -Last 1 -ExpandProperty FullName
  if (-not $RunDir) { throw "No run folder is recording in $BaseDir" }
}
$file = Join-Path $RunDir 'events.csv'
$utf8 = New-Object System.Text.UTF8Encoding $false
if (-not (Test-Path $file)) {
  [System.IO.File]::WriteAllText($file, "pc_time,event,value,note`r`n", $utf8)
}

function Write-Event($time, $event, $value, $note) {
  $q = '"' + ($note -replace '"', '""') + '"'
  $line = "$($time.ToString('yyyy-MM-dd HH:mm:ss.fff')),$event,$value,$q`r`n"
  [System.IO.File]::AppendAllText($file, $line, $utf8)
  Write-Host ("`r{0,-78}" -f '')
  Write-Host ("  {0}  {1} {2} {3}" -f $time.ToString('HH:mm:ss.fff'), $event, $value, $note)
}

$keys = [ordered]@{
  'o' = @('valve_open_start', '', 'source valve starts opening')
  'a' = @('valve_open_end', '', 'handle at the target mark or end stop')
  'c' = @('valve_close_start', '', 'source valve starts closing')
  'z' = @('valve_close_end', '', 'source valve fully closed')
  '1' = @('leak_obs_start', '1', 'observing: water escaping')
  '0' = @('leak_obs_start', '0', 'observing: no water escaping')
  'e' = @('leak_obs_end', '', 'observation ends')
}
Write-Host "Recording events to $file"
Write-Host "Keys:"
foreach ($k in $keys.Keys) { Write-Host "  $k  $($keys[$k][0]) $($keys[$k][1])  ($($keys[$k][2]))" }
Write-Host "  n  note (type text, Enter)"
Write-Host "  x  void the previous event (mistake)"
Write-Host "  q  quit"
$who = Read-Host "Observer name"
Write-Event (Get-Date) 'observer' '' $who

# The closed baseline counts from the recording start, which serial_capture.ps1
# writes to recording_start.txt once its pre-roll ends. A port-open burst can
# delay that by several seconds, so wait for the file rather than guessing.
$runStart = $null
$startFile = Join-Path $RunDir 'recording_start.txt'
$waitUntil = (Get-Date).AddSeconds(60)
while (-not (Test-Path $startFile) -and (Get-Date) -lt $waitUntil) {
  Write-Host -NoNewline "`r  Waiting for the recording to start (pre-roll)... keep the valve CLOSED   "
  Start-Sleep -Milliseconds 250
}
Write-Host ""
try {
  $runStart = [datetime]::ParseExact((Get-Content $startFile -Raw).Trim(),
    'yyyy-MM-dd HH:mm:ss.fff', $null)
} catch {}
if (-not $runStart) {
  # Older captures do not write the file; fall back to the folder time + 5 s.
  try {
    $runStart = [datetime]::ParseExact((Split-Path $RunDir -Leaf).Substring(0, 19),
      'yyyy-MM-dd_HH-mm-ss', $null).AddSeconds(5)
  } catch {}
  Write-Host "  WARNING: recording_start.txt not found; baseline counted from an estimate"
}
if (-not $runStart -or $runStart -gt (Get-Date)) { $runStart = Get-Date }
Write-Host "  Recording started $($runStart.ToString('HH:mm:ss'))"
# 1 s margin: the analysis starts the baseline at the first read after recording_start.
$openAt = $runStart.AddSeconds($BaselineS + 1)
$closeAt = $null; $doneAt = $null
$step = 'open'

function Show-Status {
  $now = Get-Date
  switch ($step) {
    'open'  { $t = $openAt;  $what = "valve CLOSED. Press o (start opening) at or after" }
    'atpos' { $t = $null;    $what = "opening. Press a when the handle is on the mark" }
    'close' { $t = $closeAt; $what = "HOLD the valve. Press c (start closing) at or after" }
    'shut'  { $t = $null;    $what = "closing. Press z when fully closed" }
    'after' { $t = $doneAt;  $what = "keep CLOSED. Press q at or after" }
    default { $t = $null;    $what = "done. Press q" }
  }
  if ($t) {
    $left = [Math]::Ceiling(($t - $now).TotalSeconds)
    $wait = if ($left -gt 0) { "WAIT $left s" } else { 'NOW OK' }
    $msg = "{0}  {1} {2} ({3})" -f $now.ToString('HH:mm:ss'), $what, $t.ToString('HH:mm:ss'), $wait
  } else {
    $msg = "{0}  {1}" -f $now.ToString('HH:mm:ss'), $what
  }
  Write-Host ("`r{0,-78}" -f $msg) -NoNewline
}

while ($true) {
  while (-not [Console]::KeyAvailable) { Show-Status; Start-Sleep -Milliseconds 250 }
  $key = [Console]::ReadKey($true)
  $now = Get-Date
  $ch = [string]$key.KeyChar
  if ($ch -ceq 'q') { break }
  if ($keys.Contains($ch)) {
    $spec = $keys[$ch]
    Write-Event $now $spec[0] $spec[1] ''
    switch ($ch) {
      'o' {
        if ($now -lt $openAt) { Write-Host "  WARNING: opened before $($openAt.ToString('HH:mm:ss')); baseline shorter than $BaselineS s" }
        $step = 'atpos'
      }
      'a' {
        $closeAt = $now.AddSeconds($SettleS + $SteadyS)
        Write-Host "  Hold until $($closeAt.ToString('HH:mm:ss')) ($SettleS s settling + $SteadyS s steady)"
        $step = 'close'
      }
      'c' {
        if ($closeAt -and $now -lt $closeAt) { Write-Host "  WARNING: closing before $($closeAt.ToString('HH:mm:ss')); steady shorter than $SteadyS s" }
        $step = 'shut'
      }
      'z' {
        $doneAt = $now.AddSeconds($SettleS + $BaselineS)
        Write-Host "  Keep closed until $($doneAt.ToString('HH:mm:ss')) ($SettleS s settling + $BaselineS s baseline)"
        $step = 'after'
      }
    }
  } elseif ($ch -ceq 'n') {
    Write-Host ''
    Write-Event $now 'note' '' (Read-Host '  note')
  } elseif ($ch -ceq 'x') {
    Write-Event $now 'void_previous' '' ''
    Write-Host '  Previous event voided. If it was a valve key, press the correct key again.'
  }
}
Write-Host ''
Write-Host "Stopped. Events are in $file"
