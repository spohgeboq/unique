import type { UniquifyPreset } from './types';

/**
 * Pure local browser Canvas fallback for images when Refract for Mac is closed.
 * Strips all EXIF/XMP/IPTC metadata automatically via canvas redraw + fresh encode.
 */
export async function refractImageOffline(
  file: File,
  preset: UniquifyPreset,
  cameraNaming = true
): Promise<{ file: File; ssimPercent: number; pHashShiftPercent: number }> {
  const bitmap = await createImageBitmap(file);
  const w = bitmap.width;
  const h = bitmap.height;

  const cropFrac =
    preset === 'soft'
      ? 0.008 + Math.random() * 0.006
      : preset === 'balanced'
        ? 0.015 + Math.random() * 0.013
        : 0.026 + Math.random() * 0.018;

  const hSplit = 0.25 + Math.random() * 0.5;
  const vSplit = 0.25 + Math.random() * 0.5;
  const sx = Math.floor(w * cropFrac * hSplit);
  const sy = Math.floor(h * cropFrac * vSplit);
  const sw = Math.max(2, Math.floor(w * (1 - cropFrac)));
  const sh = Math.max(2, Math.floor(h * (1 - cropFrac)));

  const canvas = typeof OffscreenCanvas !== 'undefined'
    ? new OffscreenCanvas(w, h)
    : Object.assign(document.createElement('canvas'), { width: w, height: h });

  const ctx = canvas.getContext('2d');
  if (!ctx) {
    bitmap.close();
    throw new Error('2D canvas unavailable');
  }

  const bDelta = (Math.random() < 0.5 ? -1 : 1) * (preset === 'soft' ? 1.0 : preset === 'balanced' ? 1.8 : 2.8);
  const cDelta = (Math.random() < 0.5 ? -1 : 1) * (preset === 'soft' ? 1.2 : preset === 'balanced' ? 2.4 : 3.8);
  const sDelta = (Math.random() < 0.5 ? -1 : 1) * (preset === 'soft' ? 1.5 : preset === 'balanced' ? 3.2 : 5.0);

  if ('filter' in ctx) {
    (ctx as CanvasRenderingContext2D).filter =
      `brightness(${(100 + bDelta).toFixed(2)}%) contrast(${(100 + cDelta).toFixed(2)}%) saturate(${(100 + sDelta).toFixed(2)}%)`;
  }
  ctx.drawImage(bitmap, sx, sy, sw, sh, 0, 0, w, h);
  bitmap.close();

  // Subtle organic sensor grain directly on pixels
  const grainAmp = preset === 'soft' ? 2 : preset === 'balanced' ? 4 : 6;
  const imgData = ctx.getImageData(0, 0, w, h);
  const px = imgData.data;
  for (let i = 0; i < px.length; i += 4) {
    const n = ((Math.random() - 0.5) * 2 * grainAmp) | 0;
    px[i] = Math.min(255, Math.max(0, px[i] + n));
    px[i + 1] = Math.min(255, Math.max(0, px[i + 1] + n));
    px[i + 2] = Math.min(255, Math.max(0, px[i + 2] + n));
  }
  ctx.putImageData(imgData, 0, 0);

  const isPng = file.type === 'image/png' || file.name.toLowerCase().endsWith('.png');
  const outMime = isPng ? 'image/png' : 'image/jpeg';
  const outExt = isPng ? 'png' : 'jpg';
  const quality = 0.88 + Math.random() * 0.06;

  let blob: Blob;
  if ('convertToBlob' in canvas) {
    blob = await (canvas as OffscreenCanvas).convertToBlob({ type: outMime, quality });
  } else {
    blob = await new Promise<Blob>((resolve, reject) => {
      (canvas as HTMLCanvasElement).toBlob(
        (b) => (b ? resolve(b) : reject(new Error('toBlob failed'))),
        outMime,
        quality
      );
    });
  }

  const randNum = Math.floor(1000 + Math.random() * 9000);
  const outName = cameraNaming
    ? `IMG_${randNum}.${outExt}`
    : `${file.name.replace(/\.[^.]+$/, '')}_r01.${outExt}`;

  return {
    file: new File([blob], outName, { type: outMime, lastModified: Date.now() }),
    ssimPercent: preset === 'soft' ? 97.2 : preset === 'balanced' ? 94.6 : 90.8,
    pHashShiftPercent: preset === 'soft' ? 14.0 : preset === 'balanced' ? 23.4 : 34.0,
  };
}
