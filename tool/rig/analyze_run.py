"""Analyse one rig run recorded by serial_capture.ps1 and event_marker.ps1.

usage: python -I tool/rig/analyze_run.py <run_dir> <template.csv> --label LABEL
           [--settle-s 10] [--steady-target-s 90] [--db-json FILE]

Reads the run's serial files, events.csv (optional) and the database frames
for the capture window (fetched read-only from TUBERYA_DB_URL, or loaded from
--db-json), then writes into the run folder:
  db_frames.json       database frames in the window (when fetched)
  analysis.txt         integrity checks, timing, segments, leak labels
  <run folder>.csv     seven-column export; the template's header with
                       timestamp_ms renamed timestamp_local (Asia/Taipei)
It never overwrites these files and never writes the database URL.

Times: events are PC times, corrected to NTP time with the measured PC clock
offset. Frame snapshot times are estimated as uptime_ms plus the smallest
(server timestamp - uptime_ms) in the run, so they can be late by up to the
fastest upload latency.
"""
import argparse
import csv
import datetime as dt
import json
import os
import re
import socket
import statistics
import struct
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

FRAME = re.compile(
    r"^t=(\d+) ms \| Inlet: (\d+) pulses, ([\d.]+) L/min \| "
    r"Outlet: (\d+) pulses, ([\d.]+) L/min \| Pressure: ([\d.]+) kPa$")
KNOWN = re.compile(
    r"^(Firebase (current|history)Upload OK|Firebase not ready.*|"
    r"Firebase initialized|Wi-Fi connected, IP: .*|Starting Wi-Fi.*|"
    r"ESP32 Smart Water Monitoring System|Firmware: .*|Initializing sensors.*|"
    r"MPU6050 [AB] ready|WARNING.*|Flow interrupts.*|Initialization complete|"
    # tuberya-final-wifisetup-2: Wi-Fi setup hotspot and device id
    r"Device: .*|Wi-Fi setup: .*|Firebase (noAuthTask|wifiCommandRead|wifiCommandClear) OK|)$")
# Automatic TDOA capture lines (wavecap-2 / wifisetup-2). They do not touch the
# telemetry frames, so they are counted and reported, never integrity failures.
CAPTURE_LINE = re.compile(
    r"^(Waveform capture.*|Firebase tdoaUpload .*|@TW1 .*|"
    r"Firebase wifiCommand(Read|Clear) failed.*)$")
CAPTURE_PROBLEM = re.compile(r"failed|too large|not uploaded|ERR ")
PULSES_PER_LITER = 450.0  # nominal firmware constant, not calibrated
# Builds whose telemetry frames this analysis accepts. A run must come from
# exactly one of them (no firmware change mid-run).
EXPECTED_FIRMWARE = ("tuberya-final-flowsync-1", "tuberya-final-wifisetup-2",
                     "tuberya-final-wifisetup-3")
# Recording-check targets chosen for this bench setup. They are not validated
# system requirements; missing one is reported, not treated as a failure.
TARGET_ARRIVAL_SPREAD_S = 1.0
TARGET_MAX_READ_GAP_S = 6.0
LABEL_MARGIN_S = 1.0  # frame-time uncertainty allowed for at observation edges
NTP_SERVER = "time.google.com"
# Exported CSV times are Asia/Taipei. Taiwan has used a fixed UTC+08:00 with
# no daylight saving since 1979, so a fixed offset is exact and needs no tzdata.
EXPORT_TZ = dt.timezone(dt.timedelta(hours=8), "Asia/Taipei")
VALVE_EVENTS = ("valve_open_start", "valve_open_end",
                "valve_close_start", "valve_close_end")
SEGMENTS = ("baseline_before", "opening_transition", "steady",
            "closing_transition", "baseline_after")


def ntp_offset_s(server=NTP_SERVER, samples=4):
    """(PC clock minus NTP time, round trip) in seconds, lowest-delay sample."""
    best = None
    for _ in range(samples):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.settimeout(3)
            t1 = time.time()
            s.sendto(b"\x1b" + 47 * b"\0", (server, 123))
            data = s.recv(48)
            t4 = time.time()
        t2, t3 = (sec - 2208988800 + frac / 2**32 for sec, frac in
                  (struct.unpack("!II", data[32:40]), struct.unpack("!II", data[40:48])))
        offset, delay = ((t2 - t1) + (t3 - t4)) / 2, (t4 - t1) - (t3 - t2)
        if best is None or delay < best[1]:
            best = (-offset, delay)
    return best


