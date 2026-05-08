#!/usr/bin/env bash
# =====================================================================
# Scenario 1 단독 정리 스크립트
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> [Scenario 1] 리소스 삭제"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found
# 학습자가 추가한 정답 매니페스트도 정리
kubectl -n prod-web delete networkpolicy allow-frontend-to-backend allow-backend-from-frontend --ignore-not-found

echo "✅ Scenario 1 정리 완료"
