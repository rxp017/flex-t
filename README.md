<p align="center">
  <img src="docs/brand/logo-512.png" alt="Flex T. Logo" width="104" />
</p>

<h1 align="center">Flex T.</h1>

<p align="center">
  <strong>Local-first Liquid Glass AI token counter &amp; flex dashboard for Windows, Android, and Web Chats.</strong><br/>
  Built for <strong>Antigravity</strong> (+ IDE toggle), <strong>Codex</strong>, <strong>Claude Code</strong>, plus <strong>ChatGPT Web</strong>, <strong>Claude Web</strong>, and <strong>Gemini Web</strong> — tuned for 120 FPS smoothness and end-to-end encrypted phone sync.
</p>

<p align="center">
  <a href="https://github.com/rxp017/flex-t/releases/latest/download/FlexT-windows-x64.zip">
    <img src="https://img.shields.io/badge/Download_for_Windows-Portable_ZIP_(FlexT.exe)-0A84FF?style=for-the-badge&logo=windows&logoColor=white" alt="Download Windows Portable ZIP" />
  </a>
  &nbsp;
  <a href="https://github.com/rxp017/flex-t/releases/latest/download/FlexT-android.apk">
    <img src="https://img.shields.io/badge/Download_for_Android-APK_Companion-30D158?style=for-the-badge&logo=android&logoColor=white" alt="Download Android APK" />
  </a>
  &nbsp;
  <a href="https://github.com/rxp017/flex-t/releases/latest/download/FlexT-web-extension.zip">
    <img src="https://img.shields.io/badge/Browser_Extension-Chrome_%26_Edge_MV3-FF9F0A?style=for-the-badge&logo=googlechrome&logoColor=white" alt="Download Browser Extension" />
  </a>
  &nbsp;
  <a href="https://github.com/rxp017/flex-t/releases/latest/download/FlexT-Setup-x64.exe">
    <img src="https://img.shields.io/badge/Windows_Installer-Setup_EXE-5E5CE6?style=for-the-badge&logo=windows&logoColor=white" alt="Download Windows Installer" />
  </a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
  <img src="https://img.shields.io/badge/100%25_Local-SQLite_WAL-30D158?style=flat-square" alt="100% Local" />
  <img src="https://img.shields.io/badge/Sync-AES--256--GCM_E2E-64D2FF?style=flat-square" alt="E2E Encrypted Sync" />
  <img src="https://img.shields.io/badge/UI-Liquid_Glass_120_FPS-BF5AF2?style=flat-square" alt="Liquid Glass 120 FPS" />
</p>

<p align="center">
  <img src="docs/screenshots/desktop-overview-dark.png" alt="Flex T. Windows Desktop Overview (Dark)" width="100%" />
</p>

---

## Screenshots

### Desktop — Light Mode, Analytics, Chats & Phone Sync

<table>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/desktop-overview-light.png" alt="Desktop Overview (Light Mode)" /><br/>
      <sub><strong>Light Mode</strong> — Frosted white Apple Liquid Glass over soft pastel mesh</sub>
    </td>
    <td width="50%">
      <img src="docs/screenshots/desktop-overview-analytics.png" alt="Models, Token Mix & Hourly Matrix" /><br/>
      <sub><strong>Models &amp; Timing</strong> — Rounded-cap donut, cache efficiency, 7×24 matrix, and projects</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/desktop-chats.png" alt="Chats Explorer" /><br/>
      <sub><strong>Chats Explorer</strong> — Searchable history across all sources with subagent rollups</sub>
    </td>
    <td width="50%">
      <img src="docs/screenshots/desktop-phone-sync.png" alt="Phone Companion Sync" /><br/>
      <sub><strong>Phone Sync</strong> — Screen-safe hidden QR shield, same Wi-Fi server, and E2E encrypted relay</sub>
    </td>
  </tr>
</table>

### Mobile Companion (Android) & Shareable Flex Cards

<table>
  <tr>
    <td width="25%">
      <img src="docs/screenshots/mobile-summary-dark.png" alt="Mobile Summary (Dark)" /><br/>
      <sub><strong>Summary (Dark)</strong></sub>
    </td>
    <td width="25%">
      <img src="docs/screenshots/mobile-summary-light.png" alt="Mobile Summary (Light)" /><br/>
      <sub><strong>Summary (Light)</strong></sub>
    </td>
    <td width="25%">
      <img src="docs/screenshots/mobile-activity-dark.png" alt="Mobile Activity Heatmap" /><br/>
      <sub><strong>Activity &amp; Projects</strong></sub>
    </td>
    <td width="25%">
      <img src="docs/screenshots/mobile-awards-dark.png" alt="Mobile Fitness Awards" /><br/>
      <sub><strong>16 Awards</strong></sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/share-glass.png" alt="Flex T. Shareable Glass Card (1200x675)" width="88%" /><br/>
  <sub><strong>Privacy-Safe Share Card</strong> — Export crisp 1200×675 Glass or 1080×1920 Story PNGs with zero chat titles, project names, or emails</sub>
