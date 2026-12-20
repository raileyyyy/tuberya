# Valve L-V1_r3 - 2026-12-13 02:26:00

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Gelaga |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat 3, order V3 -> V1 -> V2. Same V1 mark as repeats 1 and 2.
- All data-integrity checks PASS; no reboot during the recording; 80/80 frames in serial and database. Steady 139.6 s after settling (valve held open longer than the 100 s minimum). Baselines 0 pulses on both channels.
- The board had restarted at about 02:22, between runs (uptime 631 s at the end of this recording); not part of this run.
- Steady rates (nominal, uncalibrated): inlet median 6.21 L/min (5.87-6.32), outlet ~4.9 L/min (about 21 % lower).
- TDOA: 0 "tdoaUpload OK". Separate firmware issue.
