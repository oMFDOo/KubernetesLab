#!/usr/bin/env bash
# =====================================================================
#  CKA Troubleshooting Lab - 전체 시나리오 일괄 배포
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> [0/4] 클러스터 확인"
kubectl version --client=true >/dev/null
kubectl cluster-info >/dev/null

echo ">> [1/4] 공통 네임스페이스 생성"
kubectl apply -f "${SCRIPT_DIR}/common/00-namespaces.yaml"

echo ">> [2/4] Scenario 1 배포 (prod-web)"
"${SCRIPT_DIR}/scenarios/01-network-security/setup.sh" --skip-namespace

echo ">> [3/4] Scenario 2 배포 (data-platform)"
"${SCRIPT_DIR}/scenarios/02-storage-scheduling/setup.sh" --skip-namespace

echo ">> [4/4] Scenario 3 배포 (cicd-system)"
"${SCRIPT_DIR}/scenarios/03-rbac-workload/setup.sh" --skip-namespace

cat <<'EOF'

=====================================================================
 ✅ 모든 시나리오 배포 완료

   Scenario 1 → scenarios/01-network-security/README.md
   Scenario 2 → scenarios/02-storage-scheduling/README.md
   Scenario 3 → scenarios/03-rbac-workload/README.md

 정리할 때:  ./cleanup.sh
=====================================================================
EOF
