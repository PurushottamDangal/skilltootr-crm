#!/usr/bin/env bash
#
# Build the Mauri (Twenty fork) production image and push it to the
# DigitalOcean Container Registry (DOCR).
#
# Run this from a machine with enough RAM to build the frontend (>= 8 GB free).
# A small droplet will OOM during the frontend build — build locally or in CI.
#
# Prerequisites:
#   - doctl installed and authenticated: https://docs.digitalocean.com/reference/doctl/
#   - docker buildx (bundled with modern Docker)
#
# Usage:
#   REGISTRY=registry.digitalocean.com/<your-registry> ./build-and-push.sh
#   REGISTRY=... TAG=v1.0.0 ./build-and-push.sh
#
# Environment variables:
#   REGISTRY  (required) e.g. registry.digitalocean.com/my-registry
#   IMAGE_NAME (optional) defaults to "mauri"
#   TAG        (optional) defaults to the short git SHA, plus "latest"
#   PLATFORM   (optional) defaults to linux/amd64 (DO droplets are amd64)
#   TARGET     (optional) defaults to "twenty" (server + frontend)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOCKERFILE="packages/twenty-docker/twenty/Dockerfile"

REGISTRY="${REGISTRY:?Set REGISTRY, e.g. registry.digitalocean.com/my-registry}"
IMAGE_NAME="${IMAGE_NAME:-mauri}"
PLATFORM="${PLATFORM:-linux/amd64}"
TARGET="${TARGET:-twenty}"

GIT_SHA="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo manual)"
TAG="${TAG:-$GIT_SHA}"

IMAGE_TAGGED="${REGISTRY}/${IMAGE_NAME}:${TAG}"
IMAGE_LATEST="${REGISTRY}/${IMAGE_NAME}:latest"

echo "==> Repo root:   $REPO_ROOT"
echo "==> Dockerfile:  $DOCKERFILE"
echo "==> Target:      $TARGET"
echo "==> Platform:    $PLATFORM"
echo "==> Image:       $IMAGE_TAGGED"
echo "==> Also tagging: $IMAGE_LATEST"

echo "==> Authenticating Docker against DOCR..."
doctl registry login

# Pre-build the frontend natively on the host (arm64 on Mac is much faster than
# amd64 emulation inside Docker). The Dockerfile skips lingui + build when
# packages/twenty-front/build/ already exists.
if [ "${SKIP_FRONTEND_PREBUILD:-}" != "1" ]; then
  echo "==> Pre-building frontend on host (native, fast)..."
  cd "$REPO_ROOT"
  npx nx run twenty-front:lingui:extract
  npx nx run twenty-front:lingui:compile
  NODE_OPTIONS="--max-old-space-size=8192" npx nx build twenty-front
  echo "==> Frontend pre-build done."
else
  echo "==> Skipping frontend pre-build (SKIP_FRONTEND_PREBUILD=1)."
fi

echo "==> Building and pushing image..."
cd "$REPO_ROOT"
docker buildx build \
  --target "$TARGET" \
  --platform "$PLATFORM" \
  -f "$DOCKERFILE" \
  -t "$IMAGE_TAGGED" \
  -t "$IMAGE_LATEST" \
  --push \
  .

echo ""
echo "==> Done. Pushed:"
echo "      $IMAGE_TAGGED"
echo "      $IMAGE_LATEST"
echo ""
echo "On the droplet, set IMAGE in .env then deploy:"
echo "      IMAGE=$IMAGE_TAGGED"
echo "      docker compose -f docker-compose.prod.yml pull"
echo "      docker compose -f docker-compose.prod.yml up -d"
