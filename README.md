<div align="center">
  <img src="assets/icons/app_icon.png" alt="Timbre Logo" width="76" height="76" />
  <h1>Timbre</h1>
  <p><strong>简洁、跨平台的漫步者（Edifier）桌面蓝牙音箱控制端</strong></p>
  <p>
    <a href="https://github.com/ximmmi/timbre/releases"><img src="https://img.shields.io/github/v/release/ximmmi/timbre?display_name=tag&style=flat-square&color=18181b" alt="Release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS-52525b?style=flat-square" alt="Platform" />
    <img src="https://img.shields.io/badge/Flutter-3.44%2B-02569B?style=flat-square" alt="Flutter" />
  </p>
  <p>
    <a href="https://github.com/ximmmi/timbre/releases">下载安装包</a> ·
    <a href="docs/protocol/edifier_ble_protocol.md">BLE 协议文档</a> ·
    <a href="CHANGELOG.md">更新日志</a> ·
    <a href="https://github.com/ximmmi/timbre/issues">问题反馈</a>
  </p>
</div>

---

## 界面预览

![Timbre 主控制台（深色模式）](docs/images/console_dark.png)

| 主控制台（浅色模式） | 6 段自定义 EQ 均衡器 |
| :---: | :---: |
| ![主控制台浅色模式](docs/images/console_light.png) | ![6 段自定义 EQ](docs/images/eq_dark.png) |

| 系统设置与软件更新 |
| :---: |
| ![设置与软件更新](docs/images/settings_about_dark.png) |

---

## 核心特性

- **多型号目录与硬件能力感知**：内置 63 款漫步者蓝牙音箱配置（已真机验证 **N300**、**M60** 等同协议桌面音箱），通过设备能力位自动适配可用音源、触控灯光、人体感应灯、LDAC 与外观配色，并支持官方产品图本地磁盘缓存。
- **低延迟桌面音控与 Hi-Res 徽标**：实时调节音量、静音、切换输入音源（USB / 蓝牙 / AUX / 光纤 / 同轴等），并按音箱实时解码状态同步显示 **Hi-Res Audio 金标 / 灰标**。
- **6 段参数 EQ 与一键场景**：支持音乐 / 监听 / 电影 / 游戏 / 自定义音效切换及 6 段自定义频响曲线编辑；内置并支持自定义一键场景（如桌面办公、观影沉浸、深夜低噪），联动切换音源、EQ 与音量。
- **一键释放 BLE 连接**：不退出应用即可主动断开 BLE GATT 并暂停自动重连，方便随时使用手机官方 App 控制音箱，需要时一键恢复桌面连接。
- **原生桌面体验**：支持深色 / 浅色 / 跟随系统主题与简体中文 / English 即时切换、离线内置字体（`Inter` / `Noto Sans SC` / `JetBrains Mono`）、系统托盘与 macOS 菜单栏快捷控制、开机自启、最小化到托盘，以及基于 GitHub Releases 的应用内检查更新与下载。
- **离线演示模式**：未连接实体音箱时，可随时切换离线演示模式，完整体验所有交互、EQ 曲线与 BLE 通信日志。

---

## 安装使用

前往 [GitHub Releases](https://github.com/ximmmi/timbre/releases) 下载对应系统的最新安装包：

- **Windows (x64)**
  1. 下载并运行 **`timbre-v*-windows-x64-setup.exe`** 安装向导，按提示完成安装（默认当前用户目录安装，无需管理员权限，亦可在安装时选择为所有用户安装）。
  2. 后续版本可直接在应用内「设置 → 软件更新」一键下载并启动更新向导。
- **macOS**
  1. 下载并双击打开 **`timbre-v*-macos.dmg`** 磁盘镜像，将 **`Timbre.app`** 拖入 `Applications` 文件夹。
  2. 首次启动请授予系统蓝牙访问权限。如因未公证签名触发 Gatekeeper 提示，可在终端执行：
     ```bash
     xattr -cr /Applications/Timbre.app
     ```

---

## 从源码构建

### 环境要求

- [Flutter SDK](https://docs.flutter.dev/get-started/install) `3.44.0` 或更高版本（Dart `3.12+`）
- **Windows**：Visual Studio 2022+（需勾选「使用 C++ 的桌面开发」工作负载）
- **macOS**：Xcode + CocoaPods

### 构建命令

```bash
git clone https://github.com/ximmmi/timbre.git
cd timbre

# 安装依赖
flutter pub get

# 静态分析与测试
dart analyze
flutter test

# 构建 Windows Release（产物位于 build/windows/x64/runner/Release/）
flutter build windows --release

# 构建 macOS Release（产物位于 build/macos/Build/Products/Release/Timbre.app）
flutter build macos --release
```

---

## 协议文档与机型适配

Timbre 通过系统原生 BLE（Windows WinRT / macOS CoreBluetooth）与音箱本地通信，协议分析与字段说明详见：

- BLE 通信协议文档：[`docs/protocol/edifier_ble_protocol.md`](docs/protocol/edifier_ble_protocol.md)
- 内置机型能力目录：[`assets/catalog/speakers_catalog.json`](assets/catalog/speakers_catalog.json)

如你在使用其他漫步者同协议型号时发现字段差异或希望补充实测支持，欢迎提交 [Issue](https://github.com/ximmmi/timbre/issues) 或 Pull Request。

---

## 免责声明与开源协议

- **独立第三方项目**：Timbre 是由个人开发的独立第三方开源软件，与漫步者（Edifier）官方无任何隶属、赞助或授权关系。`Bluetooth®`、`LDAC™`、`Hi-Res Audio™` 等商标均归各自权利人所有。
- **本地安全控制**：本软件仅在本地通过蓝牙低功耗（BLE）执行常规音频参数控制，不涉及固件刷写，也不收集或上传任何用户数据。
- **开源许可**：本项目基于 [MIT License](LICENSE) 开源，Copyright © 2026 **Ming**。
