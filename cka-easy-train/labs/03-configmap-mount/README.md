# Lab 03 — ConfigMap 마운트 실패

> **Domain:** Workload + Configuration
> **Namespace:** `lab-03-cm`
> **결함 수:** 1
> **권장 시간:** 5 분
> **난이도:** ★☆☆

---

## 1. 시나리오 배경

새로 만든 `env-printer` Pod 가 시작 직후 죽는다. 이 Pod 는 ConfigMap 의 키를
**환경변수로 주입** 받아 출력하는 단순한 데모 앱이다.

> *"ConfigMap 잘 만들었는데 Pod 가 왜 안 뜨지?"*

---

## 2. 학습 목표

- ConfigMap 을 Pod 에 주입하는 두 가지 방법 — `envFrom` (전체) vs `env.valueFrom.configMapKeyRef` (개별)
- Pod 가 *시작도 못 하는* 이유: ConfigMap/Secret reference 가 존재하지 않을 때
- `kubectl logs` 가 비어 있을 때의 의미와 다음 명령어
- `kubectl describe pod` Events 의 `CreateContainerConfigError` 신호

---

## 3. 진단 힌트

### Step 1 — Pod 상태와 컨테이너 상태

```bash
kubectl -n lab-03-cm get pod
# STATUS=CreateContainerConfigError 또는 RunContainerError
```

### Step 2 — 상세 진단

```bash
kubectl -n lab-03-cm describe pod env-printer | tail -15
```

> 💡 Events 에서 다음과 비슷한 줄을 찾는다:
> ```
> Warning  Failed   ...  Error: configmap "app-cofig" not found
> ```
> ConfigMap 이름이 잘못되어 컨테이너 환경 변수 구성이 실패했다는 뜻.

### Step 3 — 실제 ConfigMap 이름과 비교

```bash
kubectl -n lab-03-cm get configmap
# NAME         DATA   AGE
# app-config   2      1m       ← 실제 이름은 'app-config'

kubectl -n lab-03-cm get pod env-printer \
  -o jsonpath='{.spec.containers[0].envFrom[0].configMapRef.name}'
# app-cofig                    ← Pod 가 참조하는 이름 (오타)
```

> 💡 한 글자 차이(`app-cofig` ↔ `app-config`)로 발생한 문제다. CKA 시험에서도
> 자주 나오는 패턴이니 *이름을 두 번 본다*.

---

## 4. Tasks

### Task 3.1 — Pod 의 ConfigMap 참조 이름 수정

`env-printer` Pod 가 올바른 ConfigMap (`app-config`) 을 참조하도록 수정한다.

요구사항:
- ConfigMap (`app-config`) 자체는 변경 금지
- Pod 측의 `envFrom[0].configMapRef.name` 만 수정
- Pod 이름 / 라벨 유지

> ⚠️ Pod 의 `envFrom` 필드는 일부 컨텍스트에서 immutable 일 수 있어
> `kubectl edit` 가 거부될 수 있다. 그 경우 **Pod 삭제 후 재생성** 한다.

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-03-cm` 네임스페이스 안에서만 작업 |
| C2 | ConfigMap `app-config` 변경 금지 |
| C3 | Pod 이름 `env-printer` 유지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
```

### 수동 검증

```bash
# (1) Pod Running
kubectl -n lab-03-cm get pod env-printer
# Expected: STATUS=Running

# (2) 환경 변수가 실제로 주입되었는지
kubectl -n lab-03-cm logs env-printer
# Expected:
#   GREETING=hello-from-configmap
#   LOG_LEVEL=info

# (3) 컨테이너 내부 env 확인 (선택)
kubectl -n lab-03-cm exec env-printer -- env | grep -E 'GREETING|LOG_LEVEL'
```

---

## 7. 흔한 함정

1. **Pod 의 `envFrom` 필드는 immutable**
   `kubectl edit pod` 가 거부될 수 있다. 그러면 매니페스트 수정 후
   `kubectl replace --force -f` 또는 `delete + apply`.

2. **ConfigMap optional 옵션**
   기본적으로 ConfigMap 이 없으면 Pod 가 시작 못 한다. `optional: true` 로
   놓으면 없어도 무시되지만, 이 경우 환경 변수가 주입 안 됨을 알아야 한다.

3. **`envFrom` vs `env.valueFrom.configMapKeyRef`**
   - `envFrom`: ConfigMap 의 *모든 key* 를 환경 변수로 주입 (`GREETING`, `LOG_LEVEL` 등)
   - `env.valueFrom.configMapKeyRef`: 특정 key 하나만 주입 (이름 변경 가능)

4. **`CreateContainerConfigError` 의 다른 원인**
   - Secret 이름 오타
   - 존재하지 않는 ConfigMap key 참조 (개별 key 모드)
   - ServiceAccount 의 imagePullSecret 참조 오류

---

## 8. 정답

```
solutions/
├── README.md
└── 01-fix-pod.yaml
```
