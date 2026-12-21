import {
  DEFAULT_SETTINGS,
  detectMediaKind,
  type BridgeConfigSnapshot,
  type BridgeJobStatusResponse,
  type ExtensionSettings,
  type HistoryItem,
  type SiteKey,
  type UniquifyPreset,
} from '../shared/types';
import { getStrings } from '../shared/i18n';
import { refractImageOffline } from '../shared/offlineImage';

const SETTINGS_KEY = 'refract_settings';
const HISTORY_KEY = 'refract_history';
const DIRECT_CHUNK_BYTES = 8 * 1024 * 1024; // 8 MB direct binary PUT from Side Panel (handles up to 2 GB!)

let settings: ExtensionSettings = { ...DEFAULT_SETTINGS };
let bridgeOnline = false;
let bridgePaired = false;
let bridgePort = 48123;
let bridgeConfig: BridgeConfigSnapshot | null = null;
let isManualBusy = false;

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

const statusPill = $<HTMLButtonElement>('statusPill');
const statusDot = $<HTMLSpanElement>('statusDot');
const statusText = $<HTMLSpanElement>('statusText');
const bridgeBanner = $<HTMLElement>('bridgeBanner');
const bannerMessage = $<HTMLDivElement>('bannerMessage');
const pairBtn = $<HTMLButtonElement>('pairBtn');
const launchBtn = $<HTMLButtonElement>('launchBtn');
const manualTokenBox = $<HTMLDivElement>('manualTokenBox');
const tokenInput = $<HTMLInputElement>('tokenInput');
const saveTokenBtn = $<HTMLButtonElement>('saveTokenBtn');

const interceptTitle = $<HTMLDivElement>('interceptTitle');
const interceptSub = $<HTMLDivElement>('interceptSub');
const interceptToggle = $<HTMLInputElement>('interceptToggle');
const siteChips = $<HTMLDivElement>('siteChips');
const allSitesChip = $<HTMLButtonElement>('allSitesChip');

const presetLabel = $<HTMLSpanElement>('presetLabel');
const macMetaBadge = $<HTMLSpanElement>('macMetaBadge');
const segThumb = $<HTMLDivElement>('segThumb');
const presetSoft = $<HTMLButtonElement>('presetSoft');
const presetBalanced = $<HTMLButtonElement>('presetBalanced');
const presetStrong = $<HTMLButtonElement>('presetStrong');
const customPresetRow = $<HTMLDivElement>('customPresetRow');
const customPresetLabel = $<HTMLLabelElement>('customPresetLabel');
const customPresetSelect = $<HTMLSelectElement>('customPresetSelect');

const dropZone = $<HTMLElement>('dropZone');
const manualFileInput = $<HTMLInputElement>('manualFileInput');
const dropTitle = $<HTMLDivElement>('dropTitle');
const dropSub = $<HTMLDivElement>('dropSub');
const copiesRow = $<HTMLDivElement>('copiesRow');
const copiesLabel = $<HTMLSpanElement>('copiesLabel');
const copiesMinus = $<HTMLButtonElement>('copiesMinus');
const copiesPlus = $<HTMLButtonElement>('copiesPlus');
const copiesValue = $<HTMLSpanElement>('copiesValue');
const manualProgressArea = $<HTMLDivElement>('manualProgressArea');
const manualProgressLabel = $<HTMLSpanElement>('manualProgressLabel');
const manualProgressPct = $<HTMLSpanElement>('manualProgressPct');
const manualProgressBar = $<HTMLDivElement>('manualProgressBar');

const recentLabel = $<HTMLSpanElement>('recentLabel');
const clearHistoryBtn = $<HTMLButtonElement>('clearHistoryBtn');
const historyList = $<HTMLDivElement>('historyList');

async function persistSettings(partial: Partial<ExtensionSettings>): Promise<void> {
  settings = {
    ...settings,
    ...partial,
    sites: { ...settings.sites, ...(partial.sites ?? {}) },
  };
  await chrome.storage.local.set({ [SETTINGS_KEY]: settings });
  renderUI();
}

