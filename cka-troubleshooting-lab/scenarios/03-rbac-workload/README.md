# Scenario 3 — RBAC + Workload

> **Domains:** `Deployment` · `ConfigMap` · `ServiceAccount` · `Role` · `RoleBinding` · `RollingUpdate`
> **Namespace:** `cicd-system`
> **권장 시간:** 15 분
> **난이도:** ★★★★☆

---

## 1. 시나리오 배경

CI/CD 파이프라인 러너 `pipeline-runner` 의 새 버전 배포가 실패했다.
RollingUpdate 가 `maxUnavailable=0` 설정으로 고정되어 있어 새 Pod 가 Ready
될 때까지 기존 Pod 를 죽이지 못해 **롤아웃이 무한 대기 상태** 이다.

| 시각 (KST) | 알람 | 영향 |
|---|---|---|
| 14:30 | Deployment progressing 중단 | 새 파이프라인 빌드 미반영 |
| 14:31 | Pod `ImagePullBackOff` | 새 Replica 0/1 Ready |
| 14:35 | SA 가 자체 Pod 목록 조회 실패 | 러너 self-status 기능 다운 |

직전 변경 이력:

- 보안팀이 `pipeline-bot` ServiceAccount 의 RBAC 를 새로 설계했다.
- 인프라팀이 컨테이너 이미지를 외부 레지스트리에서 내부 미러로 이전했다.
- 데브옵스팀이 readinessProbe 와 ConfigMap 구조를 표준화했다.

세 변경이 합쳐지며 **5개의 결함** 이 동시에 발생했다.

### 영향 범위

- 모든 신규 빌드 파이프라인 배포 중단
- 러너의 self-monitoring 기능 다운 (Pod 목록 조회 실패로 인한 false 알람)
- 14:30 부터 14건의 빌드가 큐에서 대기 중

---

## 2. 진단 힌트 (Diagnostic Hints)

### Step 1 — Pod 상태 진단

```bash
kubectl -n cicd-system get pods
# STATUS 가 ImagePullBackOff / ContainerCreating / 0/1 Ready 등 다양

kubectl -n cicd-system describe pod -l app=pipeline-runner | tail -30
```

> 💡 Events 에서 다음을 차례로 확인:
> - `Failed to pull image` → 이미지 태그
> - `couldn't find key ... in ConfigMap` → ConfigMap items.key
> - `Readiness probe failed` → readinessProbe 설정

### Step 2 — RollingUpdate 상태

```bash
kubectl -n cicd-system rollout status deploy/pipeline-runner --timeout=10s
kubectl -n cicd-system get rs -l app=pipeline-runner
```

> 💡 `maxUnavailable=0` 인 경우 새 Pod 가 Ready 되어야만 롤아웃이 진행된다.

### Step 3 — RBAC 진단

```bash
# SA 가 권한이 있는지 확인 (yes / no 답변)
kubectl auth can-i list pods --as=system:serviceaccount:cicd-system:pipeline-bot -n cicd-system

# Role 의 verbs 확인
kubectl -n cicd-system get role pipeline-bot-role -o yaml | grep -A2 verbs

# RoleBinding 의 subject 확인
kubectl -n cicd-system get rolebinding pipeline-bot-binding -o yaml | grep -A3 subjects
```

> 💡 RBAC 디버깅 황금 명령어:
> `kubectl auth can-i <verb> <resource> --as=system:serviceaccount:<ns>:<sa> -n <ns>`

### Step 4 — ConfigMap 키 확인

```bash
kubectl -n cicd-system get cm pipeline-config -o jsonpath='{.data}' | jq 'keys'
# ["runner.conf"]   ← key 는 'runner.conf'

kubectl -n cicd-system get deploy pipeline-runner \
  -o jsonpath='{.spec.template.spec.volumes[0].configMap.items}'
# [{"key":"config.yaml","path":"runner.conf"}]   ← key 'config.yaml' 은 존재하지 않음
```

