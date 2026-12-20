# Valve L-V2_r2 - 2026-12-13 01:16:01

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Cymon |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat 2, order V2 -> V3 -> V1. Marks unchanged from repeat 1.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 92.2 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 7.71 L/min (7.57-7.76), outlet ~5.95 L/min (about 23 % lower).
- Same V2 mark gave 5.71 L/min in r1 (00:14). The supply upstream changed between runs.
- TDOA: 27 captures printed "uploading", 0 "tdoaUpload OK". Separate firmware issue.
