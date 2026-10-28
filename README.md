# tuberya
A Multi-Sensor IoT Device for Water Pipe Leak Detection Utilizing TDOA Algorithm

## TDOA leak localization

Admin → Analysis → Leak Localization estimates where a leak sits between
vibration Sensor A and Sensor B from paired, time-aligned waveforms. The
current firmware does not upload those yet, so live mode shows "Waiting for
compatible sensor recordings"; a clearly labelled simulation mode can be
switched on to exercise the algorithm.

- How it works and why it cannot be relied on yet: [docs/tdoa_explanation.md](docs/tdoa_explanation.md)
- Data contract, firmware changes and validation plan: [docs/tdoa_data_contract.md](docs/tdoa_data_contract.md)
- Simulation from the command line: `dart run tool/tdoa_simulation.dart`
- Tests: `flutter test test/tdoa`

## App leak classification (software milestone)

The app classifies the monitored segment from the ESP32's existing frames: signed inlet − outlet flow averaged from the cumulative counters, corroborated by pressure drop and vibration. Results are Normal, Suspect or Leak Detected, shown separately from Offline, Stale and Insufficient Data. Incidents and inbox entries are stored on the device for the signed-in account; a labelled simulation mode demonstrates the flow without hardware. Thresholds are provisional, and nothing here establishes physical detection accuracy.

- Policy, formula and lifecycle: [docs/detection_policy.md](docs/detection_policy.md)
- Checklist, demonstration steps and deferred work: [docs/milestone_checklist.md](docs/milestone_checklist.md)
- Future shared incidents: [docs/shared_alert_design.md](docs/shared_alert_design.md)
- Rules checks (emulator only): `firebase emulators:exec --only firestore --project demo-tuberya "node tool/firestore_rules_check.mjs"`

## Machine learning pilot

Use the [ML starter guide](ml/README.md) and `ml/TuBerya_ML_Starter.ipynb` to audit CSV files and compare leak-detection models on independently labelled experimental trials. The notebook runs in Google Colab. This offline pilot does not change the app or its live alerts.
