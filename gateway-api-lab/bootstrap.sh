#!/usr/bin/env bash
# bootstrap.sh - NovaTech Gateway API Lab 클러스터 부트스트랩
# 한 번만 실행하면 된다. 이미 실행된 상태에서 다시 실행해도 idempotent 하다.
set -euo pipefail

CLUSTER_NAME="novatech"
GATEWAY_API_VERSION="v1.5.0"
NGF_VERSION="v2.5.1"
INGRESS_NGINX_VERSION="v1.13.3"

cd "$(dirname "$0")"

log() { echo -e "\033[1;36m[bootstrap]\033[0m $*"; }
warn() { echo -e "\033[1;33m[bootstrap]\033[0m $*"; }

# ---------------------------------------------------------------
# 1. kind 클러스터 생성
# ---------------------------------------------------------------
if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
  log "kind 클러스터 '${CLUSTER_NAME}' 이미 존재. 건너뜀."
else
  log "kind 클러스터 '${CLUSTER_NAME}' 생성 중..."
  kind create cluster --name "${CLUSTER_NAME}" --config kind-config.yaml
fi

kubectl cluster-info --context "kind-${CLUSTER_NAME}" >/dev/null

# ---------------------------------------------------------------
# 2. Gateway API CRD (Experimental Channel) 설치
#    Experimental에 TLSRoute가 포함된다.
# ---------------------------------------------------------------
log "Gateway API ${GATEWAY_API_VERSION} Experimental CRD 설치..."
# CRD가 매우 커서 client-side apply는 262KB annotation 제한에 걸린다.
# server-side apply를 써야 한다.
kubectl apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/experimental-install.yaml"

log "TLSRoute CRD 확인..."
kubectl get crd tlsroutes.gateway.networking.k8s.io >/dev/null || {
  echo "TLSRoute CRD를 찾을 수 없다. Experimental 채널 설치가 실패했다."
  exit 1
}

# ---------------------------------------------------------------
# 3. NGINX Gateway Fabric 설치
# ---------------------------------------------------------------
log "NGINX Gateway Fabric ${NGF_VERSION} CRD 설치..."
kubectl apply --server-side -f "https://raw.githubusercontent.com/nginx/nginx-gateway-fabric/${NGF_VERSION}/deploy/crds.yaml"

log "NGINX Gateway Fabric 데몬 매니페스트 설치..."
# 기본 매니페스트는 LoadBalancer 서비스로 deploy 한다. 이후에 NodePort로 패치한다.
kubectl apply -f "https://raw.githubusercontent.com/nginx/nginx-gateway-fabric/${NGF_VERSION}/deploy/default/deploy.yaml"

log "NGF 컨트롤러가 Ready 상태가 될 때까지 대기..."
# 라벨 'app.kubernetes.io/name=nginx-gateway' 로 컨트롤러만 찾는다.
# items[0]을 쓰면 NGF가 Gateway마다 만드는 데이터플레인 Deployment와 섞일 수 있다.
NGF_DEPLOY=$(kubectl -n nginx-gateway get deploy \
  -l "app.kubernetes.io/name=nginx-gateway" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "nginx-gateway")
log "감지된 NGF 컨트롤러 deployment: ${NGF_DEPLOY}"
kubectl -n nginx-gateway rollout status "deploy/${NGF_DEPLOY}" --timeout=180s

# NGF가 만든 Gateway용 Service는 Gateway 리소스가 생기면 자동으로 따라 만들어진다.
# Phase 1~3에서 Gateway를 배포할 때, NodePort 패치 스크립트를 같이 돌릴 거다.

# ---------------------------------------------------------------
# 4. Ingress NGINX Controller 설치 (Phase 0 비교용)
# ---------------------------------------------------------------
log "Ingress NGINX Controller ${INGRESS_NGINX_VERSION} 설치..."
kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-${INGRESS_NGINX_VERSION}/deploy/static/provider/kind/deploy.yaml"

# kind의 ingress-nginx provider는 hostPort 80/443으로 deploy 한다. 우리는 8080을 쓰고 싶으니
# Service를 NodePort 30080으로 패치하고 Deployment의 hostPort 매핑을 제거한다.
log "Ingress NGINX Service를 NodePort(30080)로 패치..."
# HTTPS는 30444를 쓴다. 30443은 Phase 3 imagegen-gateway(TLS Passthrough)가 독점 사용.
# 이 랩에서 Ingress NGINX의 HTTPS는 사용하지 않으므로 번호만 피해주면 된다.
kubectl -n ingress-nginx patch svc ingress-nginx-controller \
  --type='merge' \
  -p '{"spec":{"type":"NodePort","ports":[{"name":"http","port":80,"targetPort":"http","nodePort":30080,"protocol":"TCP"},{"name":"https","port":443,"targetPort":"https","nodePort":30444,"protocol":"TCP"}]}}' || warn "Service 패치 실패 (이미 패치됐을 수 있음)"

# Ingress NGINX의 hostPort 80/443 매핑은 kind의 controlPlane 노드 포트와 충돌하므로 제거.
# (우리는 30080->8080 NodePort 매핑만 쓴다.)
log "Ingress NGINX hostPort 매핑 제거..."
kubectl -n ingress-nginx patch deploy ingress-nginx-controller --type=json -p='[
  {"op": "remove", "path": "/spec/template/spec/containers/0/ports/0/hostPort"},
  {"op": "remove", "path": "/spec/template/spec/containers/0/ports/1/hostPort"}
]' 2>/dev/null || warn "hostPort 패치 실패 (이미 제거됐을 수 있음 — 무시 가능)"

log "Ingress NGINX Ready 대기..."
kubectl -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=180s

# ---------------------------------------------------------------
# 5. /etc/hosts 안내
# ---------------------------------------------------------------
cat <<EOF

============================================================
✅ 부트스트랩 완료.

다음 4개 호스트를 /etc/hosts 또는 curl --resolve 옵션으로 등록하라.
(이 랩의 모든 curl 예제는 --resolve를 쓰므로 /etc/hosts 수정은 선택사항이다.)

  127.0.0.1  shop.novatech.local
  127.0.0.1  api.novatech.local
  127.0.0.1  frontend.novatech.local
  127.0.0.1  imagegen.novatech.local

각 단계는 다음 호스트 포트를 통해 접근한다.

  Phase 0 (Ingress)        : http://localhost:8080
  Phase 1~2 (Gateway HTTP) : http://localhost:8081
  Phase 3 (TLS Passthrough): https://localhost:8443

이제 00-ingress-baseline/README.md 부터 읽어라.
============================================================
EOF
