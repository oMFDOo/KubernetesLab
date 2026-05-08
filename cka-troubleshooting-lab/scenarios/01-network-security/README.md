# Scenario 1 — Networking + Security + DNS

> **Domains:** `Service` · `NetworkPolicy` · `Ingress` · `CoreDNS`
> **Namespace:** `prod-web`
> **권장 시간:** 12 분
> **난이도:** ★★★☆☆

---

## 1. 시나리오 배경

당신은 `shop.cka.lab` 도메인으로 운영되는 이커머스 플랫폼의 SRE다. 오전
09:14, 모니터링 대시보드에 다음 알람이 동시에 발생했다.

| 시각 (KST) | 알람 | 영향 |
|---|---|---|
| 09:14 | `web-frontend → api-backend` 에러율 100% | 결제·주문 페이지 전부 5xx |
| 09:14 | `shop.cka.lab/api` HTTP 502 | 외부 트래픽 전체 실패 |
| 09:15 | `api-backend-svc` Endpoints = 0 | 서비스 디스커버리 실패 |

직전 변경 이력을 보면 신규 보안팀이 **default-deny NetworkPolicy** 를 적용
했고, 인프라팀은 **Ingress 리소스를 신규 추가** 했다. 두 변경이 합쳐지며
일련의 결함이 동시에 노출된 상태다.

### 영향 범위

- 프로덕션 트래픽 100% 다운 (SLA 99.9% 위반 임계 진입)
- Frontend → Backend 호출 / 외부 Ingress 둘 다 실패

---

## 2. 진단 힌트 (Diagnostic Hints)

> 정답을 보기 전, 아래 명령들로 직접 원인을 좁혀 본다.

### Step 1 — 서비스 디스커버리 진단

```bash
kubectl -n prod-web get svc,endpoints
kubectl -n prod-web get pods --show-labels
kubectl -n prod-web get svc api-backend-svc -o yaml | grep -A3 selector
```

> 💡 Service 의 `selector` 와 Pod 의 `labels` 가 정확히 일치하는지 비교.

### Step 2 — 네트워크 정책 진단

```bash
kubectl -n prod-web get networkpolicy
kubectl -n prod-web describe networkpolicy default-deny
```

> 💡 `default-deny` 가 모든 Ingress/Egress 를 막고 있다면, 추가 정책으로
> *허용 트래픽만* 명시해야 한다. (NetPol 은 additive)

### Step 3 — DNS 진단

```bash
FE=$(kubectl -n prod-web get pod -l app=web-frontend -o name | head -1)
kubectl -n prod-web exec $FE -- nslookup api-backend-svc      # 실패 시 Egress 53 차단
kubectl -n prod-web exec $FE -- curl -v --max-time 3 http://api-backend-svc/
```

### Step 4 — Ingress 진단

```bash
kubectl -n prod-web describe ingress web-ingress
# Backend 섹션에서 service name 이 실제 존재하는 Service 인지 확인
```

---

## 3. Tasks

### Task 1.1 — Service 엔드포인트 복구

`prod-web/api-backend-svc` 의 엔드포인트가 0개인 원인을 찾아 수정한다.

- 원인을 찾기 위해 Service 의 `spec.selector` 와 백엔드 Pod 라벨을 비교한다.
- **Service 만 수정** 한다. Pod / Deployment 라벨은 변경 금지.
- 수정 후 엔드포인트가 **2개** 표시되어야 한다.

### Task 1.2 — NetworkPolicy 추가

`web-frontend` Pod 가 `api-backend-svc:80` 으로 HTTP 호출에 성공하도록
NetworkPolicy 를 새로 추가한다.

요구사항:

- 기존 `default-deny` NetworkPolicy 는 **삭제·수정 금지**.
- 새 NetworkPolicy 는 다음 두 개로 분리해서 만든다.
  - `allow-frontend-to-backend` (frontend Pod 의 Egress 허용)
  - `allow-backend-from-frontend` (backend Pod 의 Ingress 허용)
- frontend 의 DNS 질의(UDP/TCP 53)도 허용해야 한다.
  Egress 대상은 `kube-system` 네임스페이스의 `k8s-app=kube-dns` Pod.

> ⚠️ 한쪽 NetworkPolicy 만 추가해서는 통신이 성립하지 않는다.
> NetworkPolicy 는 *Pod 단방향* 정책이며, **양쪽 Pod 모두** 통과시켜야 한다.

### Task 1.3 — Ingress 백엔드 수정

`web-ingress` 의 backend service name 을 올바른 값으로 수정한다.

- 도메인 / 경로 (`shop.cka.lab/api`) 와 IngressClass(`nginx`) 는 변경 금지.
- backend service name 만 수정한다.

