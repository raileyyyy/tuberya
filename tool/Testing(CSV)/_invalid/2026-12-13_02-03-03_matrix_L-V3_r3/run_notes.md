# Valve L-V3_r3 - 2026-12-13 02:03:06

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | John |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | INVALID (board crashed and rebooted in the after-baseline) |

## Deviations

- Crash at 02:09:32 (Guru Meditation, LoadProhibited), 14 s before the recording ended and 3 min after the valve was fully closed. Uptime at the crash: 2402 s (~40 min), with no TDOA upload completing since boot; the first 12 Dec boot also crashed after ~38 min in the same state.
- Valve cycle complete and in order before the crash. Steady 91.9 s: inlet ~7.2 L/min, then ~8.6 L/min from 02:05:38 with the valve unchanged (supply change); outlet 22-23 % below inlet throughout.
