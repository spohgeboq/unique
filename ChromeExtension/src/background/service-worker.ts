import {
  DEFAULT_SETTINGS,
  type BridgeConfigSnapshot,
  type BridgeHealthResponse,
  type BridgeJobStatusResponse,
  type ExtensionSettings,
  type HistoryItem,
} from '../shared/types';

const SETTINGS_KEY = 'refract_settings';
const HISTORY_KEY = 'refract_history';
const PORT_START = 48123;
const PORT_END = 48132;

// Enable clicking the toolbar icon to toggle the Apple Liquid Glass Side Panel
chrome.sidePanel?.setPanelBehavior?.({ openPanelOnActionClick: true }).catch(() => {});

async function getSettings(): Promise<ExtensionSettings> {
  const stored = await chrome.storage.local.get(SETTINGS_KEY);
  return {
    ...DEFAULT_SETTINGS,
    ...(stored[SETTINGS_KEY] ?? {}),
    sites: {
      ...DEFAULT_SETTINGS.sites,
      ...(stored[SETTINGS_KEY]?.sites ?? {}),
    },
  };
}

async function saveSettings(partial: Partial<ExtensionSettings>): Promise<ExtensionSettings> {
  const current = await getSettings();
  const next: ExtensionSettings = {
    ...current,
    ...partial,
    sites: { ...current.sites, ...(partial.sites ?? {}) },
  };
  await chrome.storage.local.set({ [SETTINGS_KEY]: next });
  return next;
}

async function appendHistory(entry: HistoryItem): Promise<void> {
  const stored = await chrome.storage.local.get(HISTORY_KEY);
  const list: HistoryItem[] = Array.isArray(stored[HISTORY_KEY]) ? stored[HISTORY_KEY] : [];
  list.unshift(entry);
  await chrome.storage.local.set({ [HISTORY_KEY]: list.slice(0, 25) });
}

async function discoverBridge(settings: ExtensionSettings): Promise<{ port: number; health: BridgeHealthResponse } | null> {
  const headers: Record<string, string> = {};
  if (settings.bridgeToken) headers['X-Refract-Token'] = settings.bridgeToken;

  const portsToTry = [
    settings.bridgePort,
    ...Array.from({ length: PORT_END - PORT_START + 1 }, (_, i) => PORT_START + i).filter((p) => p !== settings.bridgePort),
  ];

  for (const port of portsToTry) {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 750);
      const res = await fetch(`http://127.0.0.1:${port}/v1/health`, {
        headers,
        signal: controller.signal,
      });
      clearTimeout(timer);
      if (res.ok) {
        const health = (await res.json()) as BridgeHealthResponse;
        if (health.app === 'Refract') {
          if (port !== settings.bridgePort) {
            await saveSettings({ bridgePort: port });
          }
          return { port, health };
        }
      }
    } catch {
      // port not listening
    }
  }
  return null;
}

async function requestOneClickPairing(port: number): Promise<string> {
  const res = await fetch(`http://127.0.0.1:${port}/v1/pair/request`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      extensionId: chrome.runtime.id,
      extensionName: 'Refract for Chrome',
    }),
  });
  if (!res.ok) {
    const err = await res.json().catch(() => ({ error: 'Pairing rejected' }));
    throw new Error(err.error || 'Pairing rejected');
  }
  const data = (await res.json()) as { token: string };
  await saveSettings({ bridgeToken: data.token, bridgePort: port });
  return data.token;
}

async function fetchBridgeConfig(port: number, token: string): Promise<BridgeConfigSnapshot | null> {
  try {
    const res = await fetch(`http://127.0.0.1:${port}/v1/config`, {
      headers: { 'X-Refract-Token': token },
    });
    if (!res.ok) return null;
    return (await res.json()) as BridgeConfigSnapshot;
  } catch {
    return null;
  }
}

