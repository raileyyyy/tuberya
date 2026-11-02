# TDOA data contract and firmware integration

**Schema version:** 1 (draft)
**Status:** Implemented in the app (TDOA panel and vibration-led detection) and checked against simulated recordings only. Not yet validated on hardware. Every acceptance threshold is provisional. No calibrated hardware values exist yet.
**Firmware reference:** `tuberya_final.ino`. This document describes changes to it but does not make them.

---

## 1. What the app does now

| Piece | Location |
|---|---|
| TDOA processor (cross-correlation, delay, position, rejection) | `lib/core/tdoa/tdoa_processor.dart` |
| Recording model and contract parser (this schema) | `lib/core/tdoa/tdoa_recording.dart` |
| Calibration and provisional thresholds | `lib/core/tdoa/tdoa_config.dart` |
| Deterministic synthetic recordings (tests only) | `test/support/tdoa_simulation.dart` |
| Live state (database nodes → display state) | `lib/models/tdoa_live_state.dart` |
| Firebase listener | `lib/services/tdoa_service.dart` |
| UI (Admin → Analysis → Leak localization) | `lib/shared/widgets/tdoa_localization_panel.dart` |

The app reads two new Realtime Database nodes, `water_monitoring/tdoa/latest` and `water_monitoring/tdoa/calibration`. It does not change how `water_monitoring/current` and `water_monitoring/history` are read or written. While `tdoa/latest` is empty, the panel shows **"Waiting for compatible sensor recordings"**.

The same recordings also drive vibration-led leak detection (`MonitoringService` subscribes to them, see [detection_policy.md](detection_policy.md)):

- **V**, abnormal vibration: each sensor's processed waveform RMS is compared with its own non-leak baseline.
- **T**, reliable TDOA: three consecutive recordings with agreeing locations.

That needs the optional `operating_condition` and `accel_filter` fields (section 4) and the `detection_baselines` entries in the calibration node (section 5). Without them, abnormal vibration is reported unavailable.

The panel has no simulation mode. Synthetic recordings are generated only by the automated tests and never by the app.

---

## 2. Why the current firmware data cannot be used for TDOA

`tuberya_final.ino` uploads this every 5 s (`UPLOAD_INTERVAL_MS`) to `/water_monitoring/current` and `/water_monitoring/history`:

| Field | What it is | Why TDOA cannot use it |
|---|---|---|
| `vibration_a/b.rms_m_s2` | RMS of `abs(‖a‖ − 9.80665)` over the 5 s window | A single number per window. It has no timing, so no delay can be measured from it. |
| `vibration_a/b.peak_m_s2` | Largest value of the same unsigned quantity | Same problem. We also don't know when the peak happened. |
| `vibration_a/b.ax/ay/az_m_s2` | The single most recent sample | One point every 5 s is not a waveform. |
| `vibration_a/b.sample_count` | Samples in the window (about 250) | Shows that sampling runs at about 50 Hz (`SENSOR_SAMPLE_MS = 20`). |
| `timestamp` | Firebase server time (`.sv: timestamp`) at write | This is upload time, shared by both sensors. It says nothing about when the vibration reached A or B. |

Other blockers in the current firmware:

- **The magnitude is unsigned.** `fabsf(magnitude − g)` throws away the direction of motion. Cross-correlation needs signed samples along one axis.
- **50 Hz is far too slow.** One sample is 20 ms. Each sample of delay error moves the position estimate by `v / (2·fs)`. The processor rejects any recording in which the physically possible delay `±L/v` spans fewer than 4 samples (provisional threshold). One test covers exactly this 50 Hz case.
- **The 44 Hz low-pass filter** (`MPU6050_BAND_44_HZ`) limits the signal bandwidth, and with it the sharpness of the correlation peak.
- **There are no per-channel timestamps.** A and B are read one after the other in `sampleSensors()`, and the gap between the reads is never recorded.

