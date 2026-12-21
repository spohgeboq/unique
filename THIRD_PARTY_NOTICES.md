# Third-Party Notices

Refract's own source code (Swift packages, macOS SwiftUI app, Chrome extension, and build scripts) is licensed under the **MIT License** (see `LICENSE`).

## External Tools & Runtime Dependencies

- **FFmpeg & FFprobe** (https://ffmpeg.org)
  - Refract invokes `ffmpeg` and `ffprobe` as external subprocesses (auto-discovered via Homebrew/system `PATH` or an optional user-selected/bundled binary directory).
  - By default, building from source or running `scripts/package-dmg.sh` without `--bundle-ffmpeg` does **not** embed FFmpeg binaries.
  - If you distribute a prebuilt `.dmg` with `--bundle-ffmpeg`, ensure you comply with the license of the specific static FFmpeg build you bundle (LGPL v2.1+ for LGPL builds using Apple VideoToolbox / `libopenh264`, or GPL v2+/v3+ for GPL builds containing `libx264`).
- **Apple System Frameworks** (`SwiftUI`, `AVFoundation`, `CoreImage`, `ImageIO`, `VideoToolbox`, `AudioToolbox`, `Network`, `CryptoKit`) — provided by macOS.
- **Vite & TypeScript** (MIT / Apache-2.0) — build-time devDependencies only for bundling `ChromeExtension/dist`.