function base64ToUint8Array(b64: string): Uint8Array<ArrayBuffer> {
  const binary = atob(b64);
  const bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function arrayBufferToBase64(buf: ArrayBuffer): string {
  const bytes = new Uint8Array(buf);
  let binary = '';
  const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) {
    binary += String.fromCharCode(...bytes.subarray(i, i + step));
  }
  return btoa(binary);
}

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  (async () => {
    const settings = await getSettings();

    switch (message?.type) {
      case 'REFRACT_GET_STATUS': {
        const found = await discoverBridge(settings);
        let config: BridgeConfigSnapshot | null = null;
        if (found && found.health.paired && settings.bridgeToken) {
          config = await fetchBridgeConfig(found.port, settings.bridgeToken);
        }
        sendResponse({
          ok: true,
          online: Boolean(found),
          paired: Boolean(found?.health.paired),
          port: found?.port ?? settings.bridgePort,
          health: found?.health ?? null,
          config,
          settings,
        });
        return;
      }

      case 'REFRACT_PAIR': {
        const found = await discoverBridge(settings);
        if (!found) {
          sendResponse({ ok: false, error: 'Refract for Mac is not running' });
          return;
        }
        try {
          const token = await requestOneClickPairing(found.port);
          const config = await fetchBridgeConfig(found.port, token);
          sendResponse({ ok: true, token, port: found.port, config });
        } catch (err) {
          sendResponse({ ok: false, error: (err as Error).message });
        }
        return;
      }

      case 'REFRACT_CREATE_JOB': {
        const found = await discoverBridge(settings);
        if (!found) {
          sendResponse({ ok: false, offline: true, error: 'Refract for Mac is offline' });
          return;
        }
        if (!found.health.paired || !settings.bridgeToken) {
          sendResponse({ ok: false, unpaired: true, port: found.port, error: 'Not paired with Refract for Mac' });
          return;
        }
        const res = await fetch(`http://127.0.0.1:${found.port}/v1/jobs`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-Refract-Token': settings.bridgeToken,
          },
          body: JSON.stringify({
            filename: message.filename,
            mediaKind: message.mediaKind,
            preset: message.preset ?? settings.preset,
            copies: message.copies ?? 1,
            totalBytes: message.totalBytes,
            customPresetId: message.customPresetId ?? settings.customPresetId ?? undefined,
            namingMode: message.namingMode ?? 'cameraStyle',
          }),
        });
        if (!res.ok) {
          sendResponse({ ok: false, error: `Create job failed (${res.status})` });
          return;
        }
        const created = await res.json();
        sendResponse({ ok: true, port: found.port, ...created });
        return;
      }

      case 'REFRACT_UPLOAD_CHUNK': {
        if (!settings.bridgeToken) {
          sendResponse({ ok: false, error: 'Missing bridge token' });
          return;
        }
        const bytes = base64ToUint8Array(message.base64Data);
        const res = await fetch(
          `http://127.0.0.1:${message.port}/v1/jobs/${encodeURIComponent(message.jobId)}/chunks/${message.chunkIndex}`,
          {
            method: 'PUT',
            headers: {
              'Content-Type': 'application/octet-stream',
              'X-Refract-Token': settings.bridgeToken,
            },
            body: bytes,
          }
        );
        sendResponse({ ok: res.ok, status: res.status });
        return;
      }

      case 'REFRACT_START_JOB': {
        if (!settings.bridgeToken) {
          sendResponse({ ok: false, error: 'Missing bridge token' });
          return;
        }
        const res = await fetch(
          `http://127.0.0.1:${message.port}/v1/jobs/${encodeURIComponent(message.jobId)}/start`,
          {
            method: 'POST',
            headers: { 'X-Refract-Token': settings.bridgeToken },
          }
        );
        sendResponse({ ok: res.ok, status: res.status });
        return;
      }

      case 'REFRACT_POLL_JOB': {
        if (!settings.bridgeToken) {
          sendResponse({ ok: false, error: 'Missing bridge token' });
          return;
        }
        const res = await fetch(
          `http://127.0.0.1:${message.port}/v1/jobs/${encodeURIComponent(message.jobId)}`,
          {
            headers: { 'X-Refract-Token': settings.bridgeToken },
          }
        );
        if (!res.ok) {
          sendResponse({ ok: false, error: `Poll failed (${res.status})` });
          return;
        }
        const job = (await res.json()) as BridgeJobStatusResponse;
        sendResponse({ ok: true, job });
        return;
      }

      case 'REFRACT_DOWNLOAD_RANGE': {
        if (!settings.bridgeToken) {
          sendResponse({ ok: false, error: 'Missing bridge token' });
          return;
        }
        const res = await fetch(
          `http://127.0.0.1:${message.port}/v1/jobs/${encodeURIComponent(message.jobId)}/files/${message.fileIndex}`,
          {
            headers: {
              'X-Refract-Token': settings.bridgeToken,
              Range: `bytes=${message.start}-${message.end}`,
            },
          }
        );
        if (!res.ok && res.status !== 206) {
          sendResponse({ ok: false, error: `Range fetch failed (${res.status})` });
          return;
        }
        const buf = await res.arrayBuffer();
        sendResponse({ ok: true, base64Data: arrayBufferToBase64(buf) });
        return;
      }

      case 'REFRACT_DELETE_JOB': {
        if (settings.bridgeToken) {
          await fetch(`http://127.0.0.1:${message.port}/v1/jobs/${encodeURIComponent(message.jobId)}`, {
            method: 'DELETE',
            headers: { 'X-Refract-Token': settings.bridgeToken },
          }).catch(() => {});
        }
        sendResponse({ ok: true });
        return;
      }

      case 'REFRACT_ADD_HISTORY': {
        await appendHistory(message.entry as HistoryItem);
        sendResponse({ ok: true });
        return;
      }

      default:
        sendResponse({ ok: false, error: 'Unknown message' });
    }
  })().catch((err) => {
    sendResponse({ ok: false, error: (err as Error).message });
  });

  return true;
});
