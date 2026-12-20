# Valve L-V2_r1 - 2026-12-13 03:09:34

OUTLET-SIDE VALVE CLOSED. Extra test requested by the team, not part of the 9-run valve matrix. Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe, outlet-side valve CLOSED for the whole run |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Aspiras |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | accepted with deviations (team decision: crash 55 s into the after-baseline) |

## Deviations

- Redo of the 02:58 attempt (in _invalid). Board power-cycled at about 03:07 to end a crash loop.
- Board crashed at 03:13:27 (Guru Meditation, TDOA upload), 55 s after the valve was fully closed (03:12:32). Recording stopped with a STOP file at 03:13:43. Accepted by the team because baseline before, opening, steady and closing were complete before the crash.
- analysis.txt: "no reboot" FAIL, 21 unexpected lines (crash dump and boot), 1 post-crash frame missing from the database; the negative pulse total shown for baseline_before is an artefact of the counter reset at the crash. Use frames before 03:13:27.
- Steady 96.4 s after settling: inlet median 6.03 L/min (5.97-6.08), outlet 0 pulses. Pressure 5.8-6.7 psi.
- The labelled CSV has 47 rows (the recording ended early).
