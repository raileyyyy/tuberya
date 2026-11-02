"""Builds one non-leak detection baseline from locally saved recordings.

usage:
  python -I tool/rig/waveform_baseline.py --condition V2 --out FILE
      SESSION_DIR [SESSION_DIR ...] [--baseline-id ID] [--min-recordings 30]

Collect the recordings with waveform_capture.py on the NON-LEAK pipe, one
session (or several) per operating condition, then run this once per
condition. It writes FILE as {"<condition>": <entry>} in the app's
detection_baselines schema, plus FILE.report.json with every recording's
RMS. It never writes to Firebase: a technician reviews the entry and adds
it to water_monitoring/tdoa/calibration/detection_baselines by hand.

Processing is identical to the app (VibrationEvidenceTracker): each
channel's samples in m/s², its own mean removed, then the population RMS
over the whole window ("mean_removed_rms_v1"). P99 uses linear
interpolation between order statistics (numpy's default method).
"""
from __future__ import annotations

import argparse
import base64
import json
import math
import struct
import sys
from pathlib import Path

PROCESSING = "mean_removed_rms_v1"
KPA_TO_PSI = 0.1450377  # the firmware's conversion
RATE_TOLERANCE = 0.005  # the app's baseline sample-rate tolerance


def samples_m_s2(channel: dict) -> list[float]:
    if channel.get("encoding") != "int16_base64":
        raise ValueError("only int16_base64 recordings are supported")
    data = base64.b64decode(channel["samples"], validate=True)
    n = channel["sample_count"]
    if len(data) != 2 * n:
        raise ValueError("sample_count does not match the samples")
    scale = float(channel["scale_m_s2_per_lsb"])
    return [v * scale for v in struct.unpack(f"<{n}h", data)]


def mean_removed_rms(samples: list[float]) -> float:
    mean = sum(samples) / len(samples)
    return math.sqrt(sum((s - mean) ** 2 for s in samples) / len(samples))


def percentile(values: list[float], p: float) -> float:
    """Linear interpolation between order statistics (numpy 'linear')."""
    ordered = sorted(values)
    position = (len(ordered) - 1) * p / 100
    low = math.floor(position)
    high = min(low + 1, len(ordered) - 1)
    return ordered[low] + (ordered[high] - ordered[low]) * (position - low)


def load_recordings(sessions: list[Path], condition: str) -> tuple[list[dict], list[str]]:
    recordings, skipped = [], []
    for session in sessions:
        for path in sorted((session / "recordings").glob("*.json")):
            if path.name.endswith(".capture.json"):
                continue
            if path.name.endswith(".flagged.json"):
                skipped.append(f"{path.name}: flagged at capture")
                continue
            rec = json.loads(path.read_text(encoding="utf-8"))
            if rec.get("operating_condition") != condition:
                raise ValueError(
                    f"{path.name} declares {rec.get('operating_condition')}, not {condition}; "
                    "keep one condition per baseline"
                )
            sidecar_path = path.with_name(rec["recording_id"] + ".capture.json")
            sidecar = json.loads(sidecar_path.read_text(encoding="utf-8")) if sidecar_path.exists() else None
            if sidecar is None or not sidecar.get("usable"):
                skipped.append(f"{path.name}: no usable capture record")
                continue
            if rec["timing"]["dropped_samples"] != 0:
                skipped.append(f"{path.name}: dropped samples")
                continue
            rec["_sidecar"] = sidecar
            rec["_session"] = session
            recordings.append(rec)
    return recordings, skipped


def check_compatible(recordings: list[dict]) -> dict:
    """The acquisition settings every recording must share."""
    first = recordings[0]
    keys = {
        "device_id": lambda r: r["device_id"],
        "sensor_a_id": lambda r: r["channels"]["a"]["sensor_id"],
        "sensor_b_id": lambda r: r["channels"]["b"]["sensor_id"],
        "axis": lambda r: r["channels"]["a"]["axis"],
        "sample_count": lambda r: r["channels"]["a"]["sample_count"],
        "accel_filter": lambda r: r["accel_filter"],
    }
    shared = {}
    for key, get in keys.items():
        values = {get(r) for r in recordings}
        if len(values) != 1:
            raise ValueError(f"recordings differ in {key}: {sorted(map(str, values))}")
        shared[key] = get(first)
    for r in recordings:
        if r["channels"]["b"]["axis"] != shared["axis"]:
            raise ValueError(f"{r['recording_id']}: channels record different axes")
    rates = [r["timing"]["sample_rate_hz"] for r in recordings]
    mean_rate = sum(rates) / len(rates)
    spread = max(abs(r - mean_rate) for r in rates)
    if spread > RATE_TOLERANCE * mean_rate:
        raise ValueError(f"sample rates vary by {spread:.2f} Hz, beyond the app's tolerance")
    shared["sample_rate_hz"] = round(mean_rate, 3)
    return shared


