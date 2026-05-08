# CKA Easy Train — 초심자 → 중·상급 트러블슈팅 트랙

> CKA 시험에서 자주 등장하는 **트러블슈팅 패턴**을 단일 결함부터 복합 결함까지
> 7개 랩으로 단계별로 학습한다. 각 랩은 5~10분 안에 끝낼 수 있도록 작게 설계
> 되어 있으며, **이전 랩에서 익힌 진단 패턴이 다음 랩에서 재사용** 된다.

---

## 학습 트랙 (Learning Path)

| Lab | 주제 | 도메인 | 결함 수 | 난이도 | 권장 시간 |
|-----|---|---|---|---|---|
| [01](labs/01-pod-imagepull/README.md)        | Pod ImagePullBackOff       | Workload          | 1 | ★☆☆ | 5 분 |
| [02](labs/02-service-endpoints/README.md)    | Service Endpoints 0개       | Networking        | 1 | ★☆☆ | 5 분 |
| [03](labs/03-configmap-mount/README.md)      | ConfigMap 마운트 실패       | Workload + Config | 1 | ★☆☆ | 5 분 |
| [04](labs/04-deployment-rollout/README.md)   | Deployment Rollout 멈춤     | Workload          | 2 | ★★☆ | 8 분 |
| [05](labs/05-pvc-binding/README.md)          | PVC ↔ PV 바인딩 실패        | Storage           | 2 | ★★☆ | 8 분 |
| [06](labs/06-rbac-basics/README.md)          | RBAC 권한 부여              | Security          | 2 | ★★☆ | 8 분 |
| [07](labs/07-networkpolicy-dns/README.md)    | NetworkPolicy + DNS (캡스톤) | Networking + Security | 3 | ★★★ | 10 분 |

> **권장 순서**: 01 → 02 → 03 → 04 → 05 → 06 → 07
> Lab 04~06 은 같은 등급이라 자유 순서로 풀어도 OK. 07 은 마지막에.

---

## 디렉토리 구조

```
cka-easy-train/
├── README.md                           ← (현재 파일) 트랙 안내
├── setup.sh                            ← 7개 랩 일괄 배포
├── cleanup.sh                          ← 7개 랩 일괄 정리
├── common/
│   └── 00-namespaces.yaml              ← 랩별 네임스페이스 7개
└── labs/
    ├── 01-pod-imagepull/
    │   ├── README.md                   ← 시나리오/진단/Tasks/검증
    │   ├── manifest.yaml               ← 결함 포함 매니페스트
    │   ├── setup.sh / cleanup.sh / verify.sh
    │   └── solutions/
    │       ├── README.md               ← 해설
    │       └── *.yaml                  ← 정답 매니페스트
    ├── 02-service-endpoints/ ...
    ├── 03-configmap-mount/ ...
    ├── 04-deployment-rollout/ ...
    ├── 05-pvc-binding/ ...
    ├── 06-rbac-basics/ ...
    └── 07-networkpolicy-dns/ ...
```

---

## 사용법

### 한 랩만 진행 (권장)

```bash
cd cka-easy-train/labs/01-pod-imagepull
./setup.sh                # 이 랩만 배포
# README.md 의 Task 풀이
./verify.sh               # 자동 채점
cat solutions/README.md   # 정답 비교
./cleanup.sh              # 정리
```

### 전체 랩 일괄 배포

```bash
cd cka-easy-train
./setup.sh                # 7개 랩 모두 배포
./cleanup.sh              # 모두 정리
```

---

## 학습 가이드

### 1. **반드시 먼저 직접 풀어 본다**

`solutions/` 디렉토리는 풀이 후에만 연다. 막혀서 30분이 지났다면 그 때 정답을 본다.
정답을 보고 *왜 그렇게 풀었는지* 까지 읽는 것이 핵심.

### 2. **공통 진단 4-단계**

이 트랙의 모든 랩은 다음 4단계 진단으로 풀린다.

```bash
# Step 1: 무엇이 어떤 상태인지 파악
kubectl get <리소스> -A

# Step 2: 문제 리소스의 상세 / Events
kubectl describe <리소스> <이름> -n <ns>
kubectl logs <pod> -n <ns>          # 컨테이너 로그가 필요한 경우

# Step 3: 의심 필드 빠르게 추출
kubectl get <리소스> <이름> -n <ns> -o jsonpath='{.spec.<field>}'
kubectl get <리소스> <이름> -n <ns> -o yaml | grep <키워드>

# Step 4: 수정 적용
kubectl patch / kubectl edit / kubectl apply -f
```

### 3. **각 랩의 README 8개 섹션**

| 섹션 | 목적 |
|---|---|
| 1. 시나리오 배경 | 무슨 인시던트가 발생했는지 |
| 2. 학습 목표 | 이 랩에서 익힐 핵심 명령/개념 |
| 3. 진단 힌트 | 단계별 명령어 (초심자용 매우 친절) |
| 4. Tasks | 해결해야 할 작업 |
| 5. 제약 조건 | 시험 스타일 제약 |
| 6. 검증 | 자동 / 수동 검증 |
| 7. 흔한 함정 | 자주 하는 실수 |
| 8. 정답 위치 | solutions/ 디렉토리 안내 |

---

## 사전 요구사항

- Kubernetes 1.28+ 클러스터 (kind / minikube / k3s 단일 노드 OK)
- `kubectl` v1.29+
- `jq` (검증 스크립트에서 사용)

---

## 연계 학습

이 트랙(`cka-easy-train`)을 모두 끝낸 뒤에는 같은 저장소의
[`../cka-troubleshooting-lab/`](../cka-troubleshooting-lab/README.md) 로 이동.
도메인이 2~3개씩 얽힌 **실전 시나리오 3개** 가 기다린다.

| 트랙 | 결함 수/랩 | 도메인 결합도 | 권장 시점 |
|---|---|---|---|
| `cka-easy-train` (이 트랙)        | 1 ~ 3 | 단일 → 복합 점진적 | **여기부터 시작** |
| `cka-troubleshooting-lab` (실전)  | 3 ~ 5 | 항상 복합           | easy-train 완료 후 |

---

## CKA 시험 단축키 모음

```bash
alias k=kubectl
export do='--dry-run=client -o yaml'    # 매니페스트 골격 빠르게
export now='--grace-period=0 --force'   # Pod 즉시 삭제 (시험에서만)

# describe Events 만 빠르게
kubectl describe pod <p> -n <ns> | tail -20

# 권한 한 번에 조회
kubectl auth can-i --list --as=system:serviceaccount:<ns>:<sa> -n <ns>
```
