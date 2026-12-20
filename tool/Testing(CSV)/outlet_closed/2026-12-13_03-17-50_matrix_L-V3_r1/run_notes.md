# Valve L-V3_r1 - 2026-12-13 03:17:54

OUTLET-SIDE VALVE CLOSED. Extra test requested by the team, not part of the 9-run valve matrix. Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe, outlet-side valve CLOSED for the whole run |
| Valve condition | V3 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Gelaga |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming (for the outlet-closed series) |

## Deviations

- Outlet-closed series: V1 -> V2 -> V3, one run each. Last run of the series.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 91.0 s after settling. Baselines 0 pulses on both channels.
- Steady (nominal, uncalibrated): inlet median 6.24 L/min (5.73-6.32), outlet 0 pulses. Pressure 5.0-7.1 psi.
- analysis.txt reports "both counts increase during steady flow: NO" because the outlet is closed; expected for this test.
