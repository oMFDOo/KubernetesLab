#!/usr/bin/env bash
# setup.sh - Phase 3 (TLS Passthrough) 배포.
# 사전 조건: bash setup-certs.sh를 먼저 실행했을 것.
#
# 버그 방지 메모:
#   NGF experimental flag 추가에 'replace-all-args' 방식을 쓰면 안 된다.
#   매번 새 ReplicaSet이 생성되고 rollout이 중단된다.
#   이 스크립트는 flag가 없을 때만 'add' op으로 1회 추가한다. (idempotent)
set -euo pipefail
cd "$(dirname "$0")"

log()  { echo -e "\033[1;36m[phase3]\033[0m $*"; }
warn() { echo -e "\033[1;33m[phase3]\033[0m $*"; }
err()  { echo -e "\033[1;31m[phase3]\033[0m $*" >&2; }

# ---------------------------------------------------------------
# 0. cert / Secret 존재 확인
# ---------------------------------------------------------------
if ! kubectl -n mlops get secret imagegen-tls >/dev/null 2>&1; then
  err "Secret 'imagegen-tls' 없음. 먼저 'bash setup-certs.sh'를 실행하라."
  exit 1
fi
log "Secret imagegen-tls 확인 OK."

# ---------------------------------------------------------------
# 1. NGF 컨트롤러 Deployment 찾기
# ---------------------------------------------------------------
NGF_DEPLOY=$(kubectl -n nginx-gateway get deploy \
  -l "app.kubernetes.io/name=nginx-gateway" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)

if [ -z "${NGF_DEPLOY}" ]; then
  if kubectl -n nginx-gateway get deploy nginx-gateway >/dev/null 2>&1; then
    NGF_DEPLOY="nginx-gateway"
  else
    err "NGF 컨트롤러 Deployment를 찾을 수 없다."
    err "  kubectl -n nginx-gateway get deploy 로 직접 확인하라."
    exit 1
  fi
fi
log "NGF 컨트롤러 deployment: ${NGF_DEPLOY}"

# ---------------------------------------------------------------
# 2. --gateway-api-experimental-features 플래그 추가 (없을 때만)
# ---------------------------------------------------------------
CURRENT_ARGS=$(kubectl -n nginx-gateway get deploy "${NGF_DEPLOY}" \
  -o jsonpath='{.spec.template.spec.containers[0].args}' 2>/dev/null || true)

if echo "${CURRENT_ARGS}" | grep -q "gateway-api-experimental-features"; then
  log "experimental-features 플래그 이미 존재. 건너뜀 (ReplicaSet 변경 없음)."
else
  log "experimental-features 플래그 추가 중..."
  kubectl -n nginx-gateway patch deploy "${NGF_DEPLOY}" --type=json -p='[
    {"op": "add", "path": "/spec/template/spec/containers/0/args/-", "value": "--gateway-api-experimental-features"}
  ]'
  log "NGF rollout 대기 (최대 120s)..."
  if ! kubectl -n nginx-gateway rollout status "deploy/${NGF_DEPLOY}" --timeout=120s; then
    warn "rollout 실패 또는 타임아웃. reset-ngf.sh로 복구 시도..."
    bash "$(dirname "$0")/reset-ngf.sh" "${NGF_DEPLOY}"
  fi
fi

# 최종 NGF 상태 확인
if ! kubectl -n nginx-gateway rollout status "deploy/${NGF_DEPLOY}" --timeout=30s 2>/dev/null; then
  err "NGF가 Ready 상태가 아니다. 'bash reset-ngf.sh'를 직접 실행하라."
  exit 1
fi
log "NGF 컨트롤러 Ready 확인."

# ---------------------------------------------------------------
# 3. Gateway + Pod + Service 배포
# ---------------------------------------------------------------
log "Step 3/5: Pod / Service / Gateway 배포..."
kubectl apply -f 01-secure-gateway.yaml
kubectl -n mlops rollout status deploy/imagegen --timeout=90s
log "imagegen Deployment Ready."

# ---------------------------------------------------------------
# 4. NGF 데이터플레인 Service → NodePort 30443 패치
# ---------------------------------------------------------------
log "Step 4/5: 데이터플레인 Service NodePort(30443) 패치..."
SVC=""
for i in {1..20}; do
  SVC=$(kubectl -n nginx-gateway get svc \
    -l "gateway.networking.k8s.io/gateway-name=imagegen-gateway" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
  [ -n "${SVC}" ] && break
  log "  데이터플레인 Service 대기 중... (${i}/20)"
  sleep 3
done

if [ -z "${SVC}" ]; then
  warn "Gateway 데이터플레인 Service를 찾지 못했다. 수동 패치가 필요하다:"
  warn "  kubectl -n nginx-gateway get svc"
  warn "  kubectl -n nginx-gateway patch svc <NAME> --type=merge -p '{\"spec\":{\"type\":\"NodePort\",\"ports\":[{\"name\":\"tls\",\"port\":443,\"targetPort\":443,\"nodePort\":30443,\"protocol\":\"TCP\"}]}}'"
else
  log "패치할 Service: ${SVC}"
  kubectl -n nginx-gateway patch svc "${SVC}" --type='merge' -p '{
    "spec": {
      "type": "NodePort",
      "ports": [
        {"name":"tls","port":443,"targetPort":443,"nodePort":30443,"protocol":"TCP"}
      ]
    }
  }'
  log "NodePort 30443 패치 완료."
fi

# ---------------------------------------------------------------
# 5. TLSRoute 배포
# ---------------------------------------------------------------
log "Step 5/5: TLSRoute 배포..."
kubectl apply -f 02-imagegen-tlsroute.yaml

log "TLSRoute Accepted 대기 (최대 60s)..."
for i in {1..30}; do
  STATUS=$(kubectl get tlsroute -n mlops imagegen-route \
    -o jsonpath='{.status.parents[0].conditions[?(@.type=="Accepted")].status}' \
    2>/dev/null || true)
  if [ "${STATUS}" = "True" ]; then
    log "✅ TLSRoute Accepted=True 확인."
    break
  fi
  sleep 2
done

if [ "${STATUS:-}" != "True" ]; then
  warn "TLSRoute Accepted=True 미확인. 다음 명령으로 직접 진단하라:"
  warn "  kubectl describe tlsroute -n mlops imagegen-route"
fi

cat <<'EOF'

============================================================
✅ Phase 3 배포 완료. 아래 명령으로 직접 검증하라.

# 1) Gateway / TLSRoute Status
kubectl describe gateway -n nginx-gateway imagegen-gateway
kubectl describe tlsroute -n mlops imagegen-route

# 2) 핵심 검증: 백엔드 Pod의 인증서가 클라이언트에게 그대로 도달하는지
curl -vk --resolve imagegen.novatech.local:8443:127.0.0.1 \
  https://imagegen.novatech.local:8443/ 2>&1 \
  | grep -E "(subject:|issuer:|Hello from)"

#   → issuer가 'CN=NovaTech-Lab-CA'이면 Passthrough 성공.
#   → 응답 본문 'Hello from ImageGen TLS Pod!'가 보이면 백엔드 도달.

# 3) openssl cross-check
echo | openssl s_client -connect 127.0.0.1:8443 \
  -servername imagegen.novatech.local 2>/dev/null \
  | openssl x509 -noout -subject -issuer

# 4) 다른 SNI negative test (TLSRoute에 매칭 안 됨)
curl -vk --resolve other.novatech.local:8443:127.0.0.1 \
  https://other.novatech.local:8443/ 2>&1 | tail -10
============================================================
EOF
