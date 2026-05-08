#!/usr/bin/env bash
# =====================================================================
# Scenario 3 단독 배포 스크립트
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

echo ">> [Scenario 3] manifest 적용 (의도적 결함 포함)"
kubectl apply -f "${SCRIPT_DIR}/manifest.yaml"

echo ">> [Scenario 3] 배포 상태"
kubectl -n cicd-system get sa,role,rolebinding,deploy,configmap

cat <<'EOF'

=====================================================================
 ✅ Scenario 3 배포 완료 (cicd-system)

   다음 파일을 열어 Task 를 수행하세요:
     scenarios/03-rbac-workload/README.md

   검증:  ./verify.sh
   정리:  ./cleanup.sh
=====================================================================
EOF
