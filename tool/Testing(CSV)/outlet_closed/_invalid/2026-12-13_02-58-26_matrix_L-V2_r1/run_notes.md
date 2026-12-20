# Valve L-V2_r1 - 2026-12-13 02:58:35

Not calibration or final detection validation.

| | |
|---|---|
| Setup | (N: non-leak pipe / L: leak pipe) |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Aspiras |
| Firmware | (from the serial log) |
| **Status** | (conforming / accepted with deviations / INVALID) |

## Deviations

(none noted)

**INVALID (outlet-closed V2):** board crashed at 02:58:56 (Guru Meditation, TDOA upload) about 20 s into the recording, before the valve opened, then crash-looped. Recording stopped with a STOP file at about 02:59:00; the valve events after that (02:59:43-03:00:20) are in events.csv but have no recording. Redo.
