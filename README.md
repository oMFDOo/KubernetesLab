# kubernetesLab

> 직접 망가뜨려 보고, 진단하고, 고쳐 보면서 배우는 **Kubernetes 실습 랩 모음**.
> CKA 시험 대비부터 Gateway API v1.5 실전 마이그레이션까지, **3개 트랙 / 17개 랩**으로 구성된다.

스스로 풀고 막히면 정답을 본다. 환경은 자동으로 구성·정리되며, 각 랩에는
**자동 채점 스크립트**가 있어 풀이 결과를 객관적으로 확인할 수 있다.

---

## 📚 트랙 카탈로그

| 트랙 | 주제 | 랩 수 | 난이도 | 권장 시점 |
|---|---|---|---|---|
| [`cka-easy-train/`](./cka-easy-train/README.md)               | CKA 트러블슈팅 — 단일 결함 → 복합 결함 | 7 | ★ → ★★★ | **여기부터 시작** |
| [`cka-troubleshooting-lab/`](./cka-troubleshooting-lab/README.md) | CKA 실전 — 도메인 2~3개 얽힌 인시던트 | 3 | ★★★ → ★★★★ | easy-train 이후 |
| [`gateway-api-lab/`](./gateway-api-lab/README.md)             | Gateway API v1.5 마이그레이션 (NovaTech 시나리오) | 4 | ★★★★ | Ingress 경험자 대상 |

각 트랙의 **README가 단일 진실원(source of truth)** 이다. 이 메인 README는 라우팅과
공통 규약만 담는다.

---

## 🚀 빠른 시작

```bash
# 1) 저장소 받기
git clone https://github.com/<your-account>/kubernetesLab.git
cd kubernetesLab

# 2) 가장 쉬운 랩부터 시작
cd cka-easy-train/labs/01-pod-imagepull
./setup.sh                        # 의도적 결함이 포함된 환경 배포
# README.md 의 Task 풀이
./verify.sh                       # 자동 채점 (PASS/FAIL)
cat solutions/README.md           # 막혔을 때만 정답 열람
./cleanup.sh                      # 정리
```

---

## 🧰 사전 요구사항

| 도구 | 버전 | 비고 |
|---|---|---|
| Kubernetes 클러스터 | 1.28+ | kind / minikube / k3s 단일 노드 OK |
| `kubectl` | 1.29+ | |
| `jq` | any | 일부 검증 스크립트에서 사용 |
| `bash` | 4.0+ | 모든 스크립트가 bash 기반 |

**트랙별 추가 요구사항**

- `cka-troubleshooting-lab` — *(선택)* `ingress-nginx` 컨트롤러
- `gateway-api-lab` — `kind`, NGINX Gateway Fabric (NGF), Gateway API CRD

자세한 설치 명령은 각 트랙의 README 참조.

---

## 🗂️ 저장소 구조 (한눈에)

```
kubernetesLab/
├── README.md                         ← (현재 파일) 카탈로그 + 규약
├── cka-easy-train/                   ← 트랙 1: 초심자 → 중상급 트레이닝
│   └── labs/01..07-*                 ← 7개 랩
├── cka-troubleshooting-lab/          ← 트랙 2: 실전 복합 시나리오
│   └── scenarios/01..03-*            ← 3개 시나리오
└── gateway-api-lab/                  ← 트랙 3: Gateway API v1.5 마이그레이션
    └── 00..03-*                      ← 4단계 시나리오
```

각 트랙·랩 디렉토리의 *내부 구조*는 트랙 README에 기술되어 있다.

---

## 🧩 모든 랩이 따르는 공통 규약

신규 기여자도 5분 안에 새 랩을 만들 수 있도록 **모든 랩은 동일한 인터페이스**를 따른다.

### 디렉토리 구조

```
<lab-name>/
├── README.md          # 시나리오 / Tasks / 검증 / Pitfalls / 정답 위치
├── manifest.yaml      # 의도적 결함이 포함된 매니페스트 (학습자가 받을 초기 상태)
├── setup.sh           # 환경 배포 (--skip-namespace 옵션 지원)
├── cleanup.sh         # 환경 정리
├── verify.sh          # 자동 채점 (PASS=N FAIL=M 출력, exit code 0/1)
└── solutions/
    ├── README.md      # 단계별 정답 해설 (왜 그렇게 푸는지 포함)
    └── *.yaml         # 정답 매니페스트
```