</p>

---

## Quick Download & Run

### Windows (Portable ZIP — Recommended, No Installer Needed)

1. Click **[Download for Windows (Portable ZIP)](https://github.com/rxp017/flex-t/releases/latest/download/FlexT-windows-x64.zip)** (`FlexT-windows-x64.zip`).
2. Right-click the ZIP file → **Extract All…** (this unpacks a neat `FlexT` folder with all required runtime files).
3. Open the `FlexT` folder and double-click **`FlexT.exe`**.

*(Prefer a Start Menu installer? Grab [`FlexT-Setup-x64.exe`](https://github.com/rxp017/flex-t/releases/latest/download/FlexT-Setup-x64.exe) from the same release.)*

> **SmartScreen & Firewall tip:** Because open-source releases are unsigned, Windows SmartScreen may ask before the first launch — click **More info → Run anyway**. If Windows Firewall prompts for local network access, allow **Private networks** for instant same-Wi-Fi syncing with your phone.

### Browser Extension — ChatGPT, Claude & Gemini Web (3 Steps)

Count your full web chat history in seconds — including multi-turn context caching, reasoning tokens, **image generation, video generation, file generation, and code generation** — with exact `o200k_base` BPE tokenization and 6-worker parallel sync:

1. In the **Flex T.** desktop app, open **Sources → Install Browser Extension** (this unpacks the bundled extension folder and opens it automatically — or download **[`FlexT-web-extension.zip`](https://github.com/rxp017/flex-t/releases/latest/download/FlexT-web-extension.zip)** and extract it).
2. In Chrome or Edge, open `chrome://extensions` (or `edge://extensions`), enable **Developer mode**, click **Load unpacked**, and pick that folder.
3. On the Flex T. setup tab that opens, click **I Agree — Open All 3 Sites & Start Counting** (if any site is signed out, Flex T. guides you to sign in first, then automatically loads and counts your entire chat history in parallel + live turns).

> **Instant Offline Import (Optional):** Already have a ChatGPT or Claude Data Export archive (`conversations.json` or `.zip`)? Click **Sources → Import Export (.zip / .json)** inside Flex T. Desktop to count thousands of historical chats locally in ~1–2 seconds with zero raw chat text stored.

### Android Mobile Companion (3 Steps)

1. Download **[`FlexT-android.apk`](https://github.com/rxp017/flex-t/releases/latest/download/FlexT-android.apk)** on your Android phone and install it.
2. On your Windows PC, open **Flex T. → Phone → Reveal QR**.
3. Open **Flex T.** on your phone, tap **Scan QR code**, and point your camera at the screen. Your phone stays synced automatically over local Wi-Fi and encrypted relay.

---

## Key Features

- **Liquid Glass UI with native Windows 11 controls (Dark & Light)** — Real GLSL edge-lensing & Fresnel refraction over a pre-baked mesh wallpaper (zero per-frame `BackdropFilter`), Windows-native top-right caption buttons, bundled Inter / InterDisplay typography, and `CupertinoIcons`.
- **Web Chats companion extension & Export Importer (98–99% accuracy)** — Consent-first Chrome/Edge MV3 extension for **ChatGPT Web**, **Claude Web**, and **Gemini Web** with 6-worker unthrottled parallel sync (including ChatGPT Projects/Gizmos, all Claude orgs, and direct Gemini RPC), bundled `o200k_base` BPE tokenization, multimodal image/video/file/code/thinking counting, plus 1-click offline `.zip`/`.json` Data Export import inside Flex T. Desktop (zero raw chat text stored).
- **Accurate Orchestrator model segregation & API pricing** — Automatically resolves multi-model Orchestrator runs and subagents to their exact underlying models (`Gemini Neon`, `Gemini Carbon`, `Gemini Helium`, `Gemini Hydrogen`, `Gemini Argon`, `Gemini 3.8 Flash`, `Claude Opus/Sonnet/Haiku 4.x & 5.x`, `GPT-6.3 Astra`, `GPT-6.1 Sol`, `GPT-5.6 Terra/Luna/T Mini`, and more) with verified 2026 API pricing (fully customizable in Settings).
- **Engineered for 120 FPS** — Isolated GPU-cached card layers, zero-rebuild scroll paths, adaptive frame-time monitoring (`Auto / Full / Reduced` effects in Settings), and native highest-refresh-rate promotion on 90 Hz / 120 Hz Android displays.
- **Live rolling counter & pace** — Rolling odometer hero with 3-ring Activity Cluster (Daily Goal, Streak, Cache Hit), live 5-minute token pace, 60-minute sparkline, and system tray watcher.
- **Years of history in seconds** — Pure-Dart incremental SQLite WAL indexer reads Antigravity, Codex (`.jsonl` and archived `.jsonl.zst`), and Claude Code logs strictly read-only.
- **Multi-account swap awareness** — Detects Antigravity App and Antigravity IDE accounts separately (alongside Codex and Claude Code), credits each turn to the active signed-in account even when continuing an older chat after swapping accounts, deduplicates repeating chats automatically, supports inline account renaming, and prompts **"Add to my total?"** whenever you switch into a new or skipped account.
- **Seamless 1-click in-app updates** — Checks GitHub Releases automatically on Windows (in-place `robocopy` replacement for portable ZIP and direct silent upgrade for Setup EXE) and Android (persistently signed APK downloaded into app storage and handed directly to the Android Package Installer without needing to uninstall first).
- **Privacy-first sharing** — One-click **Private Mode** blurs chat titles, workspaces, and emails across the UI; exported Glass (`1200×675`) and Story (`1080×1920`) PNGs never contain sensitive text.
- **Pocket companion sync** — Your laptop is your database; your Android phone pulls compressed, **AES-256-GCM** encrypted snapshots over same Wi-Fi first, falling back seamlessly to an end-to-end encrypted blind Cloudflare Workers relay.

---

## Supported Plugins (100% Read-Only)

Flex T. never writes to or locks any AI tool's directory. External databases are always opened strictly read-only.

| Source | Paths Scanned | Notes |
| --- | --- | --- |
| **Antigravity** | `~/.gemini/antigravity` (+ optional `~/.gemini/antigravity-ide` toggle) | Reads transcripts and conversation state; detects Antigravity App & IDE accounts separately and deduplicates repeating chats automatically. |
| **Codex** | `~/.codex` | Incrementally indexes live `.jsonl` and archived `.jsonl.zst` sessions across all local accounts, plus 5h / 7d usage limits. |
| **Claude Code** | `~/.claude/projects` | Incrementally indexes per-project session logs with cache read/write breakdown. |
| **ChatGPT Web** | Local loopback bridge (`127.0.0.1`) | Browser extension reads full branching history, o1/o3/o4 reasoning, DALL-E/GPT-Image, Code Interpreter & sandbox files. |
| **Claude Web** | Local loopback bridge (`127.0.0.1`) | Browser extension reads full org chat trees, Extended Thinking traces, Artifacts, and attachments. |
| **Gemini Web** | Local loopback bridge (`127.0.0.1`) | Browser extension uses direct `batchexecute` RPC (`MaZiqc` / `hNvQHb`) with DOM fallback for 6x parallel history sync, exact historical timestamps, thinking, Imagen images, Veo videos, Canvas & code blocks. |

---

## Privacy & Security

- **100% local database:** All parsing and storage live locally on your PC in `%APPDATA%\Flex T\index.db`.
- **End-to-end encrypted sync:** Snapshots are gzipped and sealed with **AES-256-GCM** using a 32-byte key that only leaves your PC through your pairing QR code.
- **Blind relay:** The relay stores opaque ciphertext keyed by a derived channel hash and requires a derived write token to update or delete. Self-host your own in 4 commands via [relay/README.md](relay/README.md).
- **Screen-safe QR:** Hidden behind a privacy shield by default and auto-hides 60 seconds after reveal.

---

## Architecture

```mermaid
flowchart LR
  subgraph Tools["Local AI Tools (Read-Only)"]
    AG["Antigravity + IDE"]
    CX["Codex (.jsonl / .zst)"]
    CC["Claude Code"]
  end

  subgraph Core["flex_core (Pure Dart)"]
    PLUG["SourcePlugin Adapters"]
    DB[("Local SQLite WAL Index")]
    SNAP["StatsBuilder → Snapshot"]
  end

  subgraph Desktop["Windows App (FlexT.exe)"]
    UI["Apple Liquid Glass UI\n(GLSL Refraction + 120 FPS)"]
    LAN["Local Wi-Fi HTTP :47615"]
    ENC["AES-256-GCM Seal"]
  end

  RELAY["Cloudflare Workers + D1 Relay\n(ciphertext only)"]
  PHONE["Android Companion (iOS-Style 4-Tab Liquid Glass)"]

  AG & CX & CC --> PLUG --> DB --> SNAP
  SNAP --> UI
  SNAP --> ENC --> LAN --> PHONE
  ENC --> RELAY --> PHONE
```

---

## Build from Source

Prerequisites:
- [Flutter 3.50.3](https://docs.flutter.dev/) with Windows desktop toolchain (Visual Studio C++ Build Tools)
- Windows **Developer Mode** enabled (`Settings → System → For developers → Developer Mode: On`)

Run the Windows desktop app:
```bash
cd app
flutter pub get
flutter run -d windows
```

Preview the mobile companion layout on Windows (`412×915`):
```bash
cd app
flutter run -d windows --dart-define=FLEXT_MODE=viewer
```

Run tests:
```bash
cd packages/flex_core && dart test
cd ../../app && flutter test --exclude-tags golden
```

---

## Contributing & License

Want to add a plugin for Cursor, Windsurf, Aider, or another AI coding tool? Read [CONTRIBUTING.md](CONTRIBUTING.md) for a step-by-step `SourcePlugin` guide.

Released under the [MIT License](LICENSE).