---

## 3. Tasks

### Task 3.1 — Deployment 의 image tag 수정

`pipeline-runner` 의 컨테이너 이미지 태그가 잘못되어 ImagePullBackOff
상태이다. 정상적으로 풀링되는 태그로 변경한다.

요구사항:
- 이미지 레지스트리·이미지명은 유지 (`nginx`)
- 태그를 정상값 `1.25-alpine` 으로 변경
- replicas / strategy / 라벨은 변경 금지

### Task 3.2 — readinessProbe 수정

readinessProbe 가 잘못된 path 와 port 를 가리키고 있어 모든 Pod 가
`0/1 Ready` 이다. 컨테이너의 실제 서빙 경로/포트로 수정한다.

요구사항:
- `httpGet.path` 를 `/` 로 변경 (nginx 기본 페이지)
- `httpGet.port` 를 `80` 으로 변경 (containerPort 와 일치)
- `initialDelaySeconds`, `periodSeconds` 는 그대로 유지

### Task 3.3 — ConfigMap 마운트 수정

볼륨 마운트의 `items.key` 가 ConfigMap 의 실제 key 와 불일치하여 마운트
가 실패한다. ConfigMap 은 **재생성 금지**, *Deployment 측만* 수정한다.

요구사항:
- `volumes[0].configMap.items[0].key` 를 ConfigMap 실제 key 와 일치
- 컨테이너 내부 `/etc/runner/runner.conf` 가 정상 마운트되어야 함
- ConfigMap 자체는 변경 금지

### Task 3.4 — Role verbs 보강

`pipeline-bot` SA 가 자체 Pod 목록을 조회하기 위해 다음 권한이 필요하지만
현재 Role 의 verbs 가 부족하다.

요구사항:
- `pods`        : `get`, `list`, `watch`
- `apps/deployments` : `get`, `list`
- 새 `Role` 을 만들지 말고 기존 `pipeline-bot-role` 의 verbs 만 보강
- `ClusterRole` 사용 금지

### Task 3.5 — RoleBinding subject 수정

`RoleBinding` 의 subject ServiceAccount 이름이 오타이다 (`pipeline-robot`
↔ 실제 SA 이름 `pipeline-bot`). 정상 SA 와 바인딩되도록 수정한다.

요구사항:
- RoleBinding **이름은 유지** (`pipeline-bot-binding`)
- `subjects[0].name` 만 `pipeline-bot` 으로 수정
- ClusterRoleBinding 신규 생성 금지

---

## 4. 제약 조건 (Constraints)

| # | 제약 | 비고 |
|---|---|---|
| C1 | 모든 작업은 `cicd-system` 네임스페이스 내에서 수행 | |
| C2 | Deployment / SA / Role / RoleBinding **이름 유지** | rename 금지 |
| C3 | ConfigMap `pipeline-config` **재생성 금지** | Deployment 의 참조 방식만 수정 |
| C4 | replicas (3) 와 RollingUpdate 전략 (maxSurge=1, maxUnavailable=0) 유지 | |
| C5 | `ClusterRole` / `ClusterRoleBinding` 사용 금지 | Role/RoleBinding 으로만 부여 |
| C6 | Pod 강제 삭제 금지 | 자연 rollout |

---

## 5. 검증 (Verification)

### 자동 검증 스크립트

```bash
./verify.sh
# 약 9개 항목 모두 PASS 면 통과
```

### 수동 검증

