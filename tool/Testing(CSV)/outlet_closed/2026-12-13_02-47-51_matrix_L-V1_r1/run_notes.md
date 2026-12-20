# Valve L-V1_r1 - 2026-12-13 02:47:57

OUTLET-SIDE VALVE CLOSED. Extra test requested by the team, not part of the 9-run valve matrix. Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe, outlet-side valve CLOSED for the whole run |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Erandio |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | conforming (for the outlet-closed series) |

## Deviations

- Outlet-closed series: V1 -> V2 -> V3, one run each, no repeats.
- All data-integrity checks PASS; no reboot; 80/80 frames in serial and database. Steady 91.2 s after settling. Baselines 0 pulses on both channels.
- Steady (nominal, uncalibrated): inlet median 4.61 L/min (4.03-4.69, falling slightly over the run); outlet 0 pulses for the whole run. All inlet flow left through the leak opening.
- Pressure while open: 2.7-4.4 psi (open-outlet V1 runs: 0.4-0.7 psi).
- analysis.txt reports "both counts increase during steady flow: NO" because the outlet is closed; expected for this test.
- TDOA: no upload completed. Separate firmware issue.
