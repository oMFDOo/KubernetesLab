# Scenario 2 — Solutions

> 직접 풀어 본 뒤 비교한다. *왜* 그렇게 풀었는지에 초점.

---

## Task 2.1 — PVC 결함 수정 (storageClassName + size)

### 진단

```bash
kubectl -n data-platform describe pvc db-storage-pvc | tail -10
# Events:
#   FailedBinding   ... no persistent volumes available for this claim and no storage class is set

kubectl -n data-platform get pvc db-storage-pvc -o yaml | grep -E 'storageClass|storage:'
#   storageClassName: standard-ssd   ← 잘못됨
#   storage: 10Gi                    ← PV 가 5Gi 라 초과

kubectl get pv db-storage-pv -o yaml | grep -E 'storageClass|storage:'
#   storageClassName: managed-ssd
#   storage: 5Gi
```

### 수정 — 왜 재생성인가?

PVC 의 다음 필드는 **immutable** (또는 확장만 허용):

| 필드 | 변경 가능? |
|---|---|
| `spec.accessModes` | ❌ |
| `spec.storageClassName` | ❌ |
| `spec.resources.requests.storage` | ⬆️ 확장만 허용 (축소 불가) |
| `spec.volumeMode` | ❌ |
| `spec.selector` | ❌ |

따라서 `kubectl edit` 또는 `kubectl apply` 로는 변경 불가. **delete + create** 필요.

```bash
# Pod 가 PVC 를 잡고 있어 finalizer 가 걸리면 삭제가 멈춘다 → 먼저 replicas 0
kubectl -n data-platform scale deploy analytics-db --replicas=0

kubectl -n data-platform delete pvc db-storage-pvc
kubectl apply -f 01-fix-pvc.yaml
```

> 💡 `kubectl replace --force -f ...` 한 줄로도 가능하지만 시험에서는
> 명시적인 두 단계가 더 안전하다.

### 검증

```bash
kubectl -n data-platform get pvc db-storage-pvc
# STATUS=Pending 인 채로 일단 멈춤 (WaitForFirstConsumer)
# Task 2.2 + 2.3 을 풀어서 Pod 가 스케줄되어야 Bound 로 전환된다.
```

---

## Task 2.2 + 2.3 — Deployment NodeSelector / Toleration

### 진단

```bash
kubectl -n data-platform describe pod -l app=analytics-db | tail -10
# Events:
#   FailedScheduling  0/1 nodes are available:
#     1 node(s) didn't match Pod's node affinity/selector,
#     1 node(s) had untolerated taint {workload: critical}.

kubectl get nodes --show-labels | tr ',' '\n' | grep zone
#   topology.cka.lab/zone=zone-a    ← 실제 라벨

kubectl get nodes -o jsonpath='{.items[*].spec.taints}'
#   [{"effect":"NoSchedule","key":"workload","value":"critical"}]
```

### 수정

#### Option A — 매니페스트 적용

```bash
kubectl apply -f 02-patch-deployment.yaml
kubectl -n data-platform scale deploy analytics-db --replicas=1   # Task 2.1 에서 0 으로 내렸다면
```

#### Option B — Strategic Merge Patch

```bash
kubectl -n data-platform patch deploy analytics-db --type=strategic -p '{
  "spec":{"template":{"spec":{
    "nodeSelector":{"topology.cka.lab/zone":"zone-a"},
    "tolerations":[{"key":"workload","operator":"Equal","value":"critical","effect":"NoSchedule"}]
  }}}}'
```

### 검증

```bash
# 스케줄 성공
kubectl -n data-platform get pod -l app=analytics-db -o wide
# READY=1/1, NODE 컬럼에 노드 이름

# PVC 도 자동으로 Bound 로 전환
kubectl -n data-platform get pvc db-storage-pvc
# STATUS=Bound
```

---

## Task 2.4 — 최종 검증

```bash
../verify.sh
# 6/6 PASS

# PostgreSQL 데이터 디렉토리
POD=$(kubectl -n data-platform get pod -l app=analytics-db -o name | head -1)
kubectl -n data-platform exec $POD -- ls /var/lib/postgresql/data/pgdata
# PG_VERSION  base  global  pg_commit_ts  pg_dynshmem  ...
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| PV ↔ PVC 바인딩 | `storageClassName`, `accessModes`, `capacity ≥ requests`, `selector` 모두 만족 |
| `WaitForFirstConsumer` | Pod 가 스케줄되어야 PV 가 결정됨 — 스케줄 결함이 PVC 도 막는다 |
| PVC immutable | storageClassName / size(축소) / accessModes 변경 불가 → 재생성 |
| Taint effect | `NoSchedule`(이미 있는 Pod 유지), `NoExecute`(축출 포함), `PreferNoSchedule` |
| Toleration operator | `Equal` (key+value 일치), `Exists` (key 만 일치) |
| 디버깅 1순위 | `kubectl describe pod` 의 Events — 한 줄에 원인이 다 적힘 |

---

## 함께 보면 좋은 명령어

```bash
# PV / PVC 매칭 후보 한 줄 비교
kubectl get pv,pvc -A -o custom-columns=KIND:.kind,NAME:.metadata.name,SC:.spec.storageClassName,SIZE:.spec.capacity.storage,REQ:.spec.resources.requests.storage,STATUS:.status.phase

# 노드별 taint / label 한 번에
kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints,ZONE:.metadata.labels.topology\\.cka\\.lab/zone

# 스케줄 시뮬레이션 (kube-scheduler 1.25+)
kubectl alpha debug ...    # 실제 시험에서는 describe Events 로 충분
```
