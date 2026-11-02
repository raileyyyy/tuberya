"""Tests for waveform_capture.py. Run from the repository root:

    python -I -m unittest discover -s tool/rig/tests
"""
import base64
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import fake_firmware as fw  # noqa: E402
import waveform_capture as wc  # noqa: E402

POSITIONS = wc.load_positions(wc.DEFAULT_POSITIONS)
SWAPPED = {"position_0": POSITIONS["position_L"], "position_L": POSITIONS["position_0"],
           "verified": False}


def run(lines, condition="V2", positions=POSITIONS, session=None, **kw):
    return wc.process_lines([(1_793_500_002_200.0 + i, l) for i, l in enumerate(lines)],
                            condition, positions, session, **kw)


def assemble(lines):
    seq = json.loads(wc.parse_line(lines[0])[1])["seq"]
    a = wc.Assembler(seq)
    for l in lines:
        parsed = wc.parse_line(l)
        if parsed:
            a.add(*parsed)
    return a


class FramingTest(unittest.TestCase):
    def test_round_trip_and_crc(self):
        line = wc.frame("END seq=3 lines=8")
        self.assertEqual(wc.parse_line(line + "\r\n"), ("END", "seq=3 lines=8"))
        corrupted = line.replace("seq=3", "seq=4")
        with self.assertRaises(wc.LineError):
            wc.parse_line(corrupted)
        with self.assertRaises(wc.LineError):
            wc.parse_line("@TW1 END seq=3 lines=8")

    def test_telemetry_and_status_lines_are_not_protocol_lines(self):
        for text in (fw.telemetry(61000, 5.1), "Firebase currentUpload OK", "MPU6050 A ready", ""):
            self.assertIsNone(wc.parse_line(text))

    def test_garbage_before_the_prefix_is_tolerated_by_the_crc(self):
        line = wc.frame("END seq=3 lines=8")
        self.assertEqual(wc.parse_line("��" + line)[0], "END")


class AssemblyTest(unittest.TestCase):
    def test_complete_capture_with_interleaved_telemetry(self):
        lines = fw.lines()
        lines.insert(10, fw.telemetry(61000, 5.1))
        lines.insert(40, "Firebase historyUpload OK")
        [result] = run(lines)
        self.assertTrue(result["usable"], result.get("violations"))

    def test_samples_and_scale_round_trip_little_endian(self):
        sa, sb = fw.signal(), fw.signal(phase=0.4)
        raw = assemble(fw.lines(samples_fa=sa, samples_fb=sb)).assemble()
        self.assertEqual(raw.samples["fa"], sa)
        recording, _ = wc.recording_record(raw, None, POSITIONS)
        a = recording["channels"]["a"]
        decoded = struct.unpack("<2048h", base64.b64decode(a["samples"]))
        self.assertEqual(list(decoded), sa)
        self.assertAlmostEqual(a["scale_m_s2_per_lsb"], 9.80665 / 8192)
        self.assertEqual(a["encoding"], "int16_base64")
        self.assertEqual(a["units"], "m/s^2")

    def test_contract_metadata(self):
        raw = assemble(fw.lines(seq=4, condition="V1")).assemble()
        rec, side = wc.recording_record(raw, None, POSITIONS)
        self.assertEqual(rec["schema_version"], 1)
        self.assertEqual(rec["operating_condition"], "V1")
        self.assertEqual(rec["device_id"], "tuberya-esp32-b0cbd8cf3e70")
        self.assertEqual(rec["accel_filter"], "mpu6050_dlpf0_260hz")
        self.assertEqual(rec["timing"]["clock"], "esp_timer_us")
        self.assertEqual(rec["timing"]["dropped_samples"], 0)
        self.assertAlmostEqual(rec["timing"]["sample_rate_hz"], 1000.0, delta=0.5)
        self.assertTrue(rec["recording_id"].endswith("-00004"))
        self.assertNotIn("calibration", json.dumps(rec))
        self.assertNotIn("hardware_validated", json.dumps(rec))
        # First-sample times: fitted, absolute on the device clock.
        self.assertAlmostEqual(rec["channels"]["a"]["first_sample_us"], fw.START_US + 2_150, delta=40)
        self.assertAlmostEqual(side["timing"]["start_offset_us_fb_minus_fa"], 250, delta=60)

    def test_missing_chunk_is_reported_not_padded(self):
        lines = [l for l in fw.lines() if " s=sb i=150 " not in l]
        a = assemble(lines)
        self.assertEqual(a.missing(), ["sb@150"])
        with self.assertRaises(wc.LineError):
            a.assemble()

    def test_wrong_payload_length_is_rejected(self):
        bad = wc.frame("DAT seq=1 s=sa i=0 n=75 " + base64.b64encode(b"\0" * 10).decode())
        with self.assertRaises(wc.LineError):
            wc.Assembler(1).add(*wc.parse_line(bad))

    def test_end_line_count_must_match(self):
        a = assemble(fw.lines(end_lines=99))
        with self.assertRaises(wc.LineError):
            a.assemble()

    def test_a_resent_header_does_not_replace_the_first(self):
        lines = fw.lines()
        again = fw.lines(header_us=fw.START_US + 9_000_000)
        a = assemble(lines[:1] + again)
        self.assertEqual(a.header["header_us"], fw.START_US + 2_150_000)

    def test_firmware_errors_are_reported(self):
        [result] = run([wc.frame("ERR seq=2 code=no_window")])
        self.assertEqual(result["error"], "no_window")

    def test_condition_must_match_the_request(self):
        [result] = run(fw.lines(condition="V3"), condition="V2")
        self.assertIn("V3", result["error"])


