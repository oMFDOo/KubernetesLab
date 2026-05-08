#!/usr/bin/env bash
# =====================================================================
# Scenario 2 단독 정리 스크립트
#   - 네임스페이스 내 리소스
#   - 클러스터 스코프(PV / StorageClass)
#   - 노드 taint / label 복구
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> [Scenario 2] 매니페스트 리소스 삭제"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found

echo ">> [Scenario 2] PV / StorageClass 정리"
kubectl delete pv db-storage-pv --ignore-not-found
kubectl delete storageclass managed-ssd --ignore-not-found

echo ">> [Scenario 2] 모든 노드의 taint / label 복구"
for n in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  kubectl taint node "$n" workload=critical:NoSchedule- 2>/dev/null || true
  kubectl label node "$n" topology.cka.lab/zone- 2>/dev/null || true
done

echo "✅ Scenario 2 정리 완료"