The app therefore never computes TDOA from RMS, peak, single readings, or upload timestamps. One test feeds a real `current` frame into the TDOA path and checks that it is rejected as incompatible.

---

## 3. Algorithm summary

**Sign convention:** `delay = arrival time at B − arrival time at A`.
A positive delay means the source is closer to A, zero means the midpoint, and a negative delay means it is closer to B.

**Position:** for a source `x` m from A on a segment of length `L`, with wave speed `v`:

```
delay          = (L − x)/v − x/v = (L − 2x)/v
distanceFromA  = (L − v · correctedDelay) / 2
distanceFromB  = L − distanceFromA
```

**Steps** (`TdoaProcessor.analyze`):

1. **Validate configuration.** `L > 0`, `v > 0`, and the bias must be a finite number.
2. **Validate timing.** `fs > 0`. The channel start offset must be within the limit. The range `±L/v` must span enough samples.
3. **Validate data.** Both channels must be present, be the same length, and contain only finite values.
4. **Preprocess.** Remove each recording's own mean. This also strips gravity and tilt. Then reject any channel whose RMS is below the energy floor.
5. **Set the search window.** Search only physically possible lags, `k ∈ [(−L/v − offset + bias)·fs, (L/v − offset + bias)·fs]`, plus a small guard band. Reject the recording if any searched lag leaves too few overlapping samples.
6. **Normalized cross-correlation.** `r(k) = Σ a[i]·b[i+k] / √(Σa[i]² · Σb[i+k]²)` over the overlap. A lag whose overlap has zero energy is skipped instead of dividing by zero.
7. **Find the peak.** Take the largest positive `r(k)`, then refine it with a parabolic sub-sample fit.
8. **Check for ambiguity.** Take the main lobe around the peak, then find the strongest local maximum outside it. A window edge that the curve is still rising into counts as a local maximum.
9. **Compute delay and position.** `rawDelay = (k + δ)/fs + (tB0 − tA0)`. `correctedDelay = rawDelay − timingBias`. Then apply the formula above.
10. **Accept or reject.** Reasons for rejection are listed below.

**Result** (`TdoaResult`):
- `delaySeconds` (corrected) and `rawDelaySeconds`
- `distanceFromAMeters` and `distanceFromBMeters`
- `correlationScore`
- `isValid` and `rejections`, each with a code, a message and the affected sensor

Distances and delays are null on rejected results. The correlation score is kept when it was computed.

> **The correlation score** (−1 to 1) measures how similar the two waveforms are at the best alignment. It is **not** the probability that a leak exists, and the UI never presents it as one.

**Rejection codes:**

| Code | Raised when |
|---|---|
| `missingData` | A channel is absent, empty, or reported unavailable |
| `malformedData` | Values are non-finite, lengths differ, axes differ, or a field has the wrong type or is missing |
| `invalidConfiguration` | Spacing, speed, bias or a threshold is invalid |
| `invalidTiming` | Bad `fs`, too few samples across `±L/v`, too large a channel offset, a missing timestamp, or dropped samples |
| `insufficientOverlap` | The recording is too short for the delay window |
| `insufficientSignalEnergy` | A channel's RMS after mean removal is below the floor, or no lag had energy |
| `lowCorrelation` | The peak score is below the minimum |
| `ambiguousPeak` | Competing peak ÷ main peak is above the limit |
| `peakAtSearchBoundary` | The best match is at the window edge, so the true delay is probably outside it |
| `physicallyImpossible` | `|correctedDelay|` exceeds `L/v` by more than the tolerance |

**Provisional thresholds** (`TdoaThresholds`, override keys for the calibration node shown in brackets). These are placeholders, not hardware values:

