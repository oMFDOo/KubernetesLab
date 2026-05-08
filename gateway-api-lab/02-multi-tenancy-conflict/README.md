# Phase 2: 팀 간 라우팅 충돌 방어 (Multi-tenancy)

## 📖 시나리오

NovaTech가 커지면서 팀이 둘로 나뉘었다.
- **frontend-team**: BFF(Backend-for-Frontend) 운영. `/api`로 들어오는 트래픽을 받음.
- **backend-team**: 결제·주문 핵심 도메인. 새로 합류한 신입이 첫 PR을 올림.

신입은 README를 안 읽고 자기 서비스도 `/api`에 매달려고 한다 (frontend가 이미 차지한 path).
게다가 backend Service 이름을 `payment-svc`로 적었는데, 실제 Service는 `payment-service`다.
**두 가지 실수가 한꺼번에 들어간 PR**이 머지되면 어떻게 되는가?

Ingress라면? 아무도 모르게 한쪽이 다른 쪽을 덮어쓴다 (또는 controller-specific tie-break).
Gateway API라면? **Status 필드가 즉시 빨간불을 켠다**. 이번 단계에서 둘 다 직접 본다.

---

## 🧠 개념 튜토리얼: Gateway API의 충돌 처리 원칙

### 원칙 1) 라우팅 매칭 충돌 (같은 path를 둘이 노릴 때)

Gateway API spec은 **deterministic tie-break 규칙**을 명시한다:

1. Path match가 더 specific한 쪽이 이긴다 (예: `/api/payment` > `/api`).
2. 같으면 **HTTPRoute의 creation timestamp가 더 오래된 쪽**이 이긴다.
3. 그것도 같으면 **{namespace}/{name} 알파벳 순**으로 빠른 쪽이 이긴다.

→ "랜덤하지 않다", "선착순이다" — 운영자가 예측 가능하다.

### 원칙 2) BackendRef 검증 — ResolvedRefs (자동 감지 ✓)

`backendRefs`에 적은 Service가 존재하지 않으면:

```yaml
Status:
  Parents:
    - Conditions:
      - Type: ResolvedRefs
        Status: False
        Reason: BackendNotFound
        Message: "Service backend-team/payment-svc not found"
```

이 경우는 **ResolvedRefs=False로 즉시 감지됩니다.** ✅

---

### 원칙 3) 라우팅 경로 충돌 처리 — Tie-break (자동 감지 ❌)

그런데 **두 HTTPRoute가 같은 hostname + path를 노렸을 때**는 어떻게 될까?

Gateway API Spec에는 명시적인 tie-break 규칙이 있습니다:

```
1. Path specificity가 더 구체적인 것이 우선
   /api/payment > /api > /
   
2. path가 동일하면 HTTPRoute creation timestamp가 빠른 것이 우선
   (즉, 먼저 배포된 것이 이김)
   
3. 둘 다 동일하면 {namespace}/{name} 알파벳 순
```

**하지만 이 tie-break는 둘 다 `Accepted: True`로 표시됩니다.**

→ 결과: 후배포 HTTPRoute는 Accepted=True이지만 실제 트래픽은 못 받습니다.
→ **또 다른 형태의 silent failure**입니다.

### 원칙 3) Listener level 충돌 (Gateway 자원 보호)

만약 두 팀이 같은 hostname을 쓰려 한다면 (예: 둘 다 `*.novatech.local`을 listener로 잡음),
Listener 단계에서 `Conflicted: True`가 뜬다. 본 랩에서는 hostname은 같이 쓰지만 listener는 하나만 두므로
이 케이스는 시연하지 않는다.

---

## 📋 요구사항 명세 (체크리스트)

- [x] `nginx-gateway` 네임스페이스에 새 Gateway `team-gateway` 배포 (hostname `app.novatech.local`).
- [x] `frontend-team` NS에 정상 HTTPRoute 배포 (`/api`, frontend-svc → 정상).
- [x] `backend-team` NS에 **고의로 결함 있는** HTTPRoute 배포:
  - 실수 ①: 같은 hostname에 같은 path `/api` 점유 시도 (frontend와 충돌).
  - 실수 ②: backendRefs.name에 `payment-svc-typo`라는 존재하지 않는 Service 참조.