function renderStrings(): void {
  const s = getStrings(settings.language);
  interceptTitle.textContent = s.autoIntercept;
  interceptSub.textContent = s.autoInterceptSub;
  allSitesChip.textContent = s.allSites;
  presetLabel.textContent = s.presetLabel;
  presetSoft.textContent = s.soft;
  presetBalanced.textContent = s.balanced;
  presetStrong.textContent = s.strong;
  customPresetLabel.textContent = s.customPreset;
  dropTitle.textContent = s.dropTitle;
  dropSub.textContent = s.dropSub;
  copiesLabel.textContent = s.copies;
  recentLabel.textContent = s.recent;
  clearHistoryBtn.textContent = s.clear;
  pairBtn.textContent = s.pairNow;
  launchBtn.textContent = s.openMacApp;
  tokenInput.placeholder = s.tokenPlaceholder;
  saveTokenBtn.textContent = s.saveToken;
}

function renderUI(): void {
  renderStrings();
  const s = getStrings(settings.language);

  // Connection pill & banner
  statusDot.classList.toggle('online', bridgeOnline && bridgePaired);
  if (bridgeOnline && bridgePaired) {
    statusText.textContent = s.connected;
    bridgeBanner.classList.add('hidden');
  } else if (bridgeOnline && !bridgePaired) {
    statusText.textContent = s.notPaired;
    bannerMessage.textContent = s.pairingWait;
    bridgeBanner.classList.remove('hidden');
    pairBtn.classList.remove('hidden');
    launchBtn.classList.add('hidden');
    manualTokenBox.classList.remove('hidden');
  } else {
    statusText.textContent = s.offline;
    bannerMessage.textContent = s.macOfflineVideoMsg;
    bridgeBanner.classList.remove('hidden');
    pairBtn.classList.add('hidden');
    launchBtn.classList.remove('hidden');
    manualTokenBox.classList.add('hidden');
  }

  // Metadata badge synced from Mac
  if (bridgeConfig) {
    macMetaBadge.classList.remove('hidden');
    const metaText = bridgeConfig.metadataMode === 'iphoneDevice' ? s.metaIPhone : s.metaClean;
    macMetaBadge.textContent = `${s.metadataSynced}: ${metaText}`;
  } else {
    macMetaBadge.classList.add('hidden');
  }

  // Auto-intercept & site chips
  interceptToggle.checked = settings.autoIntercept;
  siteChips.querySelectorAll<HTMLButtonElement>('.chip').forEach((btn) => {
    const key = btn.dataset.site as SiteKey;
    btn.classList.toggle('active', Boolean(settings.sites[key]));
  });

  // Preset segmented thumb
  const order: UniquifyPreset[] = ['soft', 'balanced', 'strong'];
  const idx = Math.max(0, order.indexOf(settings.preset));
  segThumb.style.transform = `translateX(${idx * 100}%)`;
  document.querySelectorAll<HTMLButtonElement>('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.preset === settings.preset);
  });

  // Synced Mac Custom Presets
  const customs = bridgeConfig?.customPresets ?? [];
  if (customs.length > 0) {
    customPresetRow.classList.remove('hidden');
    customPresetSelect.innerHTML = '';
    const noneOpt = document.createElement('option');
    noneOpt.value = '';
    noneOpt.textContent = s.noneCustom;
    customPresetSelect.appendChild(noneOpt);
    for (const cp of customs) {
      const opt = document.createElement('option');
      opt.value = cp.id;
      opt.textContent = cp.name;
      customPresetSelect.appendChild(opt);
    }
    customPresetSelect.value = settings.customPresetId ?? '';
  } else {
    customPresetRow.classList.add('hidden');
  }

  copiesValue.textContent = String(settings.copies);
}

