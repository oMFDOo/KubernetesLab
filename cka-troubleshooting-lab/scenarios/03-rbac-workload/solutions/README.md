# Scenario 3 — Solutions

> 직접 풀어 본 뒤 비교한다. *왜* 그렇게 풀었는지에 초점.

---

## Task 3.1 — Image tag 수정

### 진단

```bash
kubectl -n cicd-system describe pod -l app=pipeline-runner | grep -A2 Events: | tail -5
# Failed to pull image "nginx:1.25-typo": ... not found

kubectl -n cicd-system get deploy pipeline-runner \
  -o jsonpath='{.spec.template.spec.containers[0].image}'
# nginx:1.25-typo
```

### 수정

```bash
# 명령어로 한 줄
kubectl -n cicd-system set image deploy/pipeline-runner runner=nginx:1.25-alpine
```

또는 `01-fix-deployment.yaml` 적용 시 한 번에 3개 결함 (3.1+3.2+3.3) 수정.

---

## Task 3.2 — readinessProbe 수정

### 진단

```bash
kubectl -n cicd-system describe pod -l app=pipeline-runner | grep -A1 'Readiness'
# Readiness probe failed: HTTP probe failed with statuscode: 404
# (또는 connection refused — 8081 미수신)
```

### 수정 방법

`01-fix-deployment.yaml` 의 `readinessProbe` 부분이 정답:

```yaml
readinessProbe:
  httpGet:
    path: /
    port: 80
  initialDelaySeconds: 3
  periodSeconds: 5
```

또는 strategic patch:

```bash
kubectl -n cicd-system patch deploy pipeline-runner --type=strategic -p '{
  "spec":{"template":{"spec":{
    "containers":[{
      "name":"runner",
      "readinessProbe":{"httpGet":{"path":"/","port":80},"initialDelaySeconds":3,"periodSeconds":5}
    }]
  }}}}'
```

> 💡 `maxUnavailable=0` + readinessProbe 실패 = **롤아웃 영원히 정지**.
> 새 Replica 가 Ready 가 되어야 기존 Pod 를 죽일 수 있기 때문.

---

## Task 3.3 — ConfigMap 마운트 키 수정

### 진단

```bash
kubectl -n cicd-system get cm pipeline-config -o jsonpath='{.data}' | jq 'keys'
# ["runner.conf"]    ← 실제 key

kubectl -n cicd-system describe pod -l app=pipeline-runner | grep -i 'configmap\|key'
# Warning  Failed   ... couldn't find key config.yaml in ConfigMap cicd-system/pipeline-config
```

### 수정

`items.key` 를 ConfigMap 의 실제 key 와 일치:

```yaml
volumes:
  - name: cfg
    configMap:
      name: pipeline-config
      items:
        - key: runner.conf       # ConfigMap key
          path: runner.conf      # 마운트될 파일명
```

> ⚠️ `configMap.items` 를 통째로 제거해도 동작은 한다 (모든 key 가
> mountPath 아래 펼쳐짐). 다만 명시적 매핑 학습이 목적이라면 key 를
> 정확히 맞춘다.

---

## Task 3.4 — Role verbs 보강

### 진단

```bash
for v in get list watch; do
  echo -n "pods $v: "
  kubectl auth can-i $v pods --as=system:serviceaccount:cicd-system:pipeline-bot -n cicd-system
done
# pods get: yes
# pods list: no       ← 부족
# pods watch: no      ← 부족
```

### 수정

#### Option A — 매니페스트

```bash
kubectl apply -f 02-fix-role.yaml
```

#### Option B — patch

```bash
kubectl -n cicd-system patch role pipeline-bot-role --type=json -p='[
  {"op":"replace","path":"/rules/0/verbs","value":["get","list","watch"]},
  {"op":"replace","path":"/rules/1/verbs","value":["get","list"]}]'
```

### 검증 — Task 3.5 까지 풀린 후 yes

이 시점에서는 RoleBinding subject 가 여전히 `pipeline-robot` 이므로
`auth can-i` 가 **여전히 no** 일 수 있다. Task 3.5 를 함께 풀어야 yes 가 된다.

---

## Task 3.5 — RoleBinding subject 수정

### 진단

```bash
kubectl -n cicd-system get rolebinding pipeline-bot-binding -o yaml | grep -A3 subjects
# subjects:
# - kind: ServiceAccount
#   name: pipeline-robot       ← 오타 (정상값: pipeline-bot)
#   namespace: cicd-system
```

### 수정

#### Option A — 매니페스트

```bash
kubectl apply -f 03-fix-rolebinding.yaml
```

#### Option B — patch (시험에서 가장 빠름)

```bash
kubectl -n cicd-system patch rolebinding pipeline-bot-binding --type=json \
  -p='[{"op":"replace","path":"/subjects/0/name","value":"pipeline-bot"}]'
```

> ⚠️ **`roleRef` 는 immutable**. 만약 roleRef 를 잘못 설정했다면 삭제 후 재생성
> 외에 방법이 없다. 본 시나리오에서는 subject 만 수정하면 된다.

### 검증

```bash
for v in get list watch; do
  kubectl auth can-i $v pods \
    --as=system:serviceaccount:cicd-system:pipeline-bot \
    -n cicd-system
done
# yes / yes / yes
```

---

## 전체 자동 적용

```bash
# solutions/ 디렉토리에서
kubectl apply -f .
../verify.sh           # 9/9 PASS 확인
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| RollingUpdate maxUnavailable=0 | 새 Pod Ready 까지 기존 Pod 유지 → readinessProbe 결함이 곧 롤아웃 정지 |
| readinessProbe | path/port 가 *컨테이너의 실제 서빙 인터페이스* 와 일치해야 함 |
| ConfigMap items.key | ConfigMap 의 실제 key 여야 하며, 없으면 마운트 자체가 실패 |
| RBAC 4요소 | SA + Role(verbs) + RoleBinding(subject ↔ role 연결) + namespace |
| `auth can-i --as=` | RBAC 디버깅 표준. 권한 체크에 별도 Pod 안 띄워도 됨 |
| RoleBinding immutable | roleRef 는 변경 불가, subject 는 patch 가능 |
| Role vs ClusterRole | 단일 ns 권한 = Role, 클러스터 전역 권한 = ClusterRole |

---

## 함께 보면 좋은 명령어

```bash
# SA 의 모든 권한 한 번에 조회
kubectl auth can-i --list \
  --as=system:serviceaccount:cicd-system:pipeline-bot \
  -n cicd-system

# RoleBinding subject ↔ Role 매핑 한 줄로 확인
kubectl -n cicd-system get rolebinding -o custom-columns=\
NAME:.metadata.name,ROLE:.roleRef.name,SUBJECT:.subjects[0].name,SUBJECT_NS:.subjects[0].namespace

# Pod 가 실제로 어떤 SA 를 쓰는지
kubectl -n cicd-system get pod -l app=pipeline-runner \
  -o jsonpath='{.items[*].spec.serviceAccountName}'
```
