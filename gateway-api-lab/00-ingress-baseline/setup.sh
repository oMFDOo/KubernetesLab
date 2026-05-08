#!/usr/bin/env bash
# setup.sh - Phase 0 (Ingress Baseline) 배포 + 검증 가이드 출력
set -euo pipefail
cd "$(dirname "$0")"

log() { echo -e "\033[1;36m[phase0]\033[0m $*"; }

log "Step 1/3: 백엔드 애플리케이션 배포..."
kubectl apply -f 01-legacy-app.yaml
kubectl -n legacy rollout status deploy/shop-api --timeout=90s

log "Step 2/3: 의도적 오타가 들어간 Ingress 배포..."
kubectl apply -f 02-legacy-ingress.yaml

log "Step 3/3: Ingress가 ADDRESS를 받을 때까지 잠깐 대기..."
for i in {1..30}; do
  ADDR=$(kubectl get ingress -n legacy shop-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
  [ -n "${ADDR}" ] && break
  sleep 2
done

cat <<'EOF'

============================================================
✅ Phase 0 배포 완료. 이제 직접 검증하라.

# 1) apply가 통과한 것을 확인
kubectl get ingress -n legacy shop-ingress

# 2) curl로 silent failure 재현 (CORS 헤더가 빠져있어야 정상 — 즉 버그가 재현된 것)
curl -v -X OPTIONS \
  -H "Origin: https://frontend.novatech.local" \
  -H "Access-Control-Request-Method: GET" \
  --resolve shop.novatech.local:8080:127.0.0.1 \
  http://shop.novatech.local:8080/api/products 2>&1 | grep -i "access-control" || \
  echo "❗ Access-Control-* 헤더가 없다 — silent failure 재현 성공"

# 3) describe로 어노테이션 오타 직접 확인
kubectl describe ingress -n legacy shop-ingress

# 4) 수정 후 재테스트
kubectl annotate ingress -n legacy shop-ingress \
  nginx.ingress.kubernetes.io/cors-allow-originnn-  \
  nginx.ingress.kubernetes.io/cors-allow-origin="https://frontend.novatech.local" \
  --overwrite

curl -v -X OPTIONS \
  -H "Origin: https://frontend.novatech.local" \
  -H "Access-Control-Request-Method: GET" \
  --resolve shop.novatech.local:8080:127.0.0.1 \
  http://shop.novatech.local:8080/api/products 2>&1 | grep -i "access-control"
============================================================
EOF
