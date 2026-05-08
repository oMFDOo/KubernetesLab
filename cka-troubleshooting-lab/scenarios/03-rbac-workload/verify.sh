#!/usr/bin/env bash
# =====================================================================
# Scenario 3 자동 검증 스크립트
# =====================================================================
set -uo pipefail
NS=cicd-system
SA=pipeline-bot
PASS=0
FAIL=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) Deployment Ready replicas 확인 ─────────────────"
READY=$(kubectl -n $NS get deploy pipeline-runner -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
DESIRED=$(kubectl -n $NS get deploy pipeline-runner -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ "$READY" == "$DESIRED" && -n "$READY" ]]; then
  ok "pipeline-runner ${READY}/${DESIRED} Ready"
else
  fail "pipeline-runner ${READY:-0}/${DESIRED:-?} Ready (전체 Ready 아님)"
fi

echo "── 2) ConfigMap 마운트 검증 ──────────────────────────"
POD=$(kubectl -n $NS get pod -l app=pipeline-runner -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [[ -n "$POD" ]] && kubectl -n $NS exec "$POD" -- sh -c 'grep -q workers=4 /etc/runner/runner.conf' >/dev/null 2>&1; then
  ok "/etc/runner/runner.conf 마운트 OK (workers=4 확인)"
else
  fail "ConfigMap 마운트 실패 — items.key 가 ConfigMap key 와 일치하는지 확인"
fi

echo "── 3) RBAC: pods 권한 (get/list/watch) ───────────────"
ALL_OK=true
for v in get list watch; do
  RES=$(kubectl auth can-i $v pods --as=system:serviceaccount:${NS}:${SA} -n $NS 2>/dev/null || echo no)
  if [[ "$RES" == "yes" ]]; then
    ok "pods $v = yes"
  else
    fail "pods $v = ${RES} (Role verbs / RoleBinding subject 확인)"
    ALL_OK=false
  fi
done

echo "── 4) RBAC: deployments 권한 (get/list) ──────────────"
for v in get list; do
  RES=$(kubectl auth can-i $v deployments.apps --as=system:serviceaccount:${NS}:${SA} -n $NS 2>/dev/null || echo no)
  if [[ "$RES" == "yes" ]]; then
    ok "deployments.apps $v = yes"
  else
    fail "deployments.apps $v = ${RES}"
  fi
done

echo "── 5) ClusterRole / ClusterRoleBinding 미사용 ────────"
CRB=$(kubectl get clusterrolebinding -o json 2>/dev/null \
  | jq -r '.items[] | select(.subjects[]?.name=="'${SA}'") | .metadata.name' 2>/dev/null)
if [[ -z "$CRB" ]]; then
  ok "pipeline-bot 에 바인딩된 ClusterRoleBinding 없음"
else
  fail "ClusterRoleBinding 발견: ${CRB} (제약 위반)"
fi

echo "── 6) ConfigMap 재생성 여부 ──────────────────────────"
CM_CREATED=$(kubectl -n $NS get cm pipeline-config -o jsonpath='{.metadata.creationTimestamp}' 2>/dev/null)
if [[ -n "$CM_CREATED" ]]; then
  ok "pipeline-config ConfigMap 존재 (생성시각: ${CM_CREATED})"
else
  fail "pipeline-config ConfigMap 미존재"
fi

echo
echo "===================================================="
echo " 결과: PASS=${PASS}  FAIL=${FAIL}"
echo "===================================================="
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
