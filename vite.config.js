import { defineConfig } from 'vite';
import { resolve } from 'node:path';
import { readdirSync, readFileSync } from 'node:fs';

// Posts do blog: posts/*.md viram entradas do Vite (páginas geradas
// por scripts/build-blog.mjs antes do build). Rascunhos ficam de fora.
const postInputs = Object.fromEntries(
  readdirSync(resolve(import.meta.dirname, 'posts'))
    .filter((f) => f.endsWith('.md'))
    .filter((f) => !/^draft:\s*true/m.test(readFileSync(resolve(import.meta.dirname, 'posts', f), 'utf8')))
    .map((f) => {
      const slug = f.replace(/\.md$/, '').replace(/^\d{4}-\d{2}-\d{2}-/, '');
      return [`escritos-${slug}`, resolve(import.meta.dirname, 'escritos', slug, 'index.html')];
    }),
);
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
        escritos: resolve(import.meta.dirname, 'escritos/index.html'),
        ...postInputs,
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

