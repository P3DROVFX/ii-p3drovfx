# ii Weather (`apps/weather.qml`)

Standalone Material 3 Expressive weather app for **ii-p3drovfx** (Quickshell/QML). Runs in its own `qs -p` process so closing the window returns 100% of its RAM to the OS and leaves zero footprint in the shell (`qs -c ii`).

## How to run

```bash
qs -p ~/.config/quickshell/ii/apps/weather.qml                              # open
qs -p ~/.config/quickshell/ii/apps/weather.qml ipc call weather open air    # switch page / focus
qs -p ~/.config/quickshell/ii/apps/weather.qml ipc call weather refresh     # force refresh
qs -p ~/.config/quickshell/ii/apps/weather.qml ipc call weather quit        # close cleanly
qs -c ii ipc call weatherApp open                                           # launch via shell (reuses open window)
```

Keyboard shortcuts:
- `Ctrl+1..4`: Overview, Forecast, Air quality, Map
- `Ctrl+,`: Settings
- `Ctrl+R`: Refresh
- `Ctrl+N`: Add place
- `Ctrl+↑ / ↓`: Previous / next place
- `Ctrl+W` / `Ctrl+Q`: Close
- `Esc`: Close open side sheet, then exit Settings

## Architecture & API decision

- **Keyless primary data (Open-Meteo):** Live weather, 5-day / 3-hour forecast (40 steps), air quality (current + 4-day hourly forecast), and city search (geocoding) all use Open-Meteo (`api.open-meteo.com`, `air-quality-api.open-meteo.com`, `geocoding-api.open-meteo.com`) plus IP location (`ipinfo.io` with `ip-api.com` fallback) and `api.bigdatacloud.net` reverse geocoding. The app works out of the box without requiring an API key.
  - Note: Open-Meteo does not report `NO` separately in its air-quality endpoint, so the `NO` card displays `—` with the `Not indexed` badge rather than inventing a value.
- **Optional OpenWeather API key (Map overlays):** The Settings page retains the OpenWeather API key form (stored securely in `KeyringStorage` under `apiKeys.openweather`, with show/hide, paste, Save, Test key, and Get a free key). When a valid key is saved, the Map page overlays all 5 OpenWeather tile layers (`precipitation_new`, `clouds_new`, `wind_new`, `temp_new`, `pressure_new`) over OpenStreetMap base tiles. Without a key, the OSM base map and saved place pins still work and a banner links directly to Settings.
- **Pure logic (`apps/weather/logic/WeatherLogic.js`):** `.pragma library` module with normalization (Open-Meteo and OpenWeather), daily aggregation using place-local timezones, Magnus dew point, Beaufort scale, AQI pollutant thresholds, unit conversions, icon mapping, and Web Mercator `tileXY`. Covered by `node --test tests/weather_logic.test.cjs` (8/8 passing).
- **Single source of truth (`apps/services/WeatherAppService.qml`):** Zero child processes for networking (`XMLHttpRequest` only), max 2 concurrent requests, 12 s per-request timeout, per-place generation tokens, deduplicated queue, debounced JSON persistence to `${Directories.appsState}/weather.json` and `${Directories.appsState}/weather-cache.json`.
- **Single-page Loader & zero Canvas:** Only the active page exists; side sheets (`AddPlaceSheet`, `PlaceMenuSheet`) are created on open and destroyed on close via `ClockSidePanel`. All charts (`SunArc`, `WindCompass`, `PressureGauge`, `LineChart`, `Ring`, `BarStrip`, `RangeBar`) use `QtQuick.Shapes` or `Rectangle`. Map tiles are bounded to a 4×3 grid (`sourceSize: 256×256`, `cache: false`) so exiting Map releases them.

## Button alignment audit (Section 7)

All action buttons center their `[icon + label]` group horizontally and vertically via `anchors.centerIn: parent` without `Layout.fillWidth` on labels or manual baseline offsets:
- Top bar view switcher (`WeatherSegmented` → `ButtonGroup` + `GroupButton`)
- Top bar unit toggle (`°C` / `°F`, `ClockButton` tonal) and refresh icon button
- Rail footer buttons (`Add place` and `Settings`, 60 px height, 3 px gap, 23/6 joined radii)
- Map layer switcher (`WeatherSegmented`) and connected zoom/recenter stack (52 px)
- Settings action buttons (`Save key`, `Test key`, `Get a free key`, `Clear` cache)
- Empty state buttons (`Add place`, `Use my location`, `Save`, `Get a free key`)
- Sheet footer buttons (`Use my location`, `Move up`, `Move down`, `Save name`, `Remove place`)
- Bar `WeatherPopup` footer button (`Open Weather`)

## Verification & footprint

Measured with `qs -p ~/.config/quickshell/ii/apps/weather.qml` (`smaps_rollup`, `pgrep -P`):

| State | PSS | Pss_Anon | Child processes | Warnings / Errors |
|---|---|---|---|---|
| Overview (idle) | 147.8 MB | 84.4 MB | 0 | 0 |
| After visiting all pages (Forecast, Air, Map, Settings, Overview) | 169.0 MB | 102.2 MB | 0 | 0 |
| After 10× Overview ↔ Map cycles | 171.8 MB (+2.8 MB) | 104.8 MB | 0 | 0 |
| After closing (`ipc call weather quit`) | 0 MB in shell | 0 MB | 0 | 0 |
