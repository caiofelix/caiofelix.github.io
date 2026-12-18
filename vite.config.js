import { defineConfig } from 'vite';
import { resolve } from 'node:path';
import htmlMinifier from 'vite-plugin-html-minifier';

export default defineConfig({
  appType: 'mpa',
  plugins: [
    htmlMinifier({
      minify: {
        collapseWhitespace: true,
        conservativeCollapse: true,
        removeComments: true,
        removeRedundantAttributes: true,
        removeScriptTypeAttributes: true,
        removeStyleLinkTypeAttributes: true,
        useShortDoctype: true,
        minifyCSS: true,
        minifyJS: true,
      },
    }),
  ],
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    target: 'es2022',
    minify: 'esbuild',
    cssMinify: 'esbuild',
    sourcemap: false,
    assetsInlineLimit: 4096,
    chunkSizeWarningLimit: 600,
    rollupOptions: {
      input: {
        main: resolve(import.meta.dirname, 'index.html'),
        cube: resolve(import.meta.dirname, 'cube/index.html'),
        musica: resolve(import.meta.dirname, 'musica/index.html'),
      },
      output: {
        manualChunks(id) {
          if (id.includes('node_modules/three')) return 'three';
        },
      },
    },
  },
  server: { port: 5173, strictPort: false },
});

