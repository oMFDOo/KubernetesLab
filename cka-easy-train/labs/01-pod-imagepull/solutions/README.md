# Lab 01 — Solution

## 진단

```bash
kubectl -n lab-01-pod get pod
# NAME         READY   STATUS             RESTARTS   AGE
# web-server   0/1     ImagePullBackOff   0          1m

kubectl -n lab-01-pod describe pod web-server | tail -10
# Events:
#   Type     Reason   ...  Message
#   ----     ------        -------
#   Normal   Scheduled     Successfully assigned ...
#   Normal   Pulling       Pulling image "nginx:1.25-doesnotexist"
#   Warning  Failed        Failed to pull image "nginx:1.25-doesnotexist": ... not found
#   Warning  Failed        Error: ErrImagePull
#   Normal   BackOff       Back-off pulling image
```

→ 이미지 태그 `nginx:1.25-doesnotexist` 가 존재하지 않음.

## 수정

### Option A — `kubectl set image` (1초 컷)

```bash
kubectl -n lab-01-pod set image pod/web-server web=nginx:1.25-alpine
```

### Option B — 매니페스트 적용

```bash
kubectl apply -f 01-fix-pod.yaml
```

> 💡 Pod 의 `image` 필드는 in-place 수정이 가능한 *몇 안 되는* 필드. 다른 필드
> (예: `nodeSelector`, `containers[*].name`) 는 immutable 이라 Pod 자체를 삭제
> 후 재생성해야 한다.

### Option C — Edit (인터랙티브)

```bash
kubectl -n lab-01-pod edit pod web-server
# spec.containers[0].image 라인을 nginx:1.25-alpine 로 수정
```

## 검증

```bash
kubectl -n lab-01-pod get pod web-server
# NAME         READY   STATUS    RESTARTS   AGE
# web-server   1/1     Running   0          ...

../verify.sh   # 2/2 PASS
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| ImagePullBackOff 진단 1순위 | `kubectl describe pod` 의 `Events:` 섹션 |
| 컨테이너가 시작 못함 | `kubectl logs` 가 비어 있다 = 이미지 / 시작 인자 / 권한 의심 |
| Pod 의 mutable 필드 | `image`, `tolerations`, `activeDeadlineSeconds` 등 일부만 수정 가능 |
| set image 명령 | `kubectl set image <kind>/<name> <container>=<image>` |

## 응용 — 같은 패턴 다른 증상

| 증상 | Events 의 신호 | 해법 |
|---|---|---|
| Private registry | `unauthorized: authentication required` | `imagePullSecrets` 추가 |
| 오프라인 환경 | `dial tcp ... timeout` | 미러 레지스트리로 변경 |
| 잘못된 도메인 | `no such host` | 이미지 URL 확인 |
| 태그 오타 | `manifest unknown` / `not found` | 태그 수정 (이번 랩) |
