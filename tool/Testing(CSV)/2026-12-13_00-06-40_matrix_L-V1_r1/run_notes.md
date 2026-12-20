# Valve L-V1_r1 - 2026-12-13 00:06:43

Not calibration or final detection validation.

| | |
|---|---|
| Setup | L: leak pipe |
| Valve condition | V1 |
| Tap or leak location | none (leak position from A: to fill in) |
| Observer at the event marker | Aidan |
| Firmware | tuberya-final-wifisetup-3 (TDOA every 15 s) |
| **Status** | accepted with deviations (serial-only integrity failure; complete Firebase copy) |

## Deviations

- First run of the restarted matrix on wifisetup-3. Outlet-side valve fully open; only the source valve moved. No reboot.
- Serial: 6 frame lines arrived as unreadable bytes (00:06:52, 00:08:32, 00:09:42, 00:10:02, 00:10:47, 00:11:02), so 6 of 80 database frames have no serial copy. All 80 frames are in the database, every serial frame matches its database frame, and pulse counts agree. Same category as the 1 Nov "accepted with recording-side deviations" runs.
- Steady 103.8 s after settling. Baselines: 0 pulses on both channels before and after.
- Steady rates (nominal, uncalibrated): inlet median 5.68 L/min, outlet ~4.44 L/min (about 22 % lower).
- TDOA: 26 captures printed "uploading", 0 "tdoaUpload OK"; tdoa/latest not updated. Separate firmware issue.
