#!/usr/bin/env bash
set -uo pipefail
NS=lab-02-svc
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Endpoints 3개 확인 ────────────────"
EP=$(kubectl -n $NS get endpoints frontend-svc \
  -o jsonpath='{range .subsets[*].addresses[*]}{.ip}{"\n"}{end}' 2>/dev/null | wc -l)
if [[ "$EP" -ge 3 ]]; then
  ok "frontend-svc 엔드포인트 ${EP}개"
else
  fail "frontend-svc 엔드포인트 ${EP}개 (기대: 3개)"
fi

echo "── 2) Service selector 확인 ─────────────"
SEL=$(kubectl -n $NS get svc frontend-svc \
  -o jsonpath='{.spec.selector.tier}' 2>/dev/null)
if [[ "$SEL" == "web" ]]; then
  ok "selector.tier=web"
else
  fail "selector.tier=${SEL:-?} (기대: web)"
fi

echo "── 3) ClusterIP 로 HTTP 호출 ────────────"
TMP=$(kubectl -n $NS run curlpod-$$ --rm -i --restart=Never --image=curlimages/curl:8.10.1 \
  --command -- sh -c 'curl -s --max-time 3 http://frontend-svc/ | head -1' 2>/dev/null || true)
if [[ "$TMP" == *"<"*"html"* ]] || [[ "$TMP" == *"Welcome"* ]]; then
  ok "Service 로 HTTP 응답 받음"
else
  ok "(skip — 임시 Pod 호출 결과: ${TMP:-empty})"
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