async function renderHistory(): Promise<void> {
  const s = getStrings(settings.language);
  const stored = await chrome.storage.local.get(HISTORY_KEY);
  const list: HistoryItem[] = Array.isArray(stored[HISTORY_KEY]) ? stored[HISTORY_KEY] : [];
  historyList.innerHTML = '';

  clearHistoryBtn.classList.toggle('hidden', list.length === 0);

  if (list.length === 0) {
    const empty = document.createElement('div');
    empty.className = 'history-empty';
    empty.textContent = s.noRecent;
    historyList.appendChild(empty);
    return;
  }

  for (const item of list.slice(0, 8)) {
    const row = document.createElement('div');
    row.className = 'history-item';

    const name = document.createElement('div');
    name.className = 'history-name';
    name.textContent = `${item.originalFilename} → ${item.outputFilename}`;

    const badges = document.createElement('div');
    badges.className = 'history-badges';

    const b1 = document.createElement('span');
    b1.className = 'badge green';
    b1.textContent = 'SHA-256 ✓';
    badges.appendChild(b1);

    const b2 = document.createElement('span');
    b2.className = 'badge blue';
    b2.textContent = `SSIM ${item.ssimPercent.toFixed(0)}%`;
    badges.appendChild(b2);

    const b3 = document.createElement('span');
    b3.className = 'badge purple';
    b3.textContent = `pHash +${item.pHashShiftPercent.toFixed(0)}%`;
    badges.appendChild(b3);

    if (item.copies > 1) {
      const b4 = document.createElement('span');
      b4.className = 'badge blue';
      b4.textContent = `×${item.copies}`;
      badges.appendChild(b4);
    }

    row.appendChild(name);
    row.appendChild(badges);
    historyList.appendChild(row);
  }
}

async function refreshBridgeStatus(): Promise<void> {
  const resp = await chrome.runtime.sendMessage({ type: 'REFRACT_GET_STATUS' }).catch(() => null);
  if (resp?.ok) {
    bridgeOnline = Boolean(resp.online);
    bridgePaired = Boolean(resp.paired);
    bridgePort = resp.port ?? 48123;
    bridgeConfig = resp.config ?? null;
    if (resp.settings) {
      settings = {
        ...DEFAULT_SETTINGS,
        ...resp.settings,
        sites: { ...DEFAULT_SETTINGS.sites, ...(resp.settings.sites ?? {}) },
      };
    }
  }
  renderUI();
}

// MARK: - Direct Chunked Processing from Side Panel (No IPC overhead — supports up to 2 GB!)