- [x] `kubectl describe`로 백엔드 팀 HTTPRoute의 `ResolvedRefs: False` 확인.
- [x] curl로 어느 쪽이 실제 트래픽을 가져가는지 확인 (creation timestamp가 빠른 frontend가 이김).
- [x] 백엔드 팀 YAML 수정 — path를 `/payment`로, service 이름을 `payment-service`로 → 두 라우트 공존.

---

## 🚀 실행 절차

### 1) 배포 (frontend 먼저, 그 다음 backend)

```bash
cd /home/mfdo/k8s_study/gateway-api-lab/02-multi-tenancy-conflict

# Frontend 팀의 정상 라우팅을 먼저 배포 (creation timestamp 선점)
kubectl apply -f 01-frontend-team.yaml

# NGF 데이터플레인 서비스를 NodePort 30081로 패치 (Phase 1과 동일 포트 재사용)
SVC=$(kubectl -n nginx-gateway get svc -l "gateway.networking.k8s.io/gateway-name=team-gateway" -o jsonpath='{.items[0].metadata.name}')
kubectl -n nginx-gateway patch svc "$SVC" --type='merge' -p '{"spec":{"type":"NodePort","ports":[{"name":"http","port":80,"targetPort":80,"nodePort":30081,"protocol":"TCP"}]}}'

# 약 5초 텀을 주고 backend의 결함 라우팅 배포
sleep 5
kubectl apply -f 02-backend-team-conflict.yaml
```

> ⚠️ Phase 1을 정리하지 않았다면 NodePort 30081이 이미 다른 Service에 잡혀있을 수 있다.
> 충돌 시 `kubectl delete -f ../01-gateway-migration/` 로 정리하고 재시도.

### 2) 검증 ① — backend HTTPRoute의 Status 확인 (backendRef 오타)

초기 상태: `backendRefs.name: "payment-svc-typo"` (존재하지 않는 Service)

```bash
kubectl describe httproute -n backend-team payment-route
```

출력:
```yaml
- Type: Accepted          Status: True       ← 라우트 spec은 valid함
- Type: ResolvedRefs      Status: False      ← 하지만 backend Service를 못 찾음 ✓
  Reason: BackendNotFound
  Message: 'spec.rules[0].backendRefs[0].name: Not found: "payment-svc-typo"'
```

**이 부분은 Gateway API가 즉시 감지합니다.** ✅ Ingress와는 다릅니다.

### 2-2) 검증 ① 계속 — backend HTTPRoute의 Status (경로 충돌)

Service 이름을 `payment-service`로 수정한 후:

```bash
kubectl patch httproute -n backend-team payment-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/backendRefs/0/name", "value": "payment-service"}
]'
```

다시 describe:
```yaml
- Type: Accepted          Status: True       ← 라우트가 valid함 (맞음)
- Type: ResolvedRefs      Status: True       ← Service도 존재함 (맞음) ✓
```

**그런데 여기서 놀라운 일이 일어납니다.**

frontend-route와 payment-route는 **같은 hostname + 같은 path (`/api`)**를 가지고 있습니다:

```bash
# frontend-team
hostnames: ["app.novatech.local"]
matches.path.value: "/api"

# backend-team  
hostnames: ["app.novatech.local"]
matches.path.value: "/api"     ← 동일!
```

하지만 **둘 다 Accepted: True, ResolvedRefs: True**입니다.

→ **경로 충돌은 ResolvedRefs로 감지되지 않습니다.** (silent failure의 다른 형태)

#### 왜 이런 일이?

Gateway API Spec은 경로 충돌을 **에러로 처리하지 않고 tie-break 규칙으로 처리**합니다:

```
creation timestamp 비교:
  frontend-route: 2026-05-05T01:47:18Z
  payment-route:  2026-05-05T01:47:51Z  ← 33초 나중
  
결과: frontend-route가 /api를 가져감
      payment-route는 /api에 매칭되지 않음 (traffic 0%)
      
둘 다 Accepted: True
  → "스펙상으로는 valid하다"는 의미 (충돌 감지 안 함)
```

### 3) 검증 ② — 실제 트래픽은 누구에게 가는가?

```bash
# 두 라우트가 같은 path를 놨을 때, 누가 응답하는가?
curl -s --resolve app.novatech.local:8081:127.0.0.1 \
  http://app.novatech.local:8081/api/test
```

응답 본문(echo-server JSON)을 보면:

