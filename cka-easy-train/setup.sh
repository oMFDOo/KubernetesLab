#!/usr/bin/env bash
# =====================================================================
#  CKA Easy Train - 전체 랩 일괄 배포
# =====================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">> 클러스터 확인"
kubectl version --client=true >/dev/null
kubectl cluster-info >/dev/null

echo ">> 공통 네임스페이스 생성"
kubectl apply -f "${SCRIPT_DIR}/common/00-namespaces.yaml"

for lab in 01-pod-imagepull 02-service-endpoints 03-configmap-mount \
           04-deployment-rollout 05-pvc-binding 06-rbac-basics \
           07-networkpolicy-dns; do
  echo ">> Lab ${lab} 배포"
  "${SCRIPT_DIR}/labs/${lab}/setup.sh" --skip-namespace
done

cat <<'EOF'

=====================================================================
 ✅ 모든 랩 배포 완료. 권장 순서대로 시작하세요.

   labs/01-pod-imagepull/README.md   ← 여기부터
   labs/02-service-endpoints/README.md
   labs/03-configmap-mount/README.md
   labs/04-deployment-rollout/README.md
   labs/05-pvc-binding/README.md
   labs/06-rbac-basics/README.md
   labs/07-networkpolicy-dns/README.md   ← 캡스톤
=====================================================================
EOF
