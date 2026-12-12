# Paired raw-waveform capture

Status (2 Nov 2026):

- `tuberya-final-wavecap-1` is flashed on the board. It was run with `tool/rig/` on the leak pipe at V2 on 1 Nov 2026 (see [Measured on the rig](#measured-on-the-rig-1-nov-2026)).
- `tuberya-final-wavecap-2` (automatic capture and direct upload) is in the repository and compiles. It has **not been flashed or run on the board**.
- `tuberya_with_dynamic_wifi.ino` (`tuberya-final-wifisetup-2`, 12 Dec 2026) is `wavecap-2` plus a Wi-Fi setup hotspot ([device_wifi_setup.md](device_wifi_setup.md)), with automatic capture every 5 s instead of 15 s ([5 s capture](#5-s-capture-tuberya-final-wifisetup-2)). It has not been compiled or flashed.
- No non-leak waveform baseline has been recorded, and TDOA has never produced a usable location on this rig.

Unless a number is listed under the measured results, it is a configured setting or a formula.

```
MPU6050 fa (I2C 0) ┐                     ┌─ local files (default)
MPU6050 fb (I2C 1) ┴▶ ESP32 RAM buffer ──▶ USB serial ──▶ waveform_capture.py ─┤
                      (during a capture)    (CRC lines)                        └─ --upload: one PUT to
                                                                                  water_monitoring/tdoa/latest ──▶ app
```

The 5 s telemetry (`water_monitoring/current`, `history`) is unchanged. With `wavecap-1`, captures are requested over serial, so they need the laptop connected by USB.

## Firmware

**Firmware source.** The capture builds start from `tuberya-final-flowsync-1` (flashed before 1 Nov), which is the 29 October checkpoint plus `flowsync-1_source.patch` (`C:\dev\tuberya-firmware-backups\2026-10-31\`). The repository's `tuberya_final.ino` now has that patch applied, so the latched flow snapshot, `pulse_count`, `uptime_ms` and `firmware_id` are kept, with the capture mode added on top. The firmware ID is now `tuberya-final-wavecap-2` (the flashed build is `wavecap-1`). Credentials stay blank in the repository.

**Compile check (`wavecap-1`):** `arduino-cli compile --fqbn esp32:esp32:esp32` (esp32 core 3.3.12) gives 1,101,798 bytes of flash (84 %) and 78,876 bytes of RAM (24 %). The only warnings are the deprecated `volatile ++` form, which the existing pulse counters already use.

### Capture settings (top of the capture section; the same on both sensors)

| Constant | Value | Meaning |
|---|---|---|
| `CAPTURE_SAMPLES` | 2048 | Fresh samples per channel, about 2.05 s |
| `CAPTURE_RATE_HZ` | 1000 | The MPU6050 accelerometer outputs at most 1 kHz (enforced by `static_assert`) |
| `CAPTURE_DLPF_CFG` | 0 | `CONFIG.DLPF_CFG`: accelerometer bandwidth about 260 Hz, reported as `accel_filter: "mpu6050_dlpf0_260hz"` |
| `CAPTURE_SMPLRT_DIV` | computed: 7 | Sample rate = gyro output rate ÷ (1 + divider). The gyro output rate is 8 kHz when `DLPF_CFG` is 0 (or 7) and 1 kHz otherwise, so 0 → 7 and 1–6 → 0. `static_assert` rejects rates that do not divide evenly. |
| `CAPTURE_AXIS` | 2 (z) | Signed single axis on both sensors |
| `CAPTURE_ACCEL_FS_SEL` | 1 (±4 g) | 8192 counts per g; `scale_m_s2_per_lsb` = 9.80665 / 8192 |
| `CAPTURE_SETTLE_SAMPLES` | 32 | Fresh samples discarded after reconfiguring, before recording starts |
| `MPU_A_INT_PIN`, `MPU_B_INT_PIN` | −1 | GPIOs wired to each MPU's INT pin, or −1 when not wired |

Before each capture, the firmware saves each sensor's `SMPLRT_DIV`, `CONFIG`, `ACCEL_CONFIG`, `INT_PIN_CFG` and `INT_ENABLE`, sets the capture values, and enables data-ready. Afterwards it restores the saved values, so monitoring keeps its 44 Hz filter.

### Fresh samples and timing

- **Data-ready.** A sample is stored only when the MPU reports data-ready. Without INT wired, the firmware polls `INT_STATUS` together with the accelerometer registers in one 7-byte I2C read (registers 0x3A–0x40). Reading `INT_STATUS` clears the flag, so a register value is never stored twice. Polling faster than 1 kHz finds no new data and stores nothing.
- **Detection time.** Each sample is stamped with `esp_timer_get_time()` at the poll that found it ready. The real acquisition happened between the previous poll and this one; the largest such window is reported as `max_detect_window_us`.
  - With INT wired, the stamp is the interrupt time of the data-ready pulse, and missed samples are counted exactly from the pulse count (`missed_edges`).
- **Not simultaneous.** A and B are on separate I2C buses but are read one after the other. Each channel keeps its own detection times, and they are never treated as simultaneous.
- **What is transmitted.** Per channel: the 2048 raw counts, and the detection-time deltas in microseconds (the first delta is the offset from capture start).
  - The sample instants themselves are uniform on each MPU's own internal oscillator, not on the ESP32 clock.
  - Register-read time, USB receipt time and Firebase upload time are all separate. Only the detection times enter the timing analysis.
- **No repairs.** Nothing is interpolated, padded or duplicated.

### Scheduling and monitoring continuity

- A request (`@CAP`) is acknowledged at once. The capture then starts only inside the window between telemetry uploads: at least 1 s after an upload, and ending at least 300 ms before the next one is due (`static_assert` checks that it fits).
  - While it runs, the loop is blocked for about 2.08 s. Flow pulses keep counting in their interrupts, and `takeFlowSnapshot()` records the counters at capture start and end.
  - The 5 s upload is not delayed, so board-uptime continuity stays within the app's 6 s limit.
- **Side effects inside that 5 s window:**
  - The vibration summary has fewer samples (`sample_count` shows it).
  - Firebase's asynchronous work from the previous upload is paused for those ~2 s, which can delay its server timestamp but not its `uptime_ms`.
- **Transmission** happens afterwards, one whole line per loop and only when the 2 KB TX buffer has room. Telemetry lines are never split, and the loop is never blocked.
  - A capture is about 28 KB of lines, roughly 2.4 s at 115200 baud.
- **Resend.** The last recording stays in RAM until the next capture, so `@RESEND <seq>` can send it again.

### Serial protocol

Every line is `@TW1 <body>*<crc32>`. The CRC is CRC-32 (IEEE, as zlib computes it) of all text before the `*`, written as 8 lowercase hex digits. Any other line is ordinary serial output: telemetry, Firebase status, boot messages.

| Direction | Line | Meaning |
|---|---|---|
| → ESP32 | `@CAP V2` | Request a capture; the condition is 1–16 of `[A-Za-z0-9_-]`, declared by the operator |
| → ESP32 | `@RESEND 7` / `@PING` | Resend capture 7 / report status |
| ← ESP32 | `ACK seq=7 cond=V2` | Accepted |
| ← ESP32 | `ERR seq=7 code=…` | `busy`, `bad_condition`, `mpu_a_unavailable`, `mpu_b_unavailable`, `no_window`, `i2c_configure`, `timeout_a…_b…`, `not_buffered` |
| ← ESP32 | `HDR {json}` | Settings, timing summary, device ID, NTP wall clock (`wall_ms`, or null before sync), flow counters at start and end |
| ← ESP32 | `DAT seq=7 s=sa i=0 n=75 <base64>` | Streams `sa`/`sb` (int16 LE counts of firmware channels A/B) and `da`/`db` (uint16 LE detection deltas, µs), 75 values per line |
| ← ESP32 | `END seq=7 lines=114` | Total lines, including header and END |

## Automatic upload without the laptop (`tuberya-final-wavecap-2`)

From `wavecap-2` the board also captures by itself every 15 s (`AUTO_CAPTURE_INTERVAL_MS`; 0 turns it off), once Firebase and NTP time are available. It runs the same timing checks as the laptop tool and uploads each recording directly to `water_monitoring/tdoa/latest` over a second Firebase connection, so the 5 s telemetry writes are not delayed.

- A recording that fails a check is uploaded with `capture_flags`. The app lists the flags and never computes a location from it.
- The operating condition is the constant `AUTO_CAPTURE_CONDITION` (default `"V2"`), set before flashing, because the board cannot see the valve. Change it when the rig's condition changes, or set `""` to leave it undeclared.
- Channel `a` is firmware MPU A, matching the default in `sensor_positions.json`.
- At one recording every 15 s, the app's 10 s limits are not met: consecutive recordings are never consecutive enough to confirm TDOA (which this rig cannot support anyway), and each recording is too old for vibration evidence for about a third of every cycle. They serve as live data for the admin. The Suspected Leak alert comes from flow and does not depend on them.
- The serial `@CAP` path and `waveform_capture.py` still work.

### 5 s capture (`tuberya-final-wifisetup-2`)

`tuberya_with_dynamic_wifi.ino` sets `AUTO_CAPTURE_INTERVAL_MS` to 4000, so one recording is captured in every 5 s telemetry cycle (adviser's request, 12 Dec 2026). `tuberya_final.ino` keeps 15 s.

- **Why 4000, not 5000.** A capture may start only 1.0 s after an upload and must end 0.3 s before the next, and it lasts about 2.13 s. Requesting every 4 s means a request is always waiting when that window opens, so every window is used and no cycle gets two.
- **Laptop captures.** Any serial command (`@CAP`, `@PING`, `@RESEND`) pauses automatic captures for 30 s (`AUTO_PAUSE_AFTER_SERIAL_MS`), and an automatic capture still waiting for its window gives way to `@CAP`. `waveform_capture.py` therefore works without reflashing; automatic uploads resume 30 s after it stops. Use the laptop tool for TDOA trials: only its `.capture.json` keeps each sensor's own fitted rate, which drift correction needs.
- **Expected cadence.** A new `tdoa/latest` recording about every 5 s, which meets the app's 10 s limits while every capture succeeds. One missed capture still breaks TDOA confirmation, and every recording is still flagged for clock drift.
- **Data volume.** Each upload is about 14 KB, so about 240 MB a day is written, and about the same is downloaded by each app that stays open.
- **Not yet compiled or run on the board.**

Compile check: 1,106,306 bytes of flash (84 %), 107,300 bytes of RAM (32 %), no warnings from the sketch. **Not yet run on the board.**

## Sensor identities and positions

| Firmware channel | Physical MPU | Telemetry field | Mounted (1 Nov 2026 tests) | Stable `sensor_id` |
|---|---|---|---|---|
| `fa` | I2C bus 0, SDA 21 / SCL 22 | `vibration_a` | outlet | `mpu6050_fwA` |
| `fb` | I2C bus 1, SDA 18 / SCL 19 | `vibration_b` | inlet | `mpu6050_fwB` |

The corrected historical CSVs swapped their columns: CSV A is the inlet (raw B) and CSV B is the outlet (raw A). **They are not used here.** Live identities always come from the firmware.

The app's TDOA convention puts contract channel `a` at position 0 and `b` at position L, with `distance_from_a` measured from `a`. **The only place that maps firmware channels to contract channels is [tool/rig/sensor_positions.json](../tool/rig/sensor_positions.json).**

- **The default keeps the firmware labels**, with no swap: `a` = `fa` = outlet. A reported distance is therefore *from the outlet sensor*.
- **To measure from the inlet instead,** exchange the two entries in that file. This single swap moves samples, timestamps and sensor IDs together.
- **Safety checks.** The tool refuses a mapping whose `sensor_id` disagrees with what the firmware reports, or that uses one channel twice. Each recording's sidecar saves the mapping that was used.
- **Baselines** carry the same sensor IDs, so a baseline from one mapping never matches recordings from the other.

Set `"verified": true` only after the tap check in [Timing validation](#physical-timing-validation-procedure), step 5.

## Laptop tool

Install the serial library once: `python -m pip install pyserial`. Close the Arduino IDE Serial Monitor and `serial_capture.ps1` first, because only one program can open COM5.

**Local capture (default; nothing leaves the laptop):**

```
python tool/rig/waveform_capture.py capture --condition V2 --count 20
```

It opens COM5 at 115200 without resetting the board (DTR/RTS off) and discards the burst of old data the port sometimes replays. It checks the firmware with `@PING`, then requests one capture about every 5 s (`--interval`).

**Files.** Each session gets its own folder under `Testing(CSV)` (`--out-dir` to change it), named `YYYY-MM-DD_HH-MM-SS_waveforms_<condition>/`:

- `serial_lines.log`: every line, with PC receipt time;
- `telemetry.jsonl`: the parsed `t=` lines, with uptime, pulses and pressure;
- `recordings/<recording_id>.json`: the schema-1 contract recording, `int16_base64`;
- `recordings/<recording_id>.capture.json`: header, timing analysis, violations, mapping, receipt times;
- `recordings/<recording_id>.flagged.json`: replaces the `.json` above when any check failed. Flagged recordings are skipped for baselines and are not uploaded unless `--upload-flagged` is given;
- `session.json`: per-capture results and the measured cadence.

**What goes into the contract recording:**

- `recording_id` = `<device_id>-<captured_at_ms>-<seq>`.
- `captured_at_ms`: the device's NTP time of the first sample. If NTP has not synced, it is the PC clock at header receipt minus the device time elapsed since the first sample, which can be up to about 0.1 s late. The sidecar says which source was used.
- `first_sample_us`: the least-squares fit of each channel's detection times (absolute `esp_timer` µs).
- `sample_rate_hz`: the mean of the two fitted rates.
- `dropped_samples`: the missed samples found.

**Checks.** A capture is flagged if any of these fail:

- every chunk is present, with the right length and CRC, and the line count matches;
- no missed or doubled samples. Each detection interval is rounded to whole periods, which is valid only while the detection window stays under half a period; otherwise the capture is flagged as unverifiable;
- no missed INT edges, no I2C errors, and no gaps over 65 ms;
- detection times within half a period of uniform sampling;
- each rate within 5 % of nominal;
- channel start offset within ±5 ms;
- **inter-sensor clock drift** within `--max-drift-samples` (default 0.25 sample, 250 µs over the window).

**Replay a saved log offline:** `python -I tool/rig/waveform_capture.py replay <session>/serial_lines.log --condition V2`.

**Optional upload** (explicit, per run):

```
set TUBERYA_DB_URL=<the project's Realtime Database URL>
python tool/rig/waveform_capture.py capture --condition V2 --count 20 --upload
```

- Each usable recording is written with one `PUT` to `water_monitoring/tdoa/latest.json`, which Realtime Database applies atomically. `uploaded_at` is set to the server timestamp.
- This is the configuration `analyze_run.py` already uses: the URL from `TUBERYA_DB_URL`, with no authentication, because the firmware relies on open rules. If rules are tightened, set `TUBERYA_DB_AUTH` to a token. The URL is never printed or saved.
- `--upload-flagged` also uploads flagged recordings, with their `capture_flags`, so the admin can see live data (used for the 1 Nov demo). The app lists the flags and never computes a location from a flagged recording; it is not TDOA evidence.
- The tool never writes `calibration`, `detection_baselines`, `detection_policy` or any validation flag.

## Baselines (non-leak pipe, one condition at a time)

```
python tool/rig/waveform_capture.py capture --condition V1 --count 60
python -I tool/rig/waveform_baseline.py --condition V1 --out baseline_V1.json "<session folder>" [more sessions]
```

Repeat for V2 and V3, with the valve held at that condition throughout and nobody touching the pipe.

**What it computes.** The tool uses the app's exact processing (`mean_removed_rms_v1`): the samples in m/s², each recording's own mean removed, then the population RMS over all 2048 samples. P99 per sensor uses linear interpolation between order statistics, which is numpy's default.

**What it refuses.** It requires at least 30 usable recordings (`--min-recordings`). It refuses to mix conditions, devices, sensors, axes, window lengths, filters, or sample rates more than 0.5 % apart.

**Pressure.** `pressure_mean_psi` / `pressure_stddev_psi` come from telemetry frames whose board uptime falls inside the recordings (print resolution 0.1 kPa, sample standard deviation). They are **omitted** if fewer than 10 frames overlap, or if any frame reads 0 kPa (the ambiguous clamp floor).

**Output.** It writes `baseline_V1.json` as `{"V1": {...}}` in the app's `detection_baselines` schema, plus `baseline_V1.json.report.json` with every recording's RMS. It never writes to Firebase. A technician reviews the entry and adds it to `water_monitoring/tdoa/calibration/detection_baselines` by hand, which restarts confirmation in the app.

**Sample-rate tolerance.** The app matches a baseline's sample rate within ±0.5 % (`OperatingBaseline.sampleRateTolerance`), because each recording declares its *measured* rate. A different configured rate (500 Hz against 1000 Hz) still does not match.

## Cadence and feasibility

**Cadence (configured, not measured):**

| | Time |
|---|---|
| Capture window start | ≥ 1.0 s after an upload |
| Capture (settle + 2048 samples) | ≈ 2.08 s |
| Transmission (~28 KB at 115200 baud) | ≈ 2.4 s |
| Upload PUT (~12 KB JSON) | ≈ 0.3–1 s, unmeasured |

At most one capture fits per 5 s telemetry cycle. If every cycle succeeds, the newest *uploaded* recording is about 5–8 s old when the app classifies a frame. The app's limits are 10 s age and 10 s between recordings (`waveform_max_age_s`, `waveform_max_interval_s`), so **one missed or flagged capture breaks confirmation**. `session.json` reports the start-to-start interval and the largest end-to-next-start gap; check them against those limits before relying on the cadence. Faster serial (for example 460800 baud) would shorten transmission, but it has not been tested on this USB adapter, and esptool was only reliable at 115200.

**TDOA resolution.** The processor rejects a recording unless

    (sensor spacing ÷ wave speed) × sample rate ≥ 4,  i.e.  spacing ≥ 4 × v / 1000 m at 1 kHz.

Each sample of delay error moves the estimate by `v / (2 × 1000)` m.

| Wave speed v (m/s) | Minimum spacing at 1 kHz | Position step per sample |
|---|---|---|
| 300 | 1.2 m | 0.15 m |
| 500 | 2.0 m | 0.25 m |
| 1000 | 4.0 m | 0.50 m |
| 1500 | 6.0 m | 0.75 m |

These rows are examples only. The wave speed has not been measured. The rig's sensors are 12.5 in (0.32 m) apart, which is below the 1.2 m minimum even at v = 300 m/s, so **this rig cannot give a TDOA location**. The rule is not relaxed. Measure spacing along the pipe and calibrate v first ([tdoa_data_contract.md §7](tdoa_data_contract.md#7-hardware-validation-plan)). A rig shorter than about 4·v/1000 cannot give a TDOA location with these MPUs at 1 kHz.

**Clock drift rules out TDOA on these sensors.** Each MPU6050 samples on its own internal oscillator; on this rig they run 0.17 % apart (see the measured results). The contract allows one shared sample rate.

- A relative difference of only about 0.012 % already drifts 250 µs (a quarter sample) across a 2.05 s window. Every capture's drift is measured and flagged above that.
- Since drift is routinely larger, TDOA needs a shared clock (the MPU6050's `CLKIN`, which common breakouts do not expose), FIFO-based capture with per-channel rates (a schema v2), or shorter windows.

## Wiring

- **Already used:** MPU `fa` on SDA 21 / SCL 22 and `fb` on SDA 18 / SCL 19 (both at address 0x68, on separate buses); flow on GPIO 27 / 26; pressure on GPIO 34.
- **Optional INT wiring (recommended for timing):** connect each MPU's `INT` pin to a free input-capable GPIO, and set `MPU_A_INT_PIN` / `MPU_B_INT_PIN` before compiling.
  - INT is configured as an active-high, push-pull, 50 µs pulse.
  - Candidate pins are 32 and 33, but **check they are free on the actual board first**. Avoid the strapping pins (0, 2, 5, 12, 15). The input-only pins 35–39 also work for INT (34 is already the pressure input).
  - INT is not wired on the current rig, so the firmware polls.
- **Both MPUs must be mounted in the same orientation**, so that the z axis points the same way.

## Measured on the rig (1 Nov 2026)

Session `2026-11-01_16-18-26_waveforms_V2` (leak pipe, V2, `wavecap-1`, laptop tool, polling):

| | Result |
|---|---|
| Orientation | Both sensors read gravity at about +9.2 m/s² on z, so they face the same way |
| Vibration with flow | About 0.045 m/s² RMS |
| Sensor rates | `fa` 1001.27 Hz, `fb` 999.60 Hz in every recording (0.17 % apart) |
| Inter-sensor drift | About 3.4 ms over each 2.05 s window, 14 times the 250 µs limit, so every recording is flagged |
| Detection window | About 0.76 ms per poll of both sensors, over the 0.5 ms needed to prove no samples were missed |
| Missed samples, I2C errors | 0 |
| Cadence | One recording every 5.9 s on average (largest 8.6 s), within the app's 10 s limits |

`wavecap-2` captures every 15 s instead, which is over both 10 s limits (`waveform_max_interval_s`, `waveform_max_age_s`). `wifisetup-2` captures every 5 s. See [Automatic upload](#automatic-upload-without-the-laptop-tuberya-final-wavecap-2).

## Physical timing-validation procedure

Do these after flashing, before trusting any recording:

1. **Stationary bench run.** Run 50 captures with no flow. In `session.json` and the sidecars, check:
   - `missed` is 0 and `max_detect_window_us` is under 500 µs;
   - the rates are near 1000 Hz;
   - the distribution of `drift_us_fb_minus_fa`.

   If drift is routinely above 250 µs, stop: see the clock-drift note above.
2. **INT comparison (if wired).** Repeat step 1 with INT enabled, and compare the `first_sample_us` fit residuals and `missed_edges`.
3. **Common impulse.** Tap a point exactly midway between the sensors 20 times. The mean measured delay is `timing_bias_s`, and its spread is the timing jitter.
4. **Known positions.** Tap beyond each sensor and at measured interior points to calibrate v and check positions ([tdoa_data_contract.md §7](tdoa_data_contract.md#7-hardware-validation-plan)).
5. **Position mapping.** Tap right next to the outlet sensor.
   - With the default mapping (`a` = outlet) the delay must be positive and the location near 0 m.
   - If it comes out near L, the mounting or mapping is wrong. Fix `sensor_positions.json` once; do not swap anywhere else.
6. **Monitoring continuity.** During 10 minutes of 5 s captures, check with `analyze_run.py` (run afterwards on a separate telemetry capture, or from the session's `telemetry.jsonl` uptimes) that consecutive frames stay at about 5 s of uptime and never exceed 6 s.
