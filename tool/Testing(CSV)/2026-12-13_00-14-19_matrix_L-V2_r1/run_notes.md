# Valve L-V2_r1 - 2026-12-13 00:14:25

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Kerby |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming |

## Deviations

- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 93.2 s after settling. Baselines 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 5.71 L/min (4.91-5.97), outlet ~4.5 L/min (about 21 % lower).
- V2 flow is about the same as V1 (00:06 run, inlet 5.68 L/min). Earlier on 12 Dec, V1 and V2 both gave ~7.7 L/min. The supply, not the source valve, may be limiting flow; to be checked with V3.
- TDOA: 27 captures printed "uploading", 0 "tdoaUpload OK". Separate firmware issue.
