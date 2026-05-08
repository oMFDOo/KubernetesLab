# NovaTech Gateway API v1.5 실전 마이그레이션 랩

> **시나리오**: 당신은 빠르게 성장하는 테크 스타트업 `NovaTech`의 DevOps 엔지니어다.
> 초기 서비스는 NGINX Ingress로 운영했지만, 팀이 늘어나고 MLOps 트래픽이 들어오면서
> "익명 어노테이션 지옥", "팀 간 라우팅 충돌", "TLS 종료 위치" 같은 문제가 한꺼번에 터졌다.
> 이 랩은 그 문제를 직접 재현하고, **Gateway API v1.5**로 우아하게 해결하는 4단계 여정이다.

---

## 🎯 학습 목표 (Outcomes)

이 랩을 완료하면 다음을 **스스로 설명하고 그릴 수 있어야** 한다.

1. **YAML 작성 감각**: 같은 라우팅 의도를 Ingress vs Gateway API로 양쪽 다 짤 수 있다.
2. **네트워크 구조 이해**: 패킷이 `kind 호스트 → NodePort → Gateway → Backend Pod`까지 어떻게 흐르는지, 그리고 TLS Passthrough일 때 어디서 복호화가 일어나는지(또는 안 일어나는지) 그릴 수 있다.
3. **Ingress vs Gateway API 차이**: 어노테이션 기반의 한계, role-oriented API(Gateway/HTTPRoute 분리), Status 필드 기반 검증 등 본질적인 차이를 말로 설명할 수 있다.

각 단계는 다음 4개 블록으로 구성된다.

| 블록 | 무엇을 하나 |
|------|-------------|
| **개념 튜토리얼** | 왜 이 시나리오를 푸는지, 어떤 K8s 리소스를 쓰는지 설명 |
| **요구사항 명세** | 이번 단계에서 만족해야 하는 조건(체크리스트) |
| **검증(Verification)** | `kubectl describe`, `curl -v`, `kubectl get events`로 확인하는 절차 |
| **채점 포인트(Checkpoint)** | "내가 정말 이해했는지" 셀프 체크 질문 |

---

## 🧰 사전 요구사항

| 도구 | 최소 버전 | 설치 확인 명령 |
|------|-----------|----------------|
| Docker / containerd | 24.x+ | `docker info` |
| kind | v0.27+ | `kind version` |
| kubectl | v1.30+ | `kubectl version --client` |
| curl | 7.x+ | `curl --version` |
| openssl | 3.x+ | `openssl version` |

> **helm은 선택사항**이다. 이 랩의 모든 설치 스크립트는 `kubectl apply` 매니페스트만으로 동작한다.

---

## 🚀 0단계: 클러스터 부트스트랩 (한 번만)

```bash
cd /home/mfdo/k8s_study/gateway-api-lab
bash bootstrap.sh
```

이 스크립트는:

1. `novatech` 이름으로 kind 클러스터를 만든다 (호스트 포트 8080/8443/8081 매핑).
2. **Gateway API v1.5 Experimental Channel CRD**를 설치한다 (TLSRoute 포함).
3. **NGINX Gateway Fabric (NGF) v2.x**를 `nginx-gateway` 네임스페이스에 배포한다.
4. **Ingress NGINX Controller**도 함께 배포한다 (Phase 0 비교용).

> 왜 Experimental Channel? `TLSRoute`는 v1.5 기준 아직 Experimental이다.
> 학습 목적이므로 Experimental 채널을 쓴다. 운영에서는 표준 채널을 권장.

---

## 🗺️ 4단계 시나리오 개요

| 단계 | 주제 | 핵심 학습 |
|------|------|-----------|
| `00-ingress-baseline` | Ingress 어노테이션 오타로 CORS 침묵 장애 재현 | "왜 Ingress는 위험한가" 체감 |
| `01-gateway-migration` | Gateway + HTTPRoute로 마이그레이션, Status 검증 | 구조화된 API의 가치 |
| `02-multi-tenancy-conflict` | 두 팀이 같은 경로 점유 충돌 → Status에 표출 | Role-oriented + 멀티테넌시 |
| `03-mlops-secure-serving` | TLS Passthrough로 ImageGen Pod까지 E2E 암호화 | TLSRoute, SNI 라우팅 이해 |

각 디렉터리의 `README.md`를 순서대로 따라가라.

---

## 🧹 전체 정리 (모두 끝났을 때)

```bash
cd /home/mfdo/k8s_study/gateway-api-lab
bash teardown.sh
```

또는 클러스터만 통째로 날리고 싶다면:

```bash
kind delete cluster --name novatech
```

---

## 🆘 트러블슈팅 (실무자 톤)

### "kind 클러스터는 떠 있는데 NGF Pod가 ImagePullBackOff다"
- 회사 사내망 / 프록시 환경에서 ghcr.io를 못 당겨오는 케이스가 흔하다.
- `kubectl -n nginx-gateway describe pod` 로그에서 정확한 이미지 태그를 보고, 사내 미러로 mirror 해서 image override 하라.

### "kubectl get gateway에 ADDRESS가 비어있다"
- NGF가 LoadBalancer 서비스를 못 받았다는 신호. kind에서는 NodePort나 hostPort가 더 안전하다.
- 본 랩의 `bootstrap.sh`는 NGF 서비스를 NodePort로 강제 패치한다. `kubectl -n nginx-gateway get svc`로 NodePort가 30081/30443으로 잡혔는지 확인하라.

### "curl이 connection refused를 뱉는다"
- 99% kind extraPortMappings와 NodePort가 안 맞은 거다. `bootstrap.sh`가 만드는 매핑은 다음과 같다.

| 호스트 포트 | 노드 포트 | 용도 |
|-------------|-----------|------|
| 8080 | 30080 | Phase 0 Ingress NGINX HTTP |
| 8081 | 30081 | Phase 1~2 NGF HTTP |
| 8443 | 30443 | Phase 3 NGF HTTPS (TLS Passthrough) |

### "HTTPRoute Status가 영원히 비어있다"
- Gateway가 먼저 `Programmed: True`가 되어야 한다. `kubectl describe gateway -n nginx-gateway` 부터 본다.
- GatewayClass 이름 오타도 흔하다 (`nginx` vs `nginx-gateway-fabric`). 본 랩은 `nginx`를 쓴다.

### "TLSRoute가 안 보인다 / 'no matches for kind'"
- Experimental Channel CRD가 안 깔린 것. `kubectl get crd tlsroutes.gateway.networking.k8s.io` 로 확인.
- 없으면 `bootstrap.sh`를 다시 돌려라.

### "NGF 로그를 어디서 보나"
- `kubectl -n nginx-gateway logs deploy/nginx-gateway -c nginx-gateway` (control-plane)
- `kubectl -n nginx-gateway logs deploy/nginx-gateway -c nginx` (data-plane)
- 라우팅 충돌, ResolvedRefs 에러 등은 control-plane 로그가 답이다.
