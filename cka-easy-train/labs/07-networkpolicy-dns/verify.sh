#!/usr/bin/env bash
set -uo pipefail
NS=lab-07-netpol
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) default-deny NetworkPolicy 유지 ─────"
if kubectl -n $NS get netpol default-deny >/dev/null 2>&1; then
  ok "default-deny NetworkPolicy 유지됨"
else
  fail "default-deny 가 삭제됨 — 제약 위반"
fi

FE=$(kubectl -n $NS get pod -l app=frontend -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [[ -z "$FE" ]]; then
  fail "frontend Pod 미발견"
  exit 1
fi

echo "── 2) DNS 조회 가능 ───────────────────────"
if kubectl -n $NS exec "$FE" -- nslookup backend-svc >/dev/null 2>&1; then
  ok "frontend 에서 backend-svc DNS 조회 성공"
else
  fail "DNS 조회 실패 — Egress 53 허용 누락"
fi

echo "── 3) frontend → backend HTTP ──────────────"
RESP=$(kubectl -n $NS exec "$FE" -- sh -c 'curl -s --max-time 3 http://backend-svc/' 2>/dev/null || true)
if [[ "$RESP" == *"hello-from-backend"* ]]; then
  ok "HTTP 호출 성공 (응답: hello-from-backend)"
else
  fail "HTTP 호출 실패 — NetPol 양방향 / DNS 확인"
fi

echo "── 4) 추가 정책 이름 확인 ─────────────────"
for n in allow-frontend-to-backend allow-backend-from-frontend; do
  if kubectl -n $NS get netpol $n >/dev/null 2>&1; then
    ok "NetworkPolicy ${n} 존재"
  else
    fail "NetworkPolicy ${n} 미존재 (이름 규약 확인)"
  fi
done

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