def timestamp_local(ms):
    """Epoch ms as e.g. '2026-11-01 00:18:23.123+08:00' (Asia/Taipei)."""
    t = dt.datetime.fromtimestamp(ms // 1000, EXPORT_TZ)
    return t.strftime("%Y-%m-%d %H:%M:%S.") + f"{ms % 1000:03d}+08:00"


def export_header(template):
    """The template header with timestamp_ms renamed to timestamp_local."""
    header = Path(template).read_bytes()
    if not header.endswith(b"\r\n"):
        header += b"\r\n"
    return header.replace(b"timestamp_ms,", b"timestamp_local,", 1)


def parse_pc(s):
    return dt.datetime.strptime(s, "%Y-%m-%d %H:%M:%S.%f").timestamp()


def hms(t):
    return dt.datetime.fromtimestamp(t).strftime("%H:%M:%S.%f")[:-3]


def read_meta(run):
    meta = {}
    for line in (run / "capture_meta.txt").read_text("utf-8-sig").splitlines():
        k, _, v = line.partition(": ")
        meta[k] = v
    return meta


def fetch_db(start, end):
    url = os.environ["TUBERYA_DB_URL"].rstrip("/")
    n = int((end - start) / 5) + 120
    q = urllib.parse.urlencode({"orderBy": '"$key"', "limitToLast": n})
    with urllib.request.urlopen(f"{url}/water_monitoring/history.json?{q}",
                                timeout=30) as r:
        rows = json.load(r)
    return {k: v for k, v in rows.items() if isinstance(v, dict)
            and (start - 6) * 1000 <= v.get("timestamp", 0) <= (end + 6) * 1000}


def read_events(run):
    """Events in file order with void_previous applied; times are PC times."""
    path = run / "events.csv"
    if not path.exists():
        return [], []
    events, voided = [], []
    with open(path, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            if r["event"] == "void_previous":
                if events:
                    voided.append(events.pop())
                continue
            events.append({**r, "t": parse_pc(r["pc_time"])})
    return events, voided


def cell(frame, block, key):
    b = frame.get(block)
    if not isinstance(b, dict) or b.get("available") is False:
        return ""
    v = b.get(key)
    return "" if v is None else repr(v)


def num(frame, block, key):
    v = cell(frame, block, key)
    return float(v) if v else None


def rng(values):
    v = [x for x in values if x is not None]
    return f"{min(v):.3f}..{max(v):.3f}" if v else "n/a"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("run_dir")
    ap.add_argument("template")
    ap.add_argument("--label", required=True)
    ap.add_argument("--settle-s", type=float, default=10.0)
    ap.add_argument("--steady-target-s", type=float, default=90.0)
    ap.add_argument("--db-json")
    a = ap.parse_args()
    run = Path(a.run_dir)
    out_csv = run / f"{run.name}.csv"
    outputs = [run / "analysis.txt", out_csv] + ([] if a.db_json else [run / "db_frames.json"])
    for p in outputs:
        if p.exists():
            sys.exit(f"refusing to overwrite {p}")

    report = []
    say = report.append
    meta = read_meta(run)
    say(a.label)
    say(f"run: {run.name}")
    # Runs recorded before the pre-roll was added have no recording_start.
    rec_start = meta.get("recording_start", meta["port_opened"])
    say(f"recording (PC local): {rec_start} to {meta['capture_end']}; ended by: {meta['ended_by']}")
    if "preroll" in meta:
        say(f"pre-roll before recording (kept in preroll_raw.txt, not analysed): {meta['preroll']}")

    # --- clock -----------------------------------------------------------
    try:
        clk, rtt = ntp_offset_s()
        clock_note = f"PC clock {clk:+.3f} s vs {NTP_SERVER} (round trip {rtt * 1000:.0f} ms), measured at analysis time"
    except OSError as e:
        clk, clock_note = 0.0, f"PC clock vs {NTP_SERVER} not measured ({e}); PC times used uncorrected"
    true = lambda pc_t: pc_t - clk  # PC time -> NTP time
    start, end = true(parse_pc(rec_start)), true(parse_pc(meta["capture_end"]))

    # --- serial ----------------------------------------------------------
    frames, anomalies, multi = [], [], 0
    capture_lines, capture_problems = 0, []
    for raw in (run / "serial_lines.log").read_text("utf-8").splitlines():
        pc, _, text = raw.partition(" | ")
        multi += text.count("t=") > 1
        m = FRAME.match(text)
        if m:
            frames.append((true(parse_pc(pc)), int(m[1]), int(m[2]), int(m[4])))
        elif CAPTURE_LINE.match(text):
            capture_lines += 1
            if CAPTURE_PROBLEM.search(text):
                capture_problems.append(raw)
        elif not KNOWN.match(text):
            anomalies.append(raw)
    ups = [f[1] for f in frames]
    steps = [y - x for x, y in zip(ups, ups[1:])]
    reads = [true(parse_pc(l.split(",")[0])) for l in
             (run / "serial_chunks.csv").read_text("utf-8").splitlines()[1:]]
    gaps = [y - x for x, y in zip(reads, reads[1:])]

    # --- database --------------------------------------------------------
    if a.db_json:
        db = json.loads(Path(a.db_json).read_text("utf-8"))
    else:
        db = fetch_db(start, end)
        (run / "db_frames.json").write_text(json.dumps(db, indent=1, sort_keys=True), "utf-8")
    rows = sorted(db.values(), key=lambda v: v["timestamp"])
    by_up = {v["device"]["uptime_ms"]: v for v in rows}
    fw_ids = sorted({str(v["device"].get("firmware_id")) for v in rows})
    lat = [v["timestamp"] - v["device"]["uptime_ms"] for v in rows]
    base_ms = min(lat) if lat else 0
    snap = lambda v: (v["device"]["uptime_ms"] + base_ms) / 1000  # NTP time, s
    in_window = [v for v in rows if start <= v["timestamp"] / 1000 <= end]
    win_ups = {v["device"]["uptime_ms"] for v in in_window}

    lags, mismatched, missing = [], [], []
    for t_pc, up, inp, outp in frames:
        v = by_up.get(up)
        if v is None:
            missing.append(up)
            continue
        lags.append(t_pc - v["timestamp"] / 1000)
        if (v["flow_in"].get("pulse_count"), v["flow_out"].get("pulse_count")) != (inp, outp):
            mismatched.append(up)
    not_in_serial = sorted(win_ups - set(ups))
    reboot = any(y < x for x, y in zip(ups, ups[1:]))

    say(f"firmware_id in database frames: {', '.join(fw_ids) or 'none'}")
    say("")
    say("== data integrity (pass/fail) ==")
    checks = []

    def check(name, ok, detail):
        checks.append(ok)
        say(f"[{'PASS' if ok else 'FAIL'}] {name}: {detail}")

    check("frame lines parsed", bool(frames), f"{len(frames)} frame lines")
    check("expected firmware", len(fw_ids) == 1 and fw_ids[0] in EXPECTED_FIRMWARE,
          ", ".join(fw_ids))
    check("no reboot during capture", not reboot, "uptime never decreased" if not reboot else "uptime decreased")
    check("no repeated fragments", multi == 0 and len(ups) == len(set(ups)),
          f"{multi} lines with more than one 't=', {len(ups) - len(set(ups))} repeated uptimes")
    check("no unexpected lines", not anomalies, f"{len(anomalies)}")
    check("serial frames found in database", not missing, f"{len(missing)} missing {missing[:5]}")
    check("database frames in window found in serial", not not_in_serial,
          f"{len(not_in_serial)} missing {not_in_serial[:5]}")
    check("pulse counts agree serial vs database", not mismatched, f"{len(mismatched)} disagree")
    for raw in anomalies[:10]:
        say(f"    unexpected: {raw[:160]}")
    integrity = all(checks)
    if capture_lines:
        say(f"automatic TDOA capture lines (reported, not pass/fail): {capture_lines}, "
            f"{len(capture_problems)} reporting a problem")
        for raw in capture_problems[:10]:
            say(f"    capture: {raw[:160]}")

    say("")
    say("== observed timing (reported, not pass/fail) ==")
    say(clock_note)
    if steps:
        say(f"board uptime between frames: min {min(steps)} ms, median {statistics.median(steps):.0f} ms, max {max(steps)} ms")
        say(f"    all intervals (ms): {steps}")
    say(f"server timestamp - uptime: spread {max(lat) - min(lat) if lat else 0} ms (upload latency variation)")
    say("PC arrival - Firebase server time compares the serial print reaching the PC with the")
    say("Firebase write reaching the server. It is not sensor acquisition delay.")
    targets = []
    if lags:
        spread = max(lags) - min(lags)
        say(f"PC arrival - server time (clock-corrected): median {statistics.median(lags):+.2f} s, "
            f"min {min(lags):+.2f} s, max {max(lags):+.2f} s, spread {spread:.2f} s")
        targets.append((f"arrival spread <= {TARGET_ARRIVAL_SPREAD_S} s", spread <= TARGET_ARRIVAL_SPREAD_S))
    if gaps:
        say(f"longest silence between serial reads: {max(gaps):.2f} s")
        targets.append((f"longest silence <= {TARGET_MAX_READ_GAP_S} s", max(gaps) <= TARGET_MAX_READ_GAP_S))
    say("recording-check targets (bench targets, not validated requirements):")
    for name, ok in targets:
        say(f"    [{'met' if ok else 'NOT met'}] {name}")

    # --- events ----------------------------------------------------------
    events, voided = read_events(run)
    say("")
    say("== events (PC time; NTP-corrected time used for analysis) ==")
    for e in events:
        say(f"{e['pc_time']}  {e['event']} {e['value']} {e['note']}".rstrip())
    for e in voided:
        say(f"voided: {e['pc_time']}  {e['event']} {e['value']}")
    if not events:
        say("no events.csv")

    # --- segments --------------------------------------------------------
    valve = [e for e in events if e["event"] in VALVE_EVENTS]
    seg_ok = [e["event"] for e in valve] == list(VALVE_EVENTS)
    seg_of = {}
    if valve and not seg_ok:
        say("")
        say("valve events are not exactly open_start, open_end, close_start, close_end in order: no segments assigned")
    if seg_ok:
        os_, oe, cs, ce = (true(e["t"]) for e in valve)
        bounds = [start, os_, oe + a.settle_s, cs, ce + a.settle_s, end]
        say("")
        say(f"== segments (settling allowance {a.settle_s:g} s, provisional) ==")
        for name, lo, hi in zip(SEGMENTS, bounds, bounds[1:]):
            say(f"{name:>19}: {hms(lo)} to {hms(hi)} ({hi - lo:.1f} s)")
        steady_s = bounds[3] - bounds[2]
        say(f"steady flow recorded after settling: {steady_s:.1f} s "
            f"({'meets' if steady_s >= a.steady_target_s else 'SHORTER than'} the {a.steady_target_s:g} s plan)")
        stats = {s: {"n": 0, "din": 0, "dout": 0, "rates": [], "frames": []} for s in SEGMENTS}
        stats["boundary"] = {"n": 0, "din": 0, "dout": 0, "rates": [], "frames": []}
        for p, c in zip(in_window, in_window[1:]):
            t0, t1 = snap(p), snap(c)
            seg = next((n for n, lo, hi in zip(SEGMENTS, bounds, bounds[1:])
                        if lo <= t0 and t1 <= hi), "boundary")
            seg_of[c["device"]["uptime_ms"]] = seg
            dur_min = (c["device"]["uptime_ms"] - p["device"]["uptime_ms"]) / 60000
            din = c["flow_in"]["pulse_count"] - p["flow_in"]["pulse_count"]
            dout = c["flow_out"]["pulse_count"] - p["flow_out"]["pulse_count"]
            s = stats[seg]
            s["n"] += 1; s["din"] += din; s["dout"] += dout
            s["rates"].append((hms(t1), din / PULSES_PER_LITER / dur_min, dout / PULSES_PER_LITER / dur_min))
            s["frames"].append(c)
        say("")
        say("per segment (frame intervals wholly inside the segment; 'boundary' intervals straddle an edge and are not counted):")
        for seg in SEGMENTS + ("boundary",):
            s = stats[seg]
            say(f"{seg:>19}: {s['n']} intervals, inlet +{s['din']} pulses, outlet +{s['dout']} pulses; "
                f"pressure_psi {rng(num(f, 'pressure', 'pressure_psi') for f in s['frames'])}; "
                f"vib A rms {rng(num(f, 'vibration_a', 'rms_m_s2') for f in s['frames'])}; "
                f"vib B rms {rng(num(f, 'vibration_b', 'rms_m_s2') for f in s['frames'])}")
        r = stats["steady"]["rates"]
        if r:
            ins, outs = [x[1] for x in r], [x[2] for x in r]
            say("")
            say(f"steady-flow interval rates (nominal L/min at {PULSES_PER_LITER:g} pulses/L, uncalibrated):")
            say(f"    inlet  min {min(ins):.3f}, median {statistics.median(ins):.3f}, max {max(ins):.3f}")
            say(f"    outlet min {min(outs):.3f}, median {statistics.median(outs):.3f}, max {max(outs):.3f}")
            for t1, i, o in r:
                say(f"    {t1}  inlet {i:.3f}  outlet {o:.3f}")
            say("    (listed so continued instability after the settling allowance can be judged and documented)")
        st, af = stats["steady"], stats["baseline_after"]
        say("")
        say(f"both counts increase during steady flow: "
            f"{'YES' if st['n'] and st['din'] > 0 and st['dout'] > 0 else 'NO'} (inlet +{st['din']}, outlet +{st['dout']})")
        say(f"both counts stop increasing in the after-baseline: "
            f"{'YES' if af['n'] and af['din'] == 0 and af['dout'] == 0 else 'NO'} "
            f"(inlet +{af['din']}, outlet +{af['dout']} over {af['n']} intervals)")

    # --- leak observation labels -------------------------------------------
    periods, open_obs, problems = [], None, []
    for e in events:
        if e["event"] == "leak_obs_start":
            if open_obs:
                problems.append(f"observation started at {open_obs['pc_time']} was not ended before {e['pc_time']}")
            open_obs = e
        elif e["event"] == "leak_obs_end":
            if open_obs:
                periods.append((true(open_obs["t"]), true(e["t"]), open_obs["value"]))
            else:
                problems.append(f"leak_obs_end at {e['pc_time']} without a start")
            open_obs = None
    if open_obs:
        problems.append(f"observation started at {open_obs['pc_time']} was never ended; not used")
    flags = {}
    prev_t = None
    for v in in_window:
        t1 = snap(v)
        t0 = prev_t if prev_t is not None else t1 - 5
        prev_t = t1
        vals = {val for lo, hi, val in periods
                if lo <= t0 - LABEL_MARGIN_S and t1 + LABEL_MARGIN_S <= hi}
        flags[v["device"]["uptime_ms"]] = vals.pop() if len(vals) == 1 else ""
    say("")
    say("== leakage_flag (independently observed escaping water only) ==")
    say("A row is labelled only when its whole frame interval, plus a "
        f"{LABEL_MARGIN_S:g} s margin, lies inside one documented observation period; otherwise blank.")
    for lo, hi, val in periods:
        say(f"observation {hms(lo)} to {hms(hi)}: {val}")
    for p in problems:
        say(f"    problem: {p}")
    labelled = sum(1 for x in flags.values() if x != "")
    say(f"rows labelled: {labelled} of {len(in_window)}")

    # --- CSV ---------------------------------------------------------------
    with open(out_csv, "xb") as f:
        f.write(export_header(a.template))
        for v in in_window:
            f.write((",".join([
                timestamp_local(v["timestamp"]),
                cell(v, "flow_in", "total_liters"),
                cell(v, "flow_out", "total_liters"),
                cell(v, "pressure", "pressure_psi"),
                cell(v, "vibration_a", "rms_m_s2"),
                cell(v, "vibration_b", "rms_m_s2"),
                flags.get(v["device"]["uptime_ms"], ""),
            ]) + "\r\n").encode("utf-8"))
    say("")
    say(f"CSV: {out_csv.name}, {len(in_window)} rows (frames whose server time is inside the capture)")
    if seg_of:
        say("segment of each CSV row (timestamp_local, raw server timestamp_ms; first row has no interval):")
        for v in in_window:
            say(f"    {timestamp_local(v['timestamp'])}  {v['timestamp']}  "
                f"{seg_of.get(v['device']['uptime_ms'], '-')}")
    say("")
    say(f"data integrity: {'PASS' if integrity else 'FAIL'}")
    (run / "analysis.txt").write_text("\n".join(report) + "\n", "utf-8")
    print("\n".join(report))


if __name__ == "__main__":
    main()
