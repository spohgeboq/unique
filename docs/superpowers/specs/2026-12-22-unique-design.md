# Refract (repo: unique) — Design Specification

**Date:** 2026-12-22
**Brand Name:** Refract (`dev.refract.app`, `refract://`, native Apple Liquid Glass UI)
**Repository:** `https://github.com/spohgeboq/unique`
**Status:** Implemented & Verified

---

## 1. Intent & Why

Build **Unique** — a local-first, privacy-respecting media uniquifier for **macOS** paired with a **Google Chrome extension**. Its goal is to transform user-provided videos (primary focus) and images so that to the human eye the output looks virtually identical to the original, while file hashes, container metadata, audio fingerprints, and visual perceptual hashes are systematically shifted for social media and ad platforms (Instagram Reels, TikTok, YouTube Shorts, Meta/TikTok Ads).

The author is building this primarily for personal daily use and plans to **open-source it on GitHub** for anyone to use freely. Therefore, the codebase, UX, documentation, and packaging must feel like a polished, minimalist Apple-grade open-source product — zero bloat, zero cloud dependencies, zero artificial file limits.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **Native macOS App (SwiftUI):** Ultra-minimalist, Apple HIG aesthetic (Light & Dark mode, vibrancy materials, SF Pro, SF Symbols), supporting macOS 14+ (Apple Silicon primary with hardware VideoToolbox acceleration, Intel compatible).
- **Video-First Engine (No Limits):** Handle any video length and resolution (10s Reels to long 4K clips, portrait 9:16, landscape 16:9, square 1:1, `.mp4`, `.mov`, `.mkv`, `.webm`, `.m4v`), including iPhone HDR (HLG/Dolby Vision), variable frame rate (VFR), rotated streams (`displaymatrix`), and videos without audio.
- **Full Image Support:** Support `.jpg`, `.jpeg`, `.png`, `.webp`, `.heic`, `.tiff` with fast native processing.
- **Flexible Batch & Multi-Copy Generation:** Support both dropping 1 file to generate **1 to 20 distinct unique copies** (user-selectable) and dropping multiple files to process a batch queue × N copies. Every copy in a batch must be unique relative to both the original and all sibling copies.
- **Verifiable Uniqueness ("Before / After"):** Compute real verification metrics for each output:
  - `SHA-256` hash change confirmation
  - Metadata audit (removed tags vs clean/optional device container)
  - Visual similarity (`SSIM` %) proving minimal human-visible change
  - Perceptual fingerprint shift (`pHash` / `dHash` Hamming distance %) proving algorithm-facing change
  - Interactive visual Before/After preview in the Mac app.
- **Chrome Extension (Manifest V3) Powered by the Mac App:**
  - Seamless **upload interception** on Instagram, TikTok, YouTube Studio, Meta Ads Manager (plus optional "All Sites" toggle): intercepts file selection/drop, routes through the local Mac app for full hardware-accelerated processing, and hands the uniquified file straight to the page's uploader.
  - Clean **Side Panel** for manual drag-and-drop, preset & copy selection (1–20), per-site intercept toggles, connection status, and history.
  - Fast local browser Canvas fallback for **images only** when the Mac app is closed; for videos when closed, fail safely with a 1-click "Launch Unique" (`unique://open`) or "Upload Original" option.
- **Open-Source Readiness:** Clean monorepo layout, MIT license, clear English + Russian README/UI localization, build scripts, and `.app` / `.dmg` packaging scripts with clean `ffmpeg`/`ffprobe` resolution (bundled inside `.app` or auto-detected from Homebrew).

### Non-Goals (v1)
- No cloud servers, user accounts, telemetry, subscriptions, or paywalls.
- No Windows or Linux native desktop builds in v1.
- No social media scraping or video downloading from URLs (operates strictly on user-provided local files and files selected for upload).
- No destructive visual edits (heavy overlays, watermarks, cropping out subjects, voice cloning) to defeat semantic AI/Content ID recognition of copyrighted music or faces.