class PositionTest(unittest.TestCase):
    def test_default_mapping_keeps_firmware_labels(self):
        sa = fw.signal()
        raw = assemble(fw.lines(samples_fa=sa)).assemble()
        rec, _ = wc.recording_record(raw, None, POSITIONS)
        self.assertEqual(rec["channels"]["a"]["sensor_id"], "mpu6050_fwA")
        self.assertEqual(POSITIONS["position_0"]["pipe_end"], "outlet")
        decoded = struct.unpack("<2048h", base64.b64decode(rec["channels"]["a"]["samples"]))
        self.assertEqual(list(decoded), sa)

    def test_one_explicit_swap_moves_samples_and_timestamps_together(self):
        sb = fw.signal(phase=0.4)
        raw = assemble(fw.lines(samples_fb=sb)).assemble()
        normal, _ = wc.recording_record(raw, None, POSITIONS)
        swapped, _ = wc.recording_record(raw, None, SWAPPED)
        self.assertEqual(swapped["channels"]["a"]["sensor_id"], "mpu6050_fwB")
        self.assertEqual(swapped["channels"]["a"]["samples"], normal["channels"]["b"]["samples"])
        self.assertEqual(swapped["channels"]["a"]["first_sample_us"],
                         normal["channels"]["b"]["first_sample_us"])

    def test_a_mapping_that_disagrees_with_the_firmware_is_refused(self):
        wrong = json.loads(json.dumps(POSITIONS))
        wrong["position_0"]["sensor_id"] = "mpu6050_fwB"
        raw = assemble(fw.lines()).assemble()
        with self.assertRaises(ValueError):
            wc.recording_record(raw, None, wrong)

    def test_a_mapping_using_one_channel_twice_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "p.json"
            path.write_text(json.dumps({"position_0": POSITIONS["position_0"],
                                        "position_L": POSITIONS["position_0"]}))
            with self.assertRaises(ValueError):
                wc.load_positions(path)


class TimingTest(unittest.TestCase):
    def flagged(self, **kw):
        raw = assemble(fw.lines(**kw)).assemble()
        _, side = wc.recording_record(raw, None, POSITIONS)
        return side

    def test_a_missed_sample_is_counted_and_flagged(self):
        side = self.flagged(times_fa=fw.detection_times(skip={700}))
        self.assertFalse(side["usable"])
        self.assertEqual(side["timing"]["channels"]["fa"]["missed"], 1)
        self.assertEqual(side["timing"]["dropped_samples"], 1)

    def test_missed_data_ready_edges_are_flagged(self):
        fa = fw.header()["channels"]["fa"] | {"missed_edges": 2, "data_ready": "int_pin"}
        side = self.flagged(fa=fa)
        self.assertFalse(side["usable"])
        self.assertTrue(any("edge" in v for v in side["violations"]))

    def test_clock_drift_between_sensors_is_flagged(self):
        side = self.flagged(times_fb=fw.detection_times(first_us=2_250, period_us=999.5, seed=11))
        self.assertFalse(side["usable"])
        self.assertTrue(any("drifted" in v for v in side["violations"]))

    def test_a_wide_detection_window_cannot_rule_out_missed_samples(self):
        fa = fw.header()["channels"]["fa"] | {"max_detect_window_us": 600}
        side = self.flagged(fa=fa)
        self.assertTrue(any("cannot be ruled out" in v for v in side["violations"]))

    def test_a_large_start_offset_is_flagged(self):
        side = self.flagged(times_fb=fw.detection_times(first_us=9_000, seed=11))
        self.assertTrue(any("start offset" in v for v in side["violations"]))

    def test_capture_time_prefers_the_device_ntp_clock(self):
        raw = assemble(fw.lines()).assemble()
        _, side = wc.recording_record(raw, 1_793_500_009_999.0, POSITIONS)
        self.assertEqual(side["captured_at_source"], "device_ntp")

    def test_without_ntp_the_pc_clock_minus_elapsed_device_time_is_used(self):
        raw = assemble(fw.lines(wall_ms=None)).assemble()
        rec, side = wc.recording_record(raw, 1_793_500_010_000.0, POSITIONS)
        self.assertEqual(side["captured_at_source"], "pc_clock_minus_serial_elapsed")
        # Header sent 2.15 s after capture start; first sample 2.0 ms after it.
        self.assertAlmostEqual(rec["captured_at_ms"], 1_793_500_010_000 - 2148, delta=1)


