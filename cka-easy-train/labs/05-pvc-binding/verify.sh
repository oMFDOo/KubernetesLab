#!/usr/bin/env bash
set -uo pipefail
NS=lab-05-pvc
PASS=0; FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) PVC Bound + 올바른 PV ──────────────"
PHASE=$(kubectl -n $NS get pvc cache-pvc -o jsonpath='{.status.phase}' 2>/dev/null)
VOL=$(kubectl -n $NS get pvc cache-pvc -o jsonpath='{.spec.volumeName}' 2>/dev/null)
if [[ "$PHASE" == "Bound" && "$VOL" == "cache-pv" ]]; then
  ok "cache-pvc Bound to cache-pv"
else
  fail "cache-pvc phase=${PHASE:-?} volume=${VOL:-?}"
fi

echo "── 2) PVC storageClass / size ────────────"
SC=$(kubectl -n $NS get pvc cache-pvc -o jsonpath='{.spec.storageClassName}' 2>/dev/null)
SIZE=$(kubectl -n $NS get pvc cache-pvc -o jsonpath='{.spec.resources.requests.storage}' 2>/dev/null)
if [[ "$SC" == "train-ssd" ]]; then
  ok "storageClassName=train-ssd"
else
  fail "storageClassName=${SC:-?} (기대: train-ssd)"
fi
case "$SIZE" in
  500Mi|1Gi|2Gi) ok "requests.storage=${SIZE} (PV 2Gi 이하)" ;;
  *) fail "requests.storage=${SIZE} (PV 2Gi 이하 권장)" ;;
esac

echo "── 3) Pod Running + 파일 작성 검증 ───────"
PHASE=$(kubectl -n $NS get pod cache-app -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$PHASE" == "Running" ]]; then
  ok "cache-app Running"
  if kubectl -n $NS exec cache-app -- cat /data/hello.txt 2>/dev/null | grep -q hello; then
    ok "/data/hello.txt 생성 확인 (PVC 마운트 OK)"
  else
    fail "/data/hello.txt 미존재"
  fi
else
  fail "cache-app phase=${PHASE:-?}"
fi

echo
echo " 결과: PASS=${PASS} FAIL=${FAIL}"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
