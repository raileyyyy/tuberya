# TuBerya documentation

Start with the [developer guide](developer_guide.md) for setup, the code map and verification commands. For an AI-assisted task, point the tool to the root [AGENTS.md](../AGENTS.md) and the relevant row below. [CLAUDE.md](../CLAUDE.md) imports the same guidance.

| Task | Read |
| --- | --- |
| Set up the app, test sign-in or change permissions | [Developer setup](developer_guide.md#local-setup), [account and platform checks](consultation_setup.md), [Firestore rules](../firestore.rules) |
| Change telemetry parsing, flow evidence or alert classification | [Detection policy](detection_policy.md), [code and test map](developer_guide.md#code-and-test-map) |
| Change waveform fields, calibration or the localization panel | [TDOA data contract](tdoa_data_contract.md), [TDOA explanation](tdoa_explanation.md), [paired waveform capture](waveform_capture.md) |
| Work on ESP32 Wi-Fi or prepare a rig run | [Device Wi-Fi setup](device_wifi_setup.md), [paired waveform capture](waveform_capture.md), [physical test plan](physical_test_plan.md) |
| Change phone alerts, incident history or notification privacy | [Android background alerts](background_alerts.md), [incident storage](detection_policy.md#where-incidents-and-notifications-live) |
| Change reporting or dashboard navigation | [Code and test map](developer_guide.md#code-and-test-map) |
| Work on cloud alerts or research cross-device alerts | [Cloud alert function (undeployed)](alert_function.md), [shared alerts (proposal)](shared_alert_design.md) |
| Review previous work or reproduce a finding | [Milestone checklist](milestone_checklist.md), [October 2026 alert review](alert_review_2026-10-23.md) |

Use the source and tests to check what the current checkout does. Use the dated rig notes to check what was measured. Update the relevant topic page when a change affects its behavior or data contract.
