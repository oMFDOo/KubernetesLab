# Scenario 2 — Storage + Scheduling

> **Domains:** `PersistentVolume` · `PersistentVolumeClaim` · `StorageClass` · `nodeSelector` · `Taint/Toleration`
> **Namespace:** `data-platform`
> **권장 시간:** 10 분
> **난이도:** ★★★☆☆

---

## 1. 시나리오 배경

데이터 팀이 분석용 PostgreSQL `analytics-db` 를 신규 배포했지만, 시작
직후부터 Pod 가 `Pending` 상태에서 진행되지 않는다. PVC 도 함께
`Pending` 이며, 데이터 분석 파이프라인이 **밤사이 멈춰** 있다.

| 시각 (KST) | 알람 | 영향 |
|---|---|---|
| 02:00 | `analytics-db` Deployment Available=0 | 야간 ETL 잡 전체 실패 |
| 02:01 | PVC `db-storage-pvc` 가 `Pending` | 영구 스토리지 미할당 |
| 02:02 | Pod `Pending` (FailedScheduling) | 스케줄러가 노드를 찾지 못함 |

직전 변경 이력:

- 인프라팀이 노드 일부에 **`workload=critical:NoSchedule` taint** 적용
  (특정 워크로드만 해당 노드를 쓰도록).
- 노드 라벨 정책이 `zone-a / zone-b` 로 표준화되었지만 일부 매니페스트가
  미반영 상태.
- 스토리지 팀이 `managed-ssd` StorageClass 를 새로 도입.

### 영향 범위

- 야간 분석 ETL 파이프라인 100% 다운
- 신규 PV 인프라 표준화의 첫 검증 사례 — 표준화 정책 자체의 문제도 의심됨

---

## 2. 진단 힌트 (Diagnostic Hints)

### Step 1 — PVC 상태

```bash
kubectl -n data-platform get pvc
kubectl -n data-platform describe pvc db-storage-pvc
kubectl get pv db-storage-pv -o yaml | grep -E 'storageClassName|capacity|accessModes'
```

> 💡 PVC ↔ PV 가 바인딩되려면 다음이 모두 일치해야 한다:
> - `storageClassName` (정확히 동일)
> - `accessModes` (PVC 가 요청한 모드를 PV 가 제공)
> - `resources.requests.storage` ≤ `capacity.storage`

### Step 2 — Pod 스케줄링 진단

```bash
kubectl -n data-platform get pods -o wide
kubectl -n data-platform describe pod -l app=analytics-db | tail -20
```

> 💡 `Events` 섹션에서 다음 메시지를 찾는다:
> - `0/N nodes are available: ... didn't match node selector` → nodeSelector 문제
> - `had untolerated taint` → tolerations 누락
> - `pod has unbound immediate PersistentVolumeClaims` → PVC Pending 동반

### Step 3 — 노드 메타데이터 확인

```bash
kubectl get nodes --show-labels
kubectl describe node <node-name> | grep -E 'Taints|Labels:' -A2
```

> 💡 setup.sh 가 어떤 노드에 다음을 적용했는지 확인:
> - taint  : `workload=critical:NoSchedule`
> - label  : `topology.cka.lab/zone=zone-a`

### Step 4 — Storage Binding 모드

```bash
kubectl get storageclass managed-ssd -o yaml | grep volumeBindingMode
# WaitForFirstConsumer
```

> 💡 `WaitForFirstConsumer` 모드의 PV 는 *Pod 가 스케줄 가능해야* PVC 가
> Bound 된다. 즉 스케줄링 결함과 PVC 결함이 **동시에** 풀려야 PVC 가 Bound 된다.

---

## 3. Tasks

### Task 2.1 — PVC 결함 수정

`db-storage-pvc` 가 기존 PV `db-storage-pv` 와 정상 바인딩되도록 PVC 를
수정한다.

요구사항:
- `storageClassName` 을 PV 와 일치하도록 변경
- `resources.requests.storage` 를 PV 용량 이하 (5Gi 이하) 로 변경
- PV / StorageClass 자체는 **수정 금지**
- PVC 의 **이름 / namespace 는 유지**

> ⚠️ PVC 의 `storageClassName` 과 `resources.requests.storage` 는 immutable
> 필드라 `kubectl edit` 로 변경 불가. **delete + create** 또는
> `kubectl replace --force` 를 사용해야 한다.

### Task 2.2 — Deployment 의 NodeSelector 수정

`analytics-db` Pod 가 클러스터의 워커(또는 단일) 노드에 정상 스케줄
되도록 `spec.template.spec.nodeSelector` 의 zone 값을 실제 노드의 라벨
과 일치하도록 수정한다.

요구사항:
- 노드 라벨 자체는 변경 금지
- `topology.cka.lab/zone` 키는 그대로 두고 *값만* 수정
- replicas / strategy / image 등 그 외 필드는 변경 금지

### Task 2.3 — Toleration 추가

setup.sh 가 적용한 노드 taint `workload=critical:NoSchedule` 를 견딜
수 있도록 PodSpec 에 toleration 을 추가한다.

요구사항:
- 정확히 `key=workload`, `operator=Equal`, `value=critical`,
  `effect=NoSchedule` 로 설정
- 기존 toleration 이 있다면 *추가* 한다 (덮어쓰기 금지)

### Task 2.4 — 최종 상태 검증

