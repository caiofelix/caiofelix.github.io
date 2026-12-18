# =============================================================================
# Stage 1: Build & Pre-compress Static Assets with Vite
# =============================================================================
FROM node:24-alpine AS builder

WORKDIR /app

# Install dependencies first (cached layer unless package*.json changes)
COPY package.json package-lock.json ./
RUN npm ci

# Copy application source and pre-compiled WASM binary (public/cube/cube.wasm)
COPY index.html vite.config.js ./
COPY src ./src
COPY cube ./cube
COPY public ./public

# Build minified MPA bundle + .gz and .br sidecar files into /app/dist
RUN npx vite build

# =============================================================================
# Stage 2: Production Nginx Server (Lightweight Alpine)
# =============================================================================
FROM nginx:1.27-alpine-slim

# Replace default Nginx vhost config with our optimized container config
COPY deploy/nginx.container.conf /etc/nginx/conf.d/default.conf

# Copy built & pre-compressed static site from builder stage
COPY --from=builder /app/dist /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:80/healthz || exit 1
