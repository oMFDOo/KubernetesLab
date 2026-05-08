# Lab 07 — NetworkPolicy + DNS (캡스톤)

> **Domain:** Networking + Security
> **Namespace:** `lab-07-netpol`
> **결함 수:** 3 (양방향 NetPol + DNS)
> **권장 시간:** 10 분
> **난이도:** ★★★

---

## 1. 시나리오 배경

보안 팀이 `lab-07-netpol` 네임스페이스에 **`default-deny` NetworkPolicy** 를
적용했다. 이제부터는 *허용 정책을 명시적으로 추가* 해야 트래픽이 흐른다.

요구사항:

- `frontend` Pod 가 `backend-svc:80` 으로 HTTP 호출에 성공해야 한다.
- `default-deny` 는 *유지* 해야 한다 (보안 정책상 삭제 불가).
- 호출 시 Service 이름으로 DNS 조회가 가능해야 한다.

> *"왜 curl 이 hostname 을 못 찾지?"* — 이 메시지가 떠오른다면 정상.
> 이 랩의 핵심은 **DNS 도 Egress 트래픽** 이라는 사실이다.

---

## 2. 학습 목표

- **NetworkPolicy 는 additive** — deny 정책 옆에 *허용 화이트리스트* 를 더한다
- **단방향 정책 모델** — Ingress / Egress 를 *각각의 Pod* 측에서 따로 정의
- **DNS 가 막히면 무엇이 일어나는가** — `could not resolve host` 의 신호
- `kubectl exec` 로 *netshoot* 컨테이너에서 직접 진단하는 법
- 이전 6개 랩에서 익힌 진단 흐름의 **종합 적용**

---

## 3. 진단 힌트

### Step 1 — 무엇이 막혀 있는가?

```bash
NS=lab-07-netpol
FE=$(kubectl -n $NS get pod -l app=frontend -o name | head -1)

# DNS 조회
kubectl -n $NS exec $FE -- nslookup backend-svc
# ;; connection timed out; no servers could be reached    ← DNS 트래픽도 차단됨

# HTTP 호출
kubectl -n $NS exec $FE -- curl -v --max-time 3 http://backend-svc/
# curl: (6) Could not resolve host: backend-svc            ← DNS 실패
# 또는 (28) Connection timed out                            ← DNS 풀린 뒤의 신호
```

> 💡 두 메시지의 차이:
> - `Could not resolve host` = **DNS** 가 차단됨
> - `Connection timed out`   = DNS 는 풀렸지만 backend 까지 도달 못 함

### Step 2 — 현재 NetworkPolicy 확인

```bash
kubectl -n $NS get netpol
# NAME           POD-SELECTOR   AGE
# default-deny   <none>         5m

kubectl -n $NS describe netpol default-deny
# spec.podSelector = {} → ns 안의 모든 Pod 가 대상
# spec.policyTypes = Ingress, Egress → 양방향 차단
```

### Step 3 — 허용해야 할 트래픽 3가지

```
    [frontend Pod]                    [backend Pod]
         │                                  ▲
         │ (1) Egress to backend:8080       │
         │ ───────────────────────────────▶ │
         │                                  │
         │ (2) Ingress from frontend ◀──────┘
         │
         │ (3) Egress to kube-dns:53 (kube-system 의 CoreDNS)
         └──────▶ [CoreDNS]
```

세 가지를 모두 허용해야 한다. **하나라도 빠지면 통신 불성립**.

### Step 4 — kube-dns Pod 의 라벨 확인 (NetPol 작성 전 필수)

```bash
kubectl -n kube-system get pod -l k8s-app=kube-dns
# 보통 CoreDNS Pod 가 'k8s-app=kube-dns' 라벨로 떠 있음

kubectl get ns kube-system --show-labels
# kubernetes.io/metadata.name=kube-system   ← 1.22+ 자동 부여 라벨
```

---

## 4. Tasks

### Task 7.1 — `allow-frontend-to-backend` NetworkPolicy 생성

`frontend` Pod 의 *Egress* 만 허용하는 정책. 두 가지 대상이 필요:

1. backend Pod 의 8080 포트 (TCP)
2. kube-dns Pod 의 53 포트 (UDP + TCP)

### Task 7.2 — `allow-backend-from-frontend` NetworkPolicy 생성

`backend` Pod 의 *Ingress* 를 허용. frontend 라벨을 가진 Pod 로부터의 8080 만 허용.

### Task 7.3 — `default-deny` 는 그대로 유지

