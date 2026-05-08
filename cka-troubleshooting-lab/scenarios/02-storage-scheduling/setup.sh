#!/usr/bin/env bash
# =====================================================================
# Scenario 2 단독 배포 스크립트
#   --skip-namespace : 상위 setup.sh 에서 호출 시 ns 중복 방지
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

SKIP_NS=false
[[ "${1:-}" == "--skip-namespace" ]] && SKIP_NS=true

if ! $SKIP_NS; then
  kubectl apply -f "${ROOT_DIR}/common/00-namespaces.yaml"
fi

echo ">> [Scenario 2] manifest 적용 (StorageClass / PV / PVC / Deployment)"
kubectl apply -f "${SCRIPT_DIR}/manifest.yaml"

# ---------------------------------------------------------------------
# 결함 (d) 재현: 워커 노드에 taint + label 적용
# 워커가 없으면 control-plane 단일 노드 환경(kind/minikube)으로 가정
# ---------------------------------------------------------------------
echo ">> [Scenario 2] 노드 taint/label 적용"
TARGET_NODE="$(kubectl get nodes \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.labels.node-role\.kubernetes\.io/control-plane}{"\n"}{end}' \
  | awk -F'\t' '$2=="" {print $1; exit}')"
if [[ -z "${TARGET_NODE}" ]]; then
  TARGET_NODE="$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')"
fi
echo "   - 대상 노드: ${TARGET_NODE}"
kubectl taint node "${TARGET_NODE}" workload=critical:NoSchedule --overwrite
kubectl label  node "${TARGET_NODE}" topology.cka.lab/zone=zone-a --overwrite

echo ">> [Scenario 2] 배포 상태"
kubectl -n data-platform get pvc,pods -o wide
kubectl get pv db-storage-pv

cat <<EOF

=====================================================================
 ✅ Scenario 2 배포 완료 (data-platform)

   대상 노드: ${TARGET_NODE}
     - taint  : workload=critical:NoSchedule
     - label  : topology.cka.lab/zone=zone-a

   다음 파일을 열어 Task 를 수행하세요:
     scenarios/02-storage-scheduling/README.md

   검증:  ./verify.sh
   정리:  ./cleanup.sh
=====================================================================
EOF
