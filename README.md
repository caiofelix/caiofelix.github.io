# cfelix — Personal Startpage & Zig Bitboard Cube Engine

Unified monorepo combining the personal startpage (`~/projetos/site`) and the 64-bit / 128-bit Rubik's Cube Bitboard Solver & 3D WebGL Visualizer (`~/projetos/cube`), structured for fast local editing and optimized static serving with **Docker + Nginx** on a VPS.

---

## 1. Where to Edit Everything (File Map)

```text
cfelix/
├── index.html                  # [EDIT] Main startpage HTML & tree bookmark links (/)
├── src/
│   ├── quotes.json             # [EDIT] Song quotes (bundled automatically on build)
│   ├── style.css               # [EDIT] Startpage colors, fonts, and layout styles
│   └── main.js                 # [EDIT] Startpage clock, quote selector, and search bar logic
├── cube/
│   ├── index.html              # [EDIT] 3D Cube Visualizer HTML markup (/cube/)
│   ├── style.css               # [EDIT] Cube HUD panels, register cards, and buttons CSS
│   └── main.js                 # [EDIT] Three.js 3D scene, animations, and WASM JS bridge
├── zig/
│   ├── build.zig               # Zig build config (compiles stripped ReleaseFast WASM)
│   └── src/                    # [EDIT] Zig 2x2 (64-bit) & 3x3 (128-bit) bitboard engines
│       ├── wasm.zig            # C-ABI / WASM exported functions
│       ├── root.zig            # 2x2 corner bitboard representation
│       ├── swar.zig            # SWAR bitwise face turns
│       ├── solver.zig          # 2x2 Meet-in-the-Middle optimal solver
│       ├── cube3x3.zig         # 3x3 128-bit (corners u64 + edges u64) representation
│       └── solver3x3.zig       # 3x3 Kociemba Two-Phase IDA* solver
├── assets/
│   └── raw/cat.gif             # [EDIT] Source GIF used by `make media` to generate WebM/MP4
├── public/                     # Static files copied as-is to the root of dist/
│   ├── cube/cube.wasm          # Compiled by `make wasm` (do not edit manually)
│   ├── media/                  # Compiled by `make media` (cat.webm, cat.mp4, cat-poster.webp)
│   ├── favicon/                # Favicons & site.webmanifest
│   └── fonts/                  # Local Fira Code .woff2 font subsets
├── deploy/
│   ├── nginx.container.conf    # Nginx config baked inside the Docker container
│   ├── nginx.vps-proxy.conf    # Host Nginx reverse-proxy config for the VPS
│   ├── nginx.conf              # Standalone bare-metal Nginx config (if not using Docker)
│   └── deploy.sh               # Automated build + rsync script for bare-metal deployment
├── Dockerfile                  # Multi-stage build (Node/Vite builder -> Nginx Alpine runtime)
├── docker-compose.yml          # Container service definition (127.0.0.1:8080 -> 80)
├── vite.config.js              # Multi-page Vite bundler + .gz/.br pre-compression plugin
└── Makefile                    # One-command shortcuts for all workflows
```

---

## 2. Step-by-Step: How to Edit & "Recompile" the Site

### Workflow A: Live Editing in the Browser (Hot Reload)

When tweaking HTML, CSS, quotes, or JavaScript, run the Vite dev server so changes appear immediately in your browser without manually rebuilding:

```bash
make dev
```

- Startpage: `http://localhost:5173/`
- 3D Cube Visualizer: `http://localhost:5173/cube/`

---

### Workflow B: Common Edits & What to Run After

| What you edited | File(s) to edit | Command to recompile |
| :--- | :--- | :--- |
| **Bookmarks / links** | [`index.html`](index.html) | `make build` *(or `make docker-up`)* |
| **Song quotes** | [`src/quotes.json`](src/quotes.json) | `make build` *(or `make docker-up`)* |
| **Startpage CSS / JS** | [`src/style.css`](src/style.css), [`src/main.js`](src/main.js) | `make build` *(or `make docker-up`)* |
| **Cube 3D UI / Three.js** | [`cube/index.html`](cube/index.html), [`cube/style.css`](cube/style.css), [`cube/main.js`](cube/main.js) | `make build` *(or `make docker-up`)* |
| **Zig Cube Engine / Solver** | [`zig/src/*.zig`](zig/src/) | `make wasm` (during dev) or `make build` / `make docker-up` |
| **Looping Animation GIF** | Replace [`assets/raw/cat.gif`](assets/raw/cat.gif) | `make media` then `make build` *(or `make docker-up`)* |

#### Details on Specific Edits

1. **Adding or Editing Quotes ([`src/quotes.json`](src/quotes.json))**
   - Edit `src/quotes.json` directly. There is no longer a duplicate `FALLBACK_QUOTES` object in `index.html`—Vite bundles `src/quotes.json` directly into the minified JS when you run `make build` or `make docker-up`.

