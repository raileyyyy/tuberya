"""Paired raw-waveform capture from the Tuberya ESP32 over USB serial.

MPUs -> ESP32 RAM buffer -> USB serial -> this tool -> local files
(-> optional upload to water_monitoring/tdoa/latest) -> the app.

usage:
  python tool/rig/waveform_capture.py capture --condition V2 [--count 10]
      [--port COM5] [--out-dir DIR] [--positions FILE] [--upload]
  python -I tool/rig/waveform_capture.py replay SERIAL_LOG --condition V2
      [--out-dir DIR] [--positions FILE]

  Both also take --max-drift-samples (default 0.25).

Captures are saved locally only, unless --upload is given. Recordings that
fail a check are uploaded only with --upload-flagged as well, and then with
their failed checks attached as capture_flags. Upload reads the
database URL from TUBERYA_DB_URL (and an optional auth token from
TUBERYA_DB_AUTH), the same configuration analyze_run.py uses, and writes one
complete recording with a single PUT, which Realtime Database applies
atomically. Recordings that fail any timing or integrity check are saved
with a ".flagged.json" suffix.

Nothing here writes calibration, baselines or hardware-validation flags.
See docs/waveform_capture.md for the serial protocol, wiring and the
timing-validation procedure.
"""
from __future__ import annotations

import argparse
import base64
import binascii
import datetime as dt
import json
import os
import re
import struct
import sys
import time
import urllib.request
import zlib
from dataclasses import dataclass, field
from pathlib import Path

PREFIX = "@TW1 "
STREAMS = ("sa", "sb", "da", "db")
CHANNEL_OF_STREAM = {"sa": "fa", "sb": "fb", "da": "fa", "db": "fb"}
DEFAULT_OUT = r"C:\Users\rhonn\OneDrive\Desktop\Aidan\Tuberya\Testing(CSV)"
DEFAULT_POSITIONS = Path(__file__).with_name("sensor_positions.json")
CONDITION = re.compile(r"^[A-Za-z0-9_-]{1,16}$")
TELEMETRY = re.compile(
    r"t=(\d+) ms \| Inlet: (\d+) pulses, ([-\d.]+) L/min \| "
    r"Outlet: (\d+) pulses, ([-\d.]+) L/min \| Pressure: ([-\d.]+) kPa"
)


# --------------------------------------------------------------- framing


class LineError(ValueError):
    """A protocol line that cannot be trusted (bad framing or CRC)."""


def crc32(text: str) -> int:
    return zlib.crc32(text.encode("ascii")) & 0xFFFFFFFF


def frame(body: str) -> str:
    """The exact line the firmware writes for [body], without newline."""
    text = PREFIX + body
    return f"{text}*{crc32(text):08x}"


def parse_line(line: str) -> tuple[str, str] | None:
    """(kind, rest) for a protocol line, None for any other serial output.

    Raises LineError for a protocol line whose framing or CRC is wrong, so
    a corrupted line is never mistaken for data.
    """
    line = line.rstrip("\r\n")
    start = line.find(PREFIX)
    if start < 0:
        return None
    line = line[start:]
    text, star, crc = line.rpartition("*")
    if not star or not re.fullmatch(r"[0-9a-f]{8}", crc):
        raise LineError("missing CRC")
    try:
        if crc32(text) != int(crc, 16):
            raise LineError("CRC mismatch")
    except UnicodeEncodeError as error:
        raise LineError("non-ASCII bytes") from error
    kind, _, rest = text[len(PREFIX):].partition(" ")
    return kind, rest


def parse_fields(rest: str, payload_last: bool = False) -> tuple[dict[str, str], str]:
    """key=value tokens, and with [payload_last] the final token as payload
    (base64 may end in '=' padding, so it must not be read as a field)."""
    tokens = rest.split(" ")
    payload = tokens.pop() if payload_last and tokens else ""
    fields: dict[str, str] = {}
    for token in tokens:
        key, eq, value = token.partition("=")
        if eq:
            fields[key] = value
    return fields, payload


