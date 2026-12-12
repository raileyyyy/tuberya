# Physical test plan: rig recording, flow check and valve matrix

Status: plan, 1 November 2026. The 18-run valve-condition matrix was completed that day: non-leak pipe 9/9 conforming; leak pipe 3 conforming and 6 accepted with recording-side deviations (serial-only integrity failures with a complete Firebase copy). Results are in the run folders, not in this repository. Flow calibration and a pressure reference are still outstanding.

These tests record how the rig behaves. None of them is flow calibration (no volume is measured), and none is final leak-detection validation. The valve matrix is **pilot characterization**. It feeds later calibration and validation work listed under [deferred physical validation](milestone_checklist.md#deferred-physical-validation-and-infrastructure).

## Fixed for every run

| Item | Value |
|---|---|
| Firmware | `tuberya-final-flowsync-1` (frames carry `device.firmware_id`) |
| Calibration constants | 450 pulses/L on both channels; pressure 0.5–4.5 V → 0–1600 kPa, divider 1.5. Nominal, not calibrated. |
| Detection thresholds | Unchanged ([detection_policy.md](detection_policy.md)) |
| Leak opening | One fixed opening on the leak pipe, separate from the source valve. Same size, position and orientation in every leak-pipe run; never adjusted during a run. Photograph and describe it once; note any change and start a new plan revision. |

If the firmware, a constant, a threshold or the leak opening changes, earlier runs are not comparable with later ones. Record the change and restart the matrix.

## Tools

These are in [`tool/rig/`](../tool/rig/). They need PowerShell and Python 3; nothing else is installed.

| Tool | Use |
|---|---|
| `serial_capture.ps1 -BaseDir <Testing(CSV)> -TestName <name> -DurationS <s>` | Creates the run folder and records the serial port (COM5, 115200) without resetting the board. A file named `STOP` in the run folder ends it early. |
| `event_marker.ps1` | Run in a separate terminal during the capture. It writes one `events.csv` row per keypress, with the PC time of the keypress. A status line counts down to the earliest allowed time for the next valve step (60 s baseline, then 10 s settling + 90 s steady after `a`, then 70 s closed after `z`). A valve key pressed early is still recorded, with a warning. Keys: `o`/`a` valve open start/at target, `c`/`z` valve close start/fully closed, `1`/`0` start observing (water escaping / not escaping), `e` end observation, `n` note, `x` void previous event, `q` quit. |
| `trial_runner.ps1 -Mode Valve\|Taps\|Quiet` | `event_marker.ps1` with the same keys, countdowns and `events.csv` format, plus what the TDOA trials need: a beep when each countdown ends; `-Mode Taps -Location midpoint\|beyond_A\|beyond_B\|near_A\|near_B` (quiet lead-in, a beep every second to tap on, `tap_start`/`tap_end`, quiet tail); `-Mode Quiet -DurationS <s>` (hands off); `-Label`, `-Condition`, `-Location` recorded in a `trial` row; a `run_notes.md` stub on quit. It also works in `waveform_capture.py` session folders, which have no pre-roll. |
| `analyze_run.py <run> <template.csv> --label "<label>"` | Checks the recording, splits it into segments, applies leak labels, and writes `analysis.txt` and the CSV. It reads the database read-only through the `TUBERYA_DB_URL` environment variable, which is never written to a file. It refuses to overwrite earlier output. |

## Order of stages

Each stage must pass before the next starts.

1. **Recording verification.** A capture with no operator action.
   - **Pass (data integrity):**
     - the expected firmware ID and no reboot;
     - no repeated fragments or repeated uptimes, and no unexpected serial lines;
     - every serial frame matches its database frame and the reverse, and the pulse counts agree.
   - **Reported, not pass/fail:** the actual uptime intervals between frames, and the PC clock offset against an NTP server.
   - **Recording-check targets** (bench targets, not validated system requirements): the clock-corrected arrival-vs-server spread is ≤ 1 s, and the serial port is never silent for more than 6 s. A missed target is reviewed, not failed automatically.
   - Arrival-vs-server time compares two different events (the serial print reaching the PC, and the Firebase write reaching the server). It is not sensor acquisition delay.
2. **Functional flow check.** Water stopped → flowing through both sensors → stopped, with valve events marked.
   - **Pass:** both pulse counts increase during steady flow and stop increasing in the after-baseline.
   - The flow segment can be any convenient opening. No volume is measured.
3. **Valve-condition matrix** (pilot characterization, below).

The earlier no-flow check (31 Oct, 0 pulses on both channels) and the interrupted functional run (labelled INTERRUPTED — INCOMPLETE) do not count towards stages 2 or 3.

## Valve-condition matrix (pilot characterization)

Two setups × three source-valve conditions = six combinations.

| | V1: fully closed → slightly open | V2: normal operating opening | V3: fully open |
|---|---|---|---|
| **N: non-leak pipe** | N-V1 | N-V2 | N-V3 |
| **L: leak pipe** | L-V1 | L-V2 | L-V3 |

- **V1 slightly open** and **V2 normal operating opening** are marked positions. Before the first run, put an index mark on the valve body and matching marks on the handle for each position. Photograph both. For a multi-turn valve, also record the turns from fully closed. Check the handle is on the mark before each run.
- **V3 fully open** means the handle is at its open end stop. Call it "fully open", not measured maximum flow.
- **Repeats:** three runs of each combination, 18 runs in total. Run one setup as a block to limit pipe swaps. Record the valve-condition order used in each repeat. Repeat 1 on the non-leak pipe runs V1, V2, V3 in that order; shuffling the order in later repeats helps separate order effects from the valve condition.
- The 18 runs are labelled **PILOT CHARACTERIZATION — VALVE MATRIX**. They are not final detection validation. Any thresholds later derived from them need separate validation trials.

### One run

Every run has the same shape, so each condition gets a closed baseline before and after:

| Segment | Valve | Duration |
|---|---|---|
| Baseline before | Fully closed | 60 s planned |
| Opening transition | From the start of opening until 10 s after the handle reaches the target | As it happens, plus 10 s settling |
| Steady flow | At the target (V1, V2 or V3) | **90 s, counted from the end of the settling allowance** |
| Closing transition | From the start of closing until 10 s after fully closed | As it happens, plus 10 s settling |
| Baseline after | Fully closed | 60 s planned |

- **Valve movement times.** Mark each movement with the event marker: open start, at target, close start, fully closed. The analysis uses these recorded times, not the planned schedule. Start closing only after 10 s settling plus 90 s steady have passed since the handle reached the target. The analysis reports the actual steady length and flags one shorter than 90 s. (The steady period was 120 s in the first draft; it was set to 90 s on 1 November before any matrix run, so all runs use 90 s.)
- **The 10 s settling allowance is provisional.** The analysis lists every steady-flow interval's inlet and outlet rate (nominal L/min). If flow is still unstable after settling, record that in the run notes as it is. Don't change the allowance mid-matrix; revise it in a new plan revision based on the recorded data.
- **Frame intervals.** The board sends a frame every ~5 s. A frame interval counts towards a segment only if it lies wholly inside it. Intervals that straddle an edge are reported as "boundary" and never counted as steady flow or baseline.
- **Invalid runs.** Mark the run INVALID in its notes, keep all its data, and repeat it if any of these happen:
  - data integrity fails, including a reboot or the wrong firmware ID;
  - the valve events are incomplete or out of order;
  - the handle is found off its mark;
  - the leak opening was disturbed;
  - the run was stopped early.

## Leak status (`leakage_flag`)

`leakage_flag` records **which pipe was installed** (team decision, 1 November 2026, replacing the earlier observed-escaping-water rule). It never comes from detector or app output.

| Value | Meaning |
|---|---|
| `0` | The non-leak pipe was installed for the whole run |
| `1` | The leak pipe, with its fixed opening, was installed for the whole run. This includes the closed-valve periods, when no water flows through the opening. |

- **The generated CSV keeps `leakage_flag` blank** and is never edited. `tool/rig/label_by_setup.py` writes `<run folder>_labelled.csv` next to it, identical except for the last column. Use the labelled copy for analysis.
- **The setup is taken from the folder name** (`matrix_N-…` → 0, `matrix_L-…` → 1) and recorded in the run notes.
- **A `1` with the valve closed** means only that the leak pipe was installed. No flow-based detector can see a leak without flow, so closed-valve rows should be scored separately from flowing rows.
- **The leak opening's size and position are undetermined.** Detection results can be checked for whether a leak exists between the inlet and outlet sensors, not for where it is.
- Earlier runs with an observation-based `events.csv` (`leak_obs_start`/`leak_obs_end`) have none recorded, so nothing is lost by the change.

## Detector performance (optional, recorded separately)

If the app's behaviour is recorded during a run:
- keep the app in the foreground on the device for the whole run, because it monitors only while open and visible;
- save its decisions (level shown, with time) and incident times (opened, escalated) in `app_observations.csv` in the run folder, noting the device and its clock;
- screenshots go in the same folder.

App output is never copied into `leakage_flag` or the seven-column CSV. Pilot runs describe detector behaviour; they don't score it as validation.

## Records for each run

Each run has its own folder under `C:\Users\rhonn\OneDrive\Desktop\Aidan\Tuberya\Testing(CSV)\`, named `YYYY-MM-DD_HH-mm-ss_<test>`. Examples: `…_recording-verification`, `…_functional-flow-check`, `…_matrix_N-V2_r1`. A folder is never reused or overwritten. Folders contain no Wi-Fi or database credentials.

| File | Content |
|---|---|
| `serial_raw.txt` | Every serial byte exactly as received |
| `serial_lines.log` | Each serial line with its PC receive time |
| `serial_chunks.csv` | Time and size of each serial read |
| `capture_meta.txt` | Port settings, start and end times, how the capture ended |
| `events.csv` | `pc_time,event,value,note`: valve movements, observation periods, notes, voids |
| `db_frames.json` | Read-only copy of the database frames in the run window |
| `analysis.txt` | Label, integrity checks, timing report, segments, pulse increments and rates, leak labels, and each CSV row's segment |
| `<folder name>.csv` | Export in the seven-column template, first column `timestamp_local` |
| `run_notes.md` | Label, setup (pipe), valve condition, repeat number, observer and method, deviations, instability notes |
| `app_observations.csv` | Only if detector behaviour is recorded |

### CSV export

The header comes from `tuberya_testing_template.csv`, with the first column renamed from `timestamp_ms` to `timestamp_local`:

`timestamp_local,inlet_total_l,outlet_total_l,pressure_psi,vibration_a_rms_m_s2,vibration_b_rms_m_s2,leakage_flag`

| Column | Source |
|---|---|
| `timestamp_local` | Firebase server timestamp of the frame in Asia/Taipei time (fixed UTC+08:00), to the millisecond, e.g. `2026-11-01 00:18:23.123+08:00`. The original epoch-ms value stays in `db_frames.json` (`timestamp`) and is listed beside each row's segment in `analysis.txt`. |
| `inlet_total_l`, `outlet_total_l` | `flow_in` / `flow_out` `.total_liters`. Nominal 450 pulses/L, not calibrated. Exact counts are in `db_frames.json` (`pulse_count`). |
| `pressure_psi` | `pressure.pressure_psi`. Not verified against a reference gauge; 0 is the firmware's clamp floor. |
| `vibration_a_rms_m_s2`, `vibration_b_rms_m_s2` | `vibration_a` / `vibration_b` `.rms_m_s2` |
| `leakage_flag` | Observed escaping water, as defined above |

Values that are missing, null, or marked `available: false` are left blank, never zero. The CSV has no column for segment labels, so `analysis.txt` lists them by `timestamp_local` and the raw epoch-ms timestamp.

## What each run reports

- Pulse increments per segment for inlet and outlet, plus the boundary intervals.
- Whether both counts increase in steady flow and stop in the after-baseline.
- Steady-flow interval rates, nominal and uncalibrated, so instability can be documented.
- Pressure and vibration ranges per segment, as recorded and uncalibrated.
- Any deviation from this plan.

Each run's label is one of: RECORDING VERIFICATION, FUNCTIONAL FLOW CHECK, or PILOT CHARACTERIZATION — VALVE MATRIX. None of them is calibration or final leak-detection validation.