class _Response:
    status = 200

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class UploadTest(unittest.TestCase):
    def setUp(self):
        self.requests = []

    def opener(self, request, timeout):
        self.requests.append(request)
        return _Response()

    def test_local_only_by_default(self):
        [result] = run(fw.lines(), opener=self.opener)
        self.assertNotIn("upload_status", result)
        self.assertEqual(self.requests, [])

    def test_upload_is_one_put_of_the_complete_recording(self):
        [result] = run(fw.lines(), db_url="https://example-db.test/", opener=self.opener)
        self.assertEqual(result["upload_status"], 200)
        [request] = self.requests
        self.assertEqual(request.get_method(), "PUT")
        self.assertEqual(request.full_url, "https://example-db.test/water_monitoring/tdoa/latest.json")
        body = json.loads(request.data)
        self.assertEqual(body["uploaded_at"], {".sv": "timestamp"})
        self.assertEqual(body["channels"]["a"]["sample_count"], 2048)
        self.assertEqual(body["channels"]["b"]["sample_count"], 2048)

    def test_flagged_recordings_are_never_uploaded(self):
        [result] = run(fw.lines(times_fa=fw.detection_times(skip={5})),
                       db_url="https://example-db.test", opener=self.opener)
        self.assertFalse(result["usable"])
        self.assertEqual(self.requests, [])
        raw = assemble(fw.lines(times_fa=fw.detection_times(skip={5}))).assemble()
        rec, side = wc.recording_record(raw, None, POSITIONS)
        with self.assertRaises(ValueError):
            wc.upload(rec, side, "https://example-db.test", opener=self.opener)

    def test_flagged_recordings_upload_only_on_request_and_with_flags(self):
        [result] = run(fw.lines(times_fa=fw.detection_times(skip={5})),
                       db_url="https://example-db.test", opener=self.opener,
                       upload_flagged=True)
        self.assertTrue(result["uploaded_flagged"])
        [request] = self.requests
        body = json.loads(request.data)
        self.assertTrue(any("missed" in f for f in body["capture_flags"]))

    def test_usable_recordings_carry_no_flags(self):
        run(fw.lines(), db_url="https://example-db.test", opener=self.opener,
            upload_flagged=True)
        self.assertNotIn("capture_flags", json.loads(self.requests[0].data))

    def test_only_https_database_urls(self):
        raw = assemble(fw.lines()).assemble()
        rec, side = wc.recording_record(raw, None, POSITIONS)
        with self.assertRaises(ValueError):
            wc.upload(rec, side, "http://example-db.test", opener=self.opener)


class SessionTest(unittest.TestCase):
    def test_files_are_saved_once_and_flagged_ones_are_marked(self):
        with tempfile.TemporaryDirectory() as d:
            session = wc.Session(Path(d), "V2", POSITIONS)
            ok, bad = run(fw.lines(seq=1) + [fw.telemetry(62000, 5.2)]
                          + fw.lines(seq=2, times_fa=fw.detection_times(skip={9})),
                          session=session)
            session.close({"cadence": wc.cadence(session.summary)})
            names = sorted(p.name for p in (session.dir / "recordings").iterdir())
            self.assertEqual(len(names), 4)
            self.assertTrue(any(n.endswith(".flagged.json") for n in names))
            self.assertEqual(len((session.dir / "telemetry.jsonl").read_text().splitlines()), 1)
            summary = json.loads((session.dir / "session.json").read_text())
            self.assertEqual(summary["cadence"]["complete"], 2)
            with self.assertRaises(FileExistsError):
                session.save(json.loads(Path(ok["path"]).read_text()),
                             {"usable": True, "recording_id": ok["recording_id"]})


if __name__ == "__main__":
    unittest.main()


class AppFixtureTest(unittest.TestCase):
    """The Dart tests parse fixtures made by this code; they must match."""

    def test_fixtures_are_current(self):
        root = Path(__file__).resolve().parents[3] / "test" / "fixtures"
        fixtures = fw.app_fixtures()
        for name, key in (("rig_capture_recording.json", "recording"),
                          ("rig_capture_baseline.json", "baseline")):
            saved = json.loads((root / name).read_text(encoding="utf-8"))
            self.assertEqual(saved, fixtures[key], f"regenerate test/fixtures/{name}")
