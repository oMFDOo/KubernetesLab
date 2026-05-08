# Lab 03 — Solution

## 진단

```bash
kubectl -n lab-03-cm get pod
# NAME          READY   STATUS                       RESTARTS   AGE
# env-printer   0/1     CreateContainerConfigError   0          1m

kubectl -n lab-03-cm describe pod env-printer | tail -10
# Events:
#   Warning  Failed   ...  Error: configmap "app-cofig" not found

kubectl -n lab-03-cm get cm
# NAME         DATA   AGE
# app-config   2      1m       ← 실제 이름은 'app-config'
```

## 수정 (Pod 재생성)

```bash
kubectl -n lab-03-cm delete pod env-printer
kubectl apply -f 01-fix-pod.yaml
```

## 검증

```bash
kubectl -n lab-03-cm logs env-printer
# GREETING=hello-from-configmap
# LOG_LEVEL=info
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| `CreateContainerConfigError` | ConfigMap/Secret 참조 단계에서 실패 — Events 가 곧 원인 |
| `envFrom` 일괄 주입 | ConfigMap 의 모든 key 를 환경변수로 전부 주입 |
| `valueFrom.configMapKeyRef` | 특정 key 하나만 골라 주입 (변수명 변경 가능) |
| `optional: true` | ConfigMap/Secret 이 없어도 Pod 시작 허용 (값은 미주입) |
| Pod immutable 필드 | `envFrom`, `volumes`, `containers[*].env` 등 거의 모든 spec — 재생성 필요 |

## envFrom vs env 비교

```yaml
# 방법 A — 일괄 주입 (이번 랩)
envFrom:
  - configMapRef:
      name: app-config

# 방법 B — 개별 key 만, 변수명 변경 가능
env:
  - name: HELLO                       # 컨테이너 내부 변수 이름 (자유)
    valueFrom:
      configMapKeyRef:
        name: app-config              # 참조할 ConfigMap
        key: GREETING                 # ConfigMap 의 key
```

## 응용 — 같은 패턴 다른 증상

| Pod STATUS | 의심 원인 |
|---|---|
| `CreateContainerConfigError` | ConfigMap/Secret 이름·key 오류 |
| `CreateContainerError` | volume mount 오류 / 권한 문제 |
| `RunContainerError` | 컨테이너 명령(`command`) 실행 실패 |
| `CrashLoopBackOff` | 시작 후 즉시 종료 → `kubectl logs --previous` |
