# Lab 01 — Pod ImagePullBackOff

> **Domain:** Workload (Pod)
> **Namespace:** `lab-01-pod`
> **결함 수:** 1
> **권장 시간:** 5 분
> **난이도:** ★☆☆

---

## 1. 시나리오 배경

당신은 신규 엔지니어다. 첫 출근일에 사수가 말했다.

> *"어제 누가 새 nginx Pod 를 올렸는데 안 뜨네요. `kubectl get pod` 한 번
> 쳐보고 무슨 일인지 알려 주세요."*

당신이 처음 봐야 할 명령어부터, Pod 가 정상이 될 때까지의 과정을 익힌다.

---

## 2. 학습 목표

- `kubectl get pod` / `kubectl describe pod` / `kubectl logs` 사용 흐름
- `STATUS` 컬럼의 의미: `Pending` / `ImagePullBackOff` / `ErrImagePull` / `CrashLoopBackOff` / `Running`
- `Events` 섹션을 읽는 법 — *원인이 한 줄에 적혀 있다*
- Pod 의 image 만 안전하게 수정하는 두 가지 방법: `kubectl edit` vs `kubectl set image`

---

## 3. 진단 힌트 (Diagnostic Hints)

> 정답을 보기 전, 아래 명령들을 *순서대로* 실행해 본다.
> 각 명령이 *무엇을 보여 주는지* 한 줄씩 적어 두면 학습 효과가 크다.

### Step 1 — 현재 상태 파악

```bash
kubectl -n lab-01-pod get pod
```

> 💡 `STATUS` 컬럼을 본다. `Running` 이 아니라면 다음 단계로.

### Step 2 — 상세 진단 (Events 가 핵심)

```bash
kubectl -n lab-01-pod describe pod web-server
```

> 💡 출력 맨 아래 `Events:` 섹션이 가장 중요하다. 다음과 비슷한 줄을 찾는다:
> ```
> Failed to pull image "nginx:1.25-doesnotexist": ... not found
> ```
> 이 한 줄이 원인의 90%를 알려 준다.

### Step 3 — 컨테이너 로그 (이번 랩에선 비어 있음)

```bash
kubectl -n lab-01-pod logs web-server
# Error: container "web" in pod "web-server" is waiting to start: ...
```

> 💡 컨테이너가 시작도 못 했으니 로그가 없다. 이 메시지 자체가 신호.

### Step 4 — 현재 이미지 태그 한 번에 추출

```bash
kubectl -n lab-01-pod get pod web-server \
  -o jsonpath='{.spec.containers[0].image}'
```

> 💡 `nginx:1.25-doesnotexist` 가 출력된다. *존재하지 않는 태그* 임을 알 수 있다.
> Docker Hub 에 들어가서 `nginx` 의 정상 태그를 찾는다 (`1.25-alpine`, `latest` 등).

---

## 4. Tasks

### Task 1.1 — 이미지 태그 수정

`web-server` Pod 의 컨테이너 이미지를 풀링 가능한 정상 태그로 변경한다.

요구사항:
- 이미지명은 `nginx` 를 유지
- 태그는 `1.25-alpine` 으로 변경
- Pod 이름 / 라벨 / namespace 는 변경 금지

> ⚠️ Pod 의 `spec.containers[*].image` 는 **수정 가능** 하지만, `spec` 의 다른 많은
> 필드(예: `nodeSelector`)는 immutable. Pod 자체를 *재생성* 해야 하는 경우가 많다.

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-01-pod` 네임스페이스 안에서만 작업 |
| C2 | Pod 이름 `web-server` 유지 |
| C3 | `kubectl delete pod --force` 사용 금지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
# 2/2 PASS 면 통과
```

### 수동 검증

```bash
# (1) Pod Running
kubectl -n lab-01-pod get pod web-server
# Expected:
#   NAME         READY   STATUS    RESTARTS   AGE
#   web-server   1/1     Running   0          ...

# (2) 이미지 태그
kubectl -n lab-01-pod get pod web-server -o jsonpath='{.spec.containers[0].image}'
# Expected: nginx:1.25-alpine
```

---

## 7. 흔한 함정

1. **`describe` 의 Events 섹션을 안 보고 헤매기**
   초심자가 가장 자주 빠지는 함정. 항상 **describe → Events** 가 1번이다.

2. **`kubectl edit pod` 가 일부 필드에서 거부됨**
   Pod 의 *대부분* 필드는 immutable 이다. `image` 와 `tolerations` 같은 일부만 수정
   가능. 막히면 Pod 를 삭제 후 매니페스트 수정해 재생성.

3. **`ImagePullBackOff` vs `ErrImagePull`**
   둘 다 풀링 실패. `ErrImagePull` = 첫 시도 실패, `ImagePullBackOff` = 재시도 대기 중.
   *원인은 동일* — 이미지 이름/태그/private registry secret.

4. **태그가 `latest` 일 때**
   `latest` 는 캐시가 갱신되지 않을 수 있어 운영에서는 명시적 태그 권장.
   학습 환경에서는 동작하지만, *시험에서 latest 만 사용* 은 권장 안 함.

---

## 8. 정답

직접 풀어본 뒤 비교한다.

```
solutions/
├── README.md                   ← 단계별 정답 해설
└── 01-fix-pod.yaml             ← 정답 매니페스트
```

```bash
# Pod 의 image 만 수정하는 가장 빠른 방법
kubectl -n lab-01-pod set image pod/web-server web=nginx:1.25-alpine
```
