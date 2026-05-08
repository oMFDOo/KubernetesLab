#!/usr/bin/env bash
# =====================================================================
# Scenario 1 자동 검증 스크립트
# 모든 검증을 통과하면 exit 0, 실패 시 exit 1
# =====================================================================
set -uo pipefail
NS=prod-web
PASS=0
FAIL=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Service 엔드포인트 확인 ─────────────────────────"
EP_COUNT=$(kubectl -n $NS get endpoints api-backend-svc \
  -o jsonpath='{range .subsets[*].addresses[*]}{.ip}{"\n"}{end}' 2>/dev/null | wc -l)
if [[ "$EP_COUNT" -ge 2 ]]; then
  ok "api-backend-svc 엔드포인트 ${EP_COUNT}개"
else
  fail "api-backend-svc 엔드포인트 ${EP_COUNT}개 (기대: 2개) — Service selector 확인 필요"
fi

echo "── 2) frontend → backend HTTP 호출 ─────────────────────"
FE=$(kubectl -n $NS get pod -l app=web-frontend -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [[ -z "$FE" ]]; then
  fail "web-frontend Pod 를 찾을 수 없음"
else
  RESP=$(kubectl -n $NS exec "$FE" -- sh -c 'curl -s --max-time 3 http://api-backend-svc/' 2>/dev/null || true)
  if [[ "$RESP" == *"hello-from-api-backend"* ]]; then
    ok "frontend 에서 backend 호출 성공"
  else
    fail "frontend 에서 backend 호출 실패 (NetworkPolicy 또는 Service 확인 필요)"
  fi
fi

echo "── 3) DNS 조회 ─────────────────────────────────────────"
if [[ -n "$FE" ]]; then
  if kubectl -n $NS exec "$FE" -- sh -c 'nslookup api-backend-svc >/dev/null 2>&1'; then
    ok "DNS 조회 성공 (Egress 53/UDP 허용 OK)"
  else
    fail "DNS 조회 실패 — NetPol egress 에 kube-dns 허용 누락"
  fi
fi

echo "── 4) default-deny NetPol 유지 여부 ────────────────────"
if kubectl -n $NS get networkpolicy default-deny >/dev/null 2>&1; then
  ok "default-deny NetworkPolicy 유지됨"
else
  fail "default-deny NetworkPolicy 가 삭제됨 — 제약 위반"
fi

echo "── 5) Ingress backend service 이름 ────────────────────"
ING_BACKEND=$(kubectl -n $NS get ingress web-ingress \
  -o jsonpath='{.spec.rules[0].http.paths[0].backend.service.name}' 2>/dev/null)
if [[ "$ING_BACKEND" == "api-backend-svc" ]]; then
  ok "Ingress backend = api-backend-svc"
else
  fail "Ingress backend = '${ING_BACKEND}' (기대: api-backend-svc)"
fi

echo
echo "===================================================="
echo " 결과: PASS=${PASS}  FAIL=${FAIL}"
echo "===================================================="
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
