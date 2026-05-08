# Lab 04 — Solution

## 진단

```bash
kubectl -n lab-04-deploy rollout status deploy/app-server --timeout=10s
# error: deployment "app-server" exceeded its progress deadline

kubectl -n lab-04-deploy get pod
# OLD pods Running 1/1, NEW pods 0/1 ImagePullBackOff

kubectl -n lab-04-deploy describe pod -l app=app-server | tail -20
# Failed to pull image "nginx:1.25-typo"   ← 결함 1
# Readiness probe failed: ... statuscode: 404   ← 결함 2 (이미지 고쳐야 비로소 보임)
```

> 💡 처음에는 `ImagePullBackOff` 만 보일 수 있다. 이미지를 고치면 그 다음에
> `Readiness probe failed` 가 나타나는 *2단 결함* 패턴이다.

## 수정 (두 결함 동시 처리)

### Option A — strategic patch (한 번에)

```bash
kubectl -n lab-04-deploy patch deploy app-server --type=strategic -p '{
  "spec":{"template":{"spec":{"containers":[{
    "name":"app",
    "image":"nginx:1.25-alpine",
    "readinessProbe":{"httpGet":{"path":"/","port":80},"initialDelaySeconds":2,"periodSeconds":5}
  }]}}}}'
```

### Option B — 매니페스트 적용

```bash
kubectl apply -f 01-fix-deployment.yaml
```

### Option C — 두 단계로 (학습 목적)

```bash
# 1단계: 이미지만 수정
kubectl -n lab-04-deploy set image deploy/app-server app=nginx:1.25-alpine
# → 새 Pod 가 Running 으로 가지만 0/1 Ready (probe 실패)

# 2단계: readinessProbe 수정
kubectl -n lab-04-deploy patch deploy app-server --type=strategic -p '{
  "spec":{"template":{"spec":{"containers":[{
    "name":"app",
    "readinessProbe":{"httpGet":{"path":"/","port":80}}
  }]}}}}'
```

## 검증

```bash
kubectl -n lab-04-deploy rollout status deploy/app-server
# deployment "app-server" successfully rolled out

kubectl -n lab-04-deploy get deploy,rs,pod
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| `maxUnavailable=0` | 새 Pod 모두 Ready 까지 OLD Pod 유지 → readinessProbe 결함이 곧 롤아웃 정지 |
| `maxSurge=1` | OLD 외에 *최대 1개* 추가 Pod 만 동시 띄움 (자원 보호) |
| `kubectl rollout` | `status`(현재), `history`(과거 버전), `undo`(롤백), `pause/resume`(일시정지) |
| readinessProbe 실패 | Pod 가 `Running` 이어도 `0/1`. Service Endpoints 에서도 제외됨 |
| set image vs patch | set image=이미지만, patch=여러 필드, edit=인터랙티브 |

## RollingUpdate 시각화

```
초기 상태  : [OLD][OLD][OLD]                   (3 Ready)
새 RS 추가 : [OLD][OLD][OLD] + [NEW]            (NEW 가 Ready 가 안 되면 멈춤!)
NEW Ready  : [OLD][OLD][OLD] + [NEW]            → 한 칸 진행
OLD 1개 ↓ : [OLD][OLD] + [NEW][NEW]
NEW 추가  : [OLD][OLD] + [NEW][NEW][NEW]
완료      :                  [NEW][NEW][NEW]   (3 Ready)
```

`maxUnavailable=0` 일 때 NEW 가 Ready 못 되면 이 진행이 두 번째 단계에서 멈춘다.

## 응용 — Probe 종류 차이

| Probe | 실패 시 동작 |
|---|---|
| `livenessProbe`  | 컨테이너 재시작 |
| `readinessProbe` | Service Endpoints 에서 제외 + 롤아웃 진행 차단 |
| `startupProbe`   | 시작 단계 한정 — 통과 후 liveness/readiness 시작 |
