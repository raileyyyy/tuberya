# Valve L-V3_r2 - 2026-12-13 01:36:26

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Railey |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat of the invalid 01:27 L-V3_r2 run (crash loop). Repeat 2 order: V2 -> V3 -> V1.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 92.5 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 8.40 L/min (8.03-8.51), outlet ~6.5 L/min (about 23 % lower).
- TDOA: 27 captures printed "uploading", 0 "tdoaUpload OK". Separate firmware issue.
