# Valve L-V3_r2 - 2026-12-13 01:27:42

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Railey |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | INVALID (board crashed and rebooted 4 times) |

## Deviations

- Crash loop: Guru Meditation (LoadProhibited) at 01:28:24, 01:28:44, 01:29:05 and 01:29:25, same backtrace as the 12 Dec crashes (uploadAutoRecording -> Database.set on aClientTdoa). After each restart the first TDOA upload succeeded ("tdoaUpload OK") and the board crashed about 15-20 s later, at the next TDOA upload. After the 01:29:26 restart the TDOA uploads stopped completing and the board stayed up.
- Valve events were complete and in order (open 01:28:44-01:28:53, close 01:30:37-01:30:44); the flow data is broken up by the restarts.
