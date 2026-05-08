#!/usr/bin/env bash
# =====================================================================
#  CKA Troubleshooting Lab - 전체 시나리오 일괄 정리
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> Scenario 1 정리"
"${SCRIPT_DIR}/scenarios/01-network-security/cleanup.sh" || true

echo ">> Scenario 2 정리 (PV / SC / 노드 taint·label 포함)"
"${SCRIPT_DIR}/scenarios/02-storage-scheduling/cleanup.sh" || true

echo ">> Scenario 3 정리"
"${SCRIPT_DIR}/scenarios/03-rbac-workload/cleanup.sh" || true

echo ">> 공통 네임스페이스 삭제"
kubectl delete -f "${SCRIPT_DIR}/common/00-namespaces.yaml" --ignore-not-found

echo "✅ 전체 정리 완료"