### Anti-Goals (Failure Modes to Avoid)
- **Visible degradation:** Washed-out iPhone HDR colors, audio/video desync, blurry upscaling, black rotation bars, or reversed subtitles/text (horizontal flip must be OFF by default).
- **Cluttered "hacker tool" UI:** Dumping dozens of raw FFmpeg sliders onto the main screen. Default view must stay radically calm and clean; advanced tuning lives inside a collapsible inspector.
- **Broken website uploads:** Chrome interception must never trap the user, loop infinitely on synthetic `change` events, break site styling, or fail silently if the Mac app is closed.
- **Identical copies in batch:** Generating 20 copies with weak randomness where some copies overlap closely in filter parameters.
- **Memory spikes on large files:** Buffering multi-GB videos into RAM during Chrome ↔ Mac transfer or verification.

---

## 3. Repository & System Architecture

```text
unique/
├── UniqueCore/                 # Swift Package: engine, recipes, FFmpeg/CoreImage pipelines, verifier, HTTP bridge core
│   ├── Sources/
│   │   ├── UniqueCore/         # Models, Presets, SeededRecipeGenerator, VideoPipeline, ImagePipeline, Verifier, BinaryLocator
│   │   ├── UniqueBridge/       # Loopback streaming HTTP server (127.0.0.1) + Pairing auth
│   │   └── unique-cli/         # CLI runner for testing, benchmarking & power users
│   └── Tests/
│       └── UniqueCoreTests/    # Unit + real media integration tests
├── UniqueApp/                  # Native macOS SwiftUI application (imports UniqueCore + UniqueBridge)
│   └── ...                     # Views, ViewModels, MenuBarExtra, Localizations (en, ru), Assets, Info.plist
├── ChromeExtension/            # Manifest V3 Chrome Extension (TypeScript + Vite)
│   ├── src/
│   │   ├── background/         # Service worker: bridge client, pairing, job streaming, image fallback
│   │   ├── content/            # Shadow-DOM isolated upload interceptor + frosted floating toast
│   │   ├── sidepanel/          # Apple-minimalist Side Panel UI
│   │   └── shared/             # Types, presets mirror, i18n (en, ru), site rules
│   └── public/manifest.json
├── scripts/
│   ├── build-app.sh            # Builds Unique.app bundle (with optional FFmpeg bundling)
│   ├── package-dmg.sh          # Packages Unique.dmg for GitHub Releases
│   └── build-extension.sh      # Builds production ChromeExtension/dist + zip
├── docs/
│   └── superpowers/specs/
├── LICENSE                     # MIT
└── README.md                   # Clean OSS docs (EN + RU)
```

### Key Architectural Decisions (Builder Calls — Confirmed Unless User Changes)
1. **App Name:** `Unique` (bundle ID `dev.unique.app`, URL scheme `unique://`).
2. **UI Languages:** Bilingual **English + Russian** (auto-follows macOS / Chrome language, with a manual switch in Settings).
3. **macOS Build Strategy:** Swift Package Manager (`Package.swift`) + shell bundling script (`scripts/build-app.sh`) producing a clean signed/ad-hoc `.app` bundle and `.dmg` without requiring brittle manual Xcode GUI steps, while still opening cleanly in Xcode. Minimum target: **macOS 14.0 (Sonoma)**.
4. **FFmpeg Binary Resolution & Encoder Capability Detection:**
   - Check in order:
     1. `Unique.app/Contents/Resources/bin/{ffmpeg,ffprobe}` (optional bundled standalone binary for zero-setup `.dmg` releases)
     2. User-configured path in Settings (optional)
     3. Homebrew / system paths (`/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`).
     If none found, show a friendly native setup sheet with a 1-click copy of `brew install ffmpeg` or file picker.
   - **Dynamic Encoder Probing:** On startup, `UniqueCore` inspects `ffmpeg -encoders` and `ffmpeg -filters` once. Primary video encoder is Apple hardware **`h264_videotoolbox`** (zero GPL obligations, blazing fast on Apple Silicon & Intel); audio encoder prefers **`aac_at`** (Apple AudioToolbox) with fallback to `aac`. Software H.264 fallback dynamically chooses **`libx264`** if available (e.g., Homebrew FFmpeg), else **`libopenh264`** (LGPL-safe), else VideoToolbox-only.
   - **Release Packaging & Licensing:** All Unique Swift/TypeScript source code is **MIT**. `scripts/build-app.sh` builds native `arm64` by default (with `--universal` flag for `arm64 + x86_64` GitHub Releases). `scripts/package-dmg.sh` defaults to Homebrew/system FFmpeg auto-detection + optional `--bundle-ffmpeg <path>` for bundling an LGPL static FFmpeg binary (or GPL static binary with `THIRD_PARTY_NOTICES.md` GPL compliance notice clearly separated from MIT app sources).