PVC 상태가 `Bound`, Pod 상태가 `Running 1/1` 이어야 한다. PostgreSQL
컨테이너 내부에서 `/var/lib/postgresql/data/pgdata/PG_VERSION` 파일이
존재해야 한다.

---

## 4. 제약 조건 (Constraints)

| # | 제약 | 비고 |
|---|---|---|
| C1 | 모든 작업은 `data-platform` 네임스페이스 내 매니페스트 변경으로만 수행 | |
| C2 | PV (`db-storage-pv`) / StorageClass (`managed-ssd`) 변경 금지 | hostPath, capacity, mode 모두 그대로 |
| C3 | 노드 라벨 / Taint 변경 금지 | `kubectl label`, `kubectl taint` 사용 금지 |
| C4 | Deployment 이름·라벨·replicas 유지 | PodSpec 의 nodeSelector/tolerations/PVC 만 수정 |
| C5 | `kubectl delete pod --force` 금지 | rollout 으로 자연 적용 |

---

## 5. 검증 (Verification)

### 자동 검증 스크립트

```bash
./verify.sh
# 6개 항목 모두 PASS 면 통과
```

### 수동 검증

```bash
# (1) PVC Bound
kubectl -n data-platform get pvc db-storage-pvc
# Expected:
#   NAME             STATUS   VOLUME           CAPACITY   ACCESS MODES   STORAGECLASS
#   db-storage-pvc   Bound    db-storage-pv    5Gi        RWO            managed-ssd

# (2) Pod Running 1/1
kubectl -n data-platform get pod -l app=analytics-db
# Expected:
#   NAME                 READY   STATUS    RESTARTS   AGE
#   analytics-db-...     1/1     Running   0          ...

# (3) PV 마운트 검증
POD=$(kubectl -n data-platform get pod -l app=analytics-db -o name | head -1)
kubectl -n data-platform exec $POD -- ls /var/lib/postgresql/data/pgdata
# Expected: PG_VERSION, base, global, ... (PostgreSQL 데이터 파일 목록)

# (4) NodeSelector & Tolerations
kubectl -n data-platform describe pod -l app=analytics-db \
  | egrep "Node-Selectors|Tolerations" -A2
# Expected:
#   Node-Selectors: topology.cka.lab/zone=zone-a
#   Tolerations:    workload=critical:NoSchedule
#                   node.kubernetes.io/not-ready:NoExecute op=Exists for 300s
#                   ...

# (5) Pod 가 실제로 어느 노드에 스케줄되었는지
kubectl -n data-platform get pod -l app=analytics-db -o wide
# Expected: NODE 컬럼에 워커 노드 이름이 표시됨
```

---

## 6. Pitfalls (자주 하는 실수)

1. **`kubectl edit pvc` 로 storageClass 변경 시도**
   PVC 의 `spec.storageClassName` 은 immutable. `field is immutable` 에러.
   해결: PVC 를 삭제 후 재생성하거나 `kubectl replace --force`.

2. **PVC 만 고치고 nodeSelector/toleration 을 안 고침**
   `WaitForFirstConsumer` 모드라 *Pod 가 스케줄되어야* PVC 가 Bound 된다.
   네 가지 결함을 동시에 풀어야 한다.

3. **Toleration 의 `operator` 누락**
   `operator: Equal` 을 빠뜨리면 기본값이 적용되며 의미가 달라질 수 있다.
   명시적으로 적는 습관을 들인다.

4. **존재하지 않는 노드 라벨로 nodeSelector 변경**
   `zone-c` 처럼 라벨이 없는 값을 넣으면 또다시 스케줄 실패. 항상
   `kubectl get nodes --show-labels` 로 현재 라벨을 확인.

5. **PVC 삭제가 멈춤 (Terminating)**
   PVC 를 삭제했는데 Pod 가 마운트 중이면 finalizer 때문에 멈춘다.
   먼저 Deployment 의 replicas 를 0 으로 줄이거나 Pod 를 정리한 뒤 PVC 삭제.

---

## 7. 학습 포인트

- **PV ↔ PVC 바인딩 4요소**: `storageClassName`, `accessModes`, `capacity`, `selector(라벨)`
- **`WaitForFirstConsumer` vs `Immediate`**: 전자는 Pod 스케줄 후 PV 바인딩 → 토폴로지 고려 가능
- **PVC immutable 필드**: `accessModes`, `resources.requests.storage` (확장만 허용),
  `storageClassName`, `volumeMode`, `selector` — 변경하려면 재생성
- **Taint Effect 종류**: `NoSchedule`, `PreferNoSchedule`, `NoExecute`
- **Toleration operator**: `Equal` (정확 일치), `Exists` (key 만 일치)
- **`describe pod` Events** 가 스케줄링 디버깅의 출발점

---

## 8. 정답

직접 풀어본 뒤 다음 디렉토리에서 정답과 비교한다.

```
solutions/
├── README.md                ← 단계별 정답 해설
├── 01-fix-pvc.yaml          ← Task 2.1
└── 02-patch-deployment.yaml ← Task 2.2 + 2.3
```

```bash
# 정답 일괄 적용 (PVC 는 재생성 필요)
kubectl -n data-platform delete pvc db-storage-pvc
kubectl apply -f solutions/01-fix-pvc.yaml
kubectl apply -f solutions/02-patch-deployment.yaml
```