| Threshold | Default | Note |
|---|---|---|
| Min signal RMS (`min_signal_rms_m_s2`) | 0.0012 m/s² | About 1 count at ±4 g. The real floor is the sensor noise, which has not been measured yet. |
| Min correlation score (`min_correlation_score`) | 0.5 | |
| Max secondary-peak ratio (`max_secondary_peak_ratio`) | 0.8 | |
| Min overlap (`min_overlap_samples`, `min_overlap_fraction`) | 256 samples and 50% | The larger of the two applies. |
| Tolerance past `±L/v` (`physical_limit_tolerance_samples`) | 1 sample | Estimates within this tolerance are clamped onto the sensor. |
| Min samples across `L/v` (`min_samples_across_max_delay`) | 4 | |
| Max channel start offset (`max_channel_start_offset_s`) | 5 ms | |
| Max dropped samples (`max_dropped_samples`) | 0 | |

**Inherent limitations.**
- A source beyond a sensor produces exactly `±L/v`, so it cannot be told apart from a source at that sensor.
- Accuracy depends on how well `L`, `v` and the timing bias are calibrated. The sub-sample accuracy seen in simulation says nothing about accuracy in the field.

---

## 4. Contract v1: paired recording

**Path:** `/water_monitoring/tdoa/latest`. Overwrite it with `set` on every capture. The firmware may also `push` each recording to `/water_monitoring/tdoa/history`, but the app does not read that path yet.

**Example** (`float_array` encoding, samples shortened):

```json
{
  "schema_version": 1,
  "recording_id": "esp32-01-000042",
  "device_id": "tuberya-esp32-01",
  "captured_at_ms": 1792700000000,
  "uploaded_at": {".sv": "timestamp"},
  "timing": {
    "clock": "esp_timer_us",
    "sample_rate_hz": 1000.0,
    "dropped_samples": 0
  },
  "channels": {
    "a": {
      "sensor_id": "mpu6050_a",
      "available": true,
      "axis": "z",
      "units": "m/s^2",
      "first_sample_us": 5000000,
      "encoding": "float_array",
      "sample_count": 2048,
      "samples": [9.791, 9.787, 9.802]
    },
    "b": {
      "sensor_id": "mpu6050_b",
      "available": true,
      "axis": "z",
      "units": "m/s^2",
      "first_sample_us": 5000400,
      "encoding": "float_array",
      "sample_count": 2048,
      "samples": [9.712, 9.709, 9.716]
    }
  }
}
```

The data contract tests in `test/tdoa/tdoa_data_contract_test.dart` build full, valid payloads (`int16_base64` encoding, synthetic samples) and parse them back.

### Top-level fields

| Field | Type | Unit | Required | Meaning |
|---|---|---|---|---|
| `schema_version` | int | – | yes | Must be `1`. |
| `recording_id` | string | – | yes | Unique per capture, for example device ID plus a counter. |
| `device_id` | string | – | no | Which ESP32 made the recording. Needed for detection: baselines are matched on it. |
| `operating_condition` | string | – | no | The rig condition declared during capture, for example `V2` for a valve setting. The device cannot observe valve positions, so the capture tool or operator writes this; it is a declaration, not a measurement. Detection picks the matching non-leak baseline by it, and a change between recordings is treated as a known valve movement (10 s settling, confirmation restarts). Without it, V and P are unavailable. |
| `accel_filter` | string | – | no | The accelerometer filter set on both sensors, for example `mpu6050_dlpf_260hz`. It must equal the baseline's `accel_filter`. |
| `captured_at_ms` | int | ms since Unix epoch | yes | Device wall-clock time when capture started, from NTP. The app shows it as the **measurement time**. It is never used in the delay calculation. |
| `uploaded_at` | server timestamp | ms since Unix epoch | no | Shown only as "Uploaded". Never used for timing. |
| `timing.clock` | string | – | yes | Name of the clock that produced `first_sample_us`, for example `esp_timer_us`. |
| `timing.sample_rate_hz` | number | Hz | yes | The **actual** uniform sampling rate, shared by both channels. |
| `timing.dropped_samples` | int ≥ 0 | samples | yes | Samples not taken on schedule (timer overruns). The default threshold rejects any value above 0. |

