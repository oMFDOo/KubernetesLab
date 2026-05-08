# Phase 1: Gateway API로 마이그레이션 + Status 검증

## 📖 시나리오

Phase 0에서 어노테이션 오타로 한 시간을 날렸다.
NovaTech CTO는 "다음에 또 이런 사고 나면 안 된다"고 못박았다.
플랫폼 팀은 **Gateway API**로 표준화를 결정. 이번 단계에서:

- `shop-api`를 그대로 두고
- 라우팅 레이어를 Ingress → Gateway + HTTPRoute로 바꾸고
- CORS 같은 응답 헤더 조작을 **구조화된 filter**로 표현하고
- Status 필드로 **컨트롤러가 검증해 준 결과**를 직접 확인한다.

---

## 🧠 개념 튜토리얼: Gateway API의 핵심 3리소스

```
┌───────────────────────────────────────────────────────────┐
│ GatewayClass (cluster-scoped)                             │
│   "어떤 컨트롤러가 Gateway를 구현하는지" 선언              │
│   예: nginx (NGF가 watch함), istio, envoy 등               │
└────────────────────────┬──────────────────────────────────┘
                         │ implemented by
┌────────────────────────▼──────────────────────────────────┐
│ Gateway (namespace-scoped)                                │
│   리스너 = "어떤 hostname / port / protocol을 받을지"      │
│   인프라 팀의 영역. 누가 이 Gateway에 라우트를 붙일지       │
│   AllowedRoutes로 제어.                                    │
└────────────────────────┬──────────────────────────────────┘
                         │ attached by parentRefs
┌────────────────────────▼──────────────────────────────────┐
│ HTTPRoute (namespace-scoped)                              │
│   path / header / method 매칭, 그리고 backend 지정         │
│   filters로 헤더 조작 / redirect / rewrite 등              │
│   서비스 팀(앱 개발자)의 영역.                              │
└────────────────────────┬──────────────────────────────────┘
                         │ forwards to
┌────────────────────────▼──────────────────────────────────┐
│ Backend Service / Pod                                      │
└────────────────────────────────────────────────────────────┘
```

### Ingress와의 핵심 차이

| 구분 | Ingress | Gateway API |
|------|---------|-------------|
| 라우팅 표현 | annotation (free-form string) | 구조화된 filter (스키마 검증) |
| 리소스 분리 | 한 Ingress에 인프라+앱 설정 혼재 | Gateway(인프라) / HTTPRoute(앱) 분리 |
| 검증 결과 | 어디서도 안 알려줌 | `.status.parents[].conditions` |
| 멀티테넌시 | 어노테이션으로 우회 | `allowedRoutes`로 명시적 제어 |
| TCP/UDP/TLS | 불가 | TCPRoute / UDPRoute / TLSRoute |

---

## 📋 요구사항 명세 (체크리스트)

- [x] `shop` 네임스페이스에 동일한 백엔드(`shop-api`) 배포.
- [x] `nginx-gateway` 네임스페이스에 `Gateway` 리소스 생성 (HTTP, port 80, hostname `shop.novatech.local`).
- [x] `Gateway`의 `allowedRoutes.namespaces.from`을 `Selector`로 설정해 `novatech.io/team=shop` 라벨이 붙은 NS만 허용.
- [x] `shop` NS에 `HTTPRoute` 배포: `/api` prefix 매칭 + `ResponseHeaderModifier` filter로 CORS 헤더 추가.
- [x] `kubectl describe httproute`에서 `Accepted: True`, `ResolvedRefs: True`를 확인.
- [x] `curl -v`로 응답에 `Access-Control-Allow-Origin` 헤더가 정확히 들어오는지 확인.

---

## 🚀 실행 절차

### 1) 배포

```bash
cd /home/mfdo/k8s_study/gateway-api-lab/01-gateway-migration
bash setup.sh
```

`setup.sh`는:
1. `shop` 네임스페이스 생성 (라벨 `novatech.io/team=shop` 부여 — Gateway가 이 라벨을 본다).
2. `01-gateway-infra.yaml` 적용 → GatewayClass + Gateway.
3. NGF가 만든 LoadBalancer/NodePort 서비스를 NodePort 30081로 패치.
4. `02-httproute-main.yaml` 적용 → HTTPRoute.
5. Status가 `Accepted=True`가 될 때까지 대기.

### 2) 검증 ① — Gateway가 Programmed 됐는지

```bash
kubectl get gateway -n nginx-gateway
# NAME      CLASS   ADDRESS    PROGRAMMED   AGE
# novatech-gateway   nginx   ...   True         1m
```

`PROGRAMMED=True`가 핵심이다. 이건 NGF가 "이 Gateway 사양을 실제 데이터플레인에 반영했다"는 의미.

