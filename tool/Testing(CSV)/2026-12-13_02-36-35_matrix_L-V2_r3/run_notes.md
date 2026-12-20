# Valve L-V2_r3 - 2026-12-13 02:36:42

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Ganapin |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- Repeat 3, order V3 -> V1 -> V2 (this run last). Last run of the 9-run leak-pipe matrix.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 91.1 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 8.48 L/min (7.68-8.53), outlet ~6.5 L/min (about 23 % lower).
- V2 flow differs across repeats with the same mark: r1 5.71, r2 7.71, r3 8.48 L/min. Treat V2 with caution.
- TDOA: 0 "tdoaUpload OK". Separate firmware issue.
