#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# VPS Deployment Script (Build + Rsync to Nginx web root)
# =============================================================================
# Usage:
#   VPS_HOST=user@your-vps-ip ./deploy/deploy.sh
#   or via Makefile:
#   make deploy VPS_HOST=user@your-vps-ip
# =============================================================================

VPS_HOST="${VPS_HOST:-}"
VPS_PATH="${VPS_PATH:-/var/www/cfelix}"
VPS_PORT="${VPS_PORT:-22}"

if [[ -z "$VPS_HOST" ]]; then
  echo "Error: VPS_HOST is not set."
  echo "Usage: make deploy VPS_HOST=user@your-vps-ip [VPS_PATH=/var/www/cfelix] [VPS_PORT=22]"
  exit 1
fi

echo "==> [1/2] Building optimized WASM + Vite bundle into dist/..."
npm run build

echo "==> [2/2] Syncing dist/ to ${VPS_HOST}:${VPS_PATH}..."
rsync -avz --delete \
  -e "ssh -p ${VPS_PORT}" \
  dist/ "${VPS_HOST}:${VPS_PATH}/"

echo "==> Deployment complete! Files synced to ${VPS_HOST}:${VPS_PATH}"
