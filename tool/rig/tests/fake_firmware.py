"""Test-only: serial lines in the exact format tuberya_final.ino writes.

It mirrors buildCaptureLine() and frameCaptureLine(); keep the two in step.
Samples and timestamps are synthetic and never leave the tests.
"""
from __future__ import annotations

import base64
import json
import math
import struct

import waveform_capture as wc

CHUNK = 75
START_US = 30_000_000


def detection_times(n=2048, first_us=2_000, period_us=1000.0, jitter_us=300,
                    skip=(), seed=7) -> list[int]:
    """Uniform sample instants plus a deterministic detection latency in
    [0, jitter_us), as offsets from capture start. Indices in [skip] are
    sample instants that were missed (the next one is stored instead)."""
    times, k, state = [], 0, seed
    while len(times) < n:
        if k in skip:
            k += 1
            continue
        state = (state * 48271) % 2147483647
        times.append(int(first_us + k * period_us + state % max(jitter_us, 1)))
        k += 1
    return times


def signal(n=2048, amplitude=600, phase=0.0) -> list[int]:
    return [int(round(amplitude * math.sin(0.37 * i + phase) + 30 * math.sin(0.051 * i)))
            for i in range(n)]


def header(seq=1, condition="V2", n=2048, wall_ms=1793500000000, fa=None, fb=None,
           **overrides) -> dict:
    def channel(sensor, bus):
        return {"sensor_id": sensor, "bus": bus, "count": n, "data_ready": "status_poll",
                "max_detect_window_us": 300, "missed_edges": 0, "i2c_errors": 0,
                "delta_overflows": 0}
    h = {
        "proto": 1, "seq": seq, "firmware_id": "tuberya-final-wavecap-1",
        "device_id": "tuberya-esp32-b0cbd8cf3e70", "operating_condition": condition,
        "clock": "esp_timer_us", "capture_start_us": START_US,
        "capture_end_us": START_US + 2_090_000, "header_us": START_US + 2_150_000,
        "wall_ms": wall_ms, "nominal_rate_hz": 1000, "sample_count": n,
        "settle_samples": 32, "axis": "z", "accel_fs_sel": 1,
        "scale_m_s2_per_lsb": 9.80665 / 8192, "dlpf_cfg": 0, "smplrt_div": 7,
        "accel_filter": "mpu6050_dlpf0_260hz", "chunk": CHUNK,
        "flow_start": [61000, 100, 90], "flow_end": [63100, 110, 99],
        "channels": {"fa": fa or channel("mpu6050_fwA", "i2c0_sda21_scl22"),
                     "fb": fb or channel("mpu6050_fwB", "i2c1_sda18_scl19")},
    }
    h.update(overrides)
    return h


def lines(seq=1, condition="V2", samples_fa=None, samples_fb=None, times_fa=None,
          times_fb=None, end_lines=None, **header_overrides) -> list[str]:
    n = header_overrides.get("n", 2048)
    sa = samples_fa if samples_fa is not None else signal(n)
    sb = samples_fb if samples_fb is not None else signal(n, phase=0.4)
    ta = times_fa if times_fa is not None else detection_times(n)
    tb = times_fb if times_fb is not None else detection_times(n, first_us=2_250, seed=11)
    out = [wc.frame("HDR " + json.dumps(header(seq, condition, **header_overrides),
                                         separators=(",", ":")))]

    def deltas(times):
        return [times[0]] + [min(b - a, 0xFFFF) for a, b in zip(times, times[1:])]

    streams = {"sa": (sa, "h"), "sb": (sb, "h"), "da": (deltas(ta), "H"), "db": (deltas(tb), "H")}
    for name in wc.STREAMS:
        values, fmt = streams[name]
        for start in range(0, n, CHUNK):
            chunk = values[start:start + CHUNK]
            data = struct.pack(f"<{len(chunk)}{fmt}", *chunk)
            out.append(wc.frame(f"DAT seq={seq} s={name} i={start} n={len(chunk)} "
                                + base64.b64encode(data).decode("ascii")))
    total = 4 * ((n + CHUNK - 1) // CHUNK) + 2
    out.append(wc.frame(f"END seq={seq} lines={end_lines or total}"))
    return out


def telemetry(uptime_ms: int, kpa: float) -> str:
    return (f"t={uptime_ms} ms | Inlet: 100 pulses, 0.00 L/min | Outlet: 90 pulses, "
            f"0.00 L/min | Pressure: {kpa:.1f} kPa")


def app_fixtures() -> dict:
    """The recording and baseline the Dart tests read from test/fixtures/,
    produced by the real tool code from synthetic lines (test-only)."""
    import tempfile
    from pathlib import Path

    import waveform_baseline as wb

    positions = wc.load_positions(wc.DEFAULT_POSITIONS)
    with tempfile.TemporaryDirectory() as d:
        session = wc.Session(Path(d), "V2", positions)
        stream = []
        for seq in range(1, 6):
            stream += lines(seq=seq, samples_fa=signal(amplitude=200 + 20 * seq),
                            samples_fb=signal(amplitude=100 + 10 * seq, phase=0.4))
        wc.process_lines([(1_793_500_000_000.0 + i, l) for i, l in enumerate(stream)],
                         "V2", positions, session)
        session.close({})
        baseline, _ = wb.build([session.dir], "V2", "bl-fixture-v2", 5)
        first = sorted((session.dir / "recordings").glob("*-00001.json"))[0]
        recording = json.loads(first.read_text(encoding="utf-8"))
    return {"recording": recording, "baseline": baseline}
