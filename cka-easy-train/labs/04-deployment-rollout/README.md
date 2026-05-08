# Lab 04 — Deployment Rolling Update 멈춤

> **Domain:** Workload (Deployment / Probe)
> **Namespace:** `lab-04-deploy`
> **결함 수:** 2
> **권장 시간:** 8 분
> **난이도:** ★★☆

---

## 1. 시나리오 배경

`app-server` Deployment 의 새 버전 롤아웃이 **30분째 멈춰** 있다.
RollingUpdate 전략이 `maxUnavailable=0, maxSurge=1` 로 설정되어 있어서
*새 Pod 가 모두 Ready 되기 전엔 기존 Pod 를 죽이지 않는* 구조이다.

> *"롤아웃이 진행 중인데 끝나질 않아요. `kubectl rollout status` 가 영원히
> 대기 상태입니다."*

---

## 2. 학습 목표

- `RollingUpdate.maxUnavailable=0` 의 의미와 함정
- `kubectl rollout status` / `kubectl rollout history` / `kubectl rollout undo`
- `readinessProbe` 가 *롤아웃 진행 조건* 임을 이해
- `kubectl describe pod` 의 두 가지 신호 — `ImagePullBackOff` + `Readiness probe failed`
- Deployment patch 의 두 가지 방식: `strategic` vs `json`

> 💡 이 랩의 두 결함 (이미지 태그 + readinessProbe) 은 **하나만 고치면 통과
> 하지 않는다**. 진단을 잘못 좁혀서 한쪽만 고치는 흔한 실수를 직접 겪어 본다.

---

## 3. 진단 힌트

### Step 1 — Rollout 상태

```bash
kubectl -n lab-04-deploy rollout status deploy/app-server --timeout=10s
# error: deployment "app-server" exceeded its progress deadline   ← 멈춤
```

### Step 2 — 어떤 Pod 가 어떤 상태인지

```bash
kubectl -n lab-04-deploy get pod
# NAME                          READY   STATUS              RESTARTS   AGE
# app-server-OLD-xxx            1/1     Running             0          2h     ← 기존 (Ready)
# app-server-NEW-yyy            0/1     ImagePullBackOff    0          5m     ← 새 (Ready X)
```

> 💡 `maxUnavailable=0` 이라 OLD 는 안 죽고 NEW 가 안 떠서 **3개 -> 4개** 로 늘어 있는 상태.

### Step 3 — describe 로 두 가지 결함을 동시에 확인

```bash
kubectl -n lab-04-deploy describe pod -l app=app-server | tail -30
```

> 💡 Events 에서 **두 종류의 경고** 를 모두 본다:
> ```
> Warning  Failed             Failed to pull image "nginx:1.25-typo"
> Warning  Unhealthy          Readiness probe failed: HTTP probe failed with statuscode: 404
> ```
> 한쪽만 고치면 다른 쪽이 여전히 막는다.

### Step 4 — 현재 spec 의 의심 필드를 한 줄로

```bash
kubectl -n lab-04-deploy get deploy app-server -o yaml \
  | grep -E 'image:|path:|port:'
#       image: nginx:1.25-typo
#         path: /ready
#         port: 80
```

---

## 4. Tasks

### Task 4.1 — 이미지 태그 수정

`app-server` 의 컨테이너 이미지 태그를 정상값으로 변경한다.
- `nginx:1.25-typo` → `nginx:1.25-alpine`

### Task 4.2 — readinessProbe path 수정

`readinessProbe.httpGet.path` 를 nginx 가 실제 응답하는 경로로 변경한다.
- `/ready` → `/` (nginx 기본 페이지)
- `port: 80` 은 그대로 유지

### Task 4.3 — 새 ReplicaSet 이 정상 롤아웃 되는지 확인

수정 후 새 Pod 3개가 Ready 가 되어야 OLD ReplicaSet 이 자연스럽게 0 으로 줄어든다.

```bash
kubectl -n lab-04-deploy rollout status deploy/app-server
# deployment "app-server" successfully rolled out
```

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-04-deploy` 네임스페이스 안에서만 작업 |
| C2 | replicas (3) 와 RollingUpdate 전략(maxSurge=1, maxUnavailable=0) 유지 |
| C3 | Deployment 이름 `app-server` 유지 |
| C4 | Pod 강제 삭제 금지 — *자연 rollout* 으로만 진행 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
```

### 수동 검증

```bash
# (1) Rollout 완료
kubectl -n lab-04-deploy rollout status deploy/app-server --timeout=60s
# Expected: deployment "app-server" successfully rolled out

# (2) Deployment 3/3 Ready
kubectl -n lab-04-deploy get deploy app-server
# Expected: READY=3/3, AVAILABLE=3

# (3) ReplicaSet 정리됨 (OLD 가 0/0/0)
kubectl -n lab-04-deploy get rs
# Expected: 새 RS 만 3/3/3, 이전 RS 는 0/0/0

# (4) Pod HTTP 응답 (선택)
POD=$(kubectl -n lab-04-deploy get pod -l app=app-server -o name | head -1)
kubectl -n lab-04-deploy exec $POD -- curl -s -o /dev/null -w '%{http_code}\n' http://localhost/
# Expected: 200
```

---

## 7. 흔한 함정

1. **`maxUnavailable=0` 환경에서 한쪽만 고치기**
   이미지만 고쳐도 readinessProbe 가 실패하면 *Ready 0/1* 이라 롤아웃이 진행
   안 된다. 두 결함을 *같이* 고쳐야 한다.

2. **`kubectl rollout undo` 로 도망치기**
   undo 는 *이전 정상 버전* 이 있을 때만 의미가 있다. 처음부터 결함 매니페스트
   였다면 undo 해도 같은 결함으로 돌아간다.

3. **Pod 직접 삭제로 강제 진행**
   `maxUnavailable=0` 위반이며 Deployment Controller 가 다시 만든 Pod 도
   여전히 결함이 있다. 결함을 *원본 spec* 에서 고쳐야 한다.

4. **`set image` 후 readinessProbe 를 잊음**
   `kubectl set image` 는 이미지만 바꾸고 다른 결함은 그대로 둔다. 두 결함을
   동시에 고치려면 `kubectl patch` 또는 매니페스트 적용이 안전.

---

## 8. 정답

```
solutions/
├── README.md                       ← 단계별 정답 해설
└── 01-fix-deployment.yaml          ← 두 결함 동시에 수정
```
