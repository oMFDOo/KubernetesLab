#!/usr/bin/env bash
set -uo pipefail
NS=lab-01-pod
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Pod Running 1/1 ────────────────────"
PHASE=$(kubectl -n $NS get pod web-server -o jsonpath='{.status.phase}' 2>/dev/null)
READY=$(kubectl -n $NS get pod web-server -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null)
if [[ "$PHASE" == "Running" && "$READY" == "true" ]]; then
  ok "web-server Running 1/1"
else
  fail "web-server phase=${PHASE:-?} ready=${READY:-?}"
fi

echo "── 2) 이미지 태그 확인 ───────────────────"
IMG=$(kubectl -n $NS get pod web-server -o jsonpath='{.spec.containers[0].image}' 2>/dev/null)
if [[ "$IMG" != *"doesnotexist"* && -n "$IMG" ]]; then
  ok "image=${IMG} (잘못된 태그 아님)"
else
  fail "image=${IMG:-?} (여전히 잘못된 태그)"
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