2. **Editing the Zig Cube Solver ([`zig/src/`](zig/src/))**
   - Run unit tests to verify your Zig changes:
     ```bash
     make test
     ```
   - Recompile the stripped `ReleaseFast` WebAssembly binary into `public/cube/cube.wasm`:
     ```bash
     make wasm
     ```
   - Note: Both `make build` and `make docker-up` automatically run `make wasm` first, so your `.wasm` binary will never get outdated.

3. **Replacing the Animation GIF ([`assets/raw/cat.gif`](assets/raw/cat.gif))**
   - Place your new GIF at `assets/raw/cat.gif` and run:
     ```bash
     make media
     ```
   - This uses `ffmpeg` to generate `public/media/cat.webm`, `public/media/cat.mp4`, and `public/media/cat-poster.webp`.

---

## 3. Recompiling for Production (Local `dist/` vs. Docker)

### Option 1: Recompile into `dist/` (Static Bundle)

```bash
make build
```

What this does under the hood:
1. Compiles `zig/src/wasm.zig` with `.optimize = .ReleaseFast` and `.strip = true` into `public/cube/cube.wasm` (~28 KB).
2. Runs `npx vite build` to minify HTML, CSS, and JS, bundle Three.js into a cached vendor chunk, and add content hashes (`dist/assets/*`).
3. Pre-compresses all text/WASM assets into `.gz` (gzip level 9) and `.br` (Brotli level 11) inside `dist/`.

To test the compiled `dist/` folder locally without Docker:

```bash
make preview
# Opens at http://localhost:8080
```

### Option 2: Recompile & Restart the Docker Container

```bash
make docker-up
```

What this does under the hood:
1. Runs `make wasm` on your host so `public/cube/cube.wasm` is freshly compiled from `zig/src/`.
2. Runs `docker compose up -d --build`, which executes the multi-stage [`Dockerfile`](Dockerfile) (`npm ci && npx vite build` inside `node:24-alpine`, then copies `dist/` into `nginx:1.27-alpine-slim`).
3. Starts/recreates the `cfelix-web` container listening at `http://localhost:8080` (and `http://localhost:8080/cube/`).

To verify that Nginx inside the container is serving `gzip_static`, `application/wasm`, and proper cache headers:

```bash
make docker-test
```

---

## 4. Updating the Site on Your VPS

### If Running the Docker Container Behind VPS Nginx (Recommended)

1. **One-time VPS Nginx Reverse-Proxy Setup**:
   ```bash
   sudo cp deploy/nginx.vps-proxy.conf /etc/nginx/sites-available/cfelix.conf
   sudo ln -sf /etc/nginx/sites-available/cfelix.conf /etc/nginx/sites-enabled/cfelix.conf
   sudo nginx -t && sudo systemctl reload nginx
   # Optional HTTPS:
   sudo certbot --nginx -d yourdomain.com
   ```

2. **Every Time You Edit & Want to Update the VPS**:
   - **If building on the VPS** (via `git pull`):
     ```bash
     git pull
     docker compose up -d --build
     ```
     *(If you edited Zig code in `zig/src/`, run `make wasm` locally before committing `public/cube/cube.wasm`, or run `make docker-up` if Zig is installed on the VPS).*

### If Serving Static Files Directly on VPS Nginx (Without Docker)

1. **One-time VPS Nginx Setup**:
   ```bash
   sudo mkdir -p /var/www/cfelix
   sudo chown -R $USER:$USER /var/www/cfelix
   sudo cp deploy/nginx.conf /etc/nginx/sites-available/cfelix.conf
   sudo ln -sf /etc/nginx/sites-available/cfelix.conf /etc/nginx/sites-enabled/cfelix.conf
   sudo nginx -t && sudo systemctl reload nginx
   ```

2. **Every Time You Edit & Want to Recompile + Deploy**:
   ```bash
   make deploy VPS_HOST=user@your-vps-ip
   ```
   *(Automatically runs `make build` locally and `rsync`s `dist/` to `/var/www/cfelix` on your VPS).*

---

## 5. Quick Reference (`make help`)

| Command | Description |
| :--- | :--- |
| `make install` | Install frontend dependencies (`vite` + `three`) |
| `make dev` | Start Vite hot-reload dev server at `http://localhost:5173` |
| `make wasm` | Compile stripped `ReleaseFast` Zig WASM into `public/cube/cube.wasm` |
| `make test` | Run Zig unit tests for 2x2 and 3x3 bitboard engines |
| `make media` | Re-encode `assets/raw/cat.gif` into `.webm`, `.mp4`, and `.webp` poster |
| `make build` | Compile WASM + build minified & pre-compressed site into `dist/` |
| `make preview` | Build and preview `dist/` locally at `http://localhost:8080` |
| `make docker-up` | Compile WASM + build & start the Nginx Docker container on port `8080` |
| `make docker-test` | Run `curl` checks against the container (`/healthz`, `gzip`, WASM MIME) |
| `make docker-logs` | Tail logs from the running Nginx container |
| `make docker-down` | Stop and remove the running Docker container |
| `make deploy` | Build `dist/` and `rsync` to VPS (`VPS_HOST=user@vps`) |
| `make clean` | Delete `dist/`, `zig/.zig-cache/`, and `zig/zig-out/` |
