# CKA Troubleshooting Lab — Multi-Topic Edition

CKA 시험 스타일의 **복합 트러블슈팅 랩** 모음. 각 시나리오는 단일 도메인이
아닌 2~3개의 도메인이 얽힌 인시던트로 설계되어 있으며, 시간 제한과 제약
조건 안에서 해결해야 한다.

---

## 디렉토리 구조

```
cka-troubleshooting-lab/
├── README.md                              ← (현재 파일) 인덱스 / 사용법 / 공통 디버깅 가이드
├── setup.sh                               ← 모든 시나리오 일괄 배포
├── cleanup.sh                             ← 모든 리소스 일괄 정리
├── common/
│   └── 00-namespaces.yaml                 ← 3개 네임스페이스 공통 정의
└── scenarios/
    ├── 01-network-security/               ← Scenario 1 (Networking + Security + DNS)
    │   ├── README.md                      ← 시나리오 배경 / Tasks / 검증 / Pitfalls
    │   ├── manifest.yaml                  ← 의도적 결함이 포함된 매니페스트
    │   ├── setup.sh                       ← 이 시나리오만 단독 배포
    │   ├── verify.sh                      ← 자동 검증 스크립트
    │   ├── cleanup.sh                     ← 이 시나리오만 정리
    │   └── solutions/
    │       ├── README.md                  ← 정답 해설 (먼저 풀어본 뒤 열람)
    │       ├── 01-fix-service-selector.yaml
    │       ├── 02-allow-frontend-to-backend.yaml
    │       └── 03-fix-ingress.yaml
    ├── 02-storage-scheduling/             ← Scenario 2 (Storage + Scheduling)
    │   ├── README.md
    │   ├── manifest.yaml
    │   ├── setup.sh
    │   ├── verify.sh
    │   ├── cleanup.sh
    │   └── solutions/
    │       ├── README.md
    │       ├── 01-fix-pvc.yaml
    │       └── 02-patch-deployment.yaml
    └── 03-rbac-workload/                  ← Scenario 3 (RBAC + Workload)
        ├── README.md
        ├── manifest.yaml
        ├── setup.sh
        ├── verify.sh
        ├── cleanup.sh
        └── solutions/
            ├── README.md
            ├── 01-fix-deployment.yaml
            ├── 02-fix-role.yaml
            └── 03-fix-rolebinding.yaml
```

---

## 시나리오 인덱스

| # | 도메인 | 네임스페이스 | 결함 수 | 권장 시간 | 난이도 |
|---|---|---|---|---|---|
| [1](scenarios/01-network-security/README.md) | Networking + Security + DNS | `prod-web` | 3 | 12 분 | ★★★☆☆ |
| [2](scenarios/02-storage-scheduling/README.md) | Storage + Scheduling | `data-platform` | 4 | 10 분 | ★★★☆☆ |
| [3](scenarios/03-rbac-workload/README.md) | RBAC + Workload | `cicd-system` | 5 | 15 분 | ★★★★☆ |

각 시나리오 README 에는 다음이 포함되어 있다.

- 시나리오 배경 (인시던트 보고 / 영향 / SLA)
- 진단 힌트 (단계별 명령어)
- 세분화된 Tasks (Task 1.1, 1.2, ...)
- 제약 조건 (CKA 스타일)
- 검증 명령어 + 기대 출력
- 흔한 함정 (Pitfalls)
- 학습 포인트
- 정답은 `solutions/` 하위로 분리

---

## 사용법

### 전체 시나리오 한 번에 배포 / 정리

```bash
cd cka-troubleshooting-lab
./setup.sh                # 1, 2, 3 모두 배포
./cleanup.sh              # 1, 2, 3 모두 정리 + node taint/label 복구
```

### 시나리오 단독 배포 / 정리 / 검증

```bash
cd cka-troubleshooting-lab/scenarios/01-network-security
./setup.sh                # 이 시나리오만 배포
# ... README.md 의 Task 수행 ...
./verify.sh               # 자동 검증
./cleanup.sh              # 이 시나리오만 정리
```

### 정답 적용 (학습용 — 직접 푼 뒤 비교)

```bash
cd scenarios/01-network-security/solutions
kubectl apply -f .        # 모든 정답 매니페스트 일괄 적용
```

---

## 사전 요구사항

- Kubernetes 클러스터 (kind / minikube / k3s / kubeadm 단일 노드 OK)
- `kubectl` v1.29+
- (선택) `ingress-nginx` 컨트롤러 — Scenario 1 의 외부 호출 검증에 필요
- `jq` (정답 검증 스크립트에서 사용)

---

## 공통 디버깅 체크리스트

| 증상 | 1차 진단 명령어 | 의심 원인 |
|---|---|---|
| Service 엔드포인트 0개 | `kubectl get endpoints <svc>` | selector 오타 / Pod 라벨 불일치 / Pod NotReady |
| Pod `Pending` | `kubectl describe pod <p>` Events | nodeSelector / nodeAffinity / Taint / 자원 부족 / PVC Pending |
| PVC `Pending` | `kubectl describe pvc <p>` | storageClassName 불일치 / size 초과 / WFC + 스케줄 실패 |
| `ImagePullBackOff` | `kubectl describe pod <p>` | 잘못된 태그 / private registry secret 누락 |
| `0/1 Ready` | `kubectl describe pod <p>` | readinessProbe path/port 오류 / 앱 부팅 시간 |
| 권한 거부 | `kubectl auth can-i <verb> <res> --as=system:serviceaccount:<ns>:<sa>` | Role verbs / RoleBinding subject / 네임스페이스 |
| NetPol 차단 | `kubectl exec ... -- curl` + `kubectl get netpol` | 양방향 정책 누락 / DNS Egress 미허용 |

---

## CKA 시험 팁

- `kubectl explain <resource>.<field>` 으로 매니페스트 필드 빠르게 조회
- `kubectl ... --dry-run=client -o yaml` 로 매니페스트 골격 생성
- `kubectl edit` 가 막힐 때 (immutable field) `delete + create` 또는 `replace --force`
- 시험 환경 단축어: `alias k=kubectl`, `export do='--dry-run=client -o yaml'`
- 모든 `kubectl describe` 의 **Events** 섹션을 가장 먼저 본다
