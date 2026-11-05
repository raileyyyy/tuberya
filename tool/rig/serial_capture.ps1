# Serial capture for Tuberya rig test runs. Does not reset the board.
#
# Creates <BaseDir>\<yyyy-MM-dd_HH-mm-ss>_<TestName>\ and writes:
#   preroll_raw.txt         bytes received while the port settles after opening
#   preroll_chunks.csv      PC time and byte count of every pre-roll read
#   serial_raw.txt          every byte of the recording exactly as received
#   serial_lines.log        "<PC time> | <line>" for each complete line
#   serial_chunks.csv       PC time and byte count of every read, to check delays
#   capture_meta.txt        port settings, start/end times, how the capture ended
#
# Re-opening the port has delivered bursts of repeated old fragments in the
# first second or so (31 Oct, 1 Nov). The pre-roll keeps reading until no read
# has exceeded $BurstBytes for $QuietS seconds, then continues to the next line
# end; the recording starts at that line boundary. The pre-roll is preserved,
# not discarded. Bytes are read straight from the port into files and lines
# are split on byte 0x0A. A file named STOP in the run folder ends the capture.
param(
  [Parameter(Mandatory)] [string]$BaseDir,
  [Parameter(Mandatory)] [string]$TestName,
  [Parameter(Mandatory)] [int]$DurationS,
  [string]$Port = 'COM5',
  [int]$BurstBytes = 256,
  [double]$QuietS = 3,
  [double]$MaxPrerollS = 30
)
$ErrorActionPreference = 'Stop'
$start = Get-Date
$runDir = Join-Path $BaseDir ($start.ToString('yyyy-MM-dd_HH-mm-ss') + '_' + $TestName)
if (Test-Path $runDir) { throw "Run folder already exists: $runDir" }
New-Item -ItemType Directory -Path $runDir | Out-Null

$sp = New-Object System.IO.Ports.SerialPort $Port, 115200
$sp.DtrEnable = $false; $sp.RtsEnable = $false
$sp.ReadBufferSize = 65536
$sp.Open()
$sp.DiscardInBuffer()  # bytes queued before this run are not part of it
$opened = Get-Date

$utf8 = New-Object System.Text.UTF8Encoding $false
$preRaw = [System.IO.File]::Open((Join-Path $runDir 'preroll_raw.txt'), 'CreateNew')
$preChunks = New-Object System.IO.StreamWriter((Join-Path $runDir 'preroll_chunks.csv'), $false, $utf8)
$preChunks.AutoFlush = $true
$preChunks.WriteLine('pc_time,bytes')
$raw = $null; $lines = $null; $chunks = $null
$buf = New-Object byte[] 4096
$line = New-Object System.IO.MemoryStream
$stopFile = Join-Path $runDir 'STOP'
$ended = 'duration reached'
$preBytes = 0; $preMax = 0; $recStart = $null

