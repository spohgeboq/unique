import { build } from 'vite';
import { cpSync, mkdirSync, rmSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname);
const dist = resolve(root, 'dist');

rmSync(dist, { recursive: true, force: true });
mkdirSync(dist, { recursive: true });

// 1. Build Side Panel (HTML + TS + Liquid Glass CSS)
await build({
  root: resolve(root, 'src'),
  base: './',
  build: {
    outDir: dist,
    emptyOutDir: false,
    rollupOptions: {
      input: resolve(root, 'src/sidepanel/index.html'),
    },
  },
  logLevel: 'warn',
});

// 2. Build Background Service Worker (ESM)
await build({
  root,
  build: {
    outDir: dist,
    emptyOutDir: false,
    lib: {
      entry: resolve(root, 'src/background/service-worker.ts'),
      formats: ['es'],
      fileName: () => 'background.js',
    },
    rollupOptions: {
      output: { inlineDynamicImports: true },
    },
  },
  logLevel: 'warn',
});

// 3. Build Content Script Upload Interceptor (Self-contained IIFE for MV3)
await build({
  root,
  build: {
    outDir: dist,
    emptyOutDir: false,
    lib: {
      entry: resolve(root, 'src/content/interceptor.ts'),
      name: 'RefractContentInterceptor',
      formats: ['iife'],
      fileName: () => 'content.js',
    },
    rollupOptions: {
      output: { inlineDynamicImports: true },
    },
  },
  logLevel: 'warn',
});

// 4. Copy static manifest.json & icons
cpSync(resolve(root, 'public'), dist, { recursive: true });

console.log('✓ Refract Chrome Extension built to', dist);