5. **Chrome ↔ Mac Bridge Protocol (Chunked Loopback HTTP):** Embedded loopback HTTP/1.1 server (`127.0.0.1:48123`, auto-fallback `48123–48132`) built on Apple `Network.framework` (`NWListener`).
   - Why chunked HTTP loopback instead of single-shot `ReadableStream` or Native Messaging: Chrome MV3 blocks `ReadableStream` upload bodies on HTTP/1.1, caps `chrome.runtime` IPC messages at ~64 MiB (JSON-serialized), and Native Messaging caps host→extension messages at 1 MiB. Chunked `PUT` upload + HTTP `Range` download streams files cleanly to/from disk in O(1) memory on HTTP/1.1 while keeping the Side Panel able to upload large files directly via `Blob.slice()`.
   - **In-Page Interception Size Guard:** In-page Chrome interception seamlessly handles files up to **300 MB** (covering virtually all Reels, TikToks, Shorts, and ad creatives) via chunked transfer (`8 MB` chunks) without blowing Chrome tab/worker memory. For files **> 300 MB** selected in a browser tab, the floating toast notifies the user and offers 1-click **"Открыть в Unique"** (`unique://open`) or **"Загрузить оригинал"**. The **Mac App itself has zero file-size limits**, and the **Chrome Side Panel** handles up to **2 GB** directly via sliced `fetch`.
   - **Security & Apple-Style Pairing:**
     - Bound strictly to `127.0.0.1` (never `0.0.0.0`).
     - Strictly private to our Chrome extension: rejects requests with non-`chrome-extension://` `Origin` and requires `X-Unique-Token` on all authenticated endpoints.
     - **1-Click Pairing Flow:** Extension sends `POST /v1/pair/request` → Mac app displays a native confirmation sheet (*"Chrome-расширение Unique запрашивает доступ — Разрешить / Отклонить"*) → upon approval, returns a 256-bit random Bearer token persisted in `chrome.storage.local` and macOS storage (manual token copy also available in Settings as fallback).
   - **Bridge Endpoints:**
     - `GET /v1/health` — `{ status, appVersion, ffmpegAvailable, paired }`.
     - `POST /v1/pair/request` — native macOS approval prompt → `{ token }`.
     - `GET /v1/config` — syncs Mac App preferences to Chrome: `{ defaultPreset, metadataMode, customPresets: [...] }`.
     - `POST /v1/jobs` — creates a job session (`{ filename, mediaKind, preset, copies, totalBytes, customPresetId?, overrides? }`) → returns `{ jobId, chunkSize }`.
     - `PUT /v1/jobs/:id/chunks/:index` — streams raw binary chunk (`application/octet-stream`) directly to disk temp file in O(1) RAM.
     - `POST /v1/jobs/:id/start` — validates uploaded size and launches `UniqueCore` processing.
     - `GET /v1/jobs/:id` — returns `{ status, progress, files: [{ index, filename, mimeType, sizeBytes, metrics }] }`.
     - `GET /v1/jobs/:id/files/:index` — streams output file from disk with full `Range` / `206 Partial Content` support (allowing chunked reassembly in Chrome without hitting IPC size caps).
     - `DELETE /v1/jobs/:id` — cancels running job and deletes temporary files.
   - All bridge temp files live in a dedicated cache subdirectory and are purged automatically after download (or after a 15-minute TTL and on app termination).

---

## 4. Media Uniquification Engine

### 4.1 Deterministic Stratified Recipe Generator
Given an input file, preset (`soft | balanced | strong`), optional manual overrides, and copy count `N` (`1...20`):
- Generates `N` distinct `TransformRecipe` objects with unique 64-bit seeds.
- Uses **stratified sampling** across key continuous parameters (crop offset quadrant, speed direction/magnitude, color temperature/tint direction, grain seed, audio pitch direction) so that generating 20 copies spreads variations cleanly without two copies accidentally sharing near-identical parameters.
- Horizontal mirror (`flipHorizontal`) is **always `false` by default** across all presets to protect embedded subtitles, captions, and logos; available only via explicit user opt-in in Fine-Tuning.

