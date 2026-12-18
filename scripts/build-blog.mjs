// Gera /escritos/ a partir de posts/*.md (Markdown + frontmatter).
// Sem dependências: suporta títulos, parágrafos, listas, citações,
// código (inline e em bloco), links, imagens, negrito e itálico.
import { readdirSync, readFileSync, writeFileSync, mkdirSync, rmSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const postsDir = join(root, 'posts');
const outDir = join(root, 'escritos');
const SITE = 'https://www.caiofelix.com';

const escapeHtml = (s) =>
  s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

function inline(text) {
  const codeSpans = [];
  let out = escapeHtml(text).replace(/`([^`]+)`/g, (_, code) => {
    codeSpans.push(`<code>${code}</code>`);
    return `\u0000${codeSpans.length - 1}\u0000`;
  });
  out = out
    .replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, '<img src="$2" alt="$1" loading="lazy" />')
    .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, '<a href="$2">$1</a>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>')
    .replace(/~~([^~]+)~~/g, '<del>$1</del>');
  return out.replace(/\u0000(\d+)\u0000/g, (_, i) => codeSpans[Number(i)]);
}

function markdownToHtml(md) {
  const lines = md.split('\n');
  const html = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) { i++; continue; }

    const fence = line.match(/^```(\w*)\s*$/);
    if (fence) {
      const buf = [];
      i++;
      while (i < lines.length && !/^```\s*$/.test(lines[i])) buf.push(lines[i++]);
      i++;
      html.push(`<pre><code${fence[1] ? ` class="language-${fence[1]}"` : ''}>${escapeHtml(buf.join('\n'))}</code></pre>`);
      continue;
    }

    const heading = line.match(/^(#{1,6})\s+(.*)$/);
    if (heading) {
      const level = Math.min(heading[1].length + 1, 6); // h1 é o título do post
      html.push(`<h${level}>${inline(heading[2])}</h${level}>`);
      i++;
      continue;
    }

    if (/^(-{3,}|\*{3,})$/.test(line.trim())) { html.push('<hr />'); i++; continue; }

    if (/^>\s?/.test(line)) {
      const buf = [];
      while (i < lines.length && /^>\s?/.test(lines[i])) buf.push(lines[i++].replace(/^>\s?/, ''));
      html.push(`<blockquote>${markdownToHtml(buf.join('\n'))}</blockquote>`);
      continue;
    }

    if (/^\s*[-*]\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^\s*[-*]\s+/.test(lines[i]))
        items.push(`<li>${inline(lines[i++].replace(/^\s*[-*]\s+/, ''))}</li>`);
      html.push(`<ul>${items.join('')}</ul>`);
      continue;
    }

    if (/^\s*\d+[.)]\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^\s*\d+[.)]\s+/.test(lines[i]))
        items.push(`<li>${inline(lines[i++].replace(/^\s*\d+[.)]\s+/, ''))}</li>`);
      html.push(`<ol>${items.join('')}</ol>`);
      continue;
    }

    const buf = [line.trim()];
    i++;
    while (i < lines.length && lines[i].trim() && !/^(#{1,6}\s|```|>\s?|\s*[-*]\s+|\s*\d+[.)]\s+)/.test(lines[i]))
      buf.push(lines[i++].trim());
    html.push(`<p>${inline(buf.join(' '))}</p>`);
  }
  return html.join('\n');
}

