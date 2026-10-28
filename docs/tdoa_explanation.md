# How TDOA leak localization works in TuBerya

**Date:** 29 October 2026
**Status:** Implemented in the app and tested on simulated recordings only. It has never run on data from the TuBerya sensors, and its accuracy on a real pipe is unknown. Section 8 explains why it cannot be relied on yet.
**Technical reference:** [tdoa_data_contract.md](tdoa_data_contract.md) has the full data format, firmware changes and validation plan. This document explains the idea and the current limits in plain language.

> **In short.** A leak makes the pipe vibrate. The vibration travels along the pipe and reaches the nearer sensor first. TDOA (Time Difference of Arrival) measures how much later it reaches the other sensor, and turns that delay into a distance. The app can do this calculation, but the ESP32 does not yet send the kind of recording it needs, the pipe has not been calibrated, and the settings were tuned on simulated data. Until that changes, TDOA results must not be treated as real leak locations.

---

## 1. The idea

Water escaping through a crack or hole makes the pipe wall vibrate. That vibration spreads along the pipe in both directions at a fixed speed, the **propagation speed** `v`.

TuBerya puts two vibration sensors on the same pipe segment: **Sensor A** at one end and **Sensor B** at the other, a distance `L` apart. If the leak is closer to A, the vibration reaches A first and B a little later. If it is closer to B, the opposite happens. If it is exactly in the middle, both sensors feel it at the same moment.

```text
   Sensor A                     leak                                Sensor B
      ●─────────── x ─────────────◆──────────────── L − x ────────────────●
      ← vibration reaches A after x / v      vibration reaches B after (L − x) / v →
```

So the **difference** in arrival times tells us where the leak is. We never need to know when the leak started, only how far apart the two arrivals are.

---

## 2. Where TDOA sits in TuBerya

| Part | Role in TDOA |
|---|---|
| Two MPU6050 accelerometers (Sensor A, Sensor B) | Record the pipe's vibration at each end of the segment |
| ESP32 (`tuberya_final.ino`) | Reads both sensors and uploads to Firebase Realtime Database |
| `water_monitoring/tdoa/latest` | Where a paired recording from both sensors is expected |
| `water_monitoring/tdoa/calibration` | Where the measured spacing, wave speed and timing correction are expected |
| App: [tdoa_processor.dart](../lib/core/tdoa/tdoa_processor.dart) | Does the calculation |
| App: Admin → **Analysis** → **Leak Localization** | Shows the result |

**What TDOA does not do.** TDOA does not decide whether there is a leak. Leak detection (Normal, Suspect, Leak Detected) comes from the difference between inlet and outlet flow, backed up by pressure and vibration level ([detection_policy.md](detection_policy.md)). TDOA only answers the next question: *where along the segment* is the leak? Detection works without it.

---

## 3. From a delay to a position

### Sign convention

The app always measures the delay the same way:

```text
delay = (time the vibration reached B) − (time it reached A)
```

| Delay | Meaning |
|---|---|
| Positive | Reached A first, so the leak is closer to **A** |
| Zero | Reached both at once, so the leak is at the **midpoint** |
| Negative | Reached B first, so the leak is closer to **B** |

### Formula

For a leak `x` metres from A:

```text
delay          = (L − x)/v − x/v  =  (L − 2x)/v

distanceFromA  = (L − v · delay) / 2
distanceFromB  = L − distanceFromA
```

Because the leak must be somewhere between the sensors (`0 ≤ x ≤ L`), the delay can never be larger than `L / v` in either direction. The app uses this as a sanity check and only searches delays inside that range.

### Worked example (simulated values)

The simulation uses a 10 m segment and a wave speed of 500 m/s. These are made-up numbers for testing, not TuBerya measurements.

- Largest possible delay: `L / v = 10 / 500 = 0.020 s` (20 ms).
- The app measures a delay of **+9.23 ms**, so the leak is closer to A.
- `distanceFromA = (10 − 500 × 0.00923) / 2 = (10 − 4.615) / 2 ≈ 2.69 m`
- `distanceFromB = 10 − 2.69 = 7.31 m`

The simulated leak was placed at 2.70 m, so the estimate is about 1 cm off.

---

## 4. How the app measures the delay

The hard part is not the formula. It is finding the delay from two noisy vibration recordings. The app does this in [TdoaProcessor.analyze](../lib/core/tdoa/tdoa_processor.dart), in four stages.

### Stage 1: Check the inputs

Before doing any maths, the app checks that:

- both recordings exist, have the same number of samples, and contain only real numbers;
- both sensors recorded the same axis (for example, both `z`);
- the sampling rate, sensor spacing and wave speed are positive numbers;
- the two recordings started within 5 ms of each other, so they came from the same capture;
- no samples were dropped;
- the sampling is fast enough. The possible delay range `±L/v` must span at least 4 samples, otherwise the app could only ever answer "at A", "middle" or "at B".

### Stage 2: Clean the signals

Each recording has gravity and the sensor's tilt in it, which are constant and say nothing about the leak. The app subtracts each recording's average so only the vibration is left. If either sensor is then almost flat (too little vibration to compare), the recording is rejected.

### Stage 3: Compare the two recordings (cross-correlation)

Picture both recordings printed on transparent strips. Lay B's strip over A's and slide it a little to the left or right. At each shift, score how well the wiggles line up, from −1 (opposite) through 0 (unrelated) to 1 (identical). The shift with the best score is the delay.

That is **normalized cross-correlation**:

```text
              Σ a[i] · b[i + k]
   r(k) = ───────────────────────────
           √( Σ a[i]²  ·  Σ b[i + k]² )
```

- `k` is the shift in samples. Only shifts inside `±L/v` are tried.
- Dividing by the energy of both signals means a weak but well-matched signal still scores high. Distance and attenuation do not hide the match.
- The best shift is a whole number of samples. The app then fits a small curve (a parabola) through the best score and its two neighbours to estimate the delay between samples.

### Stage 4: Decide whether to trust the answer

The app turns the best shift into seconds, corrects for the known gap between the two recordings' start times and for any calibrated timing bias, then applies the formula from section 3. It only reports a location if the answer passes these checks:

- **Score high enough.** The best match must score at least 0.5. Otherwise the two sensors are not hearing the same thing.
- **One clear winner.** No other shift may score more than 0.8 of the best. A steady hum, such as a pump, matches equally well at several shifts, so it cannot give one answer.
- **Not at the edge.** If the best match sits at the very edge of the allowed range, the true delay is probably outside it, which points to wrong spacing, speed or timing.
- **Physically possible.** The delay may not exceed `L/v` by more than one sample.

> The correlation score measures how similar the two recordings are at the best alignment. It is **not** the probability that a leak exists, and the app never presents it as one.

---

## 5. When the app refuses to give a location

The app prefers no answer over a wrong one. Every refusal comes with a reason.

| Reason shown | What it means in plain words |
|---|---|
| Missing data | One sensor's recording is absent or the sensor was unavailable |
| Malformed data | Broken numbers, different lengths, different axes, or a badly formed upload |
| Invalid configuration | Spacing, speed or a setting is missing or nonsensical |
| Invalid timing | Sampling too slow, recordings started too far apart, timestamps missing, or samples dropped |
| Insufficient overlap | The recording is too short for the delays being searched |
| Insufficient signal energy | A sensor recorded almost nothing (detached, stuck or silent) |
| Low correlation | The two sensors are not hearing a common source |
| Ambiguous peak | Several delays fit almost equally well |
| Peak at search boundary | The answer is at the edge of the possible range |
| Physically impossible result | The delay is longer than a leak between the sensors could produce |

---

## 6. What the user sees

**Admin → Analysis → Leak Localization** has two modes.

**Live sensors** reads Firebase and shows one of these states:

| State | When |
|---|---|
| Checking for sensor recordings… | Waiting for the first response from the database |
| Live measurements unavailable | The database cannot be reached |
| Waiting for compatible sensor recordings | Nothing usable at `tdoa/latest`. **This is what it shows today**, because the firmware does not send paired recordings |
| Calibration required | A recording arrived, but spacing and speed have not been entered |
| Location estimated / Rejected | A recording was processed. Live results also carry **Awaiting hardware validation** until the calibration and thresholds are marked as checked on the rig |

**Simulation** generates test recordings inside the app. Every result is labelled **Simulated result** and shows the true simulated source next to the estimate. Simulated recordings are never written to Firebase or mixed with live data.

**Alerts and reports** always name the monitored segment. When there is no TDOA estimate, which is every case today, they say: *"TDOA localization unavailable: no compatible paired vibration recording. The alert identifies the segment only."*

---

## 7. What the simulation shows

Output of `dart run tool/tdoa_simulation.dart` (10 m spacing, 500 m/s, 1,000 samples per second, 2,048 samples, all illustrative):