### Per-channel fields (`channels.a`, `channels.b`)

The key decides which sensor is which. `a` is Sensor A, at position 0 of the segment. `b` is Sensor B, at position `L`.

| Field | Type | Unit | Required | Meaning |
|---|---|---|---|---|
| `sensor_id` | string | – | yes | Stable ID of the physical sensor, for example `mpu6050_a`. |
| `available` | bool | – | yes | `false` if the sensor could not be read. In that case the other fields may be omitted, and the app reports "Sensor X was reported unavailable". |
| `axis` | `"x"`, `"y"` or `"z"` | – | yes | The accelerometer axis recorded. **Must match on both channels**, with both sensors mounted in the same orientation. |
| `units` | string | – | yes | Must be exactly `"m/s^2"`. For `int16_base64` this refers to the values after scaling. |
| `first_sample_us` | int | µs | yes | Time of this channel's first sample, taken by `timing.clock`. Use `esp_timer_get_time()`, which is 64-bit and does not wrap. `micros()` wraps after about 71 minutes. |
| `encoding` | string | – | yes | `"float_array"` or `"int16_base64"`. |
| `sample_count` | int | samples | yes | Must equal the number of decoded samples. This catches truncated uploads. Both channels must have the same count. |
| `samples` | array or string | m/s² | yes | Signed acceleration along `axis`, one value per sample period. Gravity may be left in, because the app removes each channel's mean. |
| `scale_m_s2_per_lsb` | number | m/s² per count | for `int16_base64` | Converts raw counts to m/s². At ±4 g this is 9.80665 / 8192. |

### Encodings

- **`float_array`.** A JSON array of numbers in m/s². Easy to read in the Firebase console, so it suits bring-up. Realtime Database stores every element as its own node. The app also accepts the index-keyed map that the database returns for sparse arrays. A missing index or a non-number is rejected.
- **`int16_base64`** (recommended for routine use). Base64 of little-endian signed 16-bit raw counts. 2048 samples come to 5,464 characters stored as one value, compared with about 12 KB and 2048 nodes for `float_array`.

### Timing alignment model

The app assumes:

```
sample i of A was taken at  first_sample_us(a) + i / sample_rate_hz
sample i of B was taken at  first_sample_us(b) + i / sample_rate_hz
```

Both channels run on **one shared clock** and are sampled uniformly at **one rate**. The offset `tB0 − tA0` is removed exactly, but it must stay within `max_channel_start_offset_s` (provisional 5 ms). A larger offset means the channels were not captured in the same acquisition loop. Any constant delay that the timestamps do not capture (filter differences, read latency) shows up as **timing bias**. It is measured during calibration (section 5) and subtracted.

### What the app rejects

Any missing required field, wrong type, wrong `schema_version`, wrong units, a `sample_count` mismatch, invalid base64 or a missing scale makes the recording **incompatible**. The panel then shows "Waiting for compatible sensor recordings" with the reasons. A well-formed recording with unusable values (a flat channel, a bad rate, dropped samples, and so on) is processed and shown as **Rejected** with specific reasons.

---

## 5. Calibration node

**Path:** `/water_monitoring/tdoa/calibration`. A technician writes it, for example from the Firebase console, after rig calibration. The firmware never writes it.

```json
{
  "sensor_spacing_m": <measured along the pipe>,
  "propagation_speed_m_s": <calibrated>,
  "timing_bias_s": <measured; 0 if not yet measured>,
  "hardware_validated": false,
  "calibrated_at_ms": <ms since epoch, optional>,
  "thresholds": {
    "min_correlation_score": <optional override>,
    "validated": false
  }
}
```

