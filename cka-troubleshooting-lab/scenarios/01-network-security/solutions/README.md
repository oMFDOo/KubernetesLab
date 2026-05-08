# Scenario 1 — Solutions

> 직접 풀어 본 뒤 비교한다. 이 문서는 *왜* 그렇게 풀었는지에 초점을 둔다.

---

## Task 1.1 — Service selector 오타 수정

### 진단

```bash
kubectl -n prod-web get endpoints api-backend-svc
# ENDPOINTS = <none> → Pod 가 없거나 selector 가 안 맞음

kubectl -n prod-web get pod -l app=api-backend
# Pod 2개 Running 1/1 — Pod 는 정상

kubectl -n prod-web get svc api-backend-svc -o jsonpath='{.spec.selector}'
# {"app":"api-backennd","tier":"backend"} ← 'api-backennd' 오타
```

### 수정

#### Option A — 매니페스트 적용

```bash
kubectl apply -f 01-fix-service-selector.yaml
```

#### Option B — patch (시험에서 빠름)

```bash
kubectl -n prod-web patch svc api-backend-svc --type=json \
  -p='[{"op":"replace","path":"/spec/selector/app","value":"api-backend"}]'
```

### 검증

```bash
kubectl -n prod-web get endpoints api-backend-svc
# api-backend-svc   10.x.x.x:8080,10.x.x.x:8080
```

---

## Task 1.2 — NetworkPolicy 추가

### 핵심 원리

- `default-deny` 가 모든 Ingress / Egress 를 차단 중.
- NetworkPolicy 는 **additive**: 같은 Pod 에 매칭되는 정책의 *허용 규칙*이 합쳐짐.
- frontend → backend 통신을 위해 **세 가지 허용**이 필요:
  1. frontend Pod 의 backend:8080 송신 (Egress)
  2. backend Pod 의 frontend 수신 (Ingress)
  3. frontend Pod 의 DNS(53) 송신 (Egress)

### 적용

```bash
kubectl apply -f 02-allow-frontend-to-backend.yaml
```

### 검증

```bash
FE=$(kubectl -n prod-web get pod -l app=web-frontend -o name | head -1)

# DNS 동작
kubectl -n prod-web exec $FE -- nslookup api-backend-svc

# HTTP 호출
kubectl -n prod-web exec $FE -- curl -s --max-time 3 http://api-backend-svc/
# hello-from-api-backend
```

### 흔한 함정

- **DNS 누락**: `curl: could not resolve host` 가 뜨면 DNS Egress 가 빠진 것.
- **양방향 정책 누락**: `curl: connection timed out` 이면 한쪽 정책만 추가된 것.
- **`namespaceSelector` 라벨**: K8s 1.22+ 부터 `kubernetes.io/metadata.name` 이 자동 부여되므로 이 라벨로 kube-system 을 식별할 수 있다.

---

## Task 1.3 — Ingress backend 수정

### 진단

```bash
kubectl -n prod-web describe ingress web-ingress | head -30
# Backends:
#   /api    api-backend-service:80   (<error: endpoints "api-backend-service" not found>)
```

### 수정

```bash
kubectl apply -f 03-fix-ingress.yaml
# 또는
kubectl -n prod-web patch ingress web-ingress --type=json \
  -p='[{"op":"replace","path":"/spec/rules/0/http/paths/0/backend/service/name","value":"api-backend-svc"}]'
```

### 검증

```bash
kubectl -n prod-web describe ingress web-ingress | grep -A5 Backends
# Backends:
#   /api    api-backend-svc:80   (10.x.x.x:8080,10.x.x.x:8080)
```

---

## 전체 자동 적용

```bash
# solutions/ 디렉토리에서
kubectl apply -f .
../verify.sh           # 5/5 PASS 확인
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| Service Endpoints | Service.selector 와 일치하는 Ready Pod IP 를 자동 수집 |
| NetworkPolicy additive | 같은 Pod 매칭 정책의 *허용 규칙* 합집합 |
| 양방향성 | Egress 와 Ingress 는 별개. 양쪽 모두 통과해야 트래픽 성립 |
| DNS Egress | Service 호출 = DNS + TCP. default-deny 환경에서 53 허용 필수 |
| Ingress Backend 검증 | `describe ingress` 의 `Backends` 섹션 = 실제 Endpoint 매핑 |
