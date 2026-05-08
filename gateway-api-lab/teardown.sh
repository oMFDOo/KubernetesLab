#!/usr/bin/env bash
# teardown.sh - 랩에서 만든 리소스를 모두 제거.
# 클러스터 자체를 삭제하려면 `kind delete cluster --name novatech`을 쓰는 게 빠르다.
set -uo pipefail

log() { echo -e "\033[1;36m[teardown]\033[0m $*"; }

cd "$(dirname "$0")"

log "Phase 3 리소스 정리..."
kubectl delete -f 03-mlops-secure-serving/02-imagegen-tlsroute.yaml --ignore-not-found
kubectl delete -f 03-mlops-secure-serving/01-secure-gateway.yaml --ignore-not-found
kubectl delete ns mlops --ignore-not-found

log "Phase 2 리소스 정리..."
kubectl delete -f 02-multi-tenancy-conflict/02-backend-team-conflict.yaml --ignore-not-found
kubectl delete -f 02-multi-tenancy-conflict/01-frontend-team.yaml --ignore-not-found
kubectl delete ns frontend-team backend-team --ignore-not-found

log "Phase 1 리소스 정리..."
kubectl delete -f 01-gateway-migration/02-httproute-main.yaml --ignore-not-found
kubectl delete -f 01-gateway-migration/01-gateway-infra.yaml --ignore-not-found
kubectl delete ns shop --ignore-not-found

log "Phase 0 리소스 정리..."
kubectl delete -f 00-ingress-baseline/02-legacy-ingress.yaml --ignore-not-found
kubectl delete -f 00-ingress-baseline/01-legacy-app.yaml --ignore-not-found
kubectl delete ns legacy --ignore-not-found

cat <<EOF

============================================================
✅ 애플리케이션 리소스 정리 완료.

클러스터, NGINX Gateway Fabric, Ingress NGINX 컨트롤러는 그대로 두었다.
완전히 날리고 싶으면:

  kind delete cluster --name novatech

============================================================
EOF