### 4.2 Presets & Parameter Ranges (Video)

| Dimension | Soft (Мягкий) | Balanced (Баланс — default) | Strong (Сильный) |
|---|---|---|---|
| **Target Visual SSIM** | ≥ 0.95 | 0.91 – 0.96 | 0.86 – 0.93 |
| **Micro-Crop + Rescale** | 0.6% – 1.4% asymmetric | 1.5% – 2.8% asymmetric | 2.8% – 4.5% asymmetric |
| **Micro-Rotation (auto-cropped)** | Off (`0°`) | `±0.20° – ±0.45°` | `±0.45° – ±0.85°` |
| **Dynamic Micro-Zoom** | Off | Off (optional) | Subtle `1.00 → 1.015–1.025` drift (optional on short clips) |
| **Color / Tone (`eq` + `colorbalance`)** | Brightness `±0.008–0.015`, Contrast `0.985–1.015`, Sat `0.98–1.025`, Gamma `0.99–1.01` | Brightness `±0.012–0.025`, Contrast `0.97–1.035`, Sat `0.96–1.045`, Gamma `0.98–1.025`, subtle RGB shift `±0.015` | Brightness `±0.02–0.035`, Contrast `0.95–1.055`, Sat `0.94–1.065`, Gamma `0.97–1.035`, RGB shift `±0.025`, faint vignette |
| **Temporal Film Grain (`noise`)** | `alls=1.5–2.5:allf=t+u` | `alls=2.5–4.5:allf=t+u` | `alls=4.5–7.0:allf=t+u` |
| **Speed / Timing** | `0.992x – 1.008x` | `0.982x – 1.018x` | `0.965x – 1.035x` |
| **Edge Trim (only if duration > 3s)** | `30 – 80 ms` start/end | `50 – 150 ms` start/end | `80 – 250 ms` start/end |
| **Encoding / Container** | Fresh GOP (`48–72`), bitrate jitter `±8%`, fresh H.264/AAC | Fresh GOP (`45–90`), bitrate jitter `±12%`, subtle FPS norm (`30↔29.97` / `60↔59.94` when matched) | Fresh GOP (`40–100`), bitrate jitter `±16%`, FPS norm, fresh `moov` atom (`+faststart`) |
| **Audio Fingerprint Shift** | Matching `atempo`, pitch `±0.2–0.5%`, 3-band EQ `±0.5 dB`, pink noise `-54 dB`, AAC `160–192k` | Matching `atempo`, pitch `±0.5–1.2%`, 3-band EQ `±1.2 dB`, pink noise `-48 dB`, micro delay `10–25 ms`, AAC `128–192k` | Matching `atempo`, pitch `±1.0–1.8%`, 3-band EQ `±2.0 dB`, pink noise `-44 dB`, micro delay `15–35 ms`, subtle stereo width, AAC `128–192k` |