# ------------------------------------------------------------ assembly


@dataclass
class RawCapture:
    header: dict
    samples: dict[str, list[int]]
    detected_us: dict[str, list[int]]  # absolute esp_timer µs per sample


class Assembler:
    """Collects the lines of one capture sequence number."""

    def __init__(self, seq: int):
        self.seq = seq
        self.header: dict | None = None
        self.chunks: dict[str, dict[int, bytes]] = {s: {} for s in STREAMS}
        self.end_lines: int | None = None
        self.error: str | None = None
        self.bad_lines = 0

    def add(self, kind: str, rest: str) -> None:
        if kind == "HDR":
            header = json.loads(rest)
            # A resend repeats the header with a later header_us; the first
            # one stays, because the capture time is anchored to its receipt.
            if header.get("seq") == self.seq and self.header is None:
                self.header = header
            return
        fields, payload = parse_fields(rest, payload_last=kind == "DAT")
        if fields.get("seq") != str(self.seq):
            return
        if kind == "DAT":
            stream = fields.get("s")
            if stream not in STREAMS:
                raise LineError(f"unknown stream {stream}")
            start, count = int(fields["i"]), int(fields["n"])
            try:
                data = base64.b64decode(payload, validate=True)
            except binascii.Error as error:
                raise LineError("invalid base64") from error
            if len(data) != 2 * count:
                raise LineError(f"{stream}@{start}: {len(data)} bytes, expected {2 * count}")
            self.chunks[stream][start] = data
        elif kind == "END":
            self.end_lines = int(fields["lines"])
        elif kind == "ERR":
            self.error = fields.get("code", "unknown")

    @property
    def done(self) -> bool:
        return self.end_lines is not None or self.error is not None

    def missing(self) -> list[str]:
        """What is still needed to assemble the capture."""
        if self.header is None:
            return ["header"]
        n, chunk = self.header["sample_count"], self.header["chunk"]
        want = range(0, n, chunk)
        gaps = [f"{s}@{i}" for s in STREAMS for i in want if i not in self.chunks[s]]
        return gaps + ([] if self.end_lines is not None else ["end"])

    def assemble(self) -> RawCapture:
        if self.missing():
            raise LineError("incomplete capture: " + ", ".join(self.missing()[:6]))
        h = self.header
        n, chunk = h["sample_count"], h["chunk"]
        expected_lines = 4 * ((n + chunk - 1) // chunk) + 2
        if self.end_lines != expected_lines:
            raise LineError(f"END reports {self.end_lines} lines, expected {expected_lines}")

        def stream(name: str, fmt: str) -> list[int]:
            data = b"".join(self.chunks[name][i] for i in range(0, n, chunk))
            if len(data) != 2 * n:
                raise LineError(f"{name}: {len(data) // 2} values, expected {n}")
            return list(struct.unpack(f"<{n}{fmt}", data))

        samples = {"fa": stream("sa", "h"), "fb": stream("sb", "h")}
        detected = {}
        for ch, name in (("fa", "da"), ("fb", "db")):
            deltas = stream(name, "H")
            t = h["capture_start_us"]
            times = []
            for d in deltas:
                t += d
                times.append(t)
            detected[ch] = times
        return RawCapture(header=h, samples=samples, detected_us=detected)


# --------------------------------------------------------------- timing


@dataclass
class Limits:
    """Checks a capture must pass to be usable. Defaults follow the app's
    TDOA processor (5 ms start offset, no dropped samples)."""

    max_drift_samples: float = 0.25
    max_start_offset_us: float = 5000.0
    max_rate_error: float = 0.05
    max_residual_samples: float = 0.5


@dataclass
class ChannelTiming:
    first_sample_us: float
    rate_hz: float
    missed: int
    duplicated: int
    max_residual_us: float
    min_interval_us: int
    max_interval_us: int
    max_detect_window_us: int
    missed_edges: int
    delta_overflows: int
    i2c_errors: int


@dataclass
class Timing:
    channels: dict[str, ChannelTiming]
    start_offset_us: float  # fb − fa, firmware channels
    drift_us: float  # change of fb − fa across the window
    rate_hz: float
    dropped_samples: int
    violations: list[str] = field(default_factory=list)


def _fit(index: list[int], times: list[int]) -> tuple[float, float]:
    n = len(index)
    mx = sum(index) / n
    my = sum(times) / n
    sxx = sum((x - mx) ** 2 for x in index)
    sxy = sum((x - mx) * (y - my) for x, y in zip(index, times))
    slope = sxy / sxx
    return my - slope * mx, slope


def channel_timing(times: list[int], nominal_hz: float, info: dict) -> ChannelTiming:
    """Sample indices from detection times, then a least-squares line.

    Each interval is rounded to whole sample periods: 1 is normal, 2 or
    more means samples were missed, 0 means one was counted twice. That is
    exact only while the detection window stays under half a period, which
    analyze() checks.
    """
    intervals = [b - a for a, b in zip(times, times[1:])]
    period = (times[-1] - times[0]) / (len(times) - 1)
    for _ in range(2):
        steps = [max(0, round(i / period)) for i in intervals]
        index = [0]
        for s in steps:
            index.append(index[-1] + s)
        intercept, period = _fit(index, times)
    residual = max(abs(t - (intercept + period * k)) for k, t in zip(index, times))
    return ChannelTiming(
        first_sample_us=intercept,
        rate_hz=1e6 / period,
        missed=sum(s - 1 for s in steps if s > 1),
        duplicated=sum(1 for s in steps if s == 0),
        max_residual_us=residual,
        min_interval_us=min(intervals),
        max_interval_us=max(intervals),
        max_detect_window_us=info.get("max_detect_window_us", 0),
        missed_edges=info.get("missed_edges", 0),
        delta_overflows=info.get("delta_overflows", 0),
        i2c_errors=info.get("i2c_errors", 0),
    )


def analyze(raw: RawCapture, limits: Limits = Limits()) -> Timing:
    h = raw.header
    nominal = float(h["nominal_rate_hz"])
    period = 1e6 / nominal
    chans = {
        ch: channel_timing(raw.detected_us[ch], nominal, h["channels"][ch])
        for ch in ("fa", "fb")
    }
    a, b = chans["fa"], chans["fb"]
    n = h["sample_count"]
    violations = []
    for name, c in chans.items():
        if c.missed:
            violations.append(f"{name}: about {c.missed} sample(s) missed")
        if c.missed_edges:
            violations.append(f"{name}: {c.missed_edges} data-ready edge(s) missed")
        if c.duplicated:
            violations.append(f"{name}: {c.duplicated} sample(s) detected twice")
        if c.delta_overflows:
            violations.append(f"{name}: {c.delta_overflows} gap(s) over 65 ms")
        if c.i2c_errors:
            violations.append(f"{name}: {c.i2c_errors} I2C read error(s)")
        if h["channels"][name].get("data_ready") == "status_poll" and (
            c.max_detect_window_us >= 0.5 * period
        ):
            violations.append(
                f"{name}: detection window {c.max_detect_window_us} µs is not under "
                f"half a period, so missed samples cannot be ruled out"
            )
        if c.max_residual_us > limits.max_residual_samples * period:
            violations.append(
                f"{name}: detection times stray {c.max_residual_us:.0f} µs from "
                "uniform sampling"
            )
        if abs(c.rate_hz - nominal) > limits.max_rate_error * nominal:
            violations.append(f"{name}: rate {c.rate_hz:.1f} Hz is far from {nominal:.0f} Hz")
    offset = b.first_sample_us - a.first_sample_us
    drift = (1e6 / b.rate_hz - 1e6 / a.rate_hz) * (n - 1)
    if abs(offset) > limits.max_start_offset_us:
        violations.append(f"channel start offset {offset:.0f} µs exceeds ±{limits.max_start_offset_us:.0f} µs")
    if abs(drift) > limits.max_drift_samples * period:
        violations.append(
            f"the two sensors' clocks drifted {drift:.0f} µs apart over the window "
            f"(limit {limits.max_drift_samples * period:.0f} µs); one shared sample "
            "rate cannot describe both"
        )
    return Timing(
        channels=chans,
        start_offset_us=offset,
        drift_us=drift,
        rate_hz=(a.rate_hz + b.rate_hz) / 2,
        dropped_samples=a.missed + b.missed + a.missed_edges + b.missed_edges,
        violations=violations,
    )


# ------------------------------------------------- positions and contract


def load_positions(path: Path) -> dict:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    p0, pl = data.get("position_0"), data.get("position_L")
    for entry in (p0, pl):
        if not isinstance(entry, dict) or entry.get("firmware_channel") not in ("fa", "fb"):
            raise ValueError("positions: firmware_channel must be fa or fb")
        if not entry.get("sensor_id"):
            raise ValueError("positions: sensor_id is required")
    if p0["firmware_channel"] == pl["firmware_channel"]:
        raise ValueError("positions: position_0 and position_L use the same channel")
    return data


def build_recording(
    raw: RawCapture,
    timing: Timing,
    positions: dict,
    captured_at_ms: int,
) -> dict:
    """The schema-1 contract recording. Contract channel a is position 0.

    The only relabelling of channels is the explicit position mapping; the
    samples are passed through unchanged (no interpolation or padding).
    """
    h = raw.header
    scale = float(h["scale_m_s2_per_lsb"])

    def channel(entry: dict) -> dict:
        fw = entry["firmware_channel"]
        reported = h["channels"][fw]["sensor_id"]
        if reported != entry["sensor_id"]:
            raise ValueError(
                f"positions say {fw} is {entry['sensor_id']} but the firmware "
                f"reports {reported}"
            )
        data = struct.pack(f"<{len(raw.samples[fw])}h", *raw.samples[fw])
        return {
            "sensor_id": reported,
            "available": True,
            "axis": h["axis"],
            "units": "m/s^2",
            "first_sample_us": int(round(timing.channels[fw].first_sample_us)),
            "encoding": "int16_base64",
            "sample_count": len(raw.samples[fw]),
            "scale_m_s2_per_lsb": scale,
            "samples": base64.b64encode(data).decode("ascii"),
        }

    return {
        "schema_version": 1,
        "recording_id": f"{h['device_id']}-{captured_at_ms}-{h['seq']:05d}",
        "device_id": h["device_id"],
        "operating_condition": h["operating_condition"],
        "accel_filter": h["accel_filter"],
        "captured_at_ms": captured_at_ms,
        "timing": {
            "clock": h["clock"],
            "sample_rate_hz": round(timing.rate_hz, 3),
            "dropped_samples": timing.dropped_samples,
        },
        "channels": {
            "a": channel(positions["position_0"]),
            "b": channel(positions["position_L"]),
        },
    }


def capture_time_ms(raw: RawCapture, timing: Timing, header_pc_ms: float | None) -> tuple[int, str]:
    """Wall-clock time of the earlier channel's first sample.

    Uses the device's NTP clock when it was synchronized; otherwise the PC
    clock at header receipt minus the device time since that first sample
    (serial delay makes this up to ~0.1 s late).
    """
    h = raw.header
    first_us = min(c.first_sample_us for c in timing.channels.values())
    if h.get("wall_ms") is not None:
        return int(round(h["wall_ms"] + (first_us - h["capture_start_us"]) / 1000)), "device_ntp"
    if header_pc_ms is None:
        raise ValueError("no device wall clock and no PC receipt time")
    return int(round(header_pc_ms - (h["header_us"] - first_us) / 1000)), "pc_clock_minus_serial_elapsed"


def recording_record(raw: RawCapture, header_pc_ms: float | None, positions: dict,
                     limits: Limits = Limits()) -> tuple[dict, dict]:
    """(contract recording, capture sidecar with timing and violations)."""
    if not CONDITION.fullmatch(str(raw.header.get("operating_condition", ""))):
        raise ValueError("the header has no valid operating_condition")
    timing = analyze(raw, limits)
    captured, source = capture_time_ms(raw, timing, header_pc_ms)
    recording = build_recording(raw, timing, positions, captured)
    sidecar = {
        "recording_id": recording["recording_id"],
        "usable": not timing.violations,
        "violations": timing.violations,
        "captured_at_source": source,
        "header_pc_ms": header_pc_ms,
        "positions": positions,
        "timing": {
            "rate_hz": timing.rate_hz,
            "start_offset_us_fb_minus_fa": timing.start_offset_us,
            "drift_us_fb_minus_fa": timing.drift_us,
            "dropped_samples": timing.dropped_samples,
            "channels": {k: vars(v) for k, v in timing.channels.items()},
            "first_sample_method": "least-squares fit of data-ready detection times",
        },
        "header": raw.header,
    }
    return recording, sidecar


# --------------------------------------------------------------- upload


def upload(recording: dict, sidecar: dict, db_url: str, auth: str | None = None,
           opener=urllib.request.urlopen, allow_flagged: bool = False) -> int:
    """One PUT of the complete recording to water_monitoring/tdoa/latest.

    A flagged recording is uploaded only with [allow_flagged], and then
    always with its failed checks in `capture_flags`, which the app shows
    and which stop it from ever giving a location.
    """
    if not sidecar["usable"] and not allow_flagged:
        raise ValueError("flagged recordings are not uploaded without --upload-flagged: "
                         + "; ".join(sidecar["violations"]))
    if not db_url.startswith("https://"):
        raise ValueError("TUBERYA_DB_URL must be an https:// database URL")
    body = dict(recording)
    if not sidecar["usable"]:
        body["capture_flags"] = list(sidecar["violations"])
    body["uploaded_at"] = {".sv": "timestamp"}
    url = db_url.rstrip("/") + "/water_monitoring/tdoa/latest.json"
    if auth:
        url += "?auth=" + urllib.request.quote(auth, safe="")
    request = urllib.request.Request(
        url,
        data=json.dumps(body, separators=(",", ":")).encode("utf-8"),
        method="PUT",
        headers={"Content-Type": "application/json"},
    )
    with opener(request, timeout=20) as response:
        return response.status


# -------------------------------------------------------------- session


def now_ms() -> float:
    return time.time() * 1000


def stamp(ms: float) -> str:
    return dt.datetime.fromtimestamp(ms / 1000).strftime("%Y-%m-%d %H:%M:%S.%f")[:-3]


class Session:
    """Saves everything for one capture session into its own folder."""

    def __init__(self, out_dir: Path, condition: str, positions: dict):
        start = dt.datetime.now()
        self.dir = Path(out_dir) / f"{start:%Y-%m-%d_%H-%M-%S}_waveforms_{condition}"
        self.dir.mkdir(parents=True, exist_ok=False)
        (self.dir / "recordings").mkdir()
        self.condition = condition
        self.positions = positions
        self.log = open(self.dir / "serial_lines.log", "a", encoding="utf-8")
        self.telemetry = open(self.dir / "telemetry.jsonl", "a", encoding="utf-8")
        self.summary: list[dict] = []

    def line(self, pc_ms: float, text: str) -> None:
        self.log.write(f"{stamp(pc_ms)} | {text}\n")
        m = TELEMETRY.search(text)
        if m:
            self.telemetry.write(json.dumps({
                "pc_ms": pc_ms, "uptime_ms": int(m[1]), "inlet_pulses": int(m[2]),
                "outlet_pulses": int(m[4]), "pressure_kpa": float(m[6]),
            }) + "\n")

    def save(self, recording: dict, sidecar: dict) -> Path:
        rid = recording["recording_id"]
        suffix = ".json" if sidecar["usable"] else ".flagged.json"
        path = self.dir / "recordings" / (rid + suffix)
        for p, data in ((path, recording), (self.dir / "recordings" / f"{rid}.capture.json", sidecar)):
            with open(p, "x", encoding="utf-8") as f:
                json.dump(data, f, indent=1)
        return path

    def close(self, extra: dict) -> None:
        with open(self.dir / "session.json", "x", encoding="utf-8") as f:
            json.dump({"condition": self.condition, "captures": self.summary, **extra}, f, indent=1)
        self.log.close()
        self.telemetry.close()


def cadence(summary: list[dict]) -> dict:
    """Start-to-start intervals and end-to-next-start gaps on the device clock."""
    ok = [s for s in summary if "capture_start_us" in s]
    starts = [s["capture_start_us"] for s in ok]
    ends = [s["capture_end_us"] for s in ok]
    intervals = [(b - a) / 1e6 for a, b in zip(starts, starts[1:])]
    gaps = [(b - a) / 1e6 for a, b in zip(ends, starts[1:])]
    return {
        "captures": len(summary),
        "complete": len(ok),
        "start_interval_s": {"mean": sum(intervals) / len(intervals), "max": max(intervals)} if intervals else None,
        "end_to_next_start_s_max": max(gaps) if gaps else None,
        "app_limits_s": {"waveform_max_interval": 10, "waveform_max_age": 10},
    }


def process_lines(lines, condition: str, positions: dict, session: Session | None,
                  db_url: str | None = None, auth: str | None = None, opener=urllib.request.urlopen,
                  limits: Limits = Limits(), upload_flagged: bool = False) -> list[dict]:
    """Assembles and saves every capture in an iterable of (pc_ms, text).

    Used by replay and by the tests; the live capture loop below adds the
    request/resend handshake around the same steps.
    """
    results = []
    assemblers: dict[int, Assembler] = {}
    header_pc: dict[int, float] = {}
    for pc_ms, text in lines:
        if session:
            session.line(pc_ms, text)
        try:
            parsed = parse_line(text)
        except LineError as error:
            results.append({"line_error": str(error), "pc_ms": pc_ms})
            continue
        if parsed is None:
            continue
        kind, rest = parsed
        if kind in ("PONG", "ACK"):
            continue
        seq = (json.loads(rest).get("seq") if kind == "HDR"
               else int(parse_fields(rest)[0].get("seq", "-1")))
        if seq is None:
            continue
        a = assemblers.setdefault(seq, Assembler(seq))
        if kind == "HDR" and seq not in header_pc:
            header_pc[seq] = pc_ms
        a.add(kind, rest)
        if a.done:
            results.append(finish(a, header_pc.get(seq), condition, positions, session,
                                  db_url, auth, opener, limits, upload_flagged))
            del assemblers[seq]
    return results


def finish(a: Assembler, header_pc_ms, condition, positions, session, db_url, auth, opener,
           limits, upload_flagged: bool = False) -> dict:
    if a.error:
        return {"seq": a.seq, "error": a.error}
    raw = a.assemble()
    if raw.header["operating_condition"] != condition:
        return {"seq": a.seq, "error": f"capture declared {raw.header['operating_condition']}, expected {condition}"}
    recording, sidecar = recording_record(raw, header_pc_ms, positions, limits)
    result = {
        "seq": a.seq,
        "recording_id": recording["recording_id"],
        "usable": sidecar["usable"],
        "violations": sidecar["violations"],
        "capture_start_us": raw.header["capture_start_us"],
        "capture_end_us": raw.header["capture_end_us"],
        "header_pc_ms": header_pc_ms,
    }
    if session:
        result["path"] = str(session.save(recording, sidecar))
    if db_url and (sidecar["usable"] or upload_flagged):
        started = now_ms()
        result["upload_status"] = upload(recording, sidecar, db_url, auth, opener,
                                         allow_flagged=upload_flagged)
        result["uploaded_flagged"] = not sidecar["usable"]
        result["upload_s"] = (now_ms() - started) / 1000
    if session:
        session.summary.append(result)
    return result


# ---------------------------------------------------------- live serial


def open_serial(port: str, baud: int):
    try:
        import serial  # pyserial
    except ImportError:
        sys.exit("pyserial is required for live capture: python -m pip install pyserial")
    s = serial.Serial()
    s.port, s.baudrate, s.timeout = port, baud, 0.2
    s.dtr = False  # never reset the board on open
    s.rts = False
    s.open()
    return s


class LineReader:
    def __init__(self, port):
        self.port = port
        self.buffer = b""

    def lines(self, until: float):
        """Complete lines (pc_ms, text) until the monotonic deadline."""
        while time.monotonic() < until:
            chunk = self.port.read(4096)
            if not chunk:
                continue
            self.buffer += chunk
            while b"\n" in self.buffer:
                raw, self.buffer = self.buffer.split(b"\n", 1)
                yield now_ms(), raw.decode("ascii", errors="replace").rstrip("\r")


def drain(port, quiet_s: float = 3.0, max_s: float = 30.0) -> int:
    """Discards the burst of old data some ports replay when opened."""
    end = time.monotonic() + max_s
    quiet_until = time.monotonic() + quiet_s
    total = 0
    while time.monotonic() < min(end, quiet_until):
        chunk = port.read(4096)
        total += len(chunk)
        if len(chunk) > 256:
            quiet_until = time.monotonic() + quiet_s
    return total


def live_capture(args, positions: dict, limits: "Limits") -> int:
    db_url = os.environ.get("TUBERYA_DB_URL") if args.upload else None
    if args.upload and not db_url:
        sys.exit("--upload needs TUBERYA_DB_URL in the environment")
    auth = os.environ.get("TUBERYA_DB_AUTH") if args.upload else None
    port = open_serial(args.port, args.baud)
    session = Session(Path(args.out_dir), args.condition, positions)
    print(f"Session: {session.dir}")
    print(f"Discarded {drain(port)} bytes while the port settled.")
    reader = LineReader(port)
    port.write(b"@PING\n")
    pong = None
    for pc_ms, text in reader.lines(time.monotonic() + 5):
        session.line(pc_ms, text)
        parsed = _safe_parse(text)
        if parsed and parsed[0] == "PONG":
            pong = json.loads(parsed[1])
            break
    if pong is None:
        session.close({"error": "no PONG: is the wavecap firmware flashed?"})
        sys.exit("No reply to @PING. Flash the wavecap firmware and close other serial monitors.")
    print(f"Firmware {pong['firmware_id']} on {pong['device_id']}")
    done = 0
    try:
        while done < args.count:
            result = capture_once(port, reader, session, args, positions, db_url, auth, limits)
            done += 1
            print(_describe(result))
            wait = args.interval - (time.monotonic() - result.get("_requested", time.monotonic()))
            if wait > 0:
                time.sleep(wait)
    finally:
        session.close({"firmware": pong, "uploaded": bool(db_url), "cadence": cadence(session.summary)})
        port.close()
    print(json.dumps(cadence(session.summary), indent=1))
    return 0


def _safe_parse(text: str):
    try:
        return parse_line(text)
    except LineError:
        return None


def capture_once(port, reader, session, args, positions, db_url, auth, limits) -> dict:
    requested = time.monotonic()
    port.write(f"@CAP {args.condition}\n".encode("ascii"))
    seq = None
    assembler = None
    header_pc = None
    resent = False
    deadline = time.monotonic() + 20
    while True:
        for pc_ms, text in reader.lines(deadline):
            session.line(pc_ms, text)
            try:
                parsed = parse_line(text)
            except LineError:
                if assembler is not None:
                    assembler.bad_lines += 1
                continue
            if parsed is None:
                continue
            kind, rest = parsed
            if kind == "ACK" and seq is None:
                seq = int(parse_fields(rest)[0]["seq"])
                assembler = Assembler(seq)
            elif kind == "ERR" and assembler is None:
                return {"error": parse_fields(rest)[0].get("code"), "_requested": requested}
            elif assembler is not None:
                if (kind == "HDR" and header_pc is None
                        and json.loads(rest).get("seq") == seq):
                    header_pc = pc_ms
                assembler.add(kind, rest)
                if assembler.done:
                    break
        if assembler is None:
            return {"error": "no ACK", "_requested": requested}
        if assembler.error or not assembler.missing():
            break
        if resent:
            return {"seq": seq, "error": "incomplete after resend: " + ", ".join(assembler.missing()[:6]),
                    "_requested": requested}
        # Lines were lost or corrupted on the way: ask for the buffer again.
        # The header receipt time stays the first one, so timing is unchanged.
        resent = True
        port.write(f"@RESEND {seq}\n".encode("ascii"))
        deadline = time.monotonic() + 10
    result = finish(assembler, header_pc, args.condition, positions, session, db_url, auth,
                    urllib.request.urlopen, limits, args.upload_flagged)
    result["_requested"] = requested
    result["resent"] = resent
    return result


def _describe(result: dict) -> str:
    if "error" in result:
        return f"capture failed: {result['error']}"
    state = "OK" if result["usable"] else "FLAGGED: " + "; ".join(result["violations"])
    upload = (f", uploaded{' with its flags' if result.get('uploaded_flagged') else ''} "
              f"({result['upload_status']})" if "upload_status" in result else "")
    return f"{result['recording_id']}: {state}{upload}"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="command", required=True)
    cap = sub.add_parser("capture", help="request captures over serial")
    cap.add_argument("--port", default="COM5")
    cap.add_argument("--baud", type=int, default=115200)
    cap.add_argument("--count", type=int, default=1)
    cap.add_argument("--interval", type=float, default=5.0, help="target seconds between requests")
    cap.add_argument("--upload", action="store_true", help="also PUT usable recordings to tdoa/latest")
    cap.add_argument("--upload-flagged", action="store_true",
                     help="with --upload, also PUT flagged recordings, with their capture_flags")
    rep = sub.add_parser("replay", help="process a saved serial log offline")
    rep.add_argument("log")
    for p in (cap, rep):
        p.add_argument("--condition", required=True)
        p.add_argument("--out-dir", default=DEFAULT_OUT)
        p.add_argument("--positions", default=str(DEFAULT_POSITIONS))
        p.add_argument("--max-drift-samples", type=float, default=Limits.max_drift_samples,
                       help="largest inter-sensor clock drift across a window, in samples")
    args = ap.parse_args(argv)
    limits = Limits(max_drift_samples=args.max_drift_samples)
    if not CONDITION.fullmatch(args.condition):
        ap.error("condition must be 1–16 letters, digits, '_' or '-'")
    positions = load_positions(Path(args.positions))
    if not positions.get("verified"):
        print("Note: sensor positions are not verified on the rig (sensor_positions.json).")
    if args.command == "capture":
        if args.upload_flagged and not args.upload:
            ap.error("--upload-flagged needs --upload")
        return live_capture(args, positions, limits)
    session = Session(Path(args.out_dir), args.condition, positions)
    lines = []
    for raw in Path(args.log).read_text(encoding="utf-8", errors="replace").splitlines():
        pc, sep, text = raw.partition(" | ")
        try:
            pc_ms = dt.datetime.strptime(pc, "%Y-%m-%d %H:%M:%S.%f").timestamp() * 1000 if sep else None
        except ValueError:
            pc_ms, text = None, raw
        lines.append((pc_ms, text if sep else raw))
    results = process_lines(lines, args.condition, positions, session, limits=limits)
    session.close({"replayed_from": args.log, "cadence": cadence(session.summary)})
    for r in results:
        print(_describe(r) if "line_error" not in r else f"bad line: {r['line_error']}")
    print(f"Session: {session.dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
