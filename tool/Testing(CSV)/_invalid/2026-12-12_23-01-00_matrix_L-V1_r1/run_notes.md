# Valve L-V1_r1 - 2026-12-12 23:01:03

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Aidan |
| Firmware | tuberya-final-wifisetup-2 |
| **Status** | INVALID (outlet-side valve closed; repeat with it fully open) |

## Deviations

- Outlet-side valve (after the outlet flow sensor) was CLOSED for the whole run; only the source valve (inlet side) was operated. The plan moves only the source valve, so the run is not comparable with the matrix. Data kept. Repeated as a new L-V1_r1 run with the outlet-side valve fully open (not counted as r2).
- Effect seen: outlet rate fell 3.97 -> 1.28 -> 0.00 L/min within ~15 s of steady flow and stayed 0 while the inlet held ~4.2 L/min; pressure rose to ~3.7 psi. All water left through the leak opening.
- Data integrity PASS (analysis.txt). Steady 103.1 s.
- Pulses during the closed baseline before: inlet +83, outlet +49 (seepage or draining).
- TDOA: 80 captures printed "uploading" but none reached Firebase (tdoa/latest still capture #1 from before the run); no OK or failed line. Firmware issue, separate from this run's flow data.