def pressure_baseline(recordings: list[dict]) -> tuple[dict, str]:
    """Mean and standard deviation of telemetry pressure during the
    recordings, from frames whose board uptime falls inside them."""
    frames = []
    for session in {r["_session"] for r in recordings}:
        path = session / "telemetry.jsonl"
        if path.exists():
            frames += [json.loads(l) for l in path.read_text(encoding="utf-8").splitlines() if l]
    spans = [(r["_sidecar"]["header"]["flow_start"][0], r["_sidecar"]["header"]["flow_end"][0])
             for r in recordings]
    lo = min(s for s, _ in spans)
    hi = max(e for _, e in spans) + 5000  # the frame after the last capture
    kpa = [f["pressure_kpa"] for f in frames if lo <= f["uptime_ms"] <= hi]
    if len(kpa) < 10:
        return {}, f"only {len(kpa)} telemetry frames overlap the recordings; pressure omitted"
    if any(v <= 0 for v in kpa):
        return {}, ("some frames read 0 kPa, the transmitter clamp floor, which is ambiguous; "
                    "pressure omitted")
    psi = [v * KPA_TO_PSI for v in kpa]
    mean = sum(psi) / len(psi)
    sd = math.sqrt(sum((p - mean) ** 2 for p in psi) / (len(psi) - 1))
    return {"pressure_mean_psi": round(mean, 4), "pressure_stddev_psi": round(sd, 4)}, \
        f"{len(psi)} telemetry frames (0.1 kPa print resolution, sample standard deviation)"


def build(sessions: list[Path], condition: str, baseline_id: str | None,
          min_recordings: int) -> tuple[dict, dict]:
    recordings, skipped = load_recordings(sessions, condition)
    if len(recordings) < min_recordings:
        raise ValueError(f"{len(recordings)} usable recordings; at least {min_recordings} are required")
    shared = check_compatible(recordings)
    rms = {"a": [], "b": []}
    for r in recordings:
        for ch in ("a", "b"):
            rms[ch].append(mean_removed_rms(samples_m_s2(r["channels"][ch])))
    pressure, pressure_note = pressure_baseline(recordings)
    measured = max(r["captured_at_ms"] for r in recordings)
    entry = {
        "baseline_id": baseline_id or f"{shared['device_id']}-{condition}-{measured}",
        "operating_condition": condition,
        "device_id": shared["device_id"],
        "sensor_a_id": shared["sensor_a_id"],
        "sensor_b_id": shared["sensor_b_id"],
        "axis": shared["axis"],
        "sample_rate_hz": shared["sample_rate_hz"],
        "sample_count": shared["sample_count"],
        "accel_filter": shared["accel_filter"],
        "processing": PROCESSING,
        "rms_p99_a_m_s2": percentile(rms["a"], 99),
        "rms_p99_b_m_s2": percentile(rms["b"], 99),
        "recording_count": len(recordings),
        **pressure,
        "measured_at_ms": measured,
    }
    report = {
        "entry": entry,
        "recordings": [
            {"recording_id": r["recording_id"], "rms_a_m_s2": a, "rms_b_m_s2": b}
            for r, a, b in zip(recordings, rms["a"], rms["b"])
        ],
        "skipped": skipped,
        "pressure": pressure_note,
        "note": "Measured on the non-leak pipe for this condition only. Review before adding "
                "it to the calibration node; this tool does not write to Firebase.",
    }
    return {condition: entry}, report


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("sessions", nargs="+", type=Path)
    ap.add_argument("--condition", required=True)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--baseline-id")
    ap.add_argument("--min-recordings", type=int, default=30)
    args = ap.parse_args(argv)
    try:
        baseline, report = build(args.sessions, args.condition, args.baseline_id, args.min_recordings)
    except ValueError as error:
        sys.exit(f"No baseline written: {error}")
    with open(args.out, "x", encoding="utf-8") as f:
        json.dump(baseline, f, indent=1)
    with open(str(args.out) + ".report.json", "x", encoding="utf-8") as f:
        json.dump(report, f, indent=1)
    entry = baseline[args.condition]
    print(f"{args.condition}: {entry['recording_count']} recordings, P99 A "
          f"{entry['rms_p99_a_m_s2']:.5f}, B {entry['rms_p99_b_m_s2']:.5f} m/s². {report['pressure']}.")
    print(f"Wrote {args.out} (not uploaded).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
