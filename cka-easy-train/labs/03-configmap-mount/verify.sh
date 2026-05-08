#!/usr/bin/env bash
set -uo pipefail
NS=lab-03-cm
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Pod Running ─────────────────────────"
PHASE=$(kubectl -n $NS get pod env-printer -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$PHASE" == "Running" ]]; then
  ok "env-printer Running"
else
  fail "env-printer phase=${PHASE:-?}"
fi

echo "── 2) ConfigMapRef name 확인 ─────────────"
NAME=$(kubectl -n $NS get pod env-printer \
  -o jsonpath='{.spec.containers[0].envFrom[0].configMapRef.name}' 2>/dev/null)
if [[ "$NAME" == "app-config" ]]; then
  ok "configMapRef.name=app-config"
else
  fail "configMapRef.name=${NAME:-?} (기대: app-config)"
fi

echo "── 3) 환경변수 주입 검증 ─────────────────"
LOG=$(kubectl -n $NS logs env-printer 2>/dev/null | tr -d '\r')
if echo "$LOG" | grep -q "GREETING=hello-from-configmap" && \
   echo "$LOG" | grep -q "LOG_LEVEL=info"; then
  ok "환경변수 정상 주입 확인"
else
  fail "환경변수 미주입 — 로그: ${LOG:-empty}"
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