### 4.3 Video Edge-Case Handling
- **Orientation / Rotation Metadata:** Rely on FFmpeg auto-rotation during decode so portrait phone videos (`rotate=90/270`) are normalized into true portrait pixels before crop/scale, and strip old rotation atoms cleanly.
- **Even Dimensions:** Target output dimensions are always rounded to even integers (`trunc(dim/2)*2`) for universal H.264 `yuv420p` compatibility across Instagram/TikTok/iOS/Android.
- **iPhone HDR (HLG / PQ / 10-bit):** Detect `color_transfer` (`arib-std-b67`, `smpte2084`) or 10-bit pixel format via `ffprobe`; dynamically apply the best supported SDR tone-mapping chain available in the detected FFmpeg binary (`tonemap` / `colorspace=all=bt709:iall=bt2020:fast=1` + `format=yuv420p` + explicit `-colorspace bt709 -color_primaries bt709 -color_trc bt709`, without depending on optional `zscale`) so uploaded Reels never appear grey or blown out.
- **No Audio Stream:** Automatically omit audio filtergraph and audio encoder flags cleanly.
- **Variable Frame Rate (VFR):** Normalize with `-fps_mode cfr` (or explicit output `-r`) so speed/audio changes never cause A/V drift.
- **Hardware Acceleration + Fallback:** Encode with `h264_videotoolbox` (targeting `sourceBitrate * jitter`, clamped to sensible quality floor/ceiling per resolution — e.g., 1080p: 6–14 Mbps, 4K: 18–40 Mbps) and `aac_at` (fallback `aac`) by default for maximum speed on Apple Silicon. Automatically fall back to software encoder (`libx264` if available, else `libopenh264`) if hardware encoder fails or if user selects Software Encoder in Fine-Tuning.
- **Metadata Strategy:**
  - Always strip source metadata (`-map_metadata -1 -map_chapters -1`).
  - Default mode (`Clean`): fresh randomized `creation_time` (within recent 1–72 hours), clean MP4 container with `+faststart`.
  - Optional mode (`Device Profile — iPhone`): inject plausible QuickTime Apple metadata (`com.apple.quicktime.make=Apple`, randomized recent iPhone model, matching `creation_time`).
- **Output Naming:**
  - In Mac App batch exports: `<original>_u01.mp4` ... `<original>_u20.mp4` (or option for randomized camera-style filenames like `IMG_4821.mp4`).
  - In Chrome Auto-Intercept: randomized realistic camera-style filename by default (e.g., `IMG_4821.mp4` / `IMG_7392.jpg`).

### 4.4 Image Pipeline (`UniqueImagePipeline`)
- Powered natively on macOS by **CoreImage + ImageIO** (hardware GPU accelerated, ~30–80 ms per photo, zero external dependencies).
- **Format Preservation Strategy:**
  - `.jpg`, `.jpeg`, `.png`, `.heic`, `.tiff` — decoded AND re-encoded 100% natively via ImageIO, preserving original format (randomized JPEG/HEIC quality `87–94%`, fresh PNG compression).
  - `.webp` — decoded natively via ImageIO (macOS ImageIO decodes WebP natively but does not ship a WebP encoder). If `cwebp` or FFmpeg `libwebp` is detected on the system, preserve `.webp` output; otherwise normalize cleanly to `.png` (when alpha channel is present) or `.jpg` (when opaque), reporting the output MIME type accurately to Chrome `DataTransfer`.
- Transforms scaled by `Soft / Balanced / Strong`:
  - Strip all EXIF, IPTC, XMP, GPS, TIFF software tags; write fresh clean container (or optional iPhone EXIF profile).
  - Asymmetric micro-crop (0.5–3.5%) + Lanczos rescale back to original dimensions (or ±2–6px randomized dimension nudge option).
  - Micro-rotation (Balanced/Strong, auto-cropped).
  - Subtle exposure, contrast, saturation, temperature/tint shift.
  - Fine natural sensor grain noise.
- Chrome offline image fallback: mirrors crop + subtle Canvas color/grain filter + fresh `toBlob('image/jpeg', q)` / `image/png` re-encode (stripping all EXIF automatically) when the Mac app is closed.

### 4.5 Verification Engine (`UniqueVerifier`)
Runs automatically after each job (fast, <1.5s even for long 4K videos by sampling up to 5 evenly spaced timestamps: 15%, 35%, 50%, 65%, 85%). Verification is **report-only** (never triggers hidden infinite re-encode loops); if a static/dark clip naturally yields low perceptual shift (`< 8%`), the UI surfaces a calm amber hint suggesting the **Strong** preset.
1. **Binary Hash:** `SHA-256` of input vs output (boolean `isBinaryUnique`).
2. **Metadata Audit:** Tag count & encoder/device fields before vs after (`metadataStripped: true`).
3. **Perceptual Fingerprint Shift (`pHash` — Unaligned):** 64-bit DCT perceptual hash computed directly between unaligned original and output frames/images (mirroring how platform hashers compare files) → average Hamming distance expressed as `0–100%` shift.
4. **Visual Similarity (`Recipe-Aligned SSIM`):** Because asymmetric micro-crop, micro-rotation, trim, and speed shift pixel coordinates without degrading perceived human visual quality, reference frames are aligned using the recipe's known timestamp/crop/rotation before computing SSIM → accurately measures true visual fidelity (color shift, grain, compression) as `0–100%` visual match (`≥95%` Soft, `91–96%` Balanced, `86–93%` Strong).

