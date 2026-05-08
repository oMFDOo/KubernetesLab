#!/usr/bin/env bash
set -uo pipefail
NS=lab-04-deploy
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Deployment 3/3 Ready ───────────────"
READY=$(kubectl -n $NS get deploy app-server -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
DESIRED=$(kubectl -n $NS get deploy app-server -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ "$READY" == "$DESIRED" && "$READY" == "3" ]]; then
  ok "app-server ${READY}/${DESIRED} Ready"
else
  fail "app-server ${READY:-0}/${DESIRED:-?}"
fi

echo "── 2) image tag 정상 ─────────────────────"
IMG=$(kubectl -n $NS get deploy app-server -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
if [[ "$IMG" != *"typo"* ]]; then
  ok "image=${IMG}"
else
  fail "image=${IMG} (여전히 잘못된 태그)"
fi

echo "── 3) readinessProbe path 정상 ───────────"
PATHV=$(kubectl -n $NS get deploy app-server \
  -o jsonpath='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}' 2>/dev/null)
if [[ "$PATHV" == "/" ]]; then
  ok "readinessProbe path=/"
else
  fail "readinessProbe path=${PATHV:-?} (기대: /)"
fi

echo "── 4) RollingUpdate 전략 유지 ────────────"
SURGE=$(kubectl -n $NS get deploy app-server -o jsonpath='{.spec.strategy.rollingUpdate.maxSurge}' 2>/dev/null)
UNAV=$(kubectl -n $NS get deploy app-server -o jsonpath='{.spec.strategy.rollingUpdate.maxUnavailable}' 2>/dev/null)
if [[ "$SURGE" == "1" && "$UNAV" == "0" ]]; then
  ok "maxSurge=1, maxUnavailable=0 유지"
else
  fail "maxSurge=${SURGE:-?}, maxUnavailable=${UNAV:-?}"
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
