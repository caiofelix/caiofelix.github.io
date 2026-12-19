# caiofelix.com

Personal site: startpage, escritos (blog), música, and projects.
Built with Vite, deployed to GitHub Pages by GitHub Actions on every push to `master`.

## Structure

```text
index.html          # Startpage (tree of links, search, clock, quotes)
src/                # Startpage JS/CSS and quotes.json
musica/             # Spotify playlists + full quotes list
escritos/           # Blog shell (pages generated from posts/)
posts/              # Blog posts as Markdown with frontmatter
public/             # Static files copied as-is (favicon, fonts, media, CNAME)
scripts/            # build-blog.mjs, fetch-projects.mjs
projects.json       # External projects pinned by release version
```

## Projects

Projects live in their own repositories and publish their build as a
GitHub Release asset (zip). At deploy time, `scripts/fetch-projects.mjs`
downloads each pinned release from `projects.json` and unzips it into
`dist/<path>/`. Example: the Zig WebAssembly Rubik's cube at `/cube/`
comes from [caiofelix/zig-cube](https://github.com/caiofelix/zig-cube).

To update a project: tag a new release in its repo, bump the version in
`projects.json`, push.

## Develop

```bash
npm install
npm run dev       # http://localhost:5173
npm run build     # blog + vite build + fetch projects into dist/
npm run preview   # http://localhost:8080
```

## Blog

Add a Markdown file to `posts/` with frontmatter (`title`, `date`,
`description`, `tags`, `draft`). The build generates `/escritos/`,
per-post pages, and the RSS feed at `/escritos/feed.xml`.