---

## 5. UX & Visual Design (Apple Minimalist Standard)

### 5.1 macOS App (`Unique`)
- **Aesthetic:** Inspired by Apple's native utilities (QuickTime, Final Cut, Things 3, CleanShot X). Clean single-window layout (`900×620` min, resizable), unified toolbar, subtle `.ultraThinMaterial` surfaces, crisp hairline borders, automatic Light & Dark mode, SF Pro + tabular numerals (`monospacedDigit()`), tactile spring animations.
- **Main Screen (Zero-Clutter Default):**
  - **Top Toolbar:** App title/badge on left; centered segmented control (**Мягкий · Баланс · Сильный**); right side: Chrome Bridge status pill (green/grey dot, opens Bridge popover with pairing/port info), Inspector toggle button (fine-tuning), and Settings.
  - **Empty State:** Large calm centered Drop Zone with subtle dashed border, SF Symbol icon, *"Перетащите видео или фото"* + *"Выбрать файлы"* button.
  - **Active / Queue State:** Clean list of queued/completed items showing thumbnail, filename, media info badge (`1080×1920 · 0:34 · HDR→SDR`), copy count badge, smooth progress bar/ring, and quick actions (**Сравнить**, **Показать в Finder**, **Повторить**).
  - **Bottom Action Bar:** Compact copies selector (**Копии: `1` … `20`** stepper + quick presets `1 · 3 · 5 · 10 · 20`), export folder pill (default: alongside original in `Unique Output/` or user-chosen folder), and one primary Apple-blue pill CTA: **Уникализировать** (or **Остановить** while running).
- **Collapsible Fine-Tuning Inspector (Hidden by Default):**
  - Tucked in a sleek right-side inspector drawer (native SwiftUI `.inspector(isPresented:)`) for power users: toggles & sliders for Crop, Color, Grain, Speed, Audio, Metadata Mode (`Clean / iPhone`), Horizontal Mirror (off by default), Encoder (`Auto VideoToolbox / Software x264`), and Saved Custom Presets.
- **Before / After Sheet:**
  - For images: smooth interactive vertical split-slider comparing Original vs Unique.
  - For videos: synchronized dual `AVPlayer` preview (play/pause/scrub together, or hold-to-compare Original) alongside clean metric pills: `SHA-256 Новый`, `Метаданные очищены`, `Сходство для глаза 96.4%`, `Сдвиг отпечатка 31%`.
- **Menu Bar Helper (`MenuBarExtra`):**
  - Lives quietly in macOS Menu Bar so Chrome Extension interception continues working smoothly even when the main window is closed. Shows active bridge status, live job progress, and "Открыть Unique".

### 5.2 Chrome Extension (`Unique for Chrome`)
- **Same Apple Minimalist Aesthetic:** `-apple-system, BlinkMacSystemFont, "SF Pro Text"`, soft light/dark surfaces (`prefers-color-scheme`), smooth transitions, zero cluttered menus.
- **Side Panel:**
  - Header with live Mac App connection pill (`Подключено к Unique` / `Подключить` / `Запустить Unique`).
  - Master toggle: **Перехват загрузок** + compact site chips (`Instagram`, `TikTok`, `YouTube`, `Meta Ads`, `Все сайты`).
  - Preset segmented control (**Мягкий · Баланс · Сильный**) synced via `GET /v1/config` — automatically inherits the Mac App's global metadata profile (`Clean / iPhone`) and encoder preference, and displays a clean compact picker for any **Saved Custom Presets** created in the Mac App (hidden when none exist to preserve minimalism).
  - Manual Drop Zone inside the panel with **Копии (1–20)** selector (downloads processed files directly or opens them in Mac app folder).
  - Recent processed history with compact uniqueness metrics.
