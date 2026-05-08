# Lab 06 — RBAC 기초

> **Domain:** Security (RBAC)
> **Namespace:** `lab-06-rbac`
> **결함 수:** 2
> **권장 시간:** 8 분
> **난이도:** ★★☆

---

## 1. 시나리오 배경

`viewer-sa` 라는 ServiceAccount 가 자체 네임스페이스 (`lab-06-rbac`) 의 Pod 와
ConfigMap 을 *조회* 할 수 있도록 RBAC 가 설정되어 있다… *고 한다*.
실제로 `kubectl get pods --as=...` 를 해보면 권한 거부가 뜬다.

> *"분명 Role 도 RoleBinding 도 만들었는데 왜 권한이 없죠?"*

이 랩에는 **2개의 결함**이 있다. 보통의 RBAC 디버깅 경로를 그대로 따라간다.

---

## 2. 학습 목표

- **RBAC 4구성요소**: ServiceAccount + Role + RoleBinding + Namespace
- `kubectl auth can-i ... --as=system:serviceaccount:<ns>:<sa>` 사용법
- Role 의 `apiGroups` / `resources` / `verbs` 의미
- RoleBinding 의 `subjects` 와 `roleRef` 차이
- *roleRef 는 immutable* — subjects 는 patch 가능

---

## 3. 진단 힌트

### Step 1 — 권한 체크 명령 (RBAC 디버깅의 황금 명령)

```bash
SA=system:serviceaccount:lab-06-rbac:viewer-sa
NS=lab-06-rbac

kubectl auth can-i get pods --as=$SA -n $NS
# yes 또는 no 가 명확히 출력됨

kubectl auth can-i list pods --as=$SA -n $NS
# no   ← 무엇이 빠졌는지 단서

kubectl auth can-i list configmaps --as=$SA -n $NS
# no
```

### Step 2 — 한 번에 *모든 권한* 조회

```bash
kubectl auth can-i --list --as=$SA -n $NS
# Resources                                       Non-Resource URLs   Resource Names   Verbs
# ...
# pods                                            []                  []               [get]
# (list/watch 가 안 보이고, configmaps 도 없다)
```

### Step 3 — Role 과 RoleBinding 의 실체 확인

```bash
kubectl -n $NS get role viewer-role -o yaml
# rules:
# - apiGroups: [""]
#   resources: ["pods"]
#   verbs: ["get"]                     ← list/watch 누락. configmaps 룰 없음.

kubectl -n $NS get rolebinding viewer-binding -o yaml | grep -A4 subjects
# subjects:
# - kind: ServiceAccount
#   name: viwer-sa                     ← 오타. 정상값: viewer-sa
#   namespace: lab-06-rbac
```

> 💡 `viwer-sa` ↔ `viewer-sa` — *한 글자 차이*. 시험에서도 잘 나오는 패턴이라
> 매니페스트의 SA 이름은 두 번 본다.

### Step 4 — RoleBinding 이 정말 SA 와 연결됐는지 (매핑 한 줄로)

```bash
kubectl -n $NS get rolebinding -o custom-columns=\
NAME:.metadata.name,ROLE:.roleRef.name,SUBJECT:.subjects[0].name,\
SUBJECT_NS:.subjects[0].namespace
```

---

## 4. Tasks

### Task 6.1 — Role verbs 보강

`viewer-role` 에 다음 권한이 모두 포함되도록 수정한다.

| apiGroup | resource    | verbs                    |
|---|---|---|
| `""`     | `pods`        | `get`, `list`, `watch`   |
| `""`     | `configmaps`  | `get`, `list`            |

요구사항:
- 기존 `viewer-role` 만 *수정*. 새 Role 생성 금지.
- `ClusterRole` 사용 금지 (단일 ns 권한이 목적).

### Task 6.2 — RoleBinding subject 수정

`viewer-binding` 의 `subjects[0].name` 을 정상 SA 이름으로 수정한다.

요구사항:
- RoleBinding 이름 (`viewer-binding`) 유지
- `roleRef` 변경 금지 (어차피 immutable)
- ClusterRoleBinding 신규 생성 금지

### Task 6.3 — Pod 내부에서 직접 검증

`viewer-shell` Pod 안에서 `kubectl get pods -n lab-06-rbac` 가 성공해야 한다.

```bash
kubectl -n lab-06-rbac exec viewer-shell -- kubectl get pods -n lab-06-rbac
```

---

## 5. 제약 조건

| # | 제약 |
|---|---|
| C1 | `lab-06-rbac` 네임스페이스 안에서만 작업 |
| C2 | ClusterRole / ClusterRoleBinding 사용 금지 |
| C3 | Role / RoleBinding 의 이름 유지 |
| C4 | ServiceAccount `viewer-sa` 변경 금지 |

---

## 6. 검증

### 자동 검증

```bash
./verify.sh
# pods get/list/watch + configmaps list + binding subject + Pod 내부 호출
```

### 수동 검증

```bash
SA=system:serviceaccount:lab-06-rbac:viewer-sa
NS=lab-06-rbac

# (1) 4개 권한 모두 yes
kubectl auth can-i get   pods       --as=$SA -n $NS
kubectl auth can-i list  pods       --as=$SA -n $NS
kubectl auth can-i watch pods       --as=$SA -n $NS
kubectl auth can-i list  configmaps --as=$SA -n $NS

# (2) Pod 내부에서 직접
kubectl -n $NS exec viewer-shell -- kubectl get pods -n $NS
# Expected: Pod 목록이 정상 출력
```

---

## 7. 흔한 함정

1. **Role 만 고치고 RoleBinding subject 는 안 봄**
   verbs 를 다 채워도 RoleBinding 이 잘못된 SA 를 가리키면 권한이 안 붙는다.
   *Role* 과 *RoleBinding* 은 항상 한 쌍으로 검증.

2. **`kubectl edit rolebinding` 으로 roleRef 변경 시도**
   `roleRef` 는 immutable. RoleBinding 자체를 삭제 후 재생성해야 한다.
   subjects 만 수정한다면 patch 로 충분.

3. **`auth can-i` 가 yes 인데 Pod 내부에서 실패**
   Pod 가 SA 토큰을 자동 마운트하지 않는 경우 (`automountServiceAccountToken: false`).
   기본값은 true.

4. **새 ClusterRole 로 풀어버리기**
   제약 C2 위반. 필요한 권한이 단일 namespace 내라면 항상 Role/RoleBinding.

5. **resources 의 apiGroup 빠뜨림**
   - Pods, ConfigMaps, Services 등 코어 API → `apiGroups: [""]`
   - Deployments, ReplicaSets, StatefulSets → `apiGroups: ["apps"]`
   - 잘못된 apiGroup 은 *조용히 무시* 되어 권한이 적용 안 된다.

---

## 8. 정답

```
solutions/
├── README.md
├── 01-fix-role.yaml
└── 02-fix-rolebinding.yaml
```
