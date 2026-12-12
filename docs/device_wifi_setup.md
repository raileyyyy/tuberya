# Device Wi-Fi setup

Status (12 Dec 2026): [`tuberya_with_dynamic_wifi.ino`](../tuberya_with_dynamic_wifi.ino) (`tuberya-final-wifisetup-2`; `wifisetup-1` was 9 Dec) is in the repository. `wifisetup-2` captures a TDOA recording every 5 s ([waveform_capture.md](waveform_capture.md#5-s-capture-tuberya-final-wifisetup-2)) and starts the Wi-Fi driver before checking for a saved network, so a saved network is found at power-up. It has **not been compiled, flashed or run on the board**. It is `tuberya_final.ino` plus the Wi-Fi setup below; `tuberya_final.ino` still uses the Wi-Fi credentials typed into the sketch.

With this sketch, the ESP32 joins Wi-Fi without re-flashing and without opening the enclosure. When it cannot reach a saved network, it opens its own setup hotspot. A phone joins the hotspot and chooses the network on a setup page. The sketch uses [WiFiManager](https://github.com/tzapu/WiFiManager) for the hotspot and the page.

## Building the sketch

Open `tuberya_with_dynamic_wifi.ino` on its own. The Arduino IDE builds every `.ino` file in a sketch folder together, so it must not share a folder with `tuberya_final.ino` (the IDE offers to move it into a `tuberya_with_dynamic_wifi` folder when opened). Set `DATABASE_URL` as in `tuberya_final.ino`. Install **WiFiManager by tzapu** from the Arduino Library Manager, alongside the libraries the sketch already needs (FirebaseClient, Adafruit MPU6050). `WIFI_SSID` and `WIFI_PASSWORD` can stay blank. If they are set, they are used only until a network is saved through the setup page.

## When the setup hotspot opens

| Situation | What the device does |
| --- | --- |
| No network saved | Opens the hotspot at power-up. |
| Saved network unreachable for 1 minute (moved, router changed, password changed) | Opens the hotspot. |
| An administrator taps **Change network** in the app (device online) | Opens the hotspot within about 10 seconds. It keeps uploading on its current network until a new one is saved. |
| BOOT button held for 5 seconds (enclosure open only) | Forgets the saved network and opens the hotspot. |

The hotspot is named `TuBerya-Setup-XXXX`, where `XXXX` is the end of the board's `device_id`. Its password is `tuberya-setup`. The app shows both. If no phone joins within 5 minutes, the hotspot closes and the device goes back to its saved network. Sensor sampling and waveform capture keep running while the hotspot is open; uploads pause only while the device has no internet.

## Steps (also in the app)

1. In the app, open **Sensors** (residents) or **Sensor nodes** (administrators) and tap **Setup steps**.
2. Near the device, join `TuBerya-Setup-XXXX` from the phone's Wi-Fi settings.
3. A "Sign in to network" page opens. If it does not, browse to `192.168.4.1`.
4. Tap **Configure WiFi**, choose the network, enter its password and tap **Save**.
5. Reconnect the phone to its usual network. Readings return within about a minute, and the app shows the device's network and signal strength.

## The app request

The app writes `{"requested_at": <server time>, "requested_by": <uid>}` to `/water_monitoring/device_commands/wifi_setup`. While online, the device reads that path every 10 seconds, deletes the request and opens the hotspot. A request more than 2 minutes old is deleted without acting on it, so a device that was offline does not open its hotspot later. Only administrators see the button. The Realtime Database rules are open, so that restriction is in the app only. No Wi-Fi password passes through the database.

## Telemetry fields

Each `/water_monitoring/current` frame's `device` block now also carries:

| Field | Meaning |
| --- | --- |
| `device_id` | `tuberya-esp32-` plus the board's MAC address. |
| `wifi_ssid` | The network the board is on. |
| `wifi_rssi` | Signal strength in dBm. |

Readers that ignore unknown fields, including the app and `tool/rig/analyze_run.py`, are unaffected.

## Limits

- 2.4 GHz networks only. Networks that need a login page (school, mall) do not work. A phone hotspot does.
- Someone must be within Wi-Fi range of the device to join its hotspot.
- A router outage longer than 1 minute also opens the hotspot. The device returns to its saved network when the hotspot closes, up to 5 minutes later.

## Checks on the board

1. Flash with blank `WIFI_SSID`. The serial monitor shows `Wi-Fi setup: hotspot TuBerya-Setup-XXXX open (no saved network)`.
2. Join the hotspot, save a phone hotspot's network. The serial monitor shows `Wi-Fi setup: saved and joined …`, then `Firebase initialized`, and readings appear in the app with the network name.
3. Power-cycle the board. It rejoins the saved network without opening the hotspot.
4. From an administrator account, tap **Change network**. The hotspot opens within about 10 seconds while readings keep arriving. Leave it unused; it closes after 5 minutes.
5. Turn off the saved network. After about 1 minute the hotspot opens. Turn the network back on; within 5 minutes the device reconnects.