```json
{
  "host": "frontend-svc",     ← frontend-route가 이겼다!
  "method": "GET",
  ...
}
```

**creation timestamp가 빠른 frontend-route가 `/api`를 전부 가져갑니다.**

payment-route는:
- Status: Accepted=True ✓ (문제없는 것처럼 보임)
- Status: ResolvedRefs=True ✓ (backend도 존재)
- **실제 traffic: 0% ❌** (하지만 status에는 안 드러남)

### 4) 검증 ③ — 충돌 감지 방법 (automatic vs manual)

Gateway API **자동으로는** path 충돌을 감지하지 않습니다.
수동으로 확인하는 방법:

```bash
# 모든 HTTPRoute의 hostname + path 조합 확인
kubectl get httproute -A -o json | jq -r '.items[] | 
  select(.spec.hostnames != null) |
  {ns: .metadata.namespace, name: .metadata.name, hostname: .spec.hostnames[0], path: .spec.rules[0].matches[0].path.value}'

# 출력:
# {
#   "ns": "frontend-team",
#   "name": "frontend-route",
#   "hostname": "app.novatech.local",
#   "path": "/api"
# }
# {
#   "ns": "backend-team",
#   "name": "payment-route",
#   "hostname": "app.novatech.local",
#   "path": "/api"      ← 동일!
# }
```

이렇게 **수동으로 조사**해야 합니다. (Ingress와 동일하게 silent failure)

### 5) 신입 PR을 올바르게 고치기

이제 backend 팀이 문제를 해결합니다:

**문제 1** (이미 수정함): Service 이름 오타 `payment-svc-typo` → `payment-service`
→ ResolvedRefs가 False에서 True로 바뀜 ✓ (Gateway API가 감지함)

**문제 2**: path 충돌 `/api` → `/payment`로 변경

```bash
# path를 /api → /payment로 변경
kubectl patch httproute -n backend-team payment-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/matches/0/path/value", "value": "/payment"}
]'
```

이제 두 라우트가 **정상적으로 공존**합니다:

```bash
# frontend의 /api는 frontend-svc로
curl -s --resolve app.novatech.local:8081:127.0.0.1 \
  http://app.novatech.local:8081/api/test | jq '.host'
# 출력: "frontend-svc" ✓

# backend의 /payment는 payment-service로
curl -s --resolve app.novatech.local:8081:127.0.0.1 \
  http://app.novatech.local:8081/payment/checkout | jq '.host'
# 출력: "payment-service" ✓
```

**이제 둘 다 자신의 트래픽을 정상적으로 받습니다.**

---

## ✅ 채점 포인트 (Self-Check)

1. **Accepted와 ResolvedRefs는 왜 분리되어 있는가?**
   - Accepted: spec이 schema-valid한가?
   - ResolvedRefs: backendRef가 실제로 존재하는가?
   - 두 가지 다른 종류의 검증이므로 분리됨.

2. **경로 충돌(path collision)이 감지되지 않는 이유는?**
   - Gateway API Spec은 "충돌은 tie-break로 처리한다"고 명시함
   - tie-break는 deterministic하지만 status로 표면화되지 않음
   - **이것도 또 다른 형태의 silent failure**

3. **tie-break의 3가지 룰을 순서대로 말하라.**
   - Path specificity (더 구체적인 path가 우선)
   - HTTPRoute creation timestamp (더 오래된 것이 우선)
   - {namespace}/{name} 알파벳 순 (최후의 수단)

4. **이 상황을 Ingress로 했다면 어떻게 됐을까?**
   - Ingress도 path 충돌을 "controller-specific tie-break"로 처리
   - 역시 status feedback 없음 = silent failure
   - 차이점: Gateway API는 backendRef 오타는 잡음, Ingress는 안 잡음

5. **경로 충돌을 자동으로 감지하려면 어떻게 할까?**
   - Validation webhook 구현 (K8s 표준 way)
   - 모든 HTTPRoute를 쿼리해서 hostname+path 조합을 비교
   - 중복 발견 시 생성 거부
   - Gateway API 자체는 이 기능을 제공하지 않음

---

## 🧹 정리 (Phase 2만)

```bash
kubectl delete -f 02-backend-team-conflict.yaml
kubectl delete -f 01-frontend-team.yaml
kubectl delete ns frontend-team backend-team
```