function parsePost(file) {
  const raw = readFileSync(join(postsDir, file), 'utf8');
  const match = raw.match(/^---\n([\s\S]*?)\n---\n?([\s\S]*)$/);
  if (!match) throw new Error(`${file}: falta o frontmatter (--- ... ---)`);
  const meta = {};
  for (const line of match[1].split('\n')) {
    const kv = line.match(/^(\w+):\s*(.*)$/);
    if (!kv) continue;
    let value = kv[2].trim().replace(/^["']|["']$/g, '');
    if (value.startsWith('[') && value.endsWith(']'))
      value = value.slice(1, -1).split(',').map((s) => s.trim()).filter(Boolean);
    meta[kv[1]] = value;
  }
  const slug = file.replace(/\.md$/, '').replace(/^\d{4}-\d{2}-\d{2}-/, '');
  return {
    slug,
    title: meta.title || slug,
    date: meta.date || file.slice(0, 10),
    description: meta.description || '',
    tags: Array.isArray(meta.tags) ? meta.tags : [],
    draft: meta.draft === 'true',
    html: markdownToHtml(match[2]),
  };
}

const formatDate = (iso) =>
  new Intl.DateTimeFormat('pt-BR', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC' })
    .format(new Date(`${iso}T00:00:00Z`))
    .replaceAll('.', '');

function page({ title, description, body }) {
  return `<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${escapeHtml(title)} — Caio Félix</title>
  <meta name="description" content="${escapeHtml(description)}" />
  <meta name="theme-color" content="#181216" />
  <link rel="icon" type="image/png" href="/favicon/favicon-96x96.png" sizes="96x96" />
  <link rel="icon" type="image/svg+xml" href="/favicon/favicon.svg" />
  <link rel="shortcut icon" href="/favicon/favicon.ico" />
  <link rel="apple-touch-icon" sizes="180x180" href="/favicon/apple-touch-icon.png" />
  <link rel="alternate" type="application/rss+xml" title="escritos — Caio Félix" href="/escritos/feed.xml" />
  <link rel="preload" href="/fonts/fira-code-latin.woff2" as="font" type="font/woff2" crossorigin />
  <link rel="preload" href="/fonts/fira-code-latin-ext.woff2" as="font" type="font/woff2" crossorigin />
</head>
<body>
  <main class="page">
${body}
  </main>
  <script type="module" src="/escritos/main.js"></script>
</body>
</html>
`;
}

const posts = readdirSync(postsDir)
  .filter((f) => f.endsWith('.md'))
  .map(parsePost)
  .filter((p) => !p.draft)
  .sort((a, b) => b.date.localeCompare(a.date));

// Limpa páginas geradas de posts removidos/renomeados (mantém main.js/style.css).
for (const entry of existsSync(outDir) ? readdirSync(outDir, { withFileTypes: true }) : []) {
  if (entry.isDirectory()) rmSync(join(outDir, entry.name), { recursive: true });
}
mkdirSync(outDir, { recursive: true });

const listItems = posts
  .map(
    (p, idx) => `      <li>
        <span class="tree-branch">${idx === posts.length - 1 ? '└──' : '├──'} </span><a href="/escritos/${p.slug}/">${escapeHtml(p.title)}</a>
        <span class="post-meta">${formatDate(p.date)}${p.tags.length ? ` · ${p.tags.map(escapeHtml).join(', ')}` : ''}</span>
        ${p.description ? `<p class="post-description">${escapeHtml(p.description)}</p>` : ''}
      </li>`,
  )
  .join('\n');

writeFileSync(
  join(outDir, 'index.html'),
  page({
    title: 'escritos',
    description: 'Textos de Caio Félix sobre programação, ensino e música.',
    body: `    <header class="page-header">
      <a class="back" href="/">← ~/</a>
      <p class="prompt">$ tree ~/escritos</p>
      <h1>escritos/</h1>
    </header>
    <ul class="post-list">
${listItems}
    </ul>
    <p class="feed-note"><a href="/escritos/feed.xml">rss</a></p>`,
  }),
);

for (const post of posts) {
  const dir = join(outDir, post.slug);
  mkdirSync(dir, { recursive: true });
  writeFileSync(
    join(dir, 'index.html'),
    page({
      title: post.title,
      description: post.description,
      body: `    <header class="page-header">
      <a class="back" href="/escritos/">← ~/escritos</a>
      <p class="prompt">$ cat ${post.slug}.md</p>
      <h1 class="post-title">${escapeHtml(post.title)}</h1>
      <p class="post-meta">${formatDate(post.date)}${post.tags.length ? ` · ${post.tags.map(escapeHtml).join(', ')}` : ''}</p>
    </header>
    <article class="post-body">
${post.html}
    </article>`,
    }),
  );
}

const rssItems = posts
  .map(
    (p) => `    <item>
      <title>${escapeHtml(p.title)}</title>
      <link>${SITE}/escritos/${p.slug}/</link>
      <guid>${SITE}/escritos/${p.slug}/</guid>
      <pubDate>${new Date(`${p.date}T12:00:00Z`).toUTCString()}</pubDate>
      <description>${escapeHtml(p.description)}</description>
    </item>`,
  )
  .join('\n');

mkdirSync(join(root, 'public', 'escritos'), { recursive: true });
writeFileSync(
  join(root, 'public', 'escritos', 'feed.xml'),
  `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>escritos — Caio Félix</title>
    <link>${SITE}/escritos/</link>
    <description>Textos de Caio Félix sobre programação, ensino e música.</description>
    <language>pt-BR</language>
${rssItems}
  </channel>
</rss>
`,
);

console.log(`blog: ${posts.length} post(s) gerado(s) em escritos/`);
