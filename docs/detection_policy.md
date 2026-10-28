# App leak classification: differential flow policy

Status: provisional software baseline, 29 October 2026. Every threshold below is a placeholder until controlled experiments on the rig. A software test shows how the app behaves for given readings; it does not show that the app detects physical leaks accurately.

The live classifier runs in the Flutter app (`lib/core/detection/`, `lib/core/monitoring/`). The ESP32 firmware only acquires and uploads readings; no classification logic was added to it. The undeployed Cloud Function in `functions/` is unchanged and still uses its older policy (see [Differences from the server function](#differences-from-the-server-function)).

## Data path

```
ESP32 ──~5 s──▶ RTDB water_monitoring/current ──▶ TelemetryService (one cancellable listener)
                                                     │
                                         MonitoringService (follows the signed-in account)
                                                     │
      FrameGate ─▶ FlowInterval ─▶ LeakClassifier ─▶ SustainedTracker ─▶ IncidentPolicy
     (dedup/order/   (matched        (one reading)      (sustained          (one incident
      staleness)      interval)                          condition, rearm)   per segment)
                                                     │
                       LocalMonitoringStore (device-local, per account/household/source)
```

`MonitoringEngine` (pure Dart, no Firebase or widgets) runs the pipeline. Time and the open incident are injected, so every behaviour is unit-tested.

## What the firmware sends, and what the app uses

| Payload field | Meaning | Used as |
|---|---|---|
| `flow_in` / `flow_out` `.flow_rate_lpm` | Pulse count over the ~20 ms sampling interval × 60/450. One pulse ≈ 6.7 L/min. | Shown for traceability only. Too coarse to be leak evidence. |
| `flow_in` / `flow_out` `.total_liters` | Cumulative pulses since boot ÷ 450. Resets on reboot. | Interval-average flow (below). |
| `device.uptime_ms` | Board `millis()` when the payload was built. | Interval length; reboot detection; frame identity. |
| `timestamp` | Firebase server time of the write. | Observation time, ordering, staleness, inactive hours. |
| `pressure.pressure_psi`, `.available` | 0–5 V transmitter, negative values clamped to 0. `available` is hard-coded true. | Pressure drop. |
| `vibration_a/b.rms_m_s2`, `.available` | RMS of \|‖a‖ − g\| over the upload window, m/s². | Vibration evidence. |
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
| Δt or server-time gap > continuity gap | `gap` — breaks the streak; never averaged across |
| Δt < 1 s | `tooShort` |

Resolution: totals are printed with 3 decimals (0.001 L), about ±0.012 L/min over 5 s. The firmware stores totals as 32-bit floats, so resolution degrades above roughly 8,000–16,000 L since boot. The uptime sample can lead the counter sample by up to one sensor loop (~20 ms, <1 % of 5 s).

### Data quality

Each numeric field becomes a `Measurement` with a quality: `valid`, `missing`, `malformed`, `nonFinite`, `negative` or `unavailable`. Invalid readings are never converted to zero. A measured zero stays valid. The firmware writes JSON `null` for NaN/Infinity and Realtime Database drops null keys, so a non-finite board reading arrives as `missing`. The raw payload is kept on each frame.

## Classifier (one reading)

### Flow balance (main evidence)

    D = Qin − Qout                         (signed; never its absolute value)
    T = max(a, r × max(Qin, Qout))

    present       ⇔  D  > T
    inconsistent  ⇔  −D > T     (outlet exceeds inlet: diagnostic, not leak evidence)
    absent        ⇔  |D| ≤ T    (the boundary D = T is within tolerance)

`a` is the absolute tolerance. It is the low-flow guard: as flow approaches zero the relative term vanishes and `a` remains, so near-zero flow cannot produce evidence from noise. `r` is the relative tolerance. With the defaults (a = 0.5 L/min, r = 10 %) the relative term takes over above 5 L/min.

A zero outlet reading while the inlet flows is flagged: a disconnected outlet sensor looks the same, because the firmware reports flow health as always true.

### Pressure drop

    drop = baseline − P;   present ⇔ drop ≥ evidence threshold

The baseline is explicit and configurable (default 70 PSI, a placeholder; measure the rig's real line pressure). A reading of exactly 0 PSI is the firmware clamp floor and cannot be told apart from a disconnected transmitter, so it is treated as unavailable with a diagnostic. "Strong" levels (`pressure_drop_leak_psi`, `vibration_leak_m_s2`) are reported in explanations only.

### Vibration

    present ⇔ max(RMS_A, RMS_B) ≥ evidence threshold

The two MPU6050s form one modality; one missing sensor makes the result partial, not unavailable.

### Inactive hours

During the household's inactive window, `a`, `r` and the pressure and vibration evidence thresholds are divided by the sensitivity multiplier (default 2×). Detection is never disabled outside the window. The window may cross midnight (22:00–06:00 by default) and is evaluated in the household time zone (Asia/Manila, a fixed UTC+08:00 offset; the Philippines has no daylight saving time), not the phone's zone.

### Policy

| Flow balance | Pressure drop | Vibration | Level |
|---|---|---|---|
| present | present | present | **Leak Detected** |
| present | any other | any other | **Suspect** |
| absent | present | present | **Suspect** |
| absent | any other | any other | **Normal** |
| unavailable / inconsistent | present | present | **Suspect** |
| unavailable / inconsistent | any other | any other | **Insufficient Data** |

Availability is reported separately: `complete` (all three modalities and both vibration sensors evaluated), `partial`, or `insufficient`. Every result records the evaluated readings, the effective thresholds, one reason per modality, what could not be evaluated, diagnostics, the algorithm version (`differential-flow-v1`), a configuration version (`cfg-xxxxxxxx`, a hash of every setting) and the telemetry source (live or simulation).

Leak Detected is an application classification. It is not an independently verified physical leak.

## Sustained condition and incidents

| Setting | Default | Meaning |
|---|---|---|
| Sustained duration | 30 s | An abnormal level must persist this long, measured between frame timestamps, before it is presented as sustained and an incident opens. |
| Continuity gap | 15 s | A longer spacing between frames ends the streak. |
| Stale after | 30 s | A frame older than this (on Firebase server time) is stale and never classified. |
| Rearm | 60 s | Continuous normal readings needed before a cleared condition may notify again. |
| Settling window | 0 s | After start, resume or a configuration change, readings are shown but not counted. |

Lifecycle rules (`SustainedTracker`, `IncidentPolicy`):

1. A streak advances only on accepted frames. Duplicates (same server time and uptime), out-of-order frames, undated frames and stale frames are rejected and never counted. Refresh timers and UI rebuilds only re-check freshness.
2. A streak ends on a gap, a reboot, a counter decrease, Insufficient Data, pause/resume, a configuration change (different `cfg-` version) or an app restart. Streaks are never persisted, so a restart cannot continue an interrupted streak.
3. One active incident per segment. A sustained Suspect opens one; a sustained Leak Detected escalates it in place.
4. After a notification the tracker is disarmed. An unchanged condition — including one that persists after an administrator resolves the incident — does not notify or open a new incident until the readings have been normal for the rearm time. Worsening to Leak Detected opens a new incident even when disarmed.
5. If the condition returns after a full recovery while the incident is still open, it records one recurrence and one inbox entry. Without a full recovery it only refreshes `lastObservedAt`, at most once a minute.
6. Incidents never resolve on their own. Telemetry loss, staleness and restarts leave them open. Only an approved administrator can resolve.

The rearm state is persisted per account, household and source so that a restart cannot re-alert for an unchanged condition.

Start-up note: until the second frame there is no flow interval. If pressure drop and vibration are both present on that first frame, it is Suspect; a sustained leak therefore opens as Suspect and escalates as soon as 30 s of flow-confirmed Leak Detected readings accumulate.

## Where incidents and notifications live

Incidents and inbox entries created by the classifier are stored on the device (SharedPreferences), keyed by signed-in account, household and live/simulation source, with bounded retention (200 incidents, 180 days for resolved ones; 100 inbox entries; 31 days of hourly observation aggregates). They are not synchronized to other devices or written to Firestore: the published rules deny client creation of `alerts` and inbox entries, and this milestone does not weaken them. See [shared_alert_design.md](shared_alert_design.md) for the future shared design.

Consequences:

- Each signed-in device keeps its own incidents. A resident's device incidents can only be resolved by an administrator signed in on that device.
- Monitoring runs only while the app is open and visible. It pauses in the background, and nothing detects leaks while the app is closed. Local incident notices are in-app snack bars and inbox entries, not FCM pushes.
- Previews follow the "Show details in push previews" privacy setting: with it off, notices say only that a condition needs attention.

## Configuration storage and compatibility

New settings are saved in `configs/{householdId}.detection` (schema version 1). Older documents without this map use the defaults above; the legacy `alert_thresholds.flow_suspect_lpm` / `flow_leak_lpm` (absolute inlet-flow levels for the server function) are kept, shown as legacy, and never reinterpreted as differential tolerances. An invalid saved map falls back to the defaults with a warning rather than loosening detection.

The published Firestore rules reject the new `detection` key until the updated `firestore.rules` in this repository is deployed. The app therefore saves in two writes: schedule and thresholds first (accepted today), then the detection map. If the second write is denied, the admin sees that only the first part was saved. Emulator checks for the updated rules: `tool/firestore_rules_check.mjs`.

Sensitivity settings change how the app evaluates readings. They do not change how often the ESP32 samples (~20 ms) or uploads (~5 s).

## Differences from the server function

| | App classifier (this document) | Server function (`functions/`, undeployed) |
|---|---|---|
| Flow evidence | Signed Qin − Qout from interval averages, all day | Inlet `flow_rate_lpm` only, inactive hours only |
| Leak Detected | Flow imbalance + pressure drop + vibration (three of three) | Any two of flow, pressure, vibration at leak level |
| Sustained | Duration between server timestamps, with gap breaks | 3 consecutive invocations, no gap check |
| Duplicates / order | Rejected | Counted (review finding P1, still open in the backend) |
| Missing data | Insufficient Data | An empty frame evaluates as normal (review finding, still open in the backend) |

The backend was not rewritten in this milestone.

## Offline ML evaluation

`ml/` evaluates, offline, whether models trained on independently labelled trials improve on the static threshold baseline. The live app uses only the static thresholds above; no trained model is used in the app. `ml/train_leak_model.py` includes a fixed threshold baseline mirroring this policy, evaluated on the same held-out trials as the candidate models. Simulated data is labelled and never reported as hardware performance.
