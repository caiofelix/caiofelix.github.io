.PHONY: help install dev wasm media build preview test clean deploy docker-build docker-up docker-down docker-logs docker-test

VPS_HOST ?=
VPS_PATH ?= /var/www/cfelix
VPS_PORT ?= 22
PORT ?= 8080

help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

install: ## Install frontend dependencies (Vite + Three.js)
	npm install

dev: ## Start Vite hot-reload dev server at http://localhost:5173
	npm run dev

wasm: ## Compile stripped ReleaseFast Zig WASM engine into public/cube/cube.wasm
	cd zig && zig build wasm

test: ## Run Zig unit tests for 2x2 and 3x3 bitboard engines
	cd zig && zig build test

media: ## Re-encode assets/raw/cat.gif into optimized WebM, MP4, and WebP poster
	mkdir -p public/media
	ffmpeg -y -i assets/raw/cat.gif -c:v libvpx-vp9 -b:v 0 -crf 30 -pix_fmt yuv420p -an public/media/cat.webm
	ffmpeg -y -i assets/raw/cat.gif -c:v libx264 -crf 22 -preset veryslow -pix_fmt yuv420p -vf "pad=ceil(iw/2)*2:ceil(ih/2)*2" -movflags +faststart -an public/media/cat.mp4
	ffmpeg -y -i assets/raw/cat.gif -vframes 1 -c:v libwebp -quality 82 public/media/cat-poster.webp

build: wasm ## Build stripped WASM + optimized production site (with .gz/.br) into dist/
	npx vite build

preview: build ## Build and preview production bundle locally at http://localhost:8080
	npx vite preview --port $(PORT)

docker-build: wasm ## Build the production Docker image (recompiles WASM first)
	docker compose build

docker-up: wasm ## Build and start the Nginx container in background at http://localhost:8080
	PORT=$(PORT) docker compose up -d --build
	@echo "==> Container running at http://localhost:$(PORT) (and http://localhost:$(PORT)/cube/)"

docker-down: ## Stop and remove the running Docker container
	docker compose down

docker-logs: ## Tail logs from the Nginx container
	docker compose logs -f

docker-test: docker-up ## Verify Nginx container endpoints, MIME types, gzip_static, and cache headers
	@echo "==> Testing /healthz..."
	@curl -fsS http://127.0.0.1:$(PORT)/healthz
	@echo "==> Testing / (Startpage with gzip)..."
	@curl -fsSI -H "Accept-Encoding: gzip" http://127.0.0.1:$(PORT)/ | grep -E "HTTP/|Content-Type|Content-Encoding|Cache-Control"
	@echo "==> Testing /cube -> /cube/ redirect..."
	@curl -fsSI http://127.0.0.1:$(PORT)/cube | grep -E "HTTP/|Location"
	@echo "==> Testing /cube/cube.wasm (WASM MIME type + gzip_static)..."
	@curl -fsSI -H "Accept-Encoding: gzip" http://127.0.0.1:$(PORT)/cube/cube.wasm | grep -E "HTTP/|Content-Type|Content-Encoding|Cache-Control"

deploy: ## Build and rsync dist/ to VPS (Usage: make deploy VPS_HOST=user@vps)
	VPS_HOST="$(VPS_HOST)" VPS_PATH="$(VPS_PATH)" VPS_PORT="$(VPS_PORT)" ./deploy/deploy.sh

clean: ## Remove build artifacts and caches
	rm -rf dist zig/.zig-cache zig/zig-out
