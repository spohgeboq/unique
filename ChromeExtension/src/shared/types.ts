export type UniquifyPreset = 'soft' | 'balanced' | 'strong';
export type MetadataMode = 'clean' | 'iphoneDevice';
export type MediaKind = 'video' | 'image';
export type SiteKey = 'instagram' | 'tiktok' | 'youtube' | 'metaAds' | 'allSites';

export interface CustomPreset {
  id: string;
  name: string;
  basePreset: UniquifyPreset;
}

export interface BridgeHealthResponse {
  app: string;
  version: string;
  status: string;
  ffmpegAvailable: boolean;
  paired: boolean;
  port: number;
}

export interface BridgeConfigSnapshot {
  defaultPreset: UniquifyPreset;
  metadataMode: MetadataMode;
  encoderPreference: string;
  customPresets: CustomPreset[];
}

export interface VerificationReport {
  originalSHA256: string;
  outputSHA256: string;
  isBinaryUnique: boolean;
  originalMetadataCount: number;
  outputMetadataCount: number;
  strippedSensitiveTags: string[];
  metadataClean: boolean;
  visualSimilaritySSIM: number;
  perceptualShiftPercent: number;
  lowShiftWarning: boolean;
  processingDurationSeconds: number;
}

export interface BridgeOutputFileInfo {
  index: number;
  filename: string;
  mimeType: string;
  sizeBytes: number;
  verification: VerificationReport;
}

export interface BridgeJobStatusResponse {
  jobId: string;
  filename: string;
  status: 'uploading' | 'queued' | 'processing' | 'verifying' | 'completed' | 'failed' | 'cancelled';
  progress: number;
  phase: string;
  error?: string;
  files: BridgeOutputFileInfo[];
}

export interface HistoryItem {
  id: string;
  originalFilename: string;
  outputFilename: string;
  mediaKind: MediaKind;
  preset: UniquifyPreset;
  copies: number;
  ssimPercent: number;
  pHashShiftPercent: number;
  source: 'intercept' | 'sidepanel' | 'offline-canvas';
  timestamp: number;
}

export interface ExtensionSettings {
  autoIntercept: boolean;
  preset: UniquifyPreset;
  customPresetId: string | null;
  copies: number;
  sites: Record<SiteKey, boolean>;
  language: 'auto' | 'ru' | 'en';
  bridgePort: number;
  bridgeToken: string | null;
}

export const DEFAULT_SETTINGS: ExtensionSettings = {
  autoIntercept: true,
  preset: 'balanced',
  customPresetId: null,
  copies: 1,
  sites: {
    instagram: true,
    tiktok: true,
    youtube: true,
    metaAds: true,
    allSites: false,
  },
  language: 'auto',
  bridgePort: 48123,
  bridgeToken: null,
};

export const IN_PAGE_MAX_BYTES = 300 * 1024 * 1024; // 300 MB in-page interception limit
export const IPC_CHUNK_BYTES = 4 * 1024 * 1024;     // 4 MB base64-safe MV3 IPC chunk

export const VIDEO_EXTENSIONS = new Set([
  'mp4', 'mov', 'm4v', 'mkv', 'webm', 'avi', 'mts', 'm2ts',
]);

export const IMAGE_EXTENSIONS = new Set([
  'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'tiff', 'tif',
]);

export function detectMediaKind(filename: string, mimeType?: string): MediaKind | null {
  if (mimeType?.startsWith('video/')) return 'video';
  if (mimeType?.startsWith('image/')) return 'image';
  const ext = filename.split('.').pop()?.toLowerCase() ?? '';
  if (VIDEO_EXTENSIONS.has(ext)) return 'video';
  if (IMAGE_EXTENSIONS.has(ext)) return 'image';
  return null;
}

export function matchSiteKey(hostname: string): SiteKey | null {
  const h = hostname.toLowerCase();
  if (h.includes('instagram.com')) return 'instagram';
  if (h.includes('tiktok.com')) return 'tiktok';
  if (h === 'studio.youtube.com') return 'youtube';
  if (h === 'business.facebook.com' || h === 'adsmanager.facebook.com') return 'metaAds';
  return null;
}
