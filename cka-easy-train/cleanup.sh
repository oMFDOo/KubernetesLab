#!/usr/bin/env bash
# =====================================================================
#  CKA Easy Train - 전체 랩 일괄 정리
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for lab in 01-pod-imagepull 02-service-endpoints 03-configmap-mount \
           04-deployment-rollout 05-pvc-binding 06-rbac-basics \
           07-networkpolicy-dns; do
  echo ">> Lab ${lab} 정리"
  "${SCRIPT_DIR}/labs/${lab}/cleanup.sh" || true
done

echo ">> 공통 네임스페이스 삭제"
kubectl delete -f "${SCRIPT_DIR}/common/00-namespaces.yaml" --ignore-not-found

echo "✅ 전체 정리 완료"