`default-deny` NetworkPolicy 를 삭제하거나 수정하지 않는다.
(NetworkPolicy 는 *additive* 이므로 추가 정책으로 화이트리스트만 만들면 OK)

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-07-netpol` 네임스페이스 안에서만 작업 |
| C2 | `default-deny` NetworkPolicy 삭제·수정 금지 |
| C3 | 새 NetworkPolicy 이름은 `allow-frontend-to-backend`, `allow-backend-from-frontend` 로 정확히 |
| C4 | Pod / Deployment / Service 변경 금지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
```

### 수동 검증

```bash
NS=lab-07-netpol
FE=$(kubectl -n $NS get pod -l app=frontend -o name | head -1)

# (1) DNS 동작
kubectl -n $NS exec $FE -- nslookup backend-svc
# Expected: backend-svc.lab-07-netpol.svc.cluster.local 의 A 레코드

# (2) HTTP 호출 성공
kubectl -n $NS exec $FE -- curl -s --max-time 3 http://backend-svc/
# Expected: hello-from-backend

# (3) 정책 3개 모두 존재
kubectl -n $NS get netpol
# Expected:
#   NAME                          POD-SELECTOR     AGE
#   allow-backend-from-frontend   app=backend      ...
#   allow-frontend-to-backend     app=frontend     ...
#   default-deny                  <none>           ...
```

---

## 7. 흔한 함정

### (1) DNS Egress 누락 — 가장 흔한 실수

```bash
kubectl -n $NS exec $FE -- curl http://backend-svc/
# curl: (6) Could not resolve host: backend-svc
```

→ Service 이름을 IP 로 바꾸지 못함. **Egress UDP/TCP 53 → kube-dns 허용** 추가.

### (2) 한쪽만 허용 — Ingress 또는 Egress 누락

```bash
kubectl -n $NS exec $FE -- curl http://backend-svc/
# curl: (28) Connection timed out
```

→ DNS 는 풀렸지만 backend 까지 못 도달. backend Pod 의 *Ingress* 정책도 추가.

### (3) `to` / `ports` 들여쓰기

NetworkPolicy 에서 `to` 와 `ports` 는 *동일 list 항목 내* 에 있어야 같이
적용된다. 분리하면 *모든 to 에 대해 모든 port 허용* 의 의미가 되어 의도와
달라진다. (보안적으로 더 느슨해질 수 있음)

```yaml
# ✅ 의도한 대로 — backend:8080 만 허용
egress:
  - to:
      - podSelector: { matchLabels: { app: backend } }
    ports:
      - protocol: TCP
        port: 8080

# ❌ 의도와 다름 — backend 외 모든 to 에 대해 8080 허용 + DNS 추가 시 의미가 꼬임
egress:
  - to:
      - podSelector: { matchLabels: { app: backend } }
  - ports:
      - protocol: TCP
        port: 8080
```

### (4) `namespaceSelector` 라벨

K8s 1.22+ 에서는 모든 namespace 에 자동으로 `kubernetes.io/metadata.name=<ns>`
라벨이 붙는다. kube-system 을 식별할 때 이 라벨을 사용한다.

### (5) CNI 플러그인이 NetworkPolicy 를 지원하지 않을 때

기본 `kindnet` 같은 일부 CNI 는 NetworkPolicy 를 *시행* 하지 않는다. 이 경우
정책을 만들어도 트래픽이 그대로 흐른다. *시행되는 환경* 인지 먼저 확인:

```bash
kubectl get pods -n kube-system | grep -E 'calico|cilium|weave'
# 이 중 하나가 보이면 NetworkPolicy 가 실제로 적용되는 환경
```

학습 목적상 정책 작성을 연습할 수 있고, 실제 차단 검증이 안 되면 매니페스트
구조만 정확히 익힌 뒤 다음 랩으로 넘어간다.

---

## 8. 정답

```
solutions/
├── README.md
├── 01-allow-frontend-to-backend.yaml
└── 02-allow-backend-from-frontend.yaml
```

```bash
kubectl apply -f solutions/
./verify.sh
```

---

## 졸업 — 다음 단계

이 캡스톤을 풀었다면 같은 저장소의
[`../../../cka-troubleshooting-lab/`](../../../cka-troubleshooting-lab/README.md)
로 이동한다. 본 랩의 패턴이 *Ingress + Service selector + 외부 도메인* 까지
확장된 실전 시나리오 3개가 기다린다.
