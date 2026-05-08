#!/usr/bin/env bash
# cleanup.sh - Phase 3 리소스만 정리한다.
#
# 정리 대상:
#   - TLSRoute (mlops/imagegen-route)
#   - Gateway (nginx-gateway/imagegen-gateway)  ← NGF 데이터플레인 Pod/SVC도 연쇄 삭제
#   - Deployment (mlops/imagegen)
#   - Service (mlops/imagegen)
#   - ConfigMap (mlops/imagegen-nginx-conf)
#   - Secret (mlops/imagegen-tls, mlops/imagegen-ca)  ← 선택적
#
# 정리하지 않는 것:
#   - mlops 네임스페이스 자체  (다른 Phase에서도 쓸 수 있음)
#   - NGF 컨트롤러 / Gateway API CRD  (부트스트랩 레벨 리소스)
#   - --gateway-api-experimental-features 플래그  (한 번 켜면 남겨둔다)
set -euo pipefail

log()  { echo -e "\033[1;36m[cleanup]\033[0m $*"; }
warn() { echo -e "\033[1;33m[cleanup]\033[0m $*"; }

REMOVE_CERTS="${REMOVE_CERTS:-no}"  # 인증서/Secret까지 지우려면: REMOVE_CERTS=yes bash cleanup.sh

# ---------------------------------------------------------------
# 1. TLSRoute
# ---------------------------------------------------------------
log "TLSRoute 삭제..."
kubectl delete tlsroute -n mlops imagegen-route 2>/dev/null || warn "imagegen-route 없음 (건너뜀)"

# ---------------------------------------------------------------
# 2. Gateway (→ 데이터플레인 Pod / Service 연쇄 삭제)
# ---------------------------------------------------------------
log "Gateway 삭제 (데이터플레인 연쇄 정리)..."
kubectl delete gateway -n nginx-gateway imagegen-gateway 2>/dev/null || warn "imagegen-gateway 없음 (건너뜀)"

# 데이터플레인 SVC가 남아 있으면 추가 정리
STALE_SVC=$(kubectl -n nginx-gateway get svc \
  -l "gateway.networking.k8s.io/gateway-name=imagegen-gateway" \
  -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true)
if [ -n "${STALE_SVC}" ]; then
  warn "잔여 데이터플레인 Service 발견, 수동 삭제: ${STALE_SVC}"
  kubectl -n nginx-gateway delete svc ${STALE_SVC} 2>/dev/null || true
fi

# ---------------------------------------------------------------
# 3. imagegen 앱 (Deployment / Service / ConfigMap)
# ---------------------------------------------------------------
log "imagegen Deployment 삭제..."
kubectl delete deployment -n mlops imagegen 2>/dev/null || warn "imagegen deployment 없음 (건너뜀)"

log "imagegen Service 삭제..."
kubectl delete service -n mlops imagegen 2>/dev/null || warn "imagegen service 없음 (건너뜀)"

log "imagegen ConfigMap 삭제..."
kubectl delete configmap -n mlops imagegen-nginx-conf 2>/dev/null || warn "imagegen-nginx-conf 없음 (건너뜀)"

# ---------------------------------------------------------------
# 4. 인증서 Secret (선택적)
# ---------------------------------------------------------------
if [ "${REMOVE_CERTS}" = "yes" ]; then
  log "인증서 Secret 삭제 (REMOVE_CERTS=yes)..."
  kubectl delete secret -n mlops imagegen-tls 2>/dev/null || warn "imagegen-tls 없음"
  kubectl delete secret -n mlops imagegen-ca  2>/dev/null || warn "imagegen-ca 없음"
else
  warn "인증서 Secret은 보존됨. 삭제하려면: REMOVE_CERTS=yes bash cleanup.sh"
fi

log ""
log "✅ Phase 3 정리 완료."
log "   다시 배포하려면: bash setup-certs.sh && bash setup.sh"
