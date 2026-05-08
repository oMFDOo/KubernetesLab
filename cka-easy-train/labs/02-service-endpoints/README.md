# Lab 02 — Service Endpoints 0개

> **Domain:** Networking (Service)
> **Namespace:** `lab-02-svc`
> **결함 수:** 1
> **권장 시간:** 5 분
> **난이도:** ★☆☆

---

## 1. 시나리오 배경

`frontend-svc` Service 가 떠 있고 Pod 도 3개 다 `Running` 인데, 다른 Pod 에서
`curl http://frontend-svc/` 를 하면 **timeout** 이 난다. 사수가 말한다.

> *"Endpoint 가 비어 있을 때 가장 먼저 의심해야 할 게 뭐죠?"*

---

## 2. 학습 목표

- **Service ↔ Endpoints ↔ Pod** 관계 이해
- `kubectl get endpoints` 가 *Service 디버깅의 출발점* 임을 익힘
- `selector` 와 Pod `labels` 의 정확 일치 검증
- `kubectl get pod -L <label>` / `--show-labels` 활용

---

## 3. 진단 힌트

### Step 1 — Service 와 Endpoints 동시에 조회

```bash
kubectl -n lab-02-svc get svc,endpoints
```

> 💡 출력 예시:
> ```
> NAME                   TYPE        CLUSTER-IP      ...
> service/frontend-svc   ClusterIP   10.96.x.x       ...
>
> NAME                     ENDPOINTS   AGE
> endpoints/frontend-svc   <none>      1m   ← ENDPOINTS 가 비어 있음
> ```
> Endpoints 가 비어 있다는 것은 *어떤 Pod 도 selector 에 매칭되지 않았다* 는 뜻.

### Step 2 — Pod 가 정말 Ready 인지 확인

```bash
kubectl -n lab-02-svc get pod
# READY 1/1 인지 확인. NotReady Pod 는 Endpoints 에서 제외됨.
```

### Step 3 — Service selector 와 Pod label 비교

```bash
# Service 의 selector
kubectl -n lab-02-svc get svc frontend-svc -o jsonpath='{.spec.selector}'
# {"app":"frontend","tier":"webby"}    ← 'webby' ?

# Pod 의 라벨
kubectl -n lab-02-svc get pod --show-labels
# 라벨에 tier=web 이 있는지 확인
```

> 💡 selector 의 모든 키-값이 *완전히* 일치해야 한다. 한 글자만 달라도 매칭 X.

### Step 4 — selector 로 Pod 직접 조회

```bash
kubectl -n lab-02-svc get pod -l app=frontend,tier=webby
# No resources found    ← selector 가 잘못됐다는 직접 증거

kubectl -n lab-02-svc get pod -l app=frontend,tier=web
# Pod 3개가 출력됨    ← 이게 맞는 라벨
```

---

## 4. Tasks

### Task 2.1 — Service selector 수정

`frontend-svc` 의 `selector` 를 Pod 라벨과 일치하도록 수정한다.

요구사항:
- Pod / Deployment 라벨은 변경 금지 (Service 측만 수정)
- `selector.app=frontend` 는 그대로 유지
- `selector.tier` 만 정상값으로 변경

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-02-svc` 네임스페이스 안에서만 작업 |
| C2 | Pod / Deployment 의 라벨 변경 금지 |
| C3 | Service 이름 `frontend-svc` 유지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
```

### 수동 검증

```bash
# (1) Endpoints 3개
kubectl -n lab-02-svc get endpoints frontend-svc
# Expected:
#   NAME           ENDPOINTS                              AGE
#   frontend-svc   10.x.x.x:80,10.x.x.x:80,10.x.x.x:80   ...

# (2) ClusterIP 호출 성공
kubectl -n lab-02-svc run test --rm -it --restart=Never \
  --image=curlimages/curl:8.10.1 -- curl -s http://frontend-svc/ | head -3
# Expected: nginx 의 환영 페이지 HTML
```

---

## 7. 흔한 함정

1. **Endpoints 가 아닌 Service 만 보고 판단**
   `kubectl get svc` 만 보면 정상으로 보인다. 항상 **Endpoints 를 함께 확인**.

2. **Pod 가 NotReady (`0/1`) 일 때**
   Pod 가 Ready 상태가 아니면 selector 가 일치해도 Endpoints 에서 제외된다.
   readinessProbe 결함으로 의심을 옮긴다.

3. **`endpointslice` 와 `endpoints` 차이**
   K8s 1.21+ 부터 EndpointSlice 가 기본. `kubectl get endpoints` 는 호환 view.
   더 정확히 보려면 `kubectl get endpointslice`.

4. **selector 의 *모든* key 가 일치해야 함**
   Service selector 는 *AND* 연산. `app=frontend AND tier=web` 둘 다 맞아야 한다.

---

## 8. 정답

```
solutions/
├── README.md
└── 01-fix-service.yaml
```
