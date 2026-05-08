# Phase 0: 레거시 Ingress의 한계 체감 (Baseline)

## 📖 시나리오

NovaTech의 첫 번째 서비스는 단순한 쇼핑몰 API였다. 트래픽도 적었고, 팀도 백엔드 한 팀뿐.
그래서 Ingress + 어노테이션으로 라우팅도 CORS도 다 처리했다.

그런데 어느 날 프론트엔드 팀에서 "API 호출이 브라우저에서 막혀요"라고 항의가 들어온다.
백엔드 팀은 `kubectl get ingress`로 보면 멀쩡하다. `kubectl apply -f ingress.yaml`도 에러 없이 통과했다.
하지만 실제 브라우저에서는 CORS preflight가 막혀서 트래픽이 안 흐른다.

**왜 그럴까?** 이번 단계에서 직접 그 함정에 빠져본다.

---

## 🧠 개념 튜토리얼: Ingress가 위험한 이유

```
┌──────────────┐
│ Browser      │ Origin: https://frontend.novatech.local
└──────┬───────┘
       │ OPTIONS /api/products  (CORS preflight)
       ▼
┌──────────────────────┐
│ Ingress NGINX        │  ← 여기서 어노테이션을 보고 CORS 헤더를 붙여줘야 한다
│ (annotation 기반)    │
└──────┬───────────────┘
       ▼
┌──────────────┐
│ Backend Pod  │
└──────────────┘
```

Ingress의 어노테이션은 **자유 텍스트(string-to-string map)**다. K8s API 서버는
어노테이션 키 이름이 `nginx.ingress.kubernetes.io/cors-allow-origin`인지
`nginx.ingress.kubernetes.io/cors-allow-originnn`(오타)인지 검증하지 않는다.
컨트롤러가 못 알아먹는 어노테이션은 **그냥 무시한다**.

→ 결과: `kubectl apply` 성공, `kubectl get` 정상, 그러나 실제 동작은 깨짐.
이게 **"silent failure"**다. Phase 1에서 Gateway API가 이걸 어떻게 해결하는지 본다.

---

## 📋 요구사항 명세 (체크리스트)

이번 Phase에서 만들 것:

- [x] `legacy` 네임스페이스에 더미 백엔드 Deployment + Service (`shop-api`).
- [x] Ingress 리소스에 **고의로 오타가 들어간 CORS 어노테이션**을 넣어 배포.
- [x] `kubectl apply`가 에러 없이 통과하는 것을 확인.
- [x] `curl -v -H "Origin: https://frontend.novatech.local"` 로 CORS 헤더가 **누락**되는 것을 확인.
- [x] 오타를 수정한 후 같은 curl로 정상 헤더를 받는 것을 확인.

---

## 🚀 실행 절차

### 1) 리소스 배포

```bash
cd /home/mfdo/k8s_study/gateway-api-lab/00-ingress-baseline
bash setup.sh
```

`setup.sh`는:
1. `legacy` 네임스페이스를 만들고 `01-legacy-app.yaml` 배포 (echo 백엔드).
2. `02-legacy-ingress.yaml` 배포 (CORS 어노테이션에 **고의 오타 포함**).
3. Ingress가 IP를 받을 때까지 대기.

### 2) 1차 검증 — apply는 통과한다

```bash
kubectl get ingress -n legacy shop-ingress
# NAME           CLASS   HOSTS                  ADDRESS   PORTS   AGE
# shop-ingress   nginx   shop.novatech.local    ...       80      10s
```

> **이 시점의 함정**: 표면적으로 모든 게 정상이다. K8s API 서버 입장에서는
> 어노테이션 키 이름이 무엇이든 그냥 string이라 뭐라 할 말이 없다.

### 3) 2차 검증 — curl로 침묵 장애 재현

