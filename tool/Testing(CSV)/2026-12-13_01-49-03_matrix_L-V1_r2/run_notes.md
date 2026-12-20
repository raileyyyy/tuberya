# Valve L-V1_r2 - 2026-12-13 01:49:06

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | John |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat 2, order V2 -> V3 -> V1 (this run last). Same V1 mark as repeat 1.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 91.5 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet ~5.7-5.9 L/min, outlet ~4.5 until 01:51:53; from 01:51:58 inlet ~4.9, outlet ~4.0 with the valve unchanged (supply change). Outlet 19-23 % below inlet.
- TDOA: 26 captures printed "uploading", 0 "tdoaUpload OK". Separate firmware issue.