### 스크립트 인터페이스

| 스크립트 | 입력 | 출력 / Exit code |
|---|---|---|
| `setup.sh [--skip-namespace]` | (선택) 상위에서 호출 시 ns 중복 방지 플래그 | 배포 후 안내 메시지 |
| `verify.sh` | 없음 | `PASS=n FAIL=m` 출력, **모두 통과 시 exit 0** |
| `cleanup.sh` | 없음 | 리소스 + 노드 taint/label 복구 |

### README 표준 섹션

각 랩 README는 다음 섹션을 *동일한 순서로* 가진다.

1. 시나리오 배경 (인시던트/비즈니스 컨텍스트)
2. 학습 목표
3. 진단 힌트 (Step 1~N, 명령어 + 무엇을 보는지)
4. Tasks
5. 제약 조건 (CKA 스타일)
6. 검증 (자동 + 수동)
7. 흔한 함정 (Pitfalls)
8. 정답 위치 (`solutions/`)

이 규약 덕분에 **새 랩이 추가되어도 학습자가 사용법을 다시 배우지 않아도 된다**.

---

## 🤝 새 랩 추가하기 (Contributing)

1. 적절한 트랙을 정한다 (또는 새 트랙 디렉토리 생성).
2. 위 *공통 규약* 의 디렉토리·인터페이스를 그대로 따른다.
   가장 가까운 기존 랩을 **참고 템플릿**으로 복사하면 가장 빠르다.
3. 트랙의 README 인덱스 표에 한 줄을 추가한다.
4. 자동 검증:
   ```bash
   # YAML / bash 문법 빠르게 확인
   find . -name '*.yaml' -exec python3 -c "import yaml,sys; list(yaml.safe_load_all(open(sys.argv[1])))" {} \;
   find . -name '*.sh'   -exec bash -n {} \;
   ```
5. 결함은 **현실적인 오타 / 설정 누락** 이어야 한다. 시험에서 안 나올 비현실적 상황 지양.

> 메인 README 는 *트랙 단위* 까지만 알면 된다. 새 랩을 추가해도
> 메인 README 를 수정할 필요가 거의 없도록 설계되어 있다.

---

## 🧭 학습 경로 추천

```
[입문]   cka-easy-train/01 → 02 → 03           (단일 결함, 진단 흐름 익히기)
   ↓
[중급]   cka-easy-train/04 → 05 → 06           (단일 도메인 / 복합 결함)
   ↓
[중상]   cka-easy-train/07                     (캡스톤: NetworkPolicy + DNS)
   ↓
[실전]   cka-troubleshooting-lab/01 → 02 → 03  (도메인 2~3개 얽힘)
   ↓
[심화]   gateway-api-lab/00 → 01 → 02 → 03    (Ingress → Gateway API 마이그레이션)
```

각 트랙은 **독립적으로 풀어도** 되지만, 위 순서가 가장 학습 효율이 좋다.

---

## 🆘 공통 트러블슈팅

| 증상 | 1차 해결 |
|---|---|
| `kubectl: command not found` | kubectl 설치 / `KUBECONFIG` 환경변수 확인 |
| `error: You must be logged in to the server` | `kubectl config current-context` 로 컨텍스트 확인 |
| 스크립트 권한 거부 | `chmod +x setup.sh cleanup.sh verify.sh` |
| `verify.sh` 가 PASS인데 다음 랩이 영향받음 | 항상 `./cleanup.sh` 로 정리 후 다음 랩 진행 |
| NetworkPolicy 가 무시되는 듯함 | CNI 가 NetPol 미지원일 수 있음 — Calico/Cilium 사용 권장 |

트랙별 트러블슈팅은 각 트랙 README 참조.

---

## 📜 라이선스 / 면책

- 학습 목적으로 자유롭게 사용·포크·수정 가능.
- 매니페스트는 **단일 노드 학습 클러스터** 를 가정한다. 운영 환경에 그대로 적용 금지.
- 일부 랩은 노드에 taint/label 을 붙였다 떼는 작업을 한다. 공유 클러스터에서는 주의.

---

## 🙋 한 줄 요약

> *"읽기보다 부숴 보기. 부수고 나서 고치면 외우려 하지 않아도 남는다."*

각 트랙 README 로 이동해 첫 번째 랩을 시작하자. → [`cka-easy-train/`](./cka-easy-train/README.md)
