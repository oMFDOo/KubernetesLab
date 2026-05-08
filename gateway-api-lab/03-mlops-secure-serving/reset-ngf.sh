#!/usr/bin/env bash
# reset-ngf.sh - NGF 컨트롤러 클린 재시작 (비상용 복구 스크립트)
#
# 언제 쓰나:
#   - setup.sh rollout이 타임아웃으로 실패했을 때
#   - "1 old replicas are pending termination" 상태로 stuck됐을 때
#   - NGF 컨트롤러가 CrashLoopBackOff 또는 unknown 상태일 때
#
# 동작:
#   1. Deployment를 scale=0으로 완전히 내린다 (모든 Pod 제거).
#   2. scale=1로 올린다 (새 RS의 새 Pod만 남는다).
#   3. rollout status 대기.
#
# 주의: 이 스크립트는 NGF 컨트롤러 Pod를 재시작한다.
#       진행 중인 트래픽이 있다면 일시적으로 중단될 수 있다.
set -euo pipefail

log()  { echo -e "\033[1;36m[reset-ngf]\033[0m $*"; }
warn() { echo -e "\033[1;33m[reset-ngf]\033[0m $*"; }
err()  { echo -e "\033[1;31m[reset-ngf]\033[0m $*" >&2; }

# 인자로 deployment 이름을 받을 수 있다. 없으면 자동 탐지.
NGF_DEPLOY="${1:-}"

if [ -z "${NGF_DEPLOY}" ]; then
  NGF_DEPLOY=$(kubectl -n nginx-gateway get deploy \
    -l "app.kubernetes.io/name=nginx-gateway" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
fi

if [ -z "${NGF_DEPLOY}" ]; then
  if kubectl -n nginx-gateway get deploy nginx-gateway >/dev/null 2>&1; then
    NGF_DEPLOY="nginx-gateway"
  else
    err "NGF 컨트롤러 Deployment를 찾을 수 없다."
    err "  kubectl -n nginx-gateway get deploy 로 직접 확인하라."
    exit 1
  fi
fi

log "대상 Deployment: nginx-gateway/${NGF_DEPLOY}"

# 현재 ReplicaSet 상황 출력
warn "현재 ReplicaSet 상태:"
kubectl -n nginx-gateway get rs -l "app.kubernetes.io/name=nginx-gateway" \
  --sort-by='.metadata.creationTimestamp' 2>/dev/null || true

log "scale → 0 (모든 Pod 제거)..."
kubectl -n nginx-gateway scale deploy "${NGF_DEPLOY}" --replicas=0
# Pod가 완전히 사라질 때까지 대기
kubectl -n nginx-gateway wait pod \
  -l "app.kubernetes.io/name=nginx-gateway" \
  --for=delete --timeout=60s 2>/dev/null || true

log "scale → 1 (새 Pod 기동)..."
kubectl -n nginx-gateway scale deploy "${NGF_DEPLOY}" --replicas=1

log "rollout 대기 (최대 120s)..."
if kubectl -n nginx-gateway rollout status "deploy/${NGF_DEPLOY}" --timeout=120s; then
  log "✅ NGF 컨트롤러 정상 기동 완료."
else
  err "rollout 실패. 상태를 직접 확인하라:"
  err "  kubectl -n nginx-gateway get pod -l app.kubernetes.io/name=nginx-gateway"
  err "  kubectl -n nginx-gateway describe deploy ${NGF_DEPLOY}"
  exit 1
fi

log "복구 후 Pod 상태:"
kubectl -n nginx-gateway get pod -l "app.kubernetes.io/name=nginx-gateway"