```bash
kubectl describe gateway -n nginx-gateway novatech-gateway
```

`Status` 섹션에서:

```yaml
Conditions:
  - Type: Accepted        Status: True   Reason: Accepted
  - Type: Programmed      Status: True   Reason: Programmed
Listeners:
  - Name: http
    Conditions:
      - Type: Accepted    Status: True
      - Type: Programmed  Status: True
      - Type: ResolvedRefs Status: True
    AttachedRoutes: 1   ← HTTPRoute 1개가 붙었다
```

> 💡 `AttachedRoutes` 카운트가 0이면 HTTPRoute가 안 붙은 것.
> `allowedRoutes.namespaces.from` 설정과 NS 라벨을 다시 보라.

### 3) 검증 ② — HTTPRoute Status 필드

```bash
kubectl describe httproute -n shop shop-api-route
```

핵심은 `.status.parents[]` 항목이다:

```yaml
Status:
  Parents:
    - ControllerName: gateway.nginx.org/nginx-gateway-controller
      Parent Ref:
        Kind: Gateway
        Name: novatech-gateway
        Namespace: nginx-gateway
      Conditions:
        - Type: Accepted        Status: True
        - Type: ResolvedRefs    Status: True   ← backendRef를 모두 찾았다
```

> 💡 `ResolvedRefs=False`가 뜨면 `backendRefs`에 적은 Service가 안 보이거나 NS가 다른 거다.
> 같은 NS인지, Service 이름이 정확한지 확인.

### 4) 검증 ③ — curl로 CORS 헤더 정상 동작

먼저 NGF로 향하는 호스트 포트는 `8081`이다 (kind-config에서 30081→8081 매핑).

```bash
curl -v -H "Origin: https://frontend.novatech.local" \
  --resolve shop.novatech.local:8081:127.0.0.1 \
  http://shop.novatech.local:8081/api/products 2>&1 \
  | grep -iE "(access-control|HTTP/)"
```

다음 두 줄이 함께 나와야 정상이다:

```
< HTTP/1.1 200 OK
< Access-Control-Allow-Origin: https://frontend.novatech.local
< Access-Control-Allow-Methods: GET, POST, OPTIONS
```

### 5) 검증 ④ — 일부러 깨뜨려보기 (학습 모드)

Gateway API의 진짜 가치는 "잘못된 설정을 했을 때 즉시 피드백을 받는 것"이다.

```bash
# 일부러 존재하지 않는 backend service를 가리키도록 패치
kubectl patch httproute -n shop shop-api-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/backendRefs/0/name", "value": "shop-api-typo"}
]'

# 1초 후 status 다시 확인
sleep 2
kubectl describe httproute -n shop shop-api-route | grep -A2 "ResolvedRefs"
```

이번에는 `ResolvedRefs: False`, `Reason: BackendNotFound`가 뜬다.

```bash
# 이벤트로도 확인
kubectl get events -n shop --field-selector involvedObject.name=shop-api-route --sort-by='.lastTimestamp'
```

원복:

```bash
kubectl patch httproute -n shop shop-api-route --type=json -p='[
  {"op": "replace", "path": "/spec/rules/0/backendRefs/0/name", "value": "shop-api"}
]'
```

> 🎓 **Phase 0과의 결정적 차이**: Ingress에서는 어노테이션 오타를 어디서도 안 알려줬다.
> Gateway API에서는 backend 오타를 0.5초 만에 `Status` 필드에 박아준다. 이게 구조화된 API의 가치다.

---

## ✅ 채점 포인트 (Self-Check)

1. **GatewayClass, Gateway, HTTPRoute의 책임을 한 줄씩 정의해 보라.**
   힌트: 누가 만들고, 누가 보고, 누가 검증하는가?

2. **HTTPRoute의 `parentRefs`는 무슨 역할인가?**
   왜 한 HTTPRoute가 여러 Gateway에 붙을 수 있는가?

3. **`allowedRoutes.namespaces.from`의 세 가지 옵션(All, Same, Selector)을 비교하라.**
   각각 어떤 운영 시나리오에 맞는가?

4. **이 Phase에서 본 `Accepted`, `Programmed`, `ResolvedRefs` 컨디션의 차이는?**
   힌트: Accept는 "받기는 함", Programmed는 "실제 동작함", ResolvedRefs는 "참조 다 찾음".

5. **Phase 0의 silent failure가 Gateway API에서 어떻게 prevented 되는가?**
   힌트: 두 가지 — 스키마 검증 + Status 표면화.

---

## 🧹 정리 (Phase 1만)

```bash
kubectl delete -f 02-httproute-main.yaml
kubectl delete -f 01-gateway-infra.yaml
kubectl delete ns shop
```