```bash
# (1) Deployment 3/3 Ready
kubectl -n cicd-system rollout status deploy/pipeline-runner --timeout=60s
kubectl -n cicd-system get deploy pipeline-runner
# Expected:
#   NAME              READY   UP-TO-DATE   AVAILABLE
#   pipeline-runner   3/3     3            3

# (2) ConfigMap 마운트 검증
POD=$(kubectl -n cicd-system get pod -l app=pipeline-runner -o name | head -1)
kubectl -n cicd-system exec $POD -- cat /etc/runner/runner.conf
# Expected:
#   log-level=info
#   poll-interval=15s
#   workers=4

# (3) RBAC: pods 권한
for v in get list watch; do
  echo -n "pods $v: "
  kubectl auth can-i $v pods \
    --as=system:serviceaccount:cicd-system:pipeline-bot \
    -n cicd-system
done
# Expected: 모두 yes

# (4) RBAC: deployments 권한
for v in get list; do
  echo -n "deployments.apps $v: "
  kubectl auth can-i $v deployments.apps \
    --as=system:serviceaccount:cicd-system:pipeline-bot \
    -n cicd-system
done
# Expected: 모두 yes

# (5) ClusterRoleBinding 미사용 확인
kubectl get clusterrolebinding -o json \
  | jq -r '.items[] | select(.subjects[]?.name=="pipeline-bot") | .metadata.name'
# Expected: (출력 없음)
```

---

## 6. Pitfalls (자주 하는 실수)

1. **이미지 태그만 고치고 readinessProbe 를 안 고침**
   Pod 가 Running 으로 가도 `0/1 Ready` 라 RollingUpdate 가 진행되지 않는다.
   `maxUnavailable=0` 환경에서는 *Ready* 가 진행 조건이다.

2. **ConfigMap 자체를 재생성**
   제약 C3 위반. 항상 *어느 쪽이 변경 가능한가* 부터 확인한다.
   ConfigMap 은 그대로 두고 Deployment 의 `items.key` 를 수정한다.

3. **`items` 필드 자체를 삭제하는 단순 해법**
   `items` 필드를 지우면 ConfigMap 의 모든 key 가 mountPath 아래로 펼쳐지며
   파일 이름도 key 와 동일해진다 (`/etc/runner/runner.conf`). 이 방법도 통하지만
   *명시적 매핑* 학습이 목적이라면 items 의 key 를 정확히 맞추는 편이 낫다.

4. **`pipeline-bot-binding` 을 삭제 후 재생성**
   제약 C2 위반. `kubectl patch rolebinding ... --type=json` 으로 subject
   이름만 교체한다.

5. **ClusterRole 로 권한 부여**
   `system:aggregate-to-view` 등 기존 ClusterRole 을 RoleBinding 에 붙이는
   해법도 있지만 제약 C5 위반.

6. **`auth can-i` 가 yes 인데도 Pod 가 실패** (참고)
   Pod 내부에서 호출이 실패할 때는 SA 토큰 마운트 여부를 함께 확인.
   `automountServiceAccountToken: false` 인지, projected volume 이 있는지.

---

## 7. 학습 포인트

- **`maxUnavailable=0` 의 의미**: 새 Pod 가 모두 Ready 되기 전까지 기존 Pod 를
  죽이지 않는다. 따라서 readinessProbe 결함이 곧 롤아웃 정지.
- **ConfigMap items 매핑**: `key` 는 ConfigMap 의 실제 key 여야 하고,
  `path` 는 mountPath 아래 생성될 파일명.
- **RBAC 4요소**: ServiceAccount + Role(권한) + RoleBinding(연결) + namespace 일치
- **`kubectl auth can-i --as=`**: RBAC 디버깅 표준 명령어
- **immutable RBAC 필드**: `RoleBinding.roleRef` 는 immutable. subject 는 patch 가능
- **ImagePullBackOff vs ErrImagePull**: 둘 다 풀링 실패. `BackOff` 는 재시도 대기 중

---

## 8. 정답

직접 풀어본 뒤 다음 디렉토리에서 정답과 비교한다.

```
solutions/
├── README.md                    ← 단계별 정답 해설
├── 01-fix-deployment.yaml       ← Task 3.1 + 3.2 + 3.3
├── 02-fix-role.yaml             ← Task 3.4
└── 03-fix-rolebinding.yaml      ← Task 3.5
```

```bash
# 정답 매니페스트 일괄 적용
kubectl apply -f solutions/
```
