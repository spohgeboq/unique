import {
  DEFAULT_SETTINGS,
  IN_PAGE_MAX_BYTES,
  IPC_CHUNK_BYTES,
  detectMediaKind,
  matchSiteKey,
  type BridgeJobStatusResponse,
  type ExtensionSettings,
} from '../shared/types';
import { getStrings, type Strings } from '../shared/i18n';
import { refractImageOffline } from '../shared/offlineImage';

const SETTINGS_KEY = 'refract_settings';

let currentSettings: ExtensionSettings = { ...DEFAULT_SETTINGS };
const bypassedInputs = new WeakSet<HTMLInputElement>();
const bypassedDropTargets = new WeakSet<EventTarget>();

async function loadSettings(): Promise<ExtensionSettings> {
  try {
    const stored = await chrome.storage.local.get(SETTINGS_KEY);
    currentSettings = {
      ...DEFAULT_SETTINGS,
      ...(stored[SETTINGS_KEY] ?? {}),
      sites: {
        ...DEFAULT_SETTINGS.sites,
        ...(stored[SETTINGS_KEY]?.sites ?? {}),
      },
    };
  } catch {
    // extension context invalidated
  }
  return currentSettings;
}

loadSettings();
chrome.storage?.onChanged?.addListener((changes) => {
  if (changes[SETTINGS_KEY]?.newValue) {
    currentSettings = {
      ...DEFAULT_SETTINGS,
      ...changes[SETTINGS_KEY].newValue,
      sites: {
        ...DEFAULT_SETTINGS.sites,
        ...(changes[SETTINGS_KEY].newValue.sites ?? {}),
      },
    };
  }
});

function isInterceptionActiveForCurrentPage(): boolean {
  if (!currentSettings.autoIntercept) return false;
  if (currentSettings.sites.allSites) return true;
  const host = window.location.hostname.toLowerCase();
  if (host === 'localhost' || host === '127.0.0.1') return true;
  const key = matchSiteKey(host);
  return key ? Boolean(currentSettings.sites[key]) : false;
}

// MARK: - Shadow-DOM Isolated Apple Liquid Glass Floating Toast

interface ToastController {
  update: (opts: {
    title: string;
    subtitle?: string;
    progress?: number;
    tone?: 'accent' | 'success' | 'warning';
    showLaunchMac?: boolean;
    showOriginal?: boolean;
    onOriginal?: () => void;
  }) => void;
  dismiss: (delayMs?: number) => void;
}