- **In-Page Upload Interception (Content Script):**
  - Uses Shadow DOM for complete CSS isolation.
  - Hooks `<input type="file">` (`change` capture phase) and drag-and-drop (`drop` capture phase) on enabled domains when a video or image file is selected.
  - Prevents the raw event temporarily, shows a sleek floating frosted-glass toast at bottom-right (*"Уникализация · Баланс · 64%"* + **"Загрузить оригинал"** button).
  - Streams file via background service worker → `127.0.0.1:48123` → receives uniquified file → writes into `DataTransfer` → re-dispatches `change` / `drop` with an internal bypass token so the interceptor does not re-trigger on its own output.
  - **Safe Failure:** If Mac app is offline on a video upload, shows a clean toast with **"Открыть Unique"** (`unique://open`) and **"Загрузить оригинал"** — never silently drops or freezes the upload!

---

## 6. Concurrency, Performance & Testing

- **Parallel Queue:** Default max concurrent video jobs = `2` (optimal for Apple Silicon Media Engine without memory pressure; configurable `1–4` in Settings). Image jobs run up to `4` concurrently via CoreImage.
- **Testing Strategy:**
  - Automated Swift unit tests for `SeededRecipeGenerator` (determinism, range bounds, stratified spread across 20 copies, zero default mirroring), FFmpeg filter-graph assembly, metadata stripping rules, and `pHash` math.
  - Automated end-to-end media tests generating synthetic test clips (standard 1080p, portrait 9:16 with rotation metadata, no-audio clip, short 1.5s clip, test JPEG/PNG with EXIF) and asserting: exit code 0, valid playable output via `ffprobe`, different `SHA-256`, stripped source metadata, `SSIM >= target`, and `pHash` Hamming shift > 0.
  - Automated Bridge HTTP tests (pairing auth, Origin validation, streaming upload/download, cancellation, temp cleanup).
  - Chrome extension build verification (`npm run build`), TypeScript strict checks, and real browser verification in Chrome (Side Panel + simulated upload interception on a test upload page).

---

## 7. Open-Source & Distribution Plan

- **License:** MIT (with clear FFmpeg license/attribution notice in `THIRD_PARTY_NOTICES.md` and `README.md`; release DMG script supports bundling LGPL/GPL-compliant FFmpeg or dynamic Homebrew lookup).
- **Packaging:**
  - `scripts/build-app.sh` builds `Unique.app` (with app icon, `Info.plist`, `unique://` URL scheme registration, and optional bundled `ffmpeg`/`ffprobe`).
  - `scripts/package-dmg.sh` creates a clean drag-to-Applications `Unique.dmg`.
  - `scripts/build-extension.sh` outputs `ChromeExtension/dist` (loadable unpacked in 10 seconds) and `Unique-Chrome-Extension.zip`.
- **README:** Clear visual overview, 2-step quick start (Mac App + Chrome Extension), explanation of presets & verification metrics, honest FAQ on how platform deduplication works.

---

## 8. Implementation Phases

1. **Phase 1 — `UniqueCore` Engine & CLI Prototype:** Recipes, FFmpeg video pipeline (VideoToolbox + HDR + edge cases), CoreImage image pipeline, Verification engine (`SHA-256`, metadata diff, `pHash`, `SSIM`), `unique-cli`, full test suite & real video calibration.
2. **Phase 2 — `UniqueBridge` Local Server:** Streaming `NWListener` HTTP server, 1-click native pairing flow, origin/token security, job management & temp cleanup, integration tests.
3. **Phase 3 — `UniqueApp` macOS SwiftUI Application:** Apple-minimalist main UI, Drop Zone, 1–20 copies & batch queue, Collapsible Fine-Tuning Inspector, Before/After visual preview & metrics sheet, Menu Bar helper, EN/RU localization, `unique://` URL scheme.
4. **Phase 4 — `ChromeExtension` (Manifest V3):** Background bridge client + 1-click pairing, Apple-styled Side Panel, Shadow-DOM Upload Interceptor (Instagram/TikTok/YouTube/Meta Ads/All sites), offline image Canvas fallback, safe fail-open handling.
5. **Phase 5 — Packaging, End-to-End Verification & Open-Source Polish:** `.app`/`.dmg` build scripts, extension zip, real end-to-end verification (Mac app + Chrome interception + 20-copy uniqueness audit), `README.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`.