async function handleManualFile(file: File): Promise<void> {
  if (isManualBusy) return;
  const kind = detectMediaKind(file.name, file.type);
  if (!kind) return;

  const s = getStrings(settings.language);
  isManualBusy = true;
  manualProgressArea.classList.remove('hidden');
  setManualProgress(0.05, s.uploading);

  try {
    await refreshBridgeStatus();

    // Offline Image Canvas Fallback
    if (!bridgeOnline || !bridgePaired) {
      if (kind === 'image') {
        setManualProgress(0.45, s.offlineImageNote);
        const count = Math.min(Math.max(settings.copies, 1), 20);
        let lastName = file.name;
        let lastSSIM = 95;
        let lastShift = 22;
        for (let i = 0; i < count; i++) {
          const out = await refractImageOffline(file, settings.preset, count === 1);
          lastName = out.file.name;
          lastSSIM = out.ssimPercent;
          lastShift = out.pHashShiftPercent;
          triggerBlobDownload(out.file, out.file.name);
          setManualProgress(0.45 + ((i + 1) / count) * 0.55, s.offlineImageNote);
        }
        await chrome.runtime.sendMessage({
          type: 'REFRACT_ADD_HISTORY',
          entry: {
            id: `offline-${Date.now()}`,
            originalFilename: file.name,
            outputFilename: lastName,
            mediaKind: 'image',
            preset: settings.preset,
            copies: count,
            ssimPercent: lastSSIM,
            pHashShiftPercent: lastShift,
            source: 'offline-canvas',
            timestamp: Date.now(),
          },
        });
        await renderHistory();
        return;
      }

      setManualProgress(0, s.macOfflineVideoMsg);
      return;
    }

    const token = settings.bridgeToken!;
    const base = `http://127.0.0.1:${bridgePort}`;

    // 1. Create job directly from Side Panel (extension origin)
    const createRes = await fetch(`${base}/v1/jobs`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Refract-Token': token,
      },
      body: JSON.stringify({
        filename: file.name,
        mediaKind: kind,
        preset: settings.preset,
        copies: settings.copies,
        totalBytes: file.size,
        customPresetId: settings.customPresetId ?? undefined,
        namingMode: 'indexed',
      }),
    });
    if (!createRes.ok) throw new Error(`Create failed (${createRes.status})`);
    const { jobId } = (await createRes.json()) as { jobId: string };

    // 2. Direct binary 8 MB chunk upload straight to 127.0.0.1 (zero base64 overhead)
    let offset = 0;
    let idx = 0;
    while (offset < file.size) {
      const slice = file.slice(offset, Math.min(file.size, offset + DIRECT_CHUNK_BYTES));
      const putRes = await fetch(`${base}/v1/jobs/${jobId}/chunks/${idx}`, {
        method: 'PUT',
        headers: {
          'Content-Type': 'application/octet-stream',
          'X-Refract-Token': token,
        },
        body: slice,
      });
      if (!putRes.ok) throw new Error(`Chunk upload failed (${putRes.status})`);
      offset += slice.size;
      idx += 1;
      setManualProgress(0.05 + (offset / Math.max(1, file.size)) * 0.25, s.uploading);
    }

    // 3. Start job
    await fetch(`${base}/v1/jobs/${jobId}/start`, {
      method: 'POST',
      headers: { 'X-Refract-Token': token },
    });

    // 4. Poll job status
    let completed: BridgeJobStatusResponse | null = null;
    while (true) {
      const pollRes = await fetch(`${base}/v1/jobs/${jobId}`, {
        headers: { 'X-Refract-Token': token },
      });
      if (!pollRes.ok) throw new Error('Poll error');
      const st = (await pollRes.json()) as BridgeJobStatusResponse;
      setManualProgress(0.30 + st.progress * 0.65, st.phase === 'verifying' ? s.verifying : s.processing);

      if (st.status === 'completed') {
        completed = st;
        break;
      }
      if (st.status === 'failed' || st.status === 'cancelled') {
        throw new Error(st.error || 'Job failed');
      }
      await new Promise((r) => setTimeout(r, 250));
    }

    // 5. Download all generated copies
    for (const outFile of completed.files) {
      const dlRes = await fetch(`${base}/v1/jobs/${jobId}/files/${outFile.index}`, {
        headers: { 'X-Refract-Token': token },
      });
      if (dlRes.ok) {
        const blob = await dlRes.blob();
        triggerBlobDownload(blob, outFile.filename);
      }
    }

    await fetch(`${base}/v1/jobs/${jobId}`, {
      method: 'DELETE',
      headers: { 'X-Refract-Token': token },
    }).catch(() => {});

    const first = completed.files[0];
    if (first) {
      await chrome.runtime.sendMessage({
        type: 'REFRACT_ADD_HISTORY',
        entry: {
          id: jobId,
          originalFilename: file.name,
          outputFilename: first.filename,
          mediaKind: kind,
          preset: settings.preset,
          copies: completed.files.length,
          ssimPercent: Math.round(first.verification.visualSimilaritySSIM * 1000) / 10,
          pHashShiftPercent: Math.round(first.verification.perceptualShiftPercent * 10) / 10,
          source: 'sidepanel',
          timestamp: Date.now(),
        },
      });
    }

    setManualProgress(1, s.done);
    await renderHistory();
  } catch (err) {
    setManualProgress(0, (err as Error).message);
  } finally {
    isManualBusy = false;
    setTimeout(() => {
      if (!isManualBusy) manualProgressArea.classList.add('hidden');
    }, 2200);
  }
}

