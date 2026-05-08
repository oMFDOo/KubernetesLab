# Lab 05 — PVC ↔ PV 바인딩 실패

> **Domain:** Storage
> **Namespace:** `lab-05-pvc`
> **결함 수:** 2
> **권장 시간:** 8 분
> **난이도:** ★★☆

---

## 1. 시나리오 배경

새로 만든 `cache-app` Pod 가 *영원히* `Pending` 이다.
`describe` 를 보면 *unbound PersistentVolumeClaim* 메시지가 보인다.

> *"PV 도 만들었고 PVC 도 만들었는데 왜 안 잡혀요?"*

PV ↔ PVC 바인딩은 **4가지 조건**이 *모두* 만족해야 일어난다.
이 랩에서 그 중 2가지가 어긋나 있다.

---

## 2. 학습 목표

- **PV ↔ PVC 4 매칭 조건**: storageClassName / accessModes / capacity / selector
- `volumeBindingMode` 의 두 가지: `Immediate` vs `WaitForFirstConsumer`
- PVC 의 **immutable 필드** — 변경 시 재생성 필요
- `kubectl describe pvc` 의 `Events:` 가 디버깅 1순위

---

## 3. 진단 힌트

### Step 1 — PVC, PV 상태 동시 조회

```bash
kubectl -n lab-05-pvc get pvc
# NAME        STATUS    VOLUME   CAPACITY   ACCESS MODES   STORAGECLASS   AGE
# cache-pvc   Pending                                      standard       1m

kubectl get pv
# NAME       CAPACITY   ACCESS MODES   ... STORAGECLASS   STATUS
# cache-pv   2Gi        RWO            ... train-ssd      Available
```

> 💡 PVC 가 `Pending` + PV 가 `Available` → *매칭 자체가 안 됨*. 두 객체의
> spec 을 직접 비교해야 한다.

### Step 2 — PVC describe 로 실패 사유

```bash
kubectl -n lab-05-pvc describe pvc cache-pvc | tail -10
# Events:
#   Warning  ProvisioningFailed   ... no persistent volumes available for this claim
#                                     and no storage class is set
```

### Step 3 — 4가지 조건 비교

| 조건 | PV (`cache-pv`) | PVC (`cache-pvc`) | 일치? |
|---|---|---|---|
| storageClassName | `train-ssd` | `standard` | ❌ |
| accessModes | `[ReadWriteOnce]` | `[ReadWriteOnce]` | ✅ |
| capacity / requests | `2Gi` | `5Gi` 요청 | ❌ (PVC 가 더 큼) |
| selector | (없음) | (없음) | ✅ |

→ 두 가지가 어긋남. 둘 다 고쳐야 바인딩 성립.

### Step 4 — Pod 의 PVC 참조 확인 (수정 절차에 영향)

```bash
kubectl -n lab-05-pvc describe pod cache-app | grep -A2 -i 'volume\|pvc'
# Pod 가 cache-pvc 를 마운트 중 → PVC 삭제 시 finalizer 로 멈춤 가능
```

---

## 4. Tasks

### Task 5.1 — PVC 의 storageClassName 일치

`cache-pvc` 의 `storageClassName` 을 PV 와 동일하게 (`train-ssd`) 변경한다.

### Task 5.2 — PVC 요청 용량 축소

`cache-pvc` 의 `requests.storage` 를 PV 용량 (2Gi) **이하** 로 변경한다.
권장값: `1Gi`.

> ⚠️ 두 필드 모두 **immutable**. 따라서 `kubectl edit pvc` 가 거부된다.
> 다음 절차를 따른다:
> 1. Pod 가 PVC 를 잡고 있어 finalizer 로 PVC 삭제가 멈출 수 있다 → Pod 먼저 삭제
> 2. PVC 삭제
> 3. 새 PVC 매니페스트 적용
> 4. Pod 재생성

### Task 5.3 — 마운트 검증

수정 후 Pod 가 `Running` 이 되고 컨테이너가 `/data/hello.txt` 를 정상 작성해야 한다.

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-05-pvc` 네임스페이스 안에서만 작업 |
| C2 | PV (`cache-pv`) / StorageClass (`train-ssd`) 변경 금지 |
| C3 | PVC 이름 `cache-pvc` 유지 |
| C4 | Pod 이름 `cache-app` 유지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
```

### 수동 검증

```bash
# (1) PVC Bound
kubectl -n lab-05-pvc get pvc cache-pvc
# Expected:
#   NAME        STATUS   VOLUME     CAPACITY   ACCESS MODES   STORAGECLASS
#   cache-pvc   Bound    cache-pv   2Gi        RWO            train-ssd

# (2) Pod Running
kubectl -n lab-05-pvc get pod cache-app
# Expected: STATUS=Running, READY=1/1

# (3) 파일 작성 확인
kubectl -n lab-05-pvc exec cache-app -- cat /data/hello.txt
# Expected: hello
```

---

## 7. 흔한 함정

1. **`kubectl edit pvc` 로 storageClass 변경 시도**
   `field is immutable` 에러. 재생성이 정답.

2. **PVC 만 바꾸고 Pod 를 그대로 둠**
   PVC 를 새로 만들어도 Pod 가 *기존 PVC* 의 UID 를 참조하면 마운트 실패.
   Pod 도 재생성한다.

3. **PVC 삭제가 멈춤 (`Terminating`)**
   PVC 에는 `kubernetes.io/pv-protection` finalizer 가 붙는다. Pod 가 마운트
   중이면 삭제가 *대기* 상태로 멈춘다. **Pod 를 먼저 삭제** 하는 순서가 정답.

4. **PVC 사이즈 *확장* 으로 풀려고 함**
   `allowVolumeExpansion: true` 인 SC 만 가능하며, *축소는 절대 불가*.
   이 랩처럼 PVC 가 PV 보다 큰 경우는 PVC 를 줄이는 것 외에 답이 없다 → 재생성.

5. **`Immediate` vs `WaitForFirstConsumer` 헷갈림**
   - `Immediate`: PVC 만들면 즉시 PV 매칭 시도
   - `WaitForFirstConsumer`: Pod 스케줄 후에야 PV 매칭 (토폴로지 인식)
   본 랩은 `Immediate` 라 PVC 가 단독으로 Pending → Bound 로 바뀌어야 정상.

---

## 8. 정답

```
solutions/
├── README.md
└── 01-fix-pvc.yaml
```
