# Valve L-V1_r1 - 2026-12-12 23:11:43

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Dan |
| Firmware | tuberya-final-wifisetup-2 |
| **Status** | conforming |

## Deviations

- Repeat of the invalid 23:01 L-V1_r1 run (moved to _invalid: outlet-side valve was closed). Here the outlet-side valve was fully open; only the source valve moved.
- Data integrity PASS (analysis.txt). Steady 91.1 s after settling. Baselines before and after: 0 pulses on both channels.
- Steady rates (nominal, uncalibrated): inlet median 7.71 L/min, outlet median 5.97 L/min.
- TDOA (not part of the matrix): 80 captures printed "uploading"; none reached Firebase. Firmware issue, separate from the flow data.
- SUPERSEDED: firmware changed to tuberya-final-wifisetup-3 (TDOA interval 15 s) on 13 Dec 2026 after crashes; the matrix restarted, so this wifisetup-2 run no longer counts.
