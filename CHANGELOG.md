# Changelog

All notable changes to **Timbre** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-11-29

### Added
- **Multi-Model Edifier Speaker Catalog**: Built-in catalog covering 63 Edifier Bluetooth speaker models (including live-verified N300 and M60) with automatic model detection, capability gating, color finish selector, and disk-cached product imagery.
- **Native Desktop BLE Control Engine**: Cross-platform BLE control via `universal_ble` (Windows WinRT & macOS CoreBluetooth) supporting Edifier 4809xxxx GATT protocol frames:
  - Real-time volume control, mute/unmute, and instant input source switching (USB, Bluetooth, AUX, Optical, Coaxial, etc. gated per model).
  - Real-time **Hi-Res Audio Gold / Gray certification badge** (`0x68`) synced with active audio codec and sample rate.
  - **6-Band Parametric / Custom EQ**: Preset switching (Music, Monitor, Movie, Game, Custom) with interactive 6-band frequency response curve editor.
  - **Hardware Capabilities (`0xD8`)**: Touch panel light toggle, motion sensor light duration/distance, LDAC quality mode (with Bluetooth reboot confirmation), auto-standby, sleep timer, Bluetooth pairing & audio disconnect, and double-confirmed factory reset.
  - **One-Click Release BLE**: Cleanly disconnects GATT and pauses auto-reconnect so you can instantly hand control back to the mobile app without closing Timbre.
  - **Keep-Alive Heartbeat & Auto-Reconnect**: Configurable lightweight polling to keep BLE awake in USB audio mode.
- **One-Click Scene Presets**: Built-in and user-customizable scenes (Desktop Work, Cinema, Late Night) applying input source, EQ preset, volume, and touch light together.
- **Desktop Integration**:
  - Custom frameless studio window with dark/light/system themes and instant Simplified Chinese (`zh-CN`) / English (`en-US`) switching.
  - Bundled offline typography (`Inter`, `Noto Sans SC`, `JetBrains Mono`) for crisp rendering without external font downloads.
  - System tray (Windows) & menu bar (macOS) resident mode with quick input source switcher, mute toggle, release BLE, and close-to-tray behavior.
  - Launch at login & start minimized to tray (Windows Registry & macOS `SMAppService`).
- **Offline Demo Mode**: Built-in simulated multi-model speaker environment so all controls, EQ curves, scenes, and packet diagnostics can be explored without hardware connected.
- **GitHub Releases Auto-Update & Native Installers**: Startup silent version check, manual check, release notes viewer, in-app download progress with cancel support, and one-click installer launch — distributing Windows x64 Inno Setup installers (`timbre-v*-windows-x64-setup.exe`) and macOS Disk Images (`timbre-v*-macos.dmg`).
