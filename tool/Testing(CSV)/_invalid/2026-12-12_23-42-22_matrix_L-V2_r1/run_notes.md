# Valve L-V2_r1 - 2026-12-12 23:42:26

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Kerby |
| Firmware | tuberya-final-wifisetup-2 |
| **Status** | INVALID (board crashed and rebooted twice during the before-baseline) |

## Deviations

- Two crashes at 23:42:30 and 23:42:40 (Guru Meditation, LoadProhibited), same backtrace as the 23:35:30 crash. Decoded against the flashed build (ELF 24ee52a69): uploadAutoRecording() -> Database.set(aClientTdoa, tdoa/latest) -> FirebaseClient could not create a request slot -> its error path crashed. Cause: automatic TDOA upload, not the rig.
- Flow (nominal): steady inlet ~7.7 L/min, outlet ~5.95 L/min, about the same as V1. Flow stopped at about 23:45:52-57, about 10 s before valve_close_start (23:46:05). Opening took 50.5 s (o to a).
- Closed baselines: inlet +1 / outlet 0 pulses before, 0 / 0 after.
