#!/usr/bin/env bash
# setup.sh - Phase 1 (Gateway API Migration) 배포 + 검증 안내
set -euo pipefail
cd "$(dirname "$0")"

log() { echo -e "\033[1;36m[phase1]\033[0m $*"; }
warn() { echo -e "\033[1;33m[phase1]\033[0m $*"; }

log "Step 1/4: Gateway 인프라(Gateway + 백엔드) 배포..."
kubectl apply -f 01-gateway-infra.yaml
kubectl -n shop rollout status deploy/shop-api --timeout=90s

log "Step 2/4: NGF가 만든 데이터플레인 Service를 NodePort(30081)로 패치..."
# NGF 2.x는 Gateway 리소스마다 데이터플레인 Service를 자동 생성한다.
# 이름 규칙: <gateway-name>-nginx (NGF 2.x 기준). 환경에 따라 약간 다를 수 있어 양쪽 다 시도.
for i in {1..20}; do
  SVC=$(kubectl -n nginx-gateway get svc -l "gateway.networking.k8s.io/gateway-name=novatech-gateway" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
  [ -n "${SVC}" ] && break
  sleep 2
done

if [ -z "${SVC:-}" ]; then
  warn "Gateway용 데이터플레인 서비스를 찾지 못했다. NGF 버전이 다를 수 있다. 수동 확인:"
  warn "  kubectl -n nginx-gateway get svc"
  warn "찾은 서비스를 NodePort 30081 (HTTP)로 직접 패치하라."
else
  log "패치할 Service: ${SVC}"
  kubectl -n nginx-gateway patch svc "${SVC}" --type='merge' -p '{
    "spec": {
      "type": "NodePort",
      "ports": [
        {"name":"http","port":80,"targetPort":80,"nodePort":30081,"protocol":"TCP"}
      ]
    }
  }'
fi

log "Step 3/4: HTTPRoute 배포..."
kubectl apply -f 02-httproute-main.yaml

log "Step 4/4: HTTPRoute가 Accepted=True가 될 때까지 대기..."
for i in {1..30}; do
  STATUS=$(kubectl get httproute -n shop shop-api-route -o jsonpath='{.status.parents[0].conditions[?(@.type=="Accepted")].status}' 2>/dev/null || true)
  [ "${STATUS}" = "True" ] && { log "✅ HTTPRoute Accepted=True 확인."; break; }
  sleep 2
done

cat <<'EOF'

============================================================
✅ Phase 1 배포 완료. 다음을 직접 실행해서 학습하라.

# 1) Gateway Status 검증
kubectl describe gateway -n nginx-gateway novatech-gateway

# 2) HTTPRoute Status 검증
kubectl describe httproute -n shop shop-api-route

# 3) curl로 CORS 헤더 정상 동작 확인 (Phase 0의 silent failure가 사라졌는지)
curl -v -H "Origin: https://frontend.novatech.local" \
  --resolve shop.novatech.local:8081:127.0.0.1 \
  http://shop.novatech.local:8081/api/products 2>&1 | grep -iE "(access-control|HTTP/)"

# 4) 일부러 backend 이름을 깨뜨려서 ResolvedRefs=False 확인
kubectl patch httproute -n shop shop-api-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/backendRefs/0/name", "value": "shop-api-typo"}
]'
sleep 2
kubectl describe httproute -n shop shop-api-route | grep -A2 "ResolvedRefs"

# 원복
kubectl patch httproute -n shop shop-api-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/backendRefs/0/name", "value": "shop-api"}
]'
============================================================
EOF