try {
  # --- pre-roll: wait for bursts to stop, then for a line end ------------
  $lastBurst = $opened
  $quiet = $false
  $lastByte = 10
  while ($true) {
    if (Test-Path $stopFile) { throw 'STOP file during pre-roll' }
    $now = Get-Date
    if (($now - $opened).TotalSeconds -gt $MaxPrerollS) {
      throw "port did not settle within $MaxPrerollS s (bursts continued)"
    }
    if (-not $quiet -and ($now - $lastBurst).TotalSeconds -ge $QuietS) {
      $quiet = $true
      if ($lastByte -eq 10) { break }
    }
    $n = $sp.BytesToRead
    if ($n -le 0) { Start-Sleep -Milliseconds 20; continue }
    $n = $sp.Read($buf, 0, [Math]::Min($n, $buf.Length))
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
    if ($n -gt $BurstBytes) { $lastBurst = Get-Date; $quiet = $false }
    $take = $n; $rest = 0
    if ($quiet) {
      # Settled: keep only up to the first line end; the rest is recorded.
      $nl = [Array]::IndexOf($buf, [byte]10, 0, $n)
      if ($nl -ge 0) { $take = $nl + 1; $rest = $n - $take }
    }
    $preRaw.Write($buf, 0, $take); $preRaw.Flush()
    $preChunks.WriteLine("$stamp,$take")
    $preBytes += $take; $preMax = [Math]::Max($preMax, $n)
    $lastByte = $buf[$take - 1]
    if ($quiet -and $lastByte -eq 10) {
      [Array]::Copy($buf, $take, $buf, 0, $rest)
      $pending = $rest
      break
    }
  }
  if (-not $pending) { $pending = 0 }
  $preRaw.Close(); $preChunks.Close()

  # --- recording ---------------------------------------------------------
  $raw = [System.IO.File]::Open((Join-Path $runDir 'serial_raw.txt'), 'CreateNew')
  $lines = New-Object System.IO.StreamWriter((Join-Path $runDir 'serial_lines.log'), $false, $utf8)
  $chunks = New-Object System.IO.StreamWriter((Join-Path $runDir 'serial_chunks.csv'), $false, $utf8)
  $lines.AutoFlush = $true; $chunks.AutoFlush = $true
  $chunks.WriteLine('pc_time,bytes')
  $recStart = Get-Date
  # event_marker.ps1 counts the closed baseline from this time.
  [System.IO.File]::WriteAllText((Join-Path $runDir 'recording_start.txt'),
    $recStart.ToString('yyyy-MM-dd HH:mm:ss.fff'), $utf8)
  Write-Output "RECORDING $($recStart.ToString('yyyy-MM-dd HH:mm:ss')) $runDir"

  while (((Get-Date) - $recStart).TotalSeconds -lt $DurationS) {
    if (Test-Path $stopFile) { $ended = 'STOP file'; break }
    if ($pending -gt 0) {
      $n = $pending; $pending = 0
    } else {
      $n = $sp.BytesToRead
      if ($n -le 0) { Start-Sleep -Milliseconds 20; continue }
      $n = $sp.Read($buf, 0, [Math]::Min($n, $buf.Length))
    }
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
    $raw.Write($buf, 0, $n); $raw.Flush()
    $chunks.WriteLine("$now,$n")
    for ($k = 0; $k -lt $n; $k++) {
      if ($buf[$k] -eq 10) {
        $text = $utf8.GetString($line.ToArray()).TrimEnd("`r")
        $lines.WriteLine("$now | $text")
        $line.SetLength(0)
      } else {
        $line.WriteByte($buf[$k])
      }
    }
  }
} catch {
  $ended = "error: $($_.Exception.Message)"
} finally {
  $sp.Close()
  if ($lines -and $line.Length -gt 0) {
    $lines.WriteLine((Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff') + ' | ' +
      $utf8.GetString($line.ToArray()) + '  [incomplete line at capture end]')
  }
  foreach ($w in @($preRaw, $preChunks, $raw, $lines, $chunks)) { if ($w) { $w.Close() } }
  $end = Get-Date
  @(
    "test_name: $TestName"
    "port: $Port 115200 8N1, DTR/RTS off (no reset), input buffer discarded at open"
    "capture_start: $($start.ToString('yyyy-MM-dd HH:mm:ss.fff'))"
    "port_opened: $($opened.ToString('yyyy-MM-dd HH:mm:ss.fff'))"
    "preroll: $preBytes bytes, largest read $preMax bytes; ends after $QuietS s with no read over $BurstBytes bytes, at a line end"
    "recording_start: $(if ($recStart) { $recStart.ToString('yyyy-MM-dd HH:mm:ss.fff') } else { 'not reached' })"
    "capture_end: $($end.ToString('yyyy-MM-dd HH:mm:ss.fff'))"
    "planned_duration_s: $DurationS (from recording_start)"
    "ended_by: $ended"
    "pc_utc_offset: $([System.TimeZoneInfo]::Local.GetUtcOffset($start))"
  ) | Set-Content -Encoding utf8 (Join-Path $runDir 'capture_meta.txt')
  Write-Output "DONE ($ended): $runDir"
}
