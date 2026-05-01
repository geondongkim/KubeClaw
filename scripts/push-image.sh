#!/usr/bin/env bash
# =============================================================================
# push-image.sh — 커스텀 DB & 앱 이미지 빌드 → 레지스트리 푸시
#
# 사용법:
#   export REGISTRY=docker.io/yourname
#   export DB_TAG=16-latest
#   export APP_TAG=1.0.0
#   bash scripts/push-image.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

REGISTRY="${REGISTRY:?'REGISTRY 환경변수를 설정하세요 (예: docker.io/yourname)'}"
DB_TAG="${DB_TAG:-16-latest}"
APP_TAG="${APP_TAG:-1.0.0}"

DB_IMAGE="${REGISTRY}/custom-pg:${DB_TAG}"
APP_IMAGE="${REGISTRY}/kubeclaw-app:${APP_TAG}"

echo "──────────────────────────────────────"
echo "📦 커스텀 PostgreSQL 이미지 빌드"
echo "   이미지: ${DB_IMAGE}"
echo "──────────────────────────────────────"
docker build \
  --file "${ROOT_DIR}/docker/Dockerfile" \
  --tag "${DB_IMAGE}" \
  "${ROOT_DIR}/docker"

echo ""
echo "──────────────────────────────────────"
echo "📦 Flask 앱 이미지 빌드"
echo "   이미지: ${APP_IMAGE}"
echo "──────────────────────────────────────"
docker build \
  --file "${ROOT_DIR}/docker/Dockerfile.app" \
  --tag "${APP_IMAGE}" \
  "${ROOT_DIR}"

echo ""
echo "──────────────────────────────────────"
echo "🚀 레지스트리 푸시"
echo "──────────────────────────────────────"
docker push "${DB_IMAGE}"
docker push "${APP_IMAGE}"

echo ""
echo "✅ 완료!"
echo "   DB  이미지: ${DB_IMAGE}"
echo "   App 이미지: ${APP_IMAGE}"
echo ""
echo "values.yaml 의 이미지 태그를 업데이트하세요:"
echo "  db.image:  ${REGISTRY}/custom-pg"
echo "  db.tag:    ${DB_TAG}"
echo "  app.image: ${REGISTRY}/kubeclaw-app"
echo "  app.tag:   ${APP_TAG}"
