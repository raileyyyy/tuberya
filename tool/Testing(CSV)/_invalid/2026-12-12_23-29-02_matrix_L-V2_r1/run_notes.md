# Valve L-V2_r1 - 2026-12-12 23:29:05

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V2 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Kerby |
| Firmware | tuberya-final-wifisetup-2 |
| **Status** | INVALID (no flow recorded; board crashed and rebooted during the after-baseline) |

## Deviations

- No flow recorded: inlet stayed at 10380 pulses and outlet at 5741 pulses for the whole run, including 93.5 s of "steady" V2 flow. Pressure stayed 0.3-6 kPa (no rise). Water most likely did not flow; cause not yet known.
- Board crash at 23:35:30 (serial): Guru Meditation Error, Core 1 LoadProhibited (EXCVADDR 0x00000000), SW_CPU_RESET, about 38 min after the 22:57 boot. Last frame before it: t=2296127 ms. Rebooted on the same firmware and rejoined Wi-Fi in 3 s.
- Closed baseline before opening: 50.9 s (60 s planned).
- TDOA uploads resumed after the reboot (tdoa/latest updating), supporting the idea that the TDOA upload client stops after a while and queued uploads lead to the crash. Not confirmed.
