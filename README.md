# tuberya
A Multi-Sensor IoT Device for Water Pipe Leak Detection Utilizing TDOA Algorithm

## TDOA leak localization

Admin → Analysis → Leak Localization estimates where a leak sits between
vibration Sensor A and Sensor B from paired, time-aligned waveforms. The
current firmware does not upload those yet, so live mode shows "Waiting for
compatible sensor recordings"; a clearly labelled simulation mode can be
switched on to exercise the algorithm.

- Data contract, firmware changes and validation plan: [docs/tdoa_data_contract.md](docs/tdoa_data_contract.md)
- Simulation from the command line: `dart run tool/tdoa_simulation.dart`
- Tests: `flutter test test/tdoa`