There are **no defaults** for spacing or speed. Until both are present and positive, the panel shows **"Calibration required"** and computes no location. `timing_bias_s` is defined as `measuredDelay − trueDelay`. Live results show **"Awaiting hardware validation"** until `hardware_validated` and `thresholds.validated` are both `true`.

### Detection baselines and policy (same node)

```json
{
  "detection_baselines": {
    "V2": {
      "baseline_id": "rig-v2-2026-11-02",
      "operating_condition": "V2",
      "device_id": "tuberya-esp32-01",
      "sensor_a_id": "mpu6050_a",
      "sensor_b_id": "mpu6050_b",
      "axis": "z",
      "sample_rate_hz": 1000.0,
      "sample_count": 2048,
      "accel_filter": "mpu6050_dlpf_260hz",
      "processing": "mean_removed_rms_v1",
      "rms_p99_a_m_s2": <measured>,
      "rms_p99_b_m_s2": <measured>,
      "recording_count": <number of non-leak recordings used>,
      "pressure_mean_psi": <measured, optional>,
      "pressure_stddev_psi": <measured, optional>,
      "measured_at_ms": <optional>
    }
  },
  "detection_policy": { "min_correlation_score": 0.6, "validated": false }
}
```

- **One baseline per operating condition**, keyed by the condition name, which must equal its `operating_condition`. It must be **measured** on the rig with the non-leak pipe, using the same device, sensors, axis, sample rate, window length and filter as live captures:
  - `rms_p99_*` is the 99th percentile of each sensor's mean-removed waveform RMS (`processing: "mean_removed_rms_v1"`) across those recordings.
  - `pressure_mean_psi` and `pressure_stddev_psi` come from non-leak telemetry at that condition. Give both or neither.
