# Valve L-V3_r3 - 2026-12-13 02:14:47

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | John |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat of the invalid 02:03 L-V3_r3 run (crash in the after-baseline). Repeat 3 order: V3 -> V1 -> V2.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 97.5 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 8.43 L/min, outlet ~6.5 L/min (about 23 % lower). Brief dip to 7.1-7.6 L/min at 02:16:44-02:16:54 with the valve unchanged (supply).
- TDOA: 0 "tdoaUpload OK". Separate firmware issue.
