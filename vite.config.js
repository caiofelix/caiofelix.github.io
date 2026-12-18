import { defineConfig } from 'vite';
import { resolve, extname } from 'node:path';
import { readdirSync, statSync, readFileSync, writeFileSync } from 'node:fs';
import { gzipSync, brotliCompressSync, constants as zlibConstants } from 'node:zlib';

const COMPRESSIBLE_EXTS = new Set([
  '.html',
  '.css',
  '.js',
  '.mjs',
  '.json',
  '.wasm',
  '.svg',
  '.webmanifest',
]);

/**
 * Built-in post-build plugin that pre-compresses static assets (.gz and .br)
 * at maximum quality so Nginx (`gzip_static on;`) serves them with zero CPU overhead.
 */
function precompressForNginxPlugin() {
  function walk(dir) {
    for (const entry of readdirSync(dir)) {
      const fullPath = resolve(dir, entry);
      const st = statSync(fullPath);
      if (st.isDirectory()) {
        walk(fullPath);
      } else if (COMPRESSIBLE_EXTS.has(extname(entry)) && st.size >= 256) {
        const raw = readFileSync(fullPath);
        const gz = gzipSync(raw, { level: zlibConstants.Z_BEST_COMPRESSION });
        if (gz.length < raw.length) {
          writeFileSync(`${fullPath}.gz`, gz);
        }
        const br = brotliCompressSync(raw, {
          params: {
            [zlibConstants.BROTLI_PARAM_QUALITY]: zlibConstants.BROTLI_MAX_QUALITY,
          },
        });
        if (br.length < raw.length) {
          writeFileSync(`${fullPath}.br`, br);
        }
      }
    }
  }

  return {
    name: 'precompress-for-nginx',
    apply: 'build',
    closeBundle() {
      const outDir = resolve(import.meta.dirname, 'dist');
      walk(outDir);
    },
  };
}

export default defineConfig({
  appType: 'mpa',
  plugins: [precompressForNginxPlugin()],
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    target: 'es2022',
    assetsInlineLimit: 4096,
    chunkSizeWarningLimit: 600,
    rollupOptions: {
      input: {
        main: resolve(import.meta.dirname, 'index.html'),
        cube: resolve(import.meta.dirname, 'cube/index.html'),
      },
      output: {
        manualChunks(id) {
          if (id.includes('node_modules/three')) {
            return 'three';
          }
        },
      },
    },
  },
  server: {
    port: 5173,
    strictPort: false,
  },
});