function createLiquidGlassToast(strings: Strings): ToastController {
  const host = document.createElement('div');
  host.id = 'refract-liquid-glass-toast-root';
  host.style.cssText = 'position:fixed;bottom:22px;right:22px;z-index:2147483647;pointer-events:auto;';
  const shadow = host.attachShadow({ mode: 'open' });

  shadow.innerHTML = `
    <style>
      :host { all: initial; }
      .card {
        width: 340px;
        border-radius: 22px;
        padding: 14px 16px;
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
        color: rgba(20, 24, 34, 0.94);
        background: linear-gradient(135deg, rgba(255, 255, 255, 0.78), rgba(242, 246, 255, 0.66));
        backdrop-filter: blur(28px) saturate(190%);
        -webkit-backdrop-filter: blur(28px) saturate(190%);
        border: 1px solid rgba(255, 255, 255, 0.72);
        box-shadow:
          0 18px 46px rgba(10, 18, 40, 0.16),
          0 2px 8px rgba(10, 18, 40, 0.08),
          inset 0 1px 1px rgba(255, 255, 255, 0.85);
        transform: translateY(14px) scale(0.96);
        opacity: 0;
        transition: transform 260ms cubic-bezier(0.23, 1, 0.32, 1), opacity 220ms ease-out;
      }
      @media (prefers-color-scheme: dark) {
        .card {
          color: rgba(245, 248, 255, 0.95);
          background: linear-gradient(135deg, rgba(28, 34, 52, 0.78), rgba(16, 20, 32, 0.72));
          border: 1px solid rgba(255, 255, 255, 0.16);
          box-shadow:
            0 20px 50px rgba(0, 0, 0, 0.48),
            inset 0 1px 1px rgba(255, 255, 255, 0.24);
        }
      }
      .card.visible {
        transform: translateY(0) scale(1);
        opacity: 1;
      }
      .top {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .prism {
        width: 28px;
        height: 28px;
        border-radius: 9px;
        flex-shrink: 0;
        background: linear-gradient(135deg, rgba(72, 168, 255, 0.9), rgba(145, 108, 255, 0.88));
        display: flex;
        align-items: center;
        justify-content: center;
        color: #fff;
        font-size: 14px;
        box-shadow: 0 4px 12px rgba(64, 140, 255, 0.35), inset 0 1px 1px rgba(255,255,255,0.6);
      }
      .prism.success { background: linear-gradient(135deg, #24c677, #14a68e); }
      .prism.warning { background: linear-gradient(135deg, #ff9f2e, #f2741f); }
      .meta { flex: 1; min-width: 0; }
      .title {
        font-size: 13px;
        font-weight: 600;
        letter-spacing: -0.01em;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .sub {
        font-size: 11.5px;
        opacity: 0.7;
        margin-top: 2px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .bar-wrap {
        margin-top: 11px;
        height: 5px;
        border-radius: 999px;
        background: rgba(120, 130, 155, 0.2);
        overflow: hidden;
      }
      .bar {
        height: 100%;
        width: 8%;
        border-radius: 999px;
        background: linear-gradient(90deg, #3291ff, #7d66ff);
        transition: width 180ms cubic-bezier(0.23, 1, 0.32, 1);
      }
      .actions {
        display: flex;
        gap: 8px;
        margin-top: 11px;
      }
      .btn {
        appearance: none;
        border: 1px solid rgba(128, 138, 160, 0.28);
        background: rgba(255, 255, 255, 0.32);
        color: inherit;
        font-family: inherit;
        font-size: 11.5px;
        font-weight: 500;
        padding: 6px 11px;
        border-radius: 999px;
        cursor: pointer;
        transition: transform 140ms ease-out, background 160ms ease;
      }
      @media (prefers-color-scheme: dark) {
        .btn { background: rgba(255, 255, 255, 0.08); border-color: rgba(255, 255, 255, 0.16); }
      }
      .btn:active { transform: scale(0.96); }
      .btn.primary {
        background: linear-gradient(135deg, #1f84ff, #4c64ff);
        border-color: transparent;
        color: #fff;
        font-weight: 600;
      }
      .hidden { display: none !important; }
    </style>
    <div class="card" id="card">
      <div class="top">
        <div class="prism" id="prism">✦</div>
        <div class="meta">
          <div class="title" id="title">Refract</div>
          <div class="sub" id="sub"></div>
        </div>
      </div>
      <div class="bar-wrap" id="barWrap"><div class="bar" id="bar"></div></div>
      <div class="actions" id="actions">
        <button class="btn primary hidden" id="launchBtn">${strings.openMacApp}</button>
        <button class="btn" id="origBtn">${strings.uploadOriginal}</button>
      </div>
    </div>
  `;

  (document.documentElement || document.body).appendChild(host);
  const card = shadow.getElementById('card')!;
  const prism = shadow.getElementById('prism')!;
  const titleEl = shadow.getElementById('title')!;
  const subEl = shadow.getElementById('sub')!;
  const barWrap = shadow.getElementById('barWrap')!;
  const bar = shadow.getElementById('bar')!;
  const actionsEl = shadow.getElementById('actions')!;
  const launchBtn = shadow.getElementById('launchBtn')!;
  const origBtn = shadow.getElementById('origBtn')!;

  let onOriginalCb: (() => void) | undefined;

  launchBtn.addEventListener('click', () => {
    window.location.href = 'refract://open';
  });
  origBtn.addEventListener('click', () => {
    onOriginalCb?.();
  });

  requestAnimationFrame(() => card.classList.add('visible'));

  return {
    update({ title, subtitle, progress, tone = 'accent', showLaunchMac = false, showOriginal = true, onOriginal }) {
      titleEl.textContent = title;
      subEl.textContent = subtitle ?? '';
      prism.className = `prism ${tone === 'success' ? 'success' : tone === 'warning' ? 'warning' : ''}`;
      prism.textContent = tone === 'success' ? '✓' : tone === 'warning' ? '!' : '✦';
      if (typeof progress === 'number') {
        barWrap.classList.remove('hidden');
        bar.style.width = `${Math.max(4, Math.min(100, Math.round(progress * 100)))}%`;
      } else {
        barWrap.classList.add('hidden');
      }
      launchBtn.classList.toggle('hidden', !showLaunchMac);
      origBtn.classList.toggle('hidden', !showOriginal);
      actionsEl.classList.toggle('hidden', !showLaunchMac && !showOriginal);
      if (onOriginal) onOriginalCb = onOriginal;
    },
    dismiss(delayMs = 0) {
      setTimeout(() => {
        card.classList.remove('visible');
        setTimeout(() => host.remove(), 260);
      }, delayMs);
    },
  };
}

