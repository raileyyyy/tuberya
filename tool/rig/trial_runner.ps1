# Records rig trial events with PC timestamps into <run folder>\events.csv.
# It works like event_marker.ps1 (same keys, countdowns, event names and
# events.csv format, so analyze_run.py reads it unchanged) and adds what the
# TDOA tests need:
#   -Mode Valve  valve on/off run: closed baseline, open, settle, steady flow,
#                close, closed baseline (as event_marker.ps1), plus a beep
#                when each countdown reaches zero
#   -Mode Taps   quiet lead-in, then a beep every -TapEveryS seconds to tap on
#                at -Location, then a quiet tail (TDOA timing, wave speed,
#                near-sensor taps)
#   -Mode Quiet  one hands-off countdown (noise floor, flow noise)
#
# usage: powershell -ExecutionPolicy Bypass -File tool\rig\trial_runner.ps1 [-Mode Valve] [-RunDir <folder>]
#   valve run:  ... -Mode Valve -Condition V2 -Label L-V2_r1
#   TDOA leak:  ... -Mode Valve -Condition V2 -SteadyS 150 -Location near_A -Label L-nearA-V2_r1
#   taps:       ... -Mode Taps -Location midpoint -Label B3_mid
#   quiet:      ... -Mode Quiet -DurationS 150 -Label B1_quiet
#
# Start the capture first (serial_capture.ps1 for valve runs, or
# waveform_capture.py for TDOA runs). Without -RunDir the runner uses the
# newest run folder that is still recording (no capture_meta.txt yet). The
# time is taken when the key is pressed. A valve key pressed early is still
# recorded, with a warning. On quit it writes a run_notes.md stub if the
# folder has none.
param(
  [ValidateSet('Valve', 'Taps', 'Quiet')]
  [string]$Mode = 'Valve',
  [string]$RunDir,
  [string]$BaseDir = 'C:\Users\rhonn\OneDrive\Desktop\Aidan\Tuberya\Testing(CSV)',
  [string]$Label = '',
  [string]$Condition = '',
  [ValidateSet('none', 'midpoint', 'beyond_A', 'beyond_B', 'near_A', 'near_B', 'other')]
  [string]$Location = 'none',
  [int]$BaselineS = 60,
  [int]$SettleS = 10,
  [int]$SteadyS = 90,
  [int]$LeadS = 15,
  [int]$TapS = 120,
  [double]$TapEveryS = 1.0,
  [int]$TailS = 10,
  [int]$DurationS = 150,
  [switch]$NoBeep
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

function Beep([int]$freq, [int]$ms) {
  if ($NoBeep) { return }
  try { [Console]::Beep($freq, $ms) } catch {}
}

$keys = [ordered]@{}
if ($Mode -eq 'Valve') {
  $keys['o'] = @('valve_open_start', '', 'source valve starts opening')
  $keys['a'] = @('valve_open_end', '', 'handle at the target mark or end stop')
  $keys['c'] = @('valve_close_start', '', 'source valve starts closing')
  $keys['z'] = @('valve_close_end', '', 'source valve fully closed')
}
$keys['1'] = @('leak_obs_start', '1', 'observing: water escaping')
$keys['0'] = @('leak_obs_start', '0', 'observing: no water escaping')
$keys['e'] = @('leak_obs_end', '', 'observation ends')

Write-Host "Recording events to $file"
Write-Host "Mode: $Mode   Label: $Label   Condition: $Condition   Location: $Location"
if ($Mode -ne 'Valve') {
  $planned = if ($Mode -eq 'Taps') { $LeadS + $TapS + $TailS } else { $DurationS }
  Write-Host ("Captures to request: about {0} (waveform_capture.py --count)" -f [Math]::Ceiling(($planned + 30) / 5.0))
}
Write-Host "Keys:"
foreach ($k in $keys.Keys) { Write-Host "  $k  $($keys[$k][0]) $($keys[$k][1])  ($($keys[$k][2]))" }
if ($Mode -eq 'Taps') { Write-Host "  SPACE  start tapping (after the quiet lead-in)" }
Write-Host "  n  note (type text, Enter)"
Write-Host "  x  void the previous event (mistake)"
Write-Host "  q  quit"
$who = Read-Host "Observer name"
Write-Event (Get-Date) 'observer' '' $who
Write-Event (Get-Date) 'trial' $Mode ("label=$Label; condition=$Condition; location=$Location")

# The closed baseline counts from the recording start, which serial_capture.ps1
# writes to recording_start.txt once its pre-roll ends. A port-open burst can
# delay that by several seconds, so wait for the file rather than guessing.
# waveform_capture.py folders have no pre-roll: they start now.
$runStart = $null
$startFile = Join-Path $RunDir 'recording_start.txt'
$serialRun = (Test-Path (Join-Path $RunDir 'preroll_raw.txt')) -or (Test-Path (Join-Path $RunDir 'serial_raw.txt'))
if ($serialRun) {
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
}
if (-not $runStart -or $runStart -gt (Get-Date)) { $runStart = Get-Date }
Write-Host "  Recording started $($runStart.ToString('HH:mm:ss'))"

# Steps. Valve: open -> atpos -> close -> shut -> after -> done (as event_marker.ps1).
# Taps: lead -> ready -> tapping -> tail -> done. Quiet: quiet -> done.
$openAt = $null; $closeAt = $null; $doneAt = $null
$leadAt = $null; $tapEnd = $null; $tailAt = $null; $quietEnd = $null
$nextBeep = $null; $beeps = 0
switch ($Mode) {
  'Valve' {
    # 1 s margin: the analysis starts the baseline at the first read after recording_start.
    $openAt = $runStart.AddSeconds($BaselineS + 1)
    $step = 'open'
  }
  'Taps' {
    $leadAt = (Get-Date).AddSeconds($LeadS)
    Write-Event (Get-Date) 'quiet_start' '' 'lead-in'
    $step = 'lead'
  }
  'Quiet' {
    $quietEnd = (Get-Date).AddSeconds($DurationS)
    Write-Event (Get-Date) 'quiet_start' $Condition ''
    $step = 'quiet'
  }
}
$beepedFor = ''

function Show-Status {
  $now = Get-Date
  switch ($step) {
    'open'    { $t = $openAt;   $what = "valve CLOSED. Press o (start opening) at or after" }
    'atpos'   { $t = $null;     $what = "opening. Press a when the handle is on the mark" }
    'close'   { $t = $closeAt;  $what = "HOLD the valve. Press c (start closing) at or after" }
    'shut'    { $t = $null;     $what = "closing. Press z when fully closed" }
    'after'   { $t = $doneAt;   $what = "keep CLOSED. Press q at or after" }
    'lead'    { $t = $leadAt;   $what = "QUIET, hands off. Get ready at $Location; tapping from" }
    'ready'   { $t = $null;     $what = "Press SPACE, then tap at $Location on every beep" }
    'tapping' { $t = $tapEnd;   $what = "TAP at $Location on every beep ($beeps so far) until" }
    'tail'    { $t = $tailAt;   $what = "QUIET, hands off, until" }
    'quiet'   { $t = $quietEnd; $what = "QUIET, nobody touches the rig, until" }
    default   { $t = $null;     $what = "done. Press q" }
  }
  if ($t) {
    $left = [Math]::Ceiling(($t - $now).TotalSeconds)
    $wait = if ($left -gt 0) { "WAIT $left s" } else { 'NOW OK' }
    $msg = "{0}  {1} {2} ({3})" -f $now.ToString('HH:mm:ss'), $what, $t.ToString('HH:mm:ss'), $wait
    # One beep when a countdown reaches zero.
    if ($left -le 0 -and $script:beepedFor -ne $step) { $script:beepedFor = $step; Beep 880 250 }
  } else {
    $msg = "{0}  {1}" -f $now.ToString('HH:mm:ss'), $what
  }
  Write-Host ("`r{0,-78}" -f $msg) -NoNewline
}

# Timed transitions for Taps and Quiet (Valve steps move only on keys).
function Advance-Timers {
  $now = Get-Date
  switch ($script:step) {
    'lead' {
      if ($now -ge $leadAt) {
        Write-Event $now 'quiet_end' '' 'lead-in'
        $script:step = 'ready'
      }
    }
    'tapping' {
      if ($now -ge $script:tapEnd) {
        Write-Event $now 'tap_end' $Location "beeps=$($script:beeps) every ${TapEveryS}s"
        Write-Event $now 'quiet_start' '' 'tail'
        $script:tailAt = $now.AddSeconds($TailS)
        $script:step = 'tail'
      } elseif ($now -ge $script:nextBeep) {
        Beep 1200 60
        $script:beeps++
        $script:nextBeep = $script:nextBeep.AddSeconds($TapEveryS)
      }
    }
    'tail' {
      if ($now -ge $script:tailAt) {
        Write-Event $now 'quiet_end' '' 'tail'
        Beep 660 300
        $script:step = 'done'
      }
    }
    'quiet' {
      if ($now -ge $quietEnd) {
        Write-Event $now 'quiet_end' $Condition ''
        Beep 660 300
        $script:step = 'done'
      }
    }
  }
}

while ($true) {
  while (-not [Console]::KeyAvailable) {
    Advance-Timers
    Show-Status
    Start-Sleep -Milliseconds $(if ($step -eq 'tapping') { 20 } else { 250 })
  }
  $key = [Console]::ReadKey($true)
  $now = Get-Date
  $ch = [string]$key.KeyChar
  if ($ch -ceq 'q') {
    if ($step -ne 'done' -and $step -ne 'after') {
      Write-Event $now 'trial_aborted' $Mode 'quit before the trial finished; mark the run INVALID if this was not intended'
    }
    break
  }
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
  } elseif ($ch -eq ' ' -and $step -eq 'ready') {
    $tapEnd = $now.AddSeconds($TapS)
    $nextBeep = $now
    Write-Event $now 'tap_start' $Location ''
    $step = 'tapping'
  } elseif ($ch -ceq 'n') {
    Write-Host ''
    Write-Event $now 'note' '' (Read-Host '  note')
  } elseif ($ch -ceq 'x') {
    Write-Event $now 'void_previous' '' ''
    Write-Host '  Previous event voided. If it was a valve key, press the correct key again.'
  }
}
Write-Host ''

# A run_notes.md stub in the layout of the November runs, completed by hand.
# An existing file is never overwritten.
$notes = Join-Path $RunDir 'run_notes.md'
if (-not (Test-Path $notes)) {
  $md = @(
    "# $Mode $Label - $($runStart.ToString('yyyy-MM-dd HH:mm:ss'))",
    '',
    'Not calibration or final detection validation.',
    '',
    '| | |',
    '|---|---|',
    "| Setup | (N: non-leak pipe / L: leak pipe) |",
    "| Valve condition | $Condition |",
    "| Tap or leak location | $Location (leak position from A: to fill in) |",
    "| Observer at the event marker | $who |",
    "| Firmware | (from the serial log) |",
    "| **Status** | (conforming / accepted with deviations / INVALID) |",
    '',
    '## Deviations',
    '',
    '(none noted)',
    '')
  [System.IO.File]::WriteAllText($notes, ($md -join "`r`n"), $utf8)
  Write-Host "Wrote $notes (fill it in)"
}
Write-Host "Stopped. Events are in $file"
