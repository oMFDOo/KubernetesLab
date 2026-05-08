#!/usr/bin/env bash
# =====================================================================
# Scenario 1 단독 배포 스크립트
#   --skip-namespace : 상위 setup.sh 에서 호출될 때 ns 중복 생성 방지
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

SKIP_NS=false
[[ "${1:-}" == "--skip-namespace" ]] && SKIP_NS=true

if ! $SKIP_NS; then
  kubectl apply -f "${ROOT_DIR}/common/00-namespaces.yaml"
fi

echo ">> [Scenario 1] manifest 적용 (의도적 결함 포함)"
kubectl apply -f "${SCRIPT_DIR}/manifest.yaml"

echo ">> [Scenario 1] 배포 상태"
kubectl -n prod-web get deploy,svc,ingress,netpol

cat <<'EOF'

=====================================================================
 ✅ Scenario 1 배포 완료 (prod-web)

   다음 파일을 열어 Task 를 수행하세요:
     scenarios/01-network-security/README.md

   검증:  ./verify.sh
   정리:  ./cleanup.sh
=====================================================================
EOF
