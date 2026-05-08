# Lab 07 — Solution

## 핵심 원리 — *왜 정책 2개가 필요한가*

NetworkPolicy 는 **Pod 단위 단방향 정책** 이다.

- frontend → backend 트래픽이 흐르려면 다음 *세* 가지가 모두 통과해야 한다:
  1. frontend Pod 의 **Egress** (DNS) 허용
  2. frontend Pod 의 **Egress** (backend:8080) 허용
  3. backend Pod 의 **Ingress** (frontend → 8080) 허용

`default-deny` 가 양쪽에 걸려 있어 기본은 모두 차단. 정책은 *additive* 이므로
허용을 명시적으로 추가한다.

---

## 진단 — 어떤 신호가 어떤 결함을 의미하는가

| curl 결과 | 의미 |
|---|---|
| `Could not resolve host` | DNS 차단 (Egress 53 허용 누락) |
| `Connection timed out` | DNS OK, 그러나 backend 까지 못 도달 (Egress to backend 또는 backend Ingress 누락) |
| `connection refused` | 도달은 했으나 backend 가 응답 안 함 (앱/포트 문제) |
| `200 OK` | 모두 정상 |

---

## 적용

```bash
kubectl apply -f 01-allow-frontend-to-backend.yaml
kubectl apply -f 02-allow-backend-from-frontend.yaml
# 또는
kubectl apply -f .
```

## 검증

```bash
NS=lab-07-netpol
FE=$(kubectl -n $NS get pod -l app=frontend -o name | head -1)

kubectl -n $NS exec $FE -- nslookup backend-svc
# Server:   10.96.0.10
# Name:     backend-svc.lab-07-netpol.svc.cluster.local
# Address:  10.x.x.x

kubectl -n $NS exec $FE -- curl -s http://backend-svc/
# hello-from-backend

../verify.sh
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| NetworkPolicy 모델 | **Pod 단위 단방향**. Ingress 와 Egress 를 *각 Pod 측에서* 따로 정의 |
| additive 룰 | 같은 Pod 에 매칭되는 정책의 *허용 규칙* 합집합 |
| default-deny 패턴 | `podSelector: {}` + `policyTypes: [Ingress, Egress]` 로 ns 전체 차단 |
| DNS 도 Egress | Service 호출 = DNS + TCP. Egress 53 허용 필수 |
| `namespaceSelector` 라벨 | K8s 1.22+ `kubernetes.io/metadata.name=<ns>` 자동 부여 |
| `to` + `ports` 들여쓰기 | 같은 list 항목 안에 두어야 *AND* 의미 — 분리하면 OR 로 느슨해짐 |

---

## 진단 흐름 한 줄 요약

```
curl 실패 → 메시지 종류로 원인 좁히기
           ├── "Could not resolve" → DNS 정책 누락 (Egress 53)
           ├── "timed out"          → 양방향 정책 중 한쪽 누락
           └── "refused"            → 앱 문제 (NetPol 무관)
```

## Cheat Sheet — 자주 쓰는 NetPol 템플릿

### default-deny (Ingress + Egress)
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: default-deny, namespace: <ns> }
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
```

### DNS 만 허용 (default-deny 옆에 항상 추가)
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: allow-dns, namespace: <ns> }
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector:
            matchLabels: { kubernetes.io/metadata.name: kube-system }
          podSelector:
            matchLabels: { k8s-app: kube-dns }
      ports:
        - { protocol: UDP, port: 53 }
        - { protocol: TCP, port: 53 }
```

### 외부 인터넷 허용 (CIDR)
```yaml
egress:
  - to:
      - ipBlock:
          cidr: 0.0.0.0/0
          except:
            - 10.0.0.0/8        # 클러스터 내부는 제외
            - 172.16.0.0/12
            - 192.168.0.0/16
```

---

## 졸업 메시지

여기까지 풀었다면 CKA 트러블슈팅 영역에서 다루는 *대부분의 단일 결함 패턴*
을 익힌 셈이다. 다음 단계로
[`../../../cka-troubleshooting-lab/`](../../../cka-troubleshooting-lab/README.md)
의 복합 시나리오 3개를 풀어보자. 이 랩에서 익힌 양방향 NetPol 패턴이
*Ingress + Service selector* 와 결합되는 실전 형태로 다시 등장한다.
