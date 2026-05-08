#!/usr/bin/env bash
# =====================================================================
# Scenario 3 단독 정리 스크립트
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> [Scenario 3] 리소스 삭제"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found

echo "✅ Scenario 3 정리 완료"
