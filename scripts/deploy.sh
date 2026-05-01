#!/usr/bin/env bash
# =============================================================================
# deploy.sh — KubeClaw Helm 배포 자동화
#
# 사용법:
#   bash scripts/deploy.sh [--dry-run]
#
# 환경변수:
#   DB_PASSWORD   — DB 비밀번호 (필수, 평문 커밋 금지)
#   REGISTRY      — 이미지 레지스트리 (기본: values.yaml 참조)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
CHART_DIR="${ROOT_DIR}/helm/kubeclaw"
RELEASE_NAME="kubeclaw"
NAMESPACE="kubeclaw"

DRY_RUN=""
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN="--dry-run"
  echo "🔍 드라이런 모드로 실행합니다."
fi

# DB 비밀번호 필수 확인
if [[ -z "${DB_PASSWORD:-}" ]]; then
  echo "❌ DB_PASSWORD 환경변수가 설정되지 않았습니다."
  echo "   export DB_PASSWORD=your_secure_password"
  exit 1
fi

echo "──────────────────────────────────────"
echo "🌐 네임스페이스 및 스토리지 설정"
echo "──────────────────────────────────────"
kubectl apply -f "${ROOT_DIR}/k8s/namespace.yaml"
kubectl apply -f "${ROOT_DIR}/k8s/storage-class.yaml"

echo ""
echo "──────────────────────────────────────"
echo "🚀 Helm 배포: ${RELEASE_NAME}"
echo "   네임스페이스: ${NAMESPACE}"
echo "──────────────────────────────────────"
helm upgrade --install "${RELEASE_NAME}" "${CHART_DIR}" \
  --namespace "${NAMESPACE}" \
  --values "${CHART_DIR}/values.yaml" \
  --set db.password="${DB_PASSWORD}" \
  --atomic \
  --timeout 5m \
  ${DRY_RUN}

echo ""
echo "✅ 배포 완료! Pod 상태 확인:"
kubectl get pods -n "${NAMESPACE}"
echo ""
echo "PVC 상태 확인:"
kubectl get pvc -n "${NAMESPACE}"
