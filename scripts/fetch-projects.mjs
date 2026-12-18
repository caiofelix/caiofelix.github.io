// Baixa os artefatos de Release dos projetos (projects.json) e
// descompacta em dist/<path>/. Roda no CI do site, depois do vite build.
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const { projects } = JSON.parse(readFileSync(join(root, 'projects.json'), 'utf8'));

for (const p of projects) {
  const url = `https://github.com/${p.repo}/releases/download/${p.version}/${p.asset}`;
  console.log(`projeto ${p.name}: ${url}`);
  const res = await fetch(url, { redirect: 'follow' });
  if (!res.ok) throw new Error(`download falhou (${res.status}): ${url}`);
  const zip = join(root, 'dist', `${p.name}.zip`);
  mkdirSync(join(root, 'dist', p.path), { recursive: true });
  writeFileSync(zip, Buffer.from(await res.arrayBuffer()));
  execFileSync('unzip', ['-o', '-q', zip, '-d', join(root, 'dist', p.path)]);
  execFileSync('rm', [zip]);
  console.log(`  -> dist/${p.path}/`);
}
