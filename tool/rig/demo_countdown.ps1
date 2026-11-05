# Countdown for the leak-alert demo: tells the valve operator when to open
# and close the valve, and when the app should show the alert.
#
# usage: powershell -ExecutionPolicy Bypass -File tool\rig\demo_countdown.ps1
#        [-ClosedS 70] [-OpenS 150] [-ConfirmS 30] [-Condition V2]
#
# It only prints times; it does not touch the board, the app or Firebase.
param(
  [int]$ClosedS = 70,
  [int]$OpenS = 150,
  [int]$ConfirmS = 30,
  [string]$Condition = 'V2'
)
$start = Get-Date
$openAt = $start.AddSeconds($ClosedS)
$alertBy = $openAt.AddSeconds($ConfirmS + 10)
$closeAt = $openAt.AddSeconds($OpenS)
$Host.UI.RawUI.WindowTitle = 'Tuberya leak demo'

function Show($color, $title, $lines) {
  Clear-Host
  Write-Host ''
  Write-Host "  TUBERYA LEAK DEMO  ($Condition, leak pipe)" -ForegroundColor Cyan
  Write-Host ''
  Write-Host "  $title" -ForegroundColor $color
  Write-Host ''
  foreach ($l in $lines) { Write-Host "  $l" }
  Write-Host ''
  Write-Host ("  Open valve at   {0:HH:mm:ss}" -f $openAt)
  Write-Host ("  Alert expected  {0:HH:mm:ss} (about {1} s after opening)" -f $alertBy, ($ConfirmS + 10))
  Write-Host ("  Close valve at  {0:HH:mm:ss}" -f $closeAt)
}

while ($true) {
  $now = Get-Date
  if ($now -lt $openAt) {
    $left = [int][math]::Ceiling(($openAt - $now).TotalSeconds)
    Show Yellow "VALVE CLOSED - open it in $left s" @(
      'Keep the app in the foreground on the Dashboard.',
      'Resolve any open incident now (admin).')
  } elseif ($now -lt $alertBy) {
    $since = [int]($now - $openAt).TotalSeconds
    Show Green "OPEN THE VALVE TO $Condition NOW  (open for $since s)" @(
      'Watch both apps: Checking unusual reading, then Suspected Leak.')
  } elseif ($now -lt $closeAt) {
    $left = [int][math]::Ceiling(($closeAt - $now).TotalSeconds)
    Show Green "VALVE OPEN - Suspected Leak should be showing  (close in $left s)" @(
      'Show: Why this condition?  and  Admin > Analysis > Leak localization.')
  } else {
    Show Cyan "CLOSE THE VALVE NOW - demo finished" @(
      'The incident stays open until an admin resolves it.')
    break
  }
  Start-Sleep -Milliseconds 500
}
Write-Host ''
Read-Host '  Press Enter to close this window'