// MARK: - Chunked Transfer via Background Service Worker

function arrayBufferToBase64(buf: ArrayBuffer): string {
  const bytes = new Uint8Array(buf);
  let binary = '';
  const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) {
    binary += String.fromCharCode(...bytes.subarray(i, i + step));
  }
  return btoa(binary);
}

function base64ToUint8Array(b64: string): Uint8Array<ArrayBuffer> {
  const bin = atob(b64);
  const out = new Uint8Array(new ArrayBuffer(bin.length));
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function processSingleFileViaMacBridge(
  file: File,
  mediaKind: 'video' | 'image',
  onProgress: (frac: number, phase: string) => void,
  isCancelled: () => boolean
): Promise<{
  file: File;
  ssimPercent: number;
  pHashShiftPercent: number;
  offline?: boolean;
  unpaired?: boolean;
}> {
  const createResp = await chrome.runtime.sendMessage({
    type: 'REFRACT_CREATE_JOB',
    filename: file.name,
    mediaKind,
    preset: currentSettings.preset,
    copies: 1,
    totalBytes: file.size,
    customPresetId: currentSettings.customPresetId,
    namingMode: 'cameraStyle',
  });

  if (!createResp?.ok) {
    return {
      file,
      ssimPercent: 0,
      pHashShiftPercent: 0,
      offline: Boolean(createResp?.offline),
      unpaired: Boolean(createResp?.unpaired),
    };
  }

  const { jobId, port } = createResp as { jobId: string; port: number };

  const cleanupJob = () => {
    chrome.runtime.sendMessage({ type: 'REFRACT_DELETE_JOB', port, jobId }).catch(() => {});
  };

  try {
    // 1. Chunked binary upload (4 MB IPC slices — never hits 64 MiB MV3 IPC cap)
    let offset = 0;
    let chunkIndex = 0;
    while (offset < file.size) {
      if (isCancelled()) {
        cleanupJob();
        throw new Error('CANCELLED');
      }
      const slice = file.slice(offset, Math.min(file.size, offset + IPC_CHUNK_BYTES));
      const buf = await slice.arrayBuffer();
      const up = await chrome.runtime.sendMessage({
        type: 'REFRACT_UPLOAD_CHUNK',
        port,
        jobId,
        chunkIndex,
        base64Data: arrayBufferToBase64(buf),
      });
      if (!up?.ok) throw new Error('Upload chunk failed');
      offset += slice.size;
      chunkIndex += 1;
      onProgress(0.05 + (offset / Math.max(1, file.size)) * 0.20, 'uploading');
    }

    // 2. Start processing
    const startResp = await chrome.runtime.sendMessage({
      type: 'REFRACT_START_JOB',
      port,
      jobId,
    });
    if (!startResp?.ok) throw new Error('Failed to start processing');

    // 3. Poll status
    let finalJob: BridgeJobStatusResponse | null = null;
    while (true) {
      if (isCancelled()) {
        cleanupJob();
        throw new Error('CANCELLED');
      }
      const poll = await chrome.runtime.sendMessage({
        type: 'REFRACT_POLL_JOB',
        port,
        jobId,
      });
      if (!poll?.ok) throw new Error(poll?.error || 'Polling failed');
      const job = poll.job as BridgeJobStatusResponse;
      onProgress(0.25 + job.progress * 0.60, job.phase);

      if (job.status === 'completed') {
        finalJob = job;
        break;
      }
      if (job.status === 'failed' || job.status === 'cancelled') {
        throw new Error(job.error || 'Processing failed');
      }
      await new Promise((r) => setTimeout(r, 220));
    }

    const outInfo = finalJob.files[0];
    if (!outInfo) throw new Error('No output file produced');

    // 4. Chunked HTTP Range download
    const parts: BlobPart[] = [];
    let dlOffset = 0;
    while (dlOffset < outInfo.sizeBytes) {
      if (isCancelled()) {
        cleanupJob();
        throw new Error('CANCELLED');
      }
      const end = Math.min(outInfo.sizeBytes - 1, dlOffset + IPC_CHUNK_BYTES - 1);
      const dl = await chrome.runtime.sendMessage({
        type: 'REFRACT_DOWNLOAD_RANGE',
        port,
        jobId,
        fileIndex: outInfo.index,
        start: dlOffset,
        end,
      });
      if (!dl?.ok) throw new Error(dl?.error || 'Download failed');
      parts.push(base64ToUint8Array(dl.base64Data));
      dlOffset = end + 1;
      onProgress(0.85 + (dlOffset / Math.max(1, outInfo.sizeBytes)) * 0.14, 'verifying');
    }

    cleanupJob();

    const blob = new Blob(parts, { type: outInfo.mimeType });
    const refractedFile = new File([blob], outInfo.filename, {
      type: outInfo.mimeType,
      lastModified: Date.now(),
    });

    const ssimPercent = Math.round(outInfo.verification.visualSimilaritySSIM * 1000) / 10;
    const pHashShiftPercent = Math.round(outInfo.verification.perceptualShiftPercent * 10) / 10;

    chrome.runtime.sendMessage({
      type: 'REFRACT_ADD_HISTORY',
      entry: {
        id: jobId,
        originalFilename: file.name,
        outputFilename: outInfo.filename,
        mediaKind,
        preset: currentSettings.preset,
        copies: 1,
        ssimPercent,
        pHashShiftPercent,
        source: 'intercept',
        timestamp: Date.now(),
      },
    }).catch(() => {});

    return { file: refractedFile, ssimPercent, pHashShiftPercent };
  } catch (err) {
    cleanupJob();
    throw err;
  }
}

// MARK: - Interception Orchestrator

async function interceptFiles(
  files: File[],
  deliverFiles: (replacement: File[]) => void
): Promise<void> {
  await loadSettings();
  const strings = getStrings(currentSettings.language);
  const toast = createLiquidGlassToast(strings);

  let cancelled = false;
  let deliveredOriginal = false;

  const fallbackToOriginal = () => {
    if (deliveredOriginal) return;
    deliveredOriginal = true;
    cancelled = true;
    toast.dismiss(100);
    deliverFiles(files);
  };

  // Check in-page 300 MB guard
  const oversized = files.find((f) => detectMediaKind(f.name, f.type) && f.size > IN_PAGE_MAX_BYTES);
  if (oversized) {
    toast.update({
      title: oversized.name,
      subtitle: strings.tooLargeMsg,
      tone: 'warning',
      showLaunchMac: true,
      showOriginal: true,
      onOriginal: fallbackToOriginal,
    });
    return;
  }

  const outputFiles: File[] = [];

  for (let i = 0; i < files.length; i++) {
    const file = files[i];
    const kind = detectMediaKind(file.name, file.type);
    if (!kind) {
      outputFiles.push(file);
      continue;
    }

    toast.update({
      title: strings.processing,
      subtitle: `${file.name} · ${currentSettings.preset.toUpperCase()}`,
      progress: 0.06,
      showOriginal: true,
      onOriginal: fallbackToOriginal,
    });

    try {
      const result = await processSingleFileViaMacBridge(
        file,
        kind,
        (frac, phase) => {
          if (cancelled) return;
          const label =
            phase === 'uploading'
              ? strings.uploading
              : phase === 'verifying'
                ? strings.verifying
                : strings.processing;
          toast.update({
            title: `${label} ${Math.round(frac * 100)}%`,
            subtitle: file.name,
            progress: frac,
            showOriginal: true,
            onOriginal: fallbackToOriginal,
          });
        },
        () => cancelled
      );

      if (cancelled) return;

      if (result.offline || result.unpaired) {
        if (kind === 'image') {
          // Instant zero-dependency Canvas fallback for images!
          const offlineOut = await refractImageOffline(file, currentSettings.preset, true);
          outputFiles.push(offlineOut.file);
          chrome.runtime.sendMessage({
            type: 'REFRACT_ADD_HISTORY',
            entry: {
              id: `offline-${Date.now()}`,
              originalFilename: file.name,
              outputFilename: offlineOut.file.name,
              mediaKind: 'image',
              preset: currentSettings.preset,
              copies: 1,
              ssimPercent: offlineOut.ssimPercent,
              pHashShiftPercent: offlineOut.pHashShiftPercent,
              source: 'offline-canvas',
              timestamp: Date.now(),
            },
          }).catch(() => {});
          continue;
        }

        // Video requires Refract for Mac — fail open safely with 1-click launch + Upload Original
        toast.update({
          title: result.unpaired ? strings.notPaired : strings.offline,
          subtitle: strings.macOfflineVideoMsg,
          tone: 'warning',
          showLaunchMac: true,
          showOriginal: true,
          onOriginal: fallbackToOriginal,
        });
        return;
      }

      outputFiles.push(result.file);
    } catch (err) {
      if (cancelled || (err as Error).message === 'CANCELLED') return;
      toast.update({
        title: strings.offline,
        subtitle: (err as Error).message,
        tone: 'warning',
        showLaunchMac: true,
        showOriginal: true,
        onOriginal: fallbackToOriginal,
      });
      return;
    }
  }

  if (cancelled || deliveredOriginal) return;

  toast.update({
    title: strings.done,
    subtitle: outputFiles.map((f) => f.name).join(', '),
    progress: 1,
    tone: 'success',
    showOriginal: false,
    showLaunchMac: false,
  });
  toast.dismiss(2400);
  deliverFiles(outputFiles);
}

// MARK: - Capture-Phase File Input & Drag-Drop Listeners

document.addEventListener(
  'change',
  (event) => {
    const target = event.target;
    if (!(target instanceof HTMLInputElement) || target.type !== 'file') return;
    if (bypassedInputs.has(target)) {
      bypassedInputs.delete(target);
      return;
    }
    if (!isInterceptionActiveForCurrentPage()) return;
    const files = Array.from(target.files ?? []);
    if (!files.some((f) => detectMediaKind(f.name, f.type) !== null)) return;

    event.stopImmediatePropagation();
    event.preventDefault();

    void interceptFiles(files, (finalFiles) => {
      const dt = new DataTransfer();
      for (const f of finalFiles) dt.items.add(f);
      target.files = dt.files;
      bypassedInputs.add(target);
      target.dispatchEvent(new Event('change', { bubbles: true, cancelable: true }));
      target.dispatchEvent(new Event('input', { bubbles: true, cancelable: true }));
    });
  },
  true
);

document.addEventListener(
  'drop',
  (event) => {
    const target = event.target;
    if (!target) return;
    if (bypassedDropTargets.has(target)) {
      bypassedDropTargets.delete(target);
      return;
    }
    if (!isInterceptionActiveForCurrentPage()) return;
    const files = Array.from(event.dataTransfer?.files ?? []);
    if (!files.some((f) => detectMediaKind(f.name, f.type) !== null)) return;

    event.stopImmediatePropagation();
    event.preventDefault();

    void interceptFiles(files, (finalFiles) => {
      const dt = new DataTransfer();
      for (const f of finalFiles) dt.items.add(f);
      bypassedDropTargets.add(target);
      const syntheticDrop = new DragEvent('drop', {
        bubbles: true,
        cancelable: true,
        dataTransfer: dt,
      });
      target.dispatchEvent(syntheticDrop);
    });
  },
  true
);
