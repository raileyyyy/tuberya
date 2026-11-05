import json
import math
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import fake_firmware as fw  # noqa: E402
import waveform_baseline as wb  # noqa: E402
import waveform_capture as wc  # noqa: E402

POSITIONS = wc.load_positions(wc.DEFAULT_POSITIONS)


def make_session(root: Path, condition="V2", count=8, kpa=(6.0, 6.2, 6.1), flagged=0):
    session = wc.Session(root, condition, POSITIONS)
    lines = []
    for seq in range(1, count + 1):
        lines += fw.lines(seq=seq, condition=condition,
                          samples_fa=fw.signal(amplitude=200 + 20 * seq),
                          samples_fb=fw.signal(amplitude=100 + 10 * seq, phase=0.4))
        lines.append(fw.telemetry(61000 + 500 * seq, kpa[seq % len(kpa)]))
    for seq in range(count + 1, count + 1 + flagged):
        lines += fw.lines(seq=seq, condition=condition,
                          times_fa=fw.detection_times(skip={3}))
    for _ in range(4):
        lines.append(fw.telemetry(62000, kpa[0]))
    wc.process_lines([(1_793_500_000_000.0 + i, l) for i, l in enumerate(lines)],
                     condition, POSITIONS, session)
    session.close({})
    return session.dir


class BaselineTest(unittest.TestCase):
    def test_entry_matches_the_app_schema_and_processing(self):
        with tempfile.TemporaryDirectory() as d:
            session = make_session(Path(d), flagged=1)
            baseline, report = wb.build([session], "V2", "bl-test", 5)
            entry = baseline["V2"]
            self.assertEqual(set(entry), {
                "baseline_id", "operating_condition", "device_id", "sensor_a_id",
                "sensor_b_id", "axis", "sample_rate_hz", "sample_count", "accel_filter",
                "processing", "rms_p99_a_m_s2", "rms_p99_b_m_s2", "recording_count",
                "pressure_mean_psi", "pressure_stddev_psi", "measured_at_ms"})
            self.assertEqual(entry["processing"], "mean_removed_rms_v1")
            self.assertEqual(entry["sensor_a_id"], "mpu6050_fwA")
            self.assertEqual(entry["recording_count"], 8)
            self.assertEqual(len(report["skipped"]), 1, "the flagged recording")
            # RMS: the app's processing, done independently here.
            scale = 9.80665 / 8192
            values = [v * scale for v in fw.signal(amplitude=220)]
            mean = sum(values) / len(values)
            expected = math.sqrt(sum((v - mean) ** 2 for v in values) / len(values))
            self.assertAlmostEqual(report["recordings"][0]["rms_a_m_s2"], expected, places=12)

    def test_p99_matches_linear_interpolation(self):
        values = [0.01 * i for i in range(1, 51)]
        try:
            import numpy
        except ImportError:
            self.skipTest("numpy not installed")
        self.assertAlmostEqual(wb.percentile(values, 99), float(numpy.percentile(values, 99)))

    def test_pressure_from_aligned_telemetry(self):
        with tempfile.TemporaryDirectory() as d:
            session = make_session(Path(d))
            entry = wb.build([session], "V2", None, 5)[0]["V2"]
            self.assertGreater(entry["pressure_mean_psi"], 0.8)
            self.assertGreater(entry["pressure_stddev_psi"], 0)

    def test_clamp_floor_pressure_is_omitted(self):
        with tempfile.TemporaryDirectory() as d:
            session = make_session(Path(d), kpa=(0.0, 1.2))
            baseline, report = wb.build([session], "V2", None, 5)
            self.assertNotIn("pressure_mean_psi", baseline["V2"])
            self.assertIn("clamp floor", report["pressure"])

    def test_too_few_recordings_writes_nothing(self):
        with tempfile.TemporaryDirectory() as d:
            session = make_session(Path(d), count=3)
            with self.assertRaises(ValueError):
                wb.build([session], "V2", None, 30)

    def test_conditions_are_never_mixed(self):
        with tempfile.TemporaryDirectory() as d:
            v1 = make_session(Path(d) / "a", condition="V1", count=5)
            v2 = make_session(Path(d) / "b", condition="V2", count=5)
            with self.assertRaises(ValueError):
                wb.build([v1, v2], "V2", None, 5)

    def test_the_output_file_is_never_overwritten(self):
        with tempfile.TemporaryDirectory() as d:
            session = make_session(Path(d), count=5)
            out = Path(d) / "baseline_V2.json"
            self.assertEqual(wb.main([str(session), "--condition", "V2", "--out", str(out),
                                      "--min-recordings", "5"]), 0)
            self.assertIn("V2", json.loads(out.read_text()))
            with self.assertRaises(FileExistsError):
                wb.main([str(session), "--condition", "V2", "--out", str(out),
                         "--min-recordings", "5"])


if __name__ == "__main__":
    unittest.main()
