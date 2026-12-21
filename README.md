<div align="center">

<img src="docs/assets/refract-icon.png" alt="Refract App Icon" width="116" height="116" />

# Refract

**Local video & image uniquifier for macOS and Google Chrome.**
<br />
Fresh digital fingerprints for Instagram Reels, TikTok, YouTube Shorts, and ad creatives. Zero visible degradation. Zero cloud uploads.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B%20%7C%20Liquid%20Glass-1c7eff?style=flat-square&logo=apple&logoColor=white)](#quick-start)
[![Chrome MV3](https://img.shields.io/badge/Chrome-Manifest%20V3-34a853?style=flat-square&logo=googlechrome&logoColor=white)](#2-install-the-chrome-extension)
[![100% Local](https://img.shields.io/badge/Privacy-100%25%20Local-6e56cf?style=flat-square)](#architecture)
[![App Size](https://img.shields.io/badge/App%20Binary-3.5%20MB-0a0f1c?style=flat-square)](#benchmarks)
[![License: MIT](https://img.shields.io/badge/License-MIT-gray?style=flat-square)](LICENSE)

[**Quick Start**](#quick-start) · [**How It Works**](#what-refract-changes) · [**Chrome Interception**](#2-install-the-chrome-extension) · [**Benchmarks**](#benchmarks) · [**Русская версия**](#русская-версия)

</div>

---

## Why Refract exists

Most video uniquifiers force you to upload raw footage to slow Telegram bots or paid web wrappers that cap file size at 50 MB, crush bitrate into mush, leak FFmpeg `Lavf` muxer tags, or flip your subtitles backwards.

Refract runs directly on your Mac hardware. You drop a 10-second Reel or a 2-hour 4K HDR `.mov` into a native SwiftUI **Apple Liquid Glass** window, pick **1 to 20 copies**, and watch Apple VideoToolbox finish in seconds. Open Chrome, select a file on Instagram, TikTok, YouTube Studio, or Meta Ads Manager, and Refract intercepts the upload locally, processes it on your Mac, and hands the fresh copy straight to the page.

| Feature | Web / Telegram Bots | Refract |
| --- | --- | --- |
| **Runs locally on your Mac** | Uploads to third-party servers | **100% local (`127.0.0.1` loopback only)** |
| **File size & duration limits** | 20–100 MB caps | **Unlimited in Mac app** |
| **Batch multi-copy output** | Usually 1 file at a time | **1 to 20 stratified distinct copies per file** |
| **Apple Silicon GPU speed** | Slow CPU queues | **Hardware `h264_videotoolbox` + `aac_at` + CoreImage** |
| **iPhone 10-bit HDR safety** | Washed-out grey exports | **Automatic HDR to SDR `bt709` conversion** |
| **Subtitle & logo protection** | Random horizontal flips | **Horizontal flip OFF by default** |
| **Before / After proof** | Blind trust | **Real SHA-256, Metadata, SSIM, and pHash telemetry** |
| **Chrome upload interception** | Manual download & re-upload | **Auto-intercepts `<input type="file">` & drag-drop** |
| **Price & binary weight** | Subscriptions / bloated Electron | **Free, open-source MIT, 3.5 MB app + 50 KB extension** |

---

## What Refract changes

Platform deduplication checks five layers, so renaming a file or changing a single pixel accomplishes nothing. Refract applies a calibrated multi-layer signal recipe using deterministic stratified sampling, ensuring all 20 copies differ from the original and from one another:

1. **Container & Metadata Hygiene:** Strips EXIF, XMP, IPTC, GPS, QuickTime editor tags, chapters, and FFmpeg's own `Lavf` encoder stamp (`-fflags +bitexact`). Writes a fresh recent timestamp or an optional **iPhone Device Profile** (`com.apple.quicktime.*`).
2. **Geometric Micro-Refraction:** Asymmetric micro-crop (0.7% to 4.4%) plus optional micro-rotation (`±0.18°` to `±0.78°`) with exact geometric inscribed margins so black corners never appear, followed by Lanczos scaling back to exact even `yuv420p` dimensions.
3. **Optical Color & Organic Grain:** Subtle brightness, contrast, saturation, gamma, and RGB channel balance shifts paired with dynamic temporal sensor grain (`noise=allf=t+u` for video, Metal CoreImage luminance noise for photos).
4. **Temporal & Stream Re-Encoding:** Micro-speed adjustment (`0.965x` to `1.035x`), gentle start/end micro-trim on clips longer than 3 seconds, fresh GOP intervals, CFR frame-rate normalization (`30 ↔ 29.97` / `60 ↔ 59.94`), and randomized target bitrate.
5. **Audio Fingerprint Shift:** Frame-accurate pitch shift (`±0.2%` to `±1.7%`) compensated by `atempo` so audio stays locked to video, subtle 3-band EQ (`120 Hz`, `1.2 kHz`, `6.5 kHz`), quiet pink ambient floor (`-56 dB` to `-43 dB`), micro-onset delay, and fresh `aac_at` encoding.

### Presets at a glance

| Preset | Visual Fidelity (Recipe-Aligned SSIM) | Best For |
| --- | --- | --- |
| **Soft** | Highest visual parity | Clean client footage, strict visual brand guidelines |
| **Balanced** *(Default)* | High visual parity + solid pHash shift | Daily Instagram Reels, TikTok, YouTube Shorts, ad creatives |
| **Strong** | Subtle film grade + maximum signal shift | Aggressive reposting tests, strict ad-account deduplication |

> **Honest technical note:** Refract shifts file hashes, metadata, audio waveforms, and perceptual frame hashes (`pHash`/`dHash`). If a video keeps the exact same spoken speech, on-screen text, face, and copyrighted song, semantic AI models and music Content ID systems can still recognize the underlying content.

---

## Architecture

Everything stays on your machine. No external servers, no accounts, no analytics.

```mermaid
flowchart LR
    Chrome["Chrome Extension (MV3, 50 KB)<br/>Auto-Intercept + Liquid Glass Side Panel"]
    Bridge["RefractBridge (127.0.0.1:48123)<br/>1-Click Approval · Chunked PUT · Range GET"]
    App["Refract.app (SwiftUI Liquid Glass)<br/>Queue · 1-20 Copies · Before/After · Menu Bar"]
    Core["RefractCore (Swift 6)<br/>VideoToolbox FFmpeg · Metal CoreImage · Verifier"]

    Chrome <-->|"Loopback HTTP + X-Refract-Token"| Bridge
    Bridge <--> App
    App --> Core
```

### Security of the Local Chrome Bridge
- Binds strictly to **`127.0.0.1`** (never exposed to LAN or internet).
- Rejects any request carrying a non-`chrome-extension://` `Origin` header with `HTTP 403`.
- **AirDrop-style 1-Click Pairing:** Clicking *Pair in 1 Click* in Chrome opens a native confirmation sheet inside Refract on Mac. Websites cannot pair silently.
- **Chunked Disk Streaming:** Transfers files in 8 MB binary chunks straight to/from a temporary cache directory (purged immediately on completion), keeping RAM flat.
- **Background Helper (`LaunchAgent`):** Ships a tiny headless `refract-helper` daemon (`0.0%` idle CPU, `0.1%` RAM) managed by macOS `launchd` so Chrome upload interception keeps working even after you quit `Refract` (`⌘Q`) or reboot (toggleable in Settings).
- **Fail-Open Safety:** In-page Chrome interception handles files up to 300 MB seamlessly (with an instant **Upload Original** button). Larger 4K files prompt a 1-click jump into `Refract.app` via `refract://open`. If the background service is turned off, images still process locally inside Chrome via an offline Canvas fallback.

---

## Benchmarks

Measured on Apple Silicon (`arm64`, macOS, FFmpeg 9.1 with `h264_videotoolbox` + `aac_at`):

| Workload | Result |
| --- | --- |
| **1080×1920 10s Reel (Balanced, 1 copy)** | **3.97s** render + verification · `SHA-256` 100% new · `SSIM 91.5%` · `pHash +18.8%` |
| **1080×1920 10s Reel (Balanced, 20 copies)** | **20 / 20 distinct SHA-256 hashes** · zero `Lavf` metadata leak · `avg 85.5% SSIM` · `avg +13.6% pHash shift` |
| **High-res JPEG with EXIF (3 copies)** | **0.24s total** (~80 ms per photo) · 100% EXIF/TIFF stripped · 3/3 distinct hashes |
| **10-bit HLG HDR `.mov` to SDR** | Clean `yuv420p` `bt709` output, zero grey washout |
| **Artifact sizes** | `Refract.app` binary: **3.5 MB** · `Refract.dmg`: **2.8 MB** · Chrome Extension zip: **50 KB** |

---

## Quick Start

### Requirements
- **macOS 14.0+** (native Apple Liquid Glass `.glassEffect` activates automatically on **macOS 26 Tahoe+**, with optical glass styling on macOS 14–15)
- **FFmpeg** for video processing:
  ```bash
  brew install ffmpeg
  ```
- **Node.js 20+** (only if building the Chrome extension from source)

### 1. Build & Run the macOS App

```bash
git clone https://github.com/spohgeboq/unique.git
cd unique

# Build Refract.app (and open it)
./scripts/build-app.sh
open build/Refract.app

# Optional: package a distributable drag-to-Applications DMG
./scripts/package-dmg.sh
```

> Want a Universal (`arm64` + `x86_64`) build or a standalone DMG with static FFmpeg binaries embedded?
> ```bash
> ./scripts/package-dmg.sh --universal --bundle-ffmpeg /path/to/static-ffmpeg-bin
> ```

### 2. Install the Chrome Extension

```bash
./scripts/build-extension.sh
```

1. Open `chrome://extensions` in Google Chrome.
2. Enable **Developer mode** (top right).
3. Click **Load unpacked** and select `ChromeExtension/dist`.
4. Click the **Refract** toolbar icon to open the Liquid Glass Side Panel, then click **Pair in 1 Click** and approve inside Refract on Mac.

Now whenever you select or drop a video/image on **Instagram**, **TikTok**, **YouTube Studio**, or **Meta Ads Manager** (or any site when *All sites* is enabled), Refract processes it locally and replaces the upload automatically.

### 3. Command-Line Power Tool (`refract-cli`)

Refract also ships a standalone CLI sharing the exact same `RefractCore` engine:

```bash
swift build -c release --product refract-cli

# Generate 10 unique copies of a Reel with iPhone QuickTime metadata
.build/release/refract-cli reel.mp4 -p balanced -c 10 --metadata iphone -o ./exports

# Machine-readable JSON telemetry report
.build/release/refract-cli photo.jpg -p strong -c 5 --naming camera --json
```

---

## Project Structure

```text
unique/
├── Package.swift                 # Swift 6 Package (RefractCore, RefractBridge, refract-cli, Refract)
├── Sources/
│   ├── RefractCore/              # Stratified recipe engine, FFmpeg VideoToolbox pipeline, CoreImage pipeline, SSIM/pHash verifier
│   ├── RefractBridge/            # Loopback NWListener HTTP/1.1 server with 1-click pairing & chunked disk streaming
│   ├── RefractCLI/               # Command-line interface & benchmark runner
│   └── RefractApp/               # Native SwiftUI Apple Liquid Glass app (Main window, Inspector, Before/After, Menu Bar)
├── Tests/RefractCoreTests/       # Unit & real media/HDR/HTTP bridge integration tests
├── ChromeExtension/              # Manifest V3 TypeScript + Vite extension (Side Panel + Shadow-DOM Upload Interceptor)
├── scripts/                      # Icon generator, .app builder, .dmg packager, extension bundler
└── docs/superpowers/specs/       # Full technical design specification
```

---

## Русская версия

### Что такое Refract?

**Refract** — это бесплатный open-source уникализатор видео и изображений для **macOS** и **Google Chrome**, который работает **на 100% локально на вашем Mac**. Без серверов, без Telegram-ботов, без лимитов по весу файла и без подписок.

Для человеческого глаза ролик или фото остаются прежними, а для алгоритмов Instagram Reels, TikTok, YouTube Shorts и рекламных кабинетов (Meta Ads / TikTok Ads) файл получает новый бинарный хеш, чистый контейнер без следов редакторов и FFmpeg, новый аудио-отпечаток и сдвинутый перцептивный отпечаток кадров (`pHash`).

### Главные возможности
- **Дизайн Apple Liquid Glass:** нативное SwiftUI-приложение под macOS (`3.5 МБ`) с поддержкой macOS 26+ `.glassEffect()`, светлой и тёмной темой, Menu Bar-помощником и интерфейсом на **русском и английском**.
- **Главный фокус — видео без ограничений:** аппаратное ускорение **Apple VideoToolbox (`h264_videotoolbox`)** и **AudioToolbox (`aac_at`)**, автоматический перевод 10-битного iPhone HDR в SDR `bt709` (без серых/выцветших цветов), корректная работа с роликами без звука и переменным FPS. Отзеркаливание выключено по умолчанию, чтобы субтитры и текст не переворачивались.
- **Фото и креативы:** нативный **CoreImage / ImageIO** (~40–80 мс на картинку), поддержка `.jpg`, `.png`, `.heic`, `.tiff`, `.webp`, полная очистка EXIF/GPS/Software-тегов.
- **От 1 до 20 разных копий за раз:** стратифицированный генератор рецептов разводит параметры всех 20 копий, чтобы каждая копия отличалась не только от оригинала, но и от остальных 19.
- **Честная проверка «До / После»:** интерактивный экран сравнения (синхронный просмотр видео / шторка для фото) и реальные цифры — новый `SHA-256`, очищенные метаданные, визуальное сходство `SSIM` и сдвиг отпечатка `pHash`.
- **Расширение Google Chrome в связке с Mac:** автоматически перехватывает загрузку файлов на Instagram, TikTok, YouTube Studio, Meta Ads (и на любых других сайтах по кнопке), прогоняет их через локальное Mac-приложение (`127.0.0.1`) с аккуратной стеклянной плашкой прогресса и отдаёт готовый файл сайту. Подключение в 1 клик через системный диалог в стиле AirDrop. Если Mac-приложение закрыто, картинки всё равно уникализируются локально прямо в браузере.

### Быстрая установка на Mac

```bash
# 1. Установите FFmpeg (если ещё не установлен)
brew install ffmpeg

# 2. Склонируйте репозиторий и соберите Refract.app + Refract.dmg
git clone https://github.com/spohgeboq/unique.git
cd unique
./scripts/package-dmg.sh
open build/Refract.app

# 3. Соберите расширение для Chrome
./scripts/build-extension.sh
```

Затем откройте `chrome://extensions`, включите **Режим разработчика**, нажмите **Загрузить распакованное расширение** и выберите папку `ChromeExtension/dist`. Нажмите на иконку **Refract** в панели Chrome → **Подключить в 1 клик** → подтвердите доступ в окне Refract на Mac.

---

## License

Released under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for external tool attributions.
