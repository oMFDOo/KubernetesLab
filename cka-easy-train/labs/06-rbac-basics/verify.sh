#!/usr/bin/env bash
set -uo pipefail
NS=lab-06-rbac
SA=viewer-sa
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) RBAC: pods get/list/watch ──────────"
for v in get list watch; do
  RES=$(kubectl auth can-i $v pods --as=system:serviceaccount:${NS}:${SA} -n $NS 2>/dev/null || echo no)
  if [[ "$RES" == "yes" ]]; then
    ok "pods $v = yes"
  else
    fail "pods $v = ${RES}"
  fi
done

echo "── 2) RBAC: configmaps list ──────────────"
RES=$(kubectl auth can-i list configmaps --as=system:serviceaccount:${NS}:${SA} -n $NS 2>/dev/null || echo no)
if [[ "$RES" == "yes" ]]; then
  ok "configmaps list = yes"
else
  fail "configmaps list = ${RES}"
fi

echo "── 3) RoleBinding subject 정확 ──────────"
SUBJ=$(kubectl -n $NS get rolebinding viewer-binding -o jsonpath='{.subjects[0].name}' 2>/dev/null)
if [[ "$SUBJ" == "$SA" ]]; then
  ok "RoleBinding subject = ${SA}"
else
  fail "RoleBinding subject = ${SUBJ:-?} (기대: ${SA})"
fi

echo "── 4) Pod 내부에서 직접 호출 검증 ────────"
PHASE=$(kubectl -n $NS get pod viewer-shell -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$PHASE" == "Running" ]]; then
  if kubectl -n $NS exec viewer-shell -- kubectl get pods -n $NS >/dev/null 2>&1; then
    ok "viewer-shell Pod 내부에서 'kubectl get pods' 성공"
  else
    fail "viewer-shell Pod 내부 호출 실패"
  fi
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