- **There are no defaults.** An entry with a missing or invalid field is skipped and reported. A recording with no matching, compatible baseline gets no V.
- **`detection_policy` overrides the proposed thresholds and timings.** The keys are listed in [detection_policy.md](detection_policy.md#policy-settings-and-baselines). An invalid override falls back to the proposed policy with a reported problem.
- **Any change to this node restarts confirmation**, so time never accumulates across changed baselines or calibration.

> Note: the current firmware uses `NoAuth`, which relies on open database rules. With open rules, anyone could also change the calibration node. Tighten the rules before field use.

---

## 6. Required firmware changes

Firmware `tuberya-final-wavecap-1` (flashed) implements a first version over USB serial instead of a direct Firebase write: a buffered 2048-sample capture at 1 kHz, single signed axis, the same filter on both sensors, data-ready detection, and NTP wall time. The laptop tool `tool/rig/waveform_capture.py` turns it into this contract and uploads it only when asked. `tuberya-final-wavecap-2` (in the repository, not flashed) also captures every 15 s and uploads directly. See [waveform_capture.md](waveform_capture.md).

When NTP has not synced, the tool sets `captured_at_ms` from the PC clock minus the device time elapsed since the first sample. The capture sidecar records which source was used.

On the rig (1 Nov 2026) every recording was flagged: the two MPU6050 clocks run 0.17 % apart (about 3.4 ms of drift per window), and the sensors are 0.32 m apart, below the spacing rule. No recording has produced a location, and flagged recordings uploaded for the demo are not TDOA evidence. The items below remain the reference for a direct-upload capture mode.

1. **Keep the existing uploads.** Leave the 5 s `current` and `history` payloads unchanged so that current monitoring keeps working. Add TDOA as a separate capture mode.
2. **Sample uniformly and fast.** Sample from a hardware timer or `esp_timer` at a fixed rate, not from `millis()` polling every 20 ms. The MPU6050 accelerometer outputs at most 1 kHz. Pick `fs` so that `(L / v) · fs` is comfortably above 4. That needs the calibrated `v`, so confirm it on the bench.
3. **Read signed, single-axis acceleration.** Use the same axis on both sensors, mounted the same way. Do not upload the magnitude or `abs(magnitude − g)`.
4. **Keep the A→B read gap short and record it.** Read only the six accelerometer data registers of each sensor, instead of `getEvent()`, which also reads temperature and gyro. Take `esp_timer_get_time()` just before reading each channel's first sample and store it as `first_sample_us`.
5. **Set the filter identically on both sensors.** Widen the low-pass filter beyond 44 Hz to cover the leak signal band (the widest Adafruit setting is `MPU6050_BAND_260_HZ`). Configure both sensors the same way, so the filter delays match and cancel in the difference. Use the same accelerometer range on both and report its scale.
6. **Buffer one capture.** For example, 2048 samples per channel, about 2 s at 1 kHz, which is 8 KB as int16 for both channels together. While capturing, do not service Wi-Fi or Firebase, or run the capture in a dedicated FreeRTOS task, so network work cannot delay samples. Count late or missed samples in `dropped_samples`.
7. **Use wall-clock time.** Sync with NTP (`configTime`) and stamp `captured_at_ms` when capture starts.
8. **Encode and upload.** Use `int16_base64` (or `float_array` during bring-up) and write it with `Database.set` to `/water_monitoring/tdoa/latest`. Build the JSON string with `reserve()` or stream it, to avoid heap fragmentation.
9. **Decide the trigger policy.** Options include a periodic capture during inactive hours, a capture when the 5 s RMS rises, or an on-request flag. This is a product decision that is still open. For leak *confirmation*, recordings must arrive at least every ~10 s (`waveform_max_age_s`, `waveform_max_interval_s`): the leak rules need three consecutive recordings and a fresh one for every telemetry frame they count.
10. **Measure the clock behaviour of the sensors.** Each MPU6050 samples on its own internal oscillator. Polling the data registers from the ESP32 returns that chip's latest internal sample, which adds timing uncertainty of up to one internal sample period per channel. Its phase can also drift during a capture.
    - A *constant* offset can be removed through `timing_bias_s`. Jitter and drift cannot.
    - Measure this on the bench. If it is significant, consider data-ready interrupts with per-sample timestamps, or a shared external clock on `CLKIN` if the breakout exposes it.
    - If each sensor's internal FIFO is used instead, the two sample rates will differ slightly. That would need a schema v2 with per-channel rates.
11. **Declare the operating condition and filter.** Write `operating_condition` and `accel_filter` with every recording (section 4), so detection can choose the right baseline.

---

## 7. Hardware validation plan

1. **Spacing `L`.** Measure along the pipe between the sensor mounting points.
2. **Timing bias.** Make an impulse that reaches both sensors at the same time, such as a tap at the exact midpoint. Repeat it many times. `timing_bias_s` is the average measured delay, and the spread of the measurements shows the timing jitter.
3. **Propagation speed `v`.** Tap on the pipe *outside* the segment, beyond Sensor A. The true delay is then exactly `+L/v`, so `v = L / (measuredDelay − bias)`. Repeat beyond B, which should give `−L/v`, and at known interior positions to cross-check against `x = (L − v·delay)/2`.
4. **Energy floor.** Record with no flow and no taps. Set `min_signal_rms_m_s2` above the observed noise RMS.
5. **Correlation thresholds.** Compare score and secondary-peak-ratio distributions from known-source recordings against no-source and pump-noise recordings. Choose `min_correlation_score` and `max_secondary_peak_ratio` from that comparison.
6. **Accuracy.** Place sources (taps, then controlled leaks) at measured positions, and record the error distribution and how often results are rejected. Only then set `hardware_validated` and `thresholds.validated` to `true`.

---

## 8. Running the tests

- **Tests:** `flutter test test/tdoa`. There are four files: processor, data contract and live state, synthetic recordings, and panel UI.

The synthetic test recordings use illustrative values: 10 m spacing, 500 m/s, 1 kHz and 2048 samples. **These are not TuBerya hardware values and must not be used as calibration.**