---

## 4. 제약 조건 (Constraints)

| # | 제약 | 위반 시 |
|---|---|---|
| C1 | 모든 작업은 `prod-web` 네임스페이스 내에서 수행 | 다른 ns 변경 금지 |
| C2 | Pod / Deployment 라벨 변경 금지 | Service 쪽을 수정해야 함 |
| C3 | `default-deny` NetworkPolicy 삭제·수정 금지 | 추가 정책으로 해결 |
| C4 | Pod 강제 삭제(`--force --grace-period=0`) 금지 | rollout 으로 자연 적용 |
| C5 | `IngressClass`, host, path 는 변경 금지 | backend.service.name 만 수정 |

---

## 5. 검증 (Verification)

### 자동 검증 스크립트

```bash
./verify.sh
# 5개 항목 모두 PASS 면 통과
```

### 수동 검증

```bash
# (1) Service 엔드포인트 2개
kubectl -n prod-web get endpoints api-backend-svc
# Expected:
#   NAME              ENDPOINTS                       AGE
#   api-backend-svc   10.x.x.x:8080,10.x.x.x:8080   ...

# (2) frontend → backend HTTP 호출
FE=$(kubectl -n prod-web get pod -l app=web-frontend -o name | head -1)
kubectl -n prod-web exec $FE -- curl -s --max-time 3 http://api-backend-svc/
# Expected:
#   hello-from-api-backend

# (3) DNS 조회 성공
kubectl -n prod-web exec $FE -- nslookup api-backend-svc
# Expected:
#   Server:   10.96.0.10
#   Address:  10.96.0.10#53
#   Name: api-backend-svc.prod-web.svc.cluster.local
#   Address: 10.x.x.x

# (4) Ingress backend
kubectl -n prod-web describe ingress web-ingress | grep -i backend
# Expected:
#   Backends:
#   ...
#   api-backend-svc:80 (10.x.x.x:8080,10.x.x.x:8080)

# (5) default-deny 유지 확인
kubectl -n prod-web get networkpolicy default-deny
# Expected:
#   NAME           POD-SELECTOR   AGE
#   default-deny   <none>         ...
```

---

## 6. Pitfalls (자주 하는 실수)

1. **NetworkPolicy 한쪽만 작성**
   frontend 측 Egress 만 허용하면 패킷은 backend Pod 까지 도달해도 backend 의
   default-deny Ingress 에서 차단된다. 양쪽 정책 모두 필요.

2. **DNS Egress 누락**
   `default-deny` 는 DNS 도 막는다. Service 이름 resolve 가 실패하므로
   `curl http://api-backend-svc` 가 *connection refused* 가 아닌
   *could not resolve host* 로 실패한다. 이 차이로 원인을 빠르게 좁힐 수 있다.

3. **NetworkPolicy 의 `to` 와 `ports` 들여쓰기**
   `to` 와 `ports` 는 *동일 list 항목 내* 에 있어야 한다. 이를 분리하면 의미가
   달라져 트래픽이 통과하지 않는다.

4. **Ingress 만 고치고 Service / NetworkPolicy 를 안 고침**
   3개 결함이 모두 풀려야 외부 트래픽이 백엔드까지 도달한다.

5. **Service selector 를 Pod 라벨에 맞추는 대신 Pod 라벨을 Service 에 맞춤**
   제약 C2 위반. 항상 *어느 쪽이 변경 가능한가* 를 먼저 확인한다.

---

## 7. 학습 포인트

- **NetworkPolicy 는 additive (허용 정책)**: deny 정책과 함께 쓰면 *허용 화이트리스트*가 된다.
- **단방향 정책 모델**: Ingress 는 수신측, Egress 는 송신측에서 별도로 정의해야 한다.
- **DNS 는 별도 트래픽**: Service 호출 시 항상 DNS 가 선행. Egress 에서 53/UDP+TCP 허용 필수.
- **Service 디버깅 순서**: Pod Ready → Pod 라벨 → Service selector → Endpoints 객체.
- **Ingress 디버깅**: `describe ingress` 의 `Backends` 섹션이 *실제 매핑된 endpoint* 를 보여준다.

---

## 8. 정답

직접 풀어본 뒤 다음 디렉토리에서 정답과 비교한다.

```
solutions/
├── README.md                              ← 단계별 정답 해설
├── 01-fix-service-selector.yaml           ← Task 1.1
├── 02-allow-frontend-to-backend.yaml      ← Task 1.2
└── 03-fix-ingress.yaml                    ← Task 1.3
```

```bash
# 정답 매니페스트 일괄 적용
kubectl apply -f solutions/
# Service selector 는 patch 가 더 안전 (solutions/README.md 참고)
```