| Scenario | Simulated truth | App result |
|---|---|---|
| Source closer to A | 2.70 m from A | 2.69 m from A (score 0.93) |
| Source at midpoint | 5.00 m from A | 4.99 m from A (score 0.87) |
| Source closer to B | 7.60 m from A | 7.61 m from A (score 0.93) |
| Noise only | No common source | Rejected: low correlation |
| Periodic hum (100 Hz) | 3.00 m from A | Rejected: ambiguous peak |
| Flat Sensor B | 4.00 m from A | Rejected: insufficient signal energy |
| Sensor B missing | 4.00 m from A | Rejected: missing data |
| Corrupted samples | 4.00 m from A | Rejected: malformed data |
| Misaligned timing (40 ms) | 4.00 m from A | Rejected: invalid timing |
| Impossible delay (true speed 450 m/s) | 0.20 m from A | Rejected: physically impossible |

Every scenario behaves as designed. This shows the code follows the method correctly. It does **not** show that the method will be accurate on the TuBerya pipe. Section 8 explains the difference.

---

## 8. Why we can't rely on TDOA yet

The TDOA software is complete and tested, but it has only ever been tested against data the project generated itself. No recording from the real sensors has passed through it, no part of the real pipe has been measured, and every setting is a placeholder. The reasons are below.

### 8.1 There is no real data to run it on

TDOA needs two **waveforms**: thousands of signed vibration samples per sensor, taken at the same time, with timestamps. The current firmware sends something else. Every 5 seconds it uploads, for each sensor:

| What the firmware sends | Why TDOA cannot use it |
|---|---|
| RMS and peak vibration over 5 s | One number per window. It has no timing, so no delay can be measured from it |
| The single most recent sample | One point every 5 s is not a waveform |
| Firebase upload time | Shared by both sensors. It says when the data was uploaded, not when the vibration arrived at A or B |

The firmware also has these blockers:

- **It samples at 50 Hz** (one sample every 20 ms). In the simulated geometry, the whole possible delay range (±20 ms) fits inside a **single sample**, so the app could only say "at A", "middle" or "at B". The app rejects this case, and a test checks that it does.
- **It discards the direction of motion.** It uploads `|magnitude − g|`, an unsigned value. Cross-correlation needs signed values along one axis.
- **Its 44 Hz filter cuts off most of the signal.** The simulated leak vibration spans 30–250 Hz. With the current filter setting, most of that band never reaches the ESP32.
- **It does not record when each sensor was read.** A and B are read one after the other, and the gap is never stored.

So the live panel shows **"Waiting for compatible sensor recordings"**, and every TDOA result produced so far came from the simulator.

### 8.2 The calibration values do not exist

The formula needs three numbers that can only come from measurements on the installed pipe:

| Value | Why it matters | Status |
|---|---|---|
| Sensor spacing `L` | Sets the scale of every answer | Not measured |
| Wave speed `v` | Depends on pipe material, diameter, wall thickness and the water. The app has no default on purpose | Not measured |
| Timing bias | A constant delay the timestamps do not capture (for example, one sensor's reading path being slower) | Not measured |

Errors in these values move the answer directly:

- **Timing.** Each millisecond of timing error moves the estimate by `v × 0.001 / 2`. At 500 m/s that is **0.25 m per millisecond**. An unmeasured 2 ms bias would shift every result by 0.5 m.
- **Wave speed.** In the simulated setup, if the real speed were 450 m/s but the app assumed 500 m/s, a leak at 2.70 m from A would be reported at about **2.44 m**. Closer to a sensor, the same mistake makes the app reject the recording as "physically impossible" (the last simulation scenario shows this).
- **Sampling rate.** One sample of delay error equals `v / (2 × sampling rate)` metres. At 1,000 samples per second and 500 m/s that is 0.25 m. At the firmware's current 50 samples per second it is **5 m**, half of the simulated segment. The MPU6050 cannot output more than 1,000 samples per second, so this limit cannot be pushed much further with the current sensors.

Until spacing and speed are entered, the live panel shows **"Calibration required"** and calculates nothing.

### 8.3 The thresholds were tuned on simulated data

Every accept/reject setting is marked **provisional** in [tdoa_config.dart](../lib/core/tdoa/tdoa_config.dart). They were chosen so the simulated scenarios behave sensibly, not from real recordings.

| Setting | Current value | What we do not know yet |
|---|---|---|
| Minimum vibration level | 0.0012 m/s² (one sensor count) | The real noise floor of the sensors on the pipe, which is higher |
| Minimum correlation score | 0.5 | What scores real leaks, taps and household noise actually produce |
| Maximum competing-peak ratio | 0.8 | How often pumps, fittings and echoes create competing peaks |
| Maximum start gap between sensors | 5 ms | The real gap on the ESP32 |
| Minimum samples across `±L/v` | 4 | Whether 4 is enough on this pipe |

Without labelled recordings (known leak, known tap, no leak), there is no way to know how often these settings would **accept a wrong location** or **reject a good one**.

### 8.4 The simulation tests the code, not the pipe

The simulator builds its recordings from the same simple picture the algorithm assumes: a straight pipe, one wave speed, the same waveform reaching both sensors, independent sensor noise and a perfect shared clock. Feeding those recordings to the algorithm shows that the code implements the method correctly. It cannot show that the method fits the real pipe, because the test data was built to fit the method. The 1 cm accuracy in section 7 comes from this match, not from anything the pipe has shown.

A real pipe adds effects the simulator leaves out:

- **Echoes** from joints, elbows, valves and pipe ends, which can create false matches at the wrong delay.
- **The vibration changing shape as it travels.** Different frequencies fade at different rates, so the two sensors do not hear exactly the same waveform.
- **Household and pump noise** reaching both sensors. Only one steady 100 Hz hum is simulated.
- **Each MPU6050 running on its own internal clock.** Reading them from the ESP32 adds timing uncertainty of up to one internal sample period per sensor, and that error can drift during a capture. A constant offset can be calibrated out. Jitter and drift cannot.
- **How each sensor is mounted.** Loose or uneven mounting changes what each sensor picks up.
- **What a real leak in this pipe sounds like.** No one has recorded one yet.

### 8.5 What has been tested and what has not

| Tested (in `test/tdoa/` and the simulator) | Not tested |
|---|---|
| The position formula and sign convention | Any recording from the real sensors |
| Finding the delay in simulated recordings | The wave speed of the TuBerya pipe |
| Correcting a known start gap and a known timing bias | The timing bias and jitter of the two MPU6050s |
| Rejecting missing, flat, corrupted, misaligned, ambiguous and impossible recordings | The sensors' noise floor on the pipe |
| Rejecting a real firmware upload as "not a paired recording" | Accuracy against leaks or taps at known positions |
| Rejecting the firmware's 50 Hz sampling as too slow | How often good recordings are rejected or wrong ones accepted |
| Labels in the panel (simulated, awaiting validation, rejected) | Behaviour with pumps, valves and normal household water use |

The left column shows the software is correct and fails safely. The right column is what would show it is **accurate**, and none of it has been measured.

### 8.6 What this means for the project now

- **Leak detection does not depend on TDOA.** Normal, Suspect and Leak Detected come from flow, pressure and vibration level. Removing TDOA would not change them.
- **Alerts identify the segment, not a point on it.** This is the honest answer until TDOA is validated.
- **Any location number in the app is labelled.** It is either **Simulated result** or **Awaiting hardware validation**. Neither should be quoted as a measured leak position.
- **Suggested wording for reports and presentations:** *"TDOA leak localization is implemented in the application and verified against simulated recordings. It has not been run on recordings from the TuBerya sensors, and its physical accuracy has not been measured."*

### 8.7 What has to happen before TDOA can be trusted

In order, each step depending on the one before:

1. **Change the firmware** to capture paired, signed, single-axis waveforms at a fixed fast rate, with a wider filter and a timestamp for each sensor, and upload them to `water_monitoring/tdoa/latest`. Keep the existing 5 s uploads as they are. ([Contract §6](tdoa_data_contract.md#6-required-firmware-changes))
2. **Measure the spacing** `L` along the pipe between the two sensor mounts.
3. **Measure the timing bias** by tapping exactly at the midpoint many times. The average delay is the bias, and the spread shows the timing jitter.
4. **Measure the wave speed** by tapping just outside the segment, beyond A and then beyond B, where the true delay is exactly `±L/v`.
5. **Measure the noise floor** with no flow and no taps, and set the minimum vibration level above it.
6. **Set the correlation thresholds** by comparing recordings with a known source against recordings with no source and with pump noise.
7. **Measure accuracy** with taps, then controlled leaks, at measured positions. Record the error and how often results are rejected.
8. **Only then** mark `hardware_validated` and `thresholds.validated` as `true` in the calibration node. Until both are `true`, the app keeps showing **Awaiting hardware validation**.

The full procedure is in [Contract §7](tdoa_data_contract.md#7-hardware-validation-plan).