```bash
# CORS preflight 흉내내기
curl -v -X OPTIONS \
  -H "Origin: https://frontend.novatech.local" \
  -H "Access-Control-Request-Method: GET" \
  --resolve shop.novatech.local:8080:127.0.0.1 \
  http://shop.novatech.local:8080/api/products
```

응답 헤더에서 다음이 **빠져있는** 것을 확인하라:

```
Access-Control-Allow-Origin: https://frontend.novatech.local   ← 없음 ❌
Access-Control-Allow-Methods: GET, POST, OPTIONS               ← 없음 ❌
```

브라우저는 이 응답을 받고 "CORS 정책 위반"으로 트래픽을 끊는다. 사용자에게는
"네트워크 오류"로만 보이고, 백엔드 로그에는 아무것도 안 남는다. **이게 silent failure다.**

### 4) 원인 진단 (실무자 톤)

```bash
kubectl describe ingress -n legacy shop-ingress
```

출력 끝에 어노테이션 섹션을 보면:

```
Annotations:
  nginx.ingress.kubernetes.io/enable-cors:        true
  nginx.ingress.kubernetes.io/cors-allow-originnn: https://frontend.novatech.local   ← 오타
  nginx.ingress.kubernetes.io/cors-allow-methods:  GET, POST, OPTIONS
```

오타가 보인다. 그런데 K8s는 안 알려줬다. 컨트롤러 로그를 보면 더 명확하다:

```bash
kubectl -n ingress-nginx logs deploy/ingress-nginx-controller | grep -i cors | tail -5
```

(아무것도 안 나오거나, 무관한 로그만 나온다. **"이런 어노테이션 모른다"는 경고조차 없다**.)

### 5) 수정해서 정상 동작 보기

```bash
# 오타 수정한 어노테이션으로 패치
kubectl annotate ingress -n legacy shop-ingress \
  nginx.ingress.kubernetes.io/cors-allow-originnn-  \
  nginx.ingress.kubernetes.io/cors-allow-origin="https://frontend.novatech.local" \
  --overwrite
```

> `cors-allow-originnn-` 끝의 하이픈은 "이 어노테이션을 삭제"라는 뜻이다.

다시 curl:

```bash
curl -v -X OPTIONS \
  -H "Origin: https://frontend.novatech.local" \
  -H "Access-Control-Request-Method: GET" \
  --resolve shop.novatech.local:8080:127.0.0.1 \
  http://shop.novatech.local:8080/api/products 2>&1 | grep -i "access-control"
```

이제 다음 헤더가 보인다:

```
< Access-Control-Allow-Origin: https://frontend.novatech.local
< Access-Control-Allow-Methods: GET, POST, OPTIONS
```

---

## ✅ 채점 포인트 (Self-Check)

다음 질문에 막힘없이 답할 수 있어야 다음 단계로 가도 된다.

1. **K8s API 서버는 왜 이 오타를 못 잡았나?**
   힌트: Ingress 리소스의 OpenAPI 스키마에서 `metadata.annotations`의 타입은 무엇인가?

2. **Ingress 컨트롤러는 왜 경고를 안 띄웠나?**
   힌트: 컨트롤러 입장에서 모르는 어노테이션은 "다른 컨트롤러가 처리할 것"으로 가정한다.
   여러 컨트롤러가 공존하는 상황에서 이게 합리적인 동작이긴 하다.

3. **이 시나리오에서 Gateway API가 어떻게 더 나을 수 있을까?**
   힌트: HTTPRoute의 `filters`는 어노테이션이 아니라 **구조화된 spec 필드**다. 다음 단계에서 직접 본다.

---

## 🧹 정리 (Phase 0만)

```bash
kubectl delete -f 02-legacy-ingress.yaml
kubectl delete -f 01-legacy-app.yaml
kubectl delete ns legacy
```

Phase 1로 넘어가기 전에 반드시 정리하지 않아도 된다 — 네임스페이스가 분리돼 있어서 충돌은 없다.
