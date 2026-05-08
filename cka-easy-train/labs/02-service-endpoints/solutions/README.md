# Lab 02 — Solution

## 진단

```bash
kubectl -n lab-02-svc get endpoints frontend-svc
# NAME           ENDPOINTS   AGE
# frontend-svc   <none>      1m       ← 비어 있음

kubectl -n lab-02-svc get svc frontend-svc -o jsonpath='{.spec.selector}'; echo
# {"app":"frontend","tier":"webby"}     ← tier=webby 가 의심

kubectl -n lab-02-svc get pod --show-labels
# ... app=frontend,tier=web,pod-template-hash=...
#                       ↑ Pod 의 tier 는 'web'
```

→ Service selector `tier=webby` ≠ Pod label `tier=web`

## 수정

### Option A — patch (가장 빠름)

```bash
kubectl -n lab-02-svc patch svc frontend-svc --type=json \
  -p='[{"op":"replace","path":"/spec/selector/tier","value":"web"}]'
```

### Option B — 매니페스트 적용

```bash
kubectl apply -f 01-fix-service.yaml
```

## 검증

```bash
kubectl -n lab-02-svc get endpoints frontend-svc
# frontend-svc   10.x.x.x:80,10.x.x.x:80,10.x.x.x:80   ...
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| Service ↔ Endpoints | Endpoints 는 *Service.selector 와 일치하는 Ready Pod IP* 의 자동 모음 |
| 디버깅 1순위 | `kubectl get endpoints` (Service 가 떠 있어 보여도 Endpoints 가 빌 수 있음) |
| selector AND | selector 의 모든 key=value 가 *동시에* 일치하는 Pod 만 매칭 |
| Pod NotReady | readinessProbe 실패 Pod 는 Endpoints 에서 제외됨 |
| EndpointSlice | K8s 1.21+ 기본. `kubectl get endpointslice` 로 더 자세히 조회 가능 |

## Cheat Sheet

```bash
# Service 가 매칭하는 Pod 조회 (selector 그대로 라벨 셀렉터로)
SEL=$(kubectl get svc frontend-svc -o jsonpath='{.spec.selector}' | jq -r 'to_entries | map("\(.key)=\(.value)") | join(",")')
kubectl get pod -l "$SEL"

# selector 와 라벨이 매칭되는지 한 줄로
kubectl get pod --show-labels | grep -E "$(kubectl get svc frontend-svc -o jsonpath='{.spec.selector.app}')"
```
