#!/usr/bin/env bash
# =====================================================================
# Scenario 2 자동 검증 스크립트
# =====================================================================
set -uo pipefail
NS=data-platform
PASS=0
FAIL=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

echo "── 1) PVC Bound 확인 ──────────────────────────────────"
PVC_STATUS=$(kubectl -n $NS get pvc db-storage-pvc -o jsonpath='{.status.phase}' 2>/dev/null)
PVC_VOL=$(kubectl -n $NS get pvc db-storage-pvc -o jsonpath='{.spec.volumeName}' 2>/dev/null)
if [[ "$PVC_STATUS" == "Bound" && "$PVC_VOL" == "db-storage-pv" ]]; then
  ok "db-storage-pvc Bound to db-storage-pv"
else
  fail "db-storage-pvc 상태=${PVC_STATUS:-?}, volume=${PVC_VOL:-?} (기대: Bound + db-storage-pv)"
fi

echo "── 2) PVC 와 PV 의 storageClass 일치 ─────────────────"
PVC_SC=$(kubectl -n $NS get pvc db-storage-pvc -o jsonpath='{.spec.storageClassName}' 2>/dev/null)
if [[ "$PVC_SC" == "managed-ssd" ]]; then
  ok "PVC storageClassName=managed-ssd"
else
  fail "PVC storageClassName=${PVC_SC} (기대: managed-ssd)"
fi

echo "── 3) PVC 요청 용량 ≤ PV 용량 ────────────────────────"
PVC_REQ=$(kubectl -n $NS get pvc db-storage-pvc -o jsonpath='{.spec.resources.requests.storage}' 2>/dev/null)
case "$PVC_REQ" in
  1Gi|2Gi|3Gi|4Gi|5Gi) ok "PVC 요청 용량=${PVC_REQ} (PV 5Gi 이하)" ;;
  *) fail "PVC 요청 용량=${PVC_REQ} (PV 5Gi 이하 권장)" ;;
esac

echo "── 4) Pod Running 1/1 확인 ───────────────────────────"
POD_PHASE=$(kubectl -n $NS get pod -l app=analytics-db -o jsonpath='{.items[0].status.phase}' 2>/dev/null)
POD_READY=$(kubectl -n $NS get pod -l app=analytics-db \
  -o jsonpath='{.items[0].status.containerStatuses[0].ready}' 2>/dev/null)
if [[ "$POD_PHASE" == "Running" && "$POD_READY" == "true" ]]; then
  ok "analytics-db Pod Running 1/1"
else
  fail "analytics-db Pod 상태=${POD_PHASE:-?} ready=${POD_READY:-?}"
fi

echo "── 5) Toleration / NodeSelector 확인 ─────────────────"
TOL=$(kubectl -n $NS get deploy analytics-db \
  -o jsonpath='{.spec.template.spec.tolerations[?(@.key=="workload")].value}' 2>/dev/null)
NSELECT=$(kubectl -n $NS get deploy analytics-db \
  -o jsonpath='{.spec.template.spec.nodeSelector.topology\.cka\.lab/zone}' 2>/dev/null)
if [[ "$TOL" == "critical" ]]; then
  ok "tolerations: workload=critical 포함"
else
  fail "tolerations 에 workload=critical 없음"
fi
if [[ "$NSELECT" == "zone-a" ]]; then
  ok "nodeSelector: topology.cka.lab/zone=zone-a"
else
  fail "nodeSelector zone 값=${NSELECT:-?} (기대: zone-a)"
fi

echo "── 6) PostgreSQL 데이터 디렉토리 ─────────────────────"
POD=$(kubectl -n $NS get pod -l app=analytics-db -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [[ -n "$POD" ]] && kubectl -n $NS exec "$POD" -- ls /var/lib/postgresql/data/pgdata/PG_VERSION >/dev/null 2>&1; then
  ok "PG_VERSION 파일 확인됨 (PVC 마운트 OK)"
else
  fail "PostgreSQL 데이터 디렉토리 미확인"
fi

echo
echo "===================================================="
echo " 결과: PASS=${PASS}  FAIL=${FAIL}"
echo "===================================================="
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
