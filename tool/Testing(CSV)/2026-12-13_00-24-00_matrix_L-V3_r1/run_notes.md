# Valve L-V3_r1 - 2026-12-13 00:24:05

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Rex |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | accepted with deviations (serial-only integrity failure; complete Firebase copy) |

## Deviations

- No reboot. Serial: 7 lines arrived as unreadable bytes; 3 of 80 database frames have no serial copy. All 80 frames are in the database, every serial frame matches, pulse counts agree.
- Steady 95.3 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet ~8.0-8.1 L/min, outlet ~6.2-6.3 L/min until 00:26:32; from 00:26:37 inlet ~7.1, outlet ~5.5 with the valve unchanged (supply change). Outlet about 22-23 % below inlet throughout.
- V3 gave more flow than V1 (5.68) and V2 (5.71) from the same session.
- TDOA: 24 captures printed "uploading", 0 "tdoaUpload OK". Separate firmware issue.