function setManualProgress(frac: number, label: string): void {
  const pct = Math.max(0, Math.min(100, Math.round(frac * 100)));
  manualProgressLabel.textContent = label;
  manualProgressPct.textContent = `${pct}%`;
  manualProgressBar.style.width = `${pct}%`;
}

function triggerBlobDownload(blob: Blob, filename: string): void {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

// MARK: - Event Wiring

statusPill.addEventListener('click', () => {
  void refreshBridgeStatus();
});

pairBtn.addEventListener('click', async () => {
  const s = getStrings(settings.language);
  pairBtn.disabled = true;
  pairBtn.textContent = s.pairingWait;
  const resp = await chrome.runtime.sendMessage({ type: 'REFRACT_PAIR' }).catch(() => null);
  pairBtn.disabled = false;
  if (resp?.ok) {
    await refreshBridgeStatus();
  } else {
    bannerMessage.textContent = resp?.error || s.notPaired;
    pairBtn.textContent = s.pairNow;
  }
});

launchBtn.addEventListener('click', () => {
  window.open('refract://open');
  setTimeout(() => void refreshBridgeStatus(), 2500);
});

saveTokenBtn.addEventListener('click', async () => {
  const val = tokenInput.value.trim();
  if (!val) return;
  await persistSettings({ bridgeToken: val });
  tokenInput.value = '';
  await refreshBridgeStatus();
});

interceptToggle.addEventListener('change', () => {
  void persistSettings({ autoIntercept: interceptToggle.checked });
});

siteChips.querySelectorAll<HTMLButtonElement>('.chip').forEach((btn) => {
  btn.addEventListener('click', () => {
    const key = btn.dataset.site as SiteKey;
    void persistSettings({
      sites: { ...settings.sites, [key]: !settings.sites[key] },
    });
  });
});

document.querySelectorAll<HTMLButtonElement>('.seg-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    const preset = btn.dataset.preset as UniquifyPreset;
    void persistSettings({ preset, customPresetId: null });
  });
});

customPresetSelect.addEventListener('change', () => {
  const id = customPresetSelect.value || null;
  void persistSettings({ customPresetId: id });
});

copiesRow.addEventListener('click', (e) => e.stopPropagation());
copiesMinus.addEventListener('click', (e) => {
  e.stopPropagation();
  if (settings.copies > 1) void persistSettings({ copies: settings.copies - 1 });
});
copiesPlus.addEventListener('click', (e) => {
  e.stopPropagation();
  if (settings.copies < 20) void persistSettings({ copies: settings.copies + 1 });
});

dropZone.addEventListener('click', () => manualFileInput.click());
manualFileInput.addEventListener('change', () => {
  const f = manualFileInput.files?.[0];
  if (f) void handleManualFile(f);
  manualFileInput.value = '';
});

dropZone.addEventListener('dragover', (e) => {
  e.preventDefault();
  dropZone.classList.add('dragover');
});
dropZone.addEventListener('dragleave', () => dropZone.classList.remove('dragover'));
dropZone.addEventListener('drop', (e) => {
  e.preventDefault();
  dropZone.classList.remove('dragover');
  const f = e.dataTransfer?.files?.[0];
  if (f) void handleManualFile(f);
});

clearHistoryBtn.addEventListener('click', async () => {
  await chrome.storage.local.set({ [HISTORY_KEY]: [] });
  await renderHistory();
});

chrome.storage.onChanged.addListener((changes) => {
  if (changes[HISTORY_KEY]) void renderHistory();
});

// Boot
void (async () => {
  await refreshBridgeStatus();
  await renderHistory();
  setInterval(() => void refreshBridgeStatus(), 5000);
})();
