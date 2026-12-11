# App leak classification: vibration-led policy

Status: provisional software policy, 1 November 2026. **Not validated on the rig.** Every vibration, TDOA and pressure threshold below is a proposed engineering starting point. The 18 valve-matrix pilot runs (1 November) separated the two pipes by flow imbalance (about 3.5–6.3 % on the non-leak pipe, 22.5–24.4 % on the leak pipe). Pressure and vibration *telemetry summaries* did not separate them consistently. The only paired waveform recordings (leak pipe, V2, 1 November) all failed the clock-drift check, and no non-leak waveform baseline exists, so nothing in V, T or P has been measured against a leak. A software test shows how the app behaves for given readings. It does not show that the app detects physical leaks accurately.

The live classifier runs in the Flutter app (`lib/core/detection/`, `lib/core/monitoring/`). The ESP32 firmware only acquires and uploads readings; no classification logic was added to it. The undeployed Cloud Function in `functions/` is unchanged and still uses its older policy (see [Differences from the server function](#differences-from-the-server-function)).

## Data path

```
ESP32 ──~5 s──▶ RTDB water_monitoring/current ─────────▶ TelemetryService ─┐
capture tool ─▶ RTDB water_monitoring/tdoa/latest ──────┐                  │
technician ───▶ RTDB water_monitoring/tdoa/calibration ─┴▶ TdoaService ────┤
                                                                           │
                              MonitoringService (follows the signed-in account)
                                                                           │
  waveforms ─▶ VibrationEvidenceTracker (V, T) ──┐
  frames ────▶ FrameGate ─▶ FlowInterval ─▶ LeakClassifier ─▶ SustainedTracker ─▶ IncidentPolicy
              (dedup/order/  (matched      (V, T, F, P →      (rule timers on      (one incident
               staleness)     interval)     level)             acquisition time)    per segment)
                                                                           │
                       LocalMonitoringStore (device-local, per account/household)
```

`MonitoringEngine` (pure Dart, no Firebase or widgets) runs the pipeline. Frames advance confirmation; waveform recordings only update the V and T evidence the next frame is classified with. Time and the open incident are injected, so every behaviour is unit-tested.

**Hardware limitation.** `tuberya_final.ino` uploads 5 s vibration *summaries* (RMS of unsigned |‖a‖ − g|, sampled at ~50 Hz). They carry no timing, so they cannot provide TDOA or be compared with a waveform baseline, and the classifier never uses them as evidence. Until compatible paired recordings are uploaded ([tdoa_data_contract.md](tdoa_data_contract.md); the serial capture path is in [waveform_capture.md](waveform_capture.md)), V and T are reported **unavailable**. The app can still open a **Suspected Leak** from sustained flow loss (F), but never **Leak Detected**. No synthetic live data and no location estimate is ever manufactured.

## What the firmware sends, and what the app uses

| Payload field | Meaning | Used as |
|---|---|---|
| `flow_in` / `flow_out` `.flow_rate_lpm` | Pulse count over the ~20 ms sampling interval × 60/450. One pulse ≈ 6.7 L/min. | Shown for traceability only. Too coarse to be leak evidence. |
| `flow_in` / `flow_out` `.total_liters` | Cumulative pulses since boot ÷ 450. Resets on reboot. | Interval-average flow (below). |
| `device.uptime_ms` | Board `millis()` when the payload was built. | Interval length; acquisition time and continuity; reboot detection; frame identity. |
| `timestamp` | Firebase server time of the write. | Observation time, ordering, staleness, delivery gaps, inactive hours. Not used to time confirmation. |
| `pressure.pressure_psi`, `.available` | 0–5 V transmitter, negative values clamped to 0. `available` is hard-coded true. | P, against the condition's measured baseline. |
| `vibration_a/b.rms_m_s2`, `.available` | RMS of \|‖a‖ − g\| over the upload window, m/s². | **Display only.** Never vibration evidence. |
| `sensor_health.*` | Flow and pressure flags are hard-coded true. | Recorded only; not proof of connection. |

### Interval-average flow

For two consecutive accepted frames P and C:

    Δt   = C.uptime_ms − P.uptime_ms            (board clock, not upload or receipt time)
    Qin  = (C.flow_in.total_liters  − P.flow_in.total_liters)  / Δt[min]
    Qout = (C.flow_out.total_liters − P.flow_out.total_liters) / Δt[min]

Both totals are sampled together in `updateFlowMeasurements()`, so Qin and Qout cover the same interval. No average is produced, and the result is labelled, when:

| Condition | Status |
|---|---|
| No earlier frame | `firstFrame` |
| A total or uptime missing/invalid in either frame | `missingCounters` |
| Uptime decreased (reboot) | `reboot` — breaks the sustained streak |
| A total decreased without a reboot | `counterDecrease` — breaks the streak |
| Same uptime (duplicate) | `duplicate` |
| Δt > 6 s acquisition limit, or server-time gap > continuity gap | `gap` — breaks the streak; never averaged across |
| Δt < 1 s | `tooShort` |

Resolution: totals are printed with 3 decimals (0.001 L), about ±0.012 L/min over 5 s. The firmware stores totals as 32-bit floats, so resolution degrades above roughly 8,000–16,000 L since boot. The uptime sample can lead the counter sample by up to one sensor loop (~20 ms, <1 % of 5 s).

### Data quality

Each numeric field becomes a `Measurement` with a quality: `valid`, `missing`, `malformed`, `nonFinite`, `negative` or `unavailable`. Invalid readings are never converted to zero. A measured zero stays valid. The firmware writes JSON `null` for NaN/Infinity and Realtime Database drops null keys, so a non-finite board reading arrives as `missing`. The raw payload is kept on each frame.

## Factors (one reading)

### V — abnormal vibration (paired raw waveforms only)

For the latest fresh paired recording:

    rms_X = √( mean( (s_X[i] − mean(s_X))² ) )      for each sensor X ∈ {A, B}
    V present ⇔ rms_A > P99_A  or  rms_B > P99_B

`P99_X` is that sensor's own 99th percentile of the same processed RMS over measured **non-leak** recordings for the **same operating condition**. The processing (`mean_removed_rms_v1`) uses the signed single-axis samples with each recording's own mean removed, over the whole recording window. The app applies no further filtering.

Baselines and live recordings must match on device, sensor IDs, axis, sample rate, window length (sample count) and accelerometer filter, and the baseline must declare the same processing. A mismatch, a missing baseline, or a recording that does not declare its operating condition makes V **unavailable**, with the reason; no value is ever filled in. One sensor above its own P99 is enough for V, but V on its own is never a leak.

### T — reliable TDOA

The existing `TdoaProcessor` checks timing, overlap, signal energy, ambiguity and physical delay. On top of that, T needs:

- correlation score ≥ 0.60. This measures how similar the waveforms are, **not** the probability of a leak;
- secondary ÷ main correlation-peak ratio ≤ 0.80;
- **three fresh, consecutive, non-overlapping** recordings that each pass, with location estimates that agree within the consistency tolerance.

**Consistency tolerance:**

    tolerance = max(location_tolerance_min_m, location_tolerance_samples × v / (2·fs))

`v / (2·fs)` is how far one sample of delay error moves the estimate: the finest step the rig can resolve before sub-sample interpolation. The default is 2 samples, for example 0.5 m at 500 m/s and 1 kHz. Both terms are configurable. A recording whose estimate falls outside the tolerance restarts confirmation from itself.

Only a new `recording_id` can advance T. Repeated database events, calibration edits and UI refreshes never do. These all restart the sequence:

- a recording that overlaps or precedes the previous one, on the device clock or on capture time;
- more than 10 s between recordings;
- a change of device or clock, or a device clock restart (reboot);
- a rejected recording, or an incompatible upload.

A correlated source is not necessarily a leak.

### F — supporting flow imbalance

    D = Qin − Qout    (interval averages from cumulative totals, board uptime clock)
    F present ⇔ D > 0.3 L/min  and  D > 0.10 × Qin

Both boundaries are strict. The interval averages come from changes in `total_liters` over the board's `uptime_ms` difference, never from the firmware's ~20 ms `flow_rate_lpm` snapshots or from upload timing (see [Interval-average flow](#interval-average-flow)).

- **Outlet at zero while the inlet flows** (with D over the thresholds) is **ambiguous**. It may be a leak or a disconnected outlet sensor, because the firmware always reports flow health as true. It is reported and counts toward a Hydraulic Warning, but is never used to confirm a leak.
- **Outlet exceeding inlet** beyond the household's flow tolerance (`max(a, r × max(Qin, Qout))`, default 0.5 L/min / 10 %) is a **sensor or calibration warning**, not evidence.

### P — supporting pressure drop

    drop = mean_baseline − P
    P present ⇔ drop > max(0.30 PSI, 3 × σ_baseline)

`mean_baseline` and `σ_baseline` are measured non-leak line pressure for the **current operating condition**, taken from the baseline of the latest fresh recording.

P is **unavailable** when:

- the pressure reading is missing, or the sensor reports itself unavailable;
- the baseline has no pressure values;
- the condition is unknown, because no fresh recording declares one.

**0 PSI at the transmitter clamp floor is ambiguous**: no line pressure and a disconnected transmitter look the same. The legacy 70 PSI placeholder in `alert_thresholds` is not used by this policy.

### Combinations

| Factors | Level | Confirmation |
|---|---|---|
| V + T + F + P | **Leak Detected** with hydraulic corroboration | sustained **15 s** |
| V + T + F | **Leak Detected** | sustained **30 s** |
| V + T + P, no F | **Suspected Leak**. Pressure-only support is not promoted until it is validated on the rig. | sustained duration (30 s) |
| V + T, no F or P | **Suspected Leak** | sustained duration (30 s) |
| F (with or without V), no reliable T | **Suspected Leak** from flow loss: opens an incident and alerts; never promoted to Leak Detected without V + T (team decision, 1 November 2026) | sustained duration (30 s) |
| V, no reliable T, no F | **Vibration Anomaly**: localization unavailable (advisory) | sustained duration |
| P (or ambiguous F), no V and no F | **Hydraulic Warning**: not vibration-confirmed (advisory) | sustained duration |
| V evaluated and normal, no F or P | **Normal** | — |
| V unavailable, no F or P | **Insufficient Data** | — |

The advisory levels are shown on the dashboard, but they never open, escalate or resolve an incident, and they never count as recovery for rearm. The household's inactive-hours sensitivity does not change these thresholds.

Every result records:

- the factor statuses, values and thresholds;
- the waveform evidence: baseline identity, recording IDs and times, location and its spread, and TDOA validation status;
- the algorithm version (`vibration-tdoa-v1`);
- the configuration version (`cfg-…`);
- the vibration setup version (`vib-…`), a hash of the policy, baselines, calibration and TDOA thresholds.

Leak Detected is an application classification. It is not an independently verified physical leak.

### Policy settings and baselines

Both live in the technician-written `water_monitoring/tdoa/calibration` node (format in [tdoa_data_contract.md](tdoa_data_contract.md#5-calibration-node)):

| `detection_policy` key | Default | Meaning |
|---|---|---|
| `min_correlation_score` | 0.60 | T |
| `max_secondary_peak_ratio` | 0.80 | T |
| `required_recordings` | 3 | T |
| `location_tolerance_samples`, `location_tolerance_min_m` | 2, 0 m | T consistency |
| `flow_min_imbalance_lpm`, `flow_min_imbalance_fraction` | 0.3, 0.10 | F. Lowered on 1 November 2026 from 1.0 L/min and 15 % (team decision): at that day's weak supply (about 2.5 L/min) the leak loss was 0.37–0.55 L/min, 14.7–19 %, and hovered around 15 %. The non-leak pipe's loss in the 18 pilot runs was 3.5–6.3 %. |
| `pressure_min_drop_psi`, `pressure_stddev_multiplier` | 0.30, 3 | P |
| `leak_confirmation_s`, `corroborated_leak_confirmation_s` | 30, 15 | Leak rules |
| `valve_settling_s` | 10 (minimum 10) | After a declared valve movement |
| `acquisition_continuity_limit_s` | 6 | Largest board-uptime gap between frames |
| `waveform_max_age_s`, `waveform_max_interval_s` | 10, 10 | Recording freshness; spacing of consecutive recordings |
| `validated` | false | Marks the policy as validated on the rig |

An invalid override falls back to these defaults with a reported problem, so a bad override never silently loosens detection.

## Sustained condition and incidents

| Setting | Default | Meaning |
|---|---|---|
| Leak confirmation | 30 s (V + T + F) / 15 s (V + T + F + P) | From the policy above. |
| Sustained duration | 30 s | For Suspected Leak and the advisory levels. |
| Acquisition continuity | 6 s | A longer board-uptime gap between frames ends every streak. |
| Continuity gap | 15 s | A longer *delivery* (server-time) gap also ends the streak. |
| Stale after | 30 s | A frame older than this (on Firebase server time) is stale and never classified. |
| Rearm | 60 s | Continuous normal readings needed before a cleared condition may notify again. |
| Settling window | 0 s | After start, resume or a configuration change, readings are shown but not counted. |
| Valve settling | 10 s | After a declared operating-condition change. |

**Acquisition time.** Confirmation is measured on the board's own uptime, anchored to the first frame of a continuous run. Upload delays (up to 36 s in the 1 November pilot) therefore neither stretch nor shrink a streak. Waveform timing (the device capture clock) and telemetry delivery timing (Firebase server time) are kept separate. Server time is used only for ordering, staleness, the delivery-gap check and inactive hours.

**Two leak timers.** V + T + F and V + T + F + P are timed independently. The 15 s timer starts only when pressure support appears, so time without it is never reused. Once Leak Detected is established, it stays established while V + T + F continues, even if P drops out.

**Valve movements.** The firmware cannot observe valve positions, and no valve event input exists. The only known valve movement is a change in the `operating_condition` declared in paired recordings. It restarts confirmation and starts the 10 s valve settling from that recording's capture time. Physical valve movements that are not declared are not detected.

Lifecycle rules (`SustainedTracker`, `IncidentPolicy`):

1. A streak advances only on accepted frames. Duplicates (same server time and uptime), out-of-order frames, undated frames and stale frames are rejected and never counted. Refresh timers and UI rebuilds only re-check freshness.
2. A streak ends on any of these, and streaks are never persisted, so a restart cannot continue an interrupted streak:
   - missing data, or a stale or missing recording;
   - an acquisition or delivery gap, a reboot, or a counter decrease;
   - Insufficient Data, or pause and resume;
   - a configuration change (different `cfg-` version);
   - a changed vibration setup (different `vib-` version: baselines, policy, calibration or TDOA thresholds);
   - a declared condition change, or an app restart.
3. There is one active incident per segment. A sustained Suspected Leak opens one, and a sustained Leak Detected escalates it in place. The incident stores:
   - the classification evidence;
   - the triggered rule (`V+T+F` or `V+T+F+P`);
   - the TDOA location, only when T was confirmed. It is marked "awaiting hardware validation" until the calibration and thresholds are validated.
4. After a notification the tracker is disarmed. An unchanged condition does not notify or open a new incident until the readings have been normal for the rearm time. This includes a condition that persists after an administrator resolves the incident. Advisory readings do not count as recovery. Worsening to Leak Detected opens a new incident even when disarmed.
5. If the condition returns after a full recovery while the incident is still open, it records one recurrence and one inbox entry. Without a full recovery, it only refreshes `lastObservedAt`, at most once a minute.
6. Incidents never resolve on their own. Telemetry loss, staleness, restarts and valve closure all leave them open. Only an approved administrator can resolve one.

The rearm state is persisted per account and household, so a restart cannot re-alert for an unchanged condition.

## Where incidents and notifications live

Incidents and inbox entries created by the classifier are stored on the device (SharedPreferences), keyed by signed-in account and household, with bounded retention (200 incidents, 180 days for resolved ones; 100 inbox entries; 31 days of hourly observation aggregates). They are not synchronized to other devices or written to Firestore: the published rules deny client creation of `alerts` and inbox entries, and this milestone does not weaken them. See [shared_alert_design.md](shared_alert_design.md) for the future shared design.

Consequences:

- Each signed-in device keeps its own incidents. A resident's device incidents can only be resolved by an administrator signed in on that device.
- The app monitors while it is open and visible. On Android, with **Leak alerts on this phone** switched on, a foreground service takes over while the app is hidden or closed, including after a reboot, and posts a phone notification for each incident event ([background_alerts.md](background_alerts.md)). Only one of the two monitors is active at a time, so an incident is announced once. Elsewhere, and with the switch off, nothing detects leaks while the app is closed. In the app, notices are snack bars and inbox entries. None of these are FCM pushes.
- Previews follow the "Show details in push previews" privacy setting: with it off, notices say only that a condition needs attention.

## Configuration storage and compatibility

New settings are saved in `configs/{householdId}.detection` (schema version 1). Older documents without this map use the defaults above; the legacy `alert_thresholds.flow_suspect_lpm` / `flow_leak_lpm` (absolute inlet-flow levels for the server function) are kept, shown as legacy, and never reinterpreted as differential tolerances. An invalid saved map falls back to the defaults with a warning rather than loosening detection.

The published Firestore rules reject the new `detection` key until the updated `firestore.rules` in this repository is deployed. The app therefore saves in two writes: schedule and thresholds first (accepted today), then the detection map. If the second write is denied, the admin sees that only the first part was saved. Emulator checks for the updated rules: `tool/firestore_rules_check.mjs`.

Sensitivity settings change how the app evaluates readings. They do not change how often the ESP32 samples (~20 ms) or uploads (~5 s).

## Differences from the server function

| | App classifier (this document) | Server function (`functions/`, undeployed) |
|---|---|---|
| Primary evidence | Paired waveforms: V against per-sensor P99 baselines, confirmed T | Telemetry RMS summary at leak level |
| Flow evidence | Qin − Qout > 0.3 L/min and > 10 %, interval averages; alone it opens a Suspected Leak, and with V + T it supports Leak Detected | Inlet `flow_rate_lpm` only, inactive hours only |
| Leak Detected | V + T + F (30 s) or V + T + F + P (15 s) | Any two of flow, pressure, vibration at leak level |
| Sustained | Acquisition (board uptime) time, with gap breaks | 3 consecutive invocations, no gap check |
| Duplicates / order | Rejected | Counted (review finding P1, still open in the backend) |
| Missing data | Insufficient Data | An empty frame evaluates as normal (review finding, still open in the backend) |

The backend was not rewritten in this milestone.

## Offline ML evaluation

`ml/` evaluates, offline, whether models trained on independently labelled trials improve on the static threshold baseline. The live app uses only the rule-based policy above; no trained model is used in the app. `ml/train_leak_model.py` includes a fixed threshold baseline mirroring this policy, evaluated on the same held-out trials as the candidate models. Simulated data is labelled and never reported as hardware performance.
