# Phase 3: MLOps ImageGen 모델 보안 서빙 (TLS Passthrough)

## 📖 시나리오

NovaTech의 핵심 자산은 자체 학습한 ImageGen 모델이다. 보안 규정상:

> "모델 추론 트래픽은 클라이언트 → Pod까지 **end-to-end TLS**여야 하며,
> Gateway/L7 LB 단에서 복호화되어선 안 된다 (PII / 영업기밀 보호)."

즉, Phase 1처럼 Gateway에서 TLS를 종료(terminate)하는 일반적인 패턴은 안 된다.
Gateway는 **SNI만 보고 적절한 백엔드로 패스스루(Passthrough)**해야 한다.

이번 단계에서:

- Pod가 직접 TLS 인증서를 들고 HTTPS를 서빙한다 (자체 서명).
- Gateway listener를 `protocol: TLS` + `mode: Passthrough`로 둔다.
- `TLSRoute`로 SNI 기반 라우팅을 한다.
- curl로 **Gateway가 정말 TLS를 안 깠는지** 백엔드 인증서를 받아서 검증한다.

---

## 🧠 개념 튜토리얼: TLS Termination vs Passthrough

```
[Termination 모드 — Phase 1의 일반 HTTPS 케이스]
Client --TLS--> Gateway (복호화) --HTTP--> Pod
                  ▲
                  └ Gateway가 cert 들고 있음. Pod는 평문 받음.

[Passthrough 모드 — 이번 Phase]
Client --TLS--> Gateway (복호화 안 함, SNI만 봄) --TLS--> Pod
                                                          ▲
                                                          └ Pod가 cert 들고 있음. E2E 암호화 유지.
```

### Passthrough가 필요한 이유

1. **컴플라이언스**: PII / PHI 데이터 처리 시 L7 LB도 신뢰 경계 밖.
2. **mTLS 백엔드**: 백엔드가 클라이언트 인증서를 직접 봐야 할 때 (API 게이트웨이가 깠다 다시 끼우면 클라이언트 신원이 사라진다).
3. **프로토콜 투명성**: Gateway가 모르는 application protocol (예: gRPC over TLS with custom ALPN, 또는 RDP/SSH 같은 비-HTTP) 운영.

### SNI로 어떻게 라우팅하나?

TLS handshake의 첫 패킷(`ClientHello`)에 **SNI(Server Name Indication)** 필드가 있다.
Gateway는 이 평문 필드만 보고 (TLS 본문은 복호화 안 함) 백엔드를 결정한다.

```
ClientHello {
  ServerName: "imagegen.novatech.local"   ← Gateway가 보는 유일한 단서
  ... (이 뒤는 모두 암호화)
}
```

→ TLSRoute의 `hostnames`는 SNI와 매칭된다. path 매칭은 **불가능**하다 (path는 암호화돼서 안 보임).

---

### ❓ "그러면 경로(/api/generate, /api/status)는 누가 처리하나? 도메인 하나에 API 하나뿐인가?"

이건 TLS Passthrough를 처음 배울 때 반드시 드는 의문이다. 정확히 짚자.

#### 결론부터: 경로 처리는 Gateway의 역할이 아니라 Pod의 역할이다.

```
┌────────────────────────────────────────────────────────────────────────┐
│ Gateway가 라우팅하는 계층과 Pod 내부가 라우팅하는 계층은 다르다          │
│                                                                         │
│  Client                Gateway               Pod 내부                   │
│    │                      │                    │                        │
│    │  ClientHello         │                    │                        │
│    │  SNI: imagegen...    │                    │                        │
│    │ ──────────────────▶  │                    │                        │
│    │                      │ (SNI만 보고 결정)   │                        │
│    │                      │ ──────────────────▶ │                        │
│    │ ◀─────────────────────────────────────────  │                        │
│    │  (TLS 터널 수립 완료)                        │                        │
│    │                                             │                        │
│    │  GET /api/generate   ← 이 라인은 암호화됨    │                        │
│    │  (Gateway 못 봄)     ────────────────────▶  │ nginx.conf의           │
│    │                                             │ location /api/generate  │
│    │  GET /api/status     ← 이 라인도 암호화됨   │ location /api/status   │
│    │  (Gateway 못 봄)     ────────────────────▶  │ location /api/health   │
│    │                                             │ 가 처리                  │
└────────────────────────────────────────────────────────────────────────┘
```

**즉:** 도메인 1개 = API N개가 완전히 가능하다. 단 그 N개의 경로 분기를 **Pod 내부 애플리케이션**이 해야 한다.

#### 비유: 건물 경비원 vs 내부 안내원

| 역할 | TLS Passthrough에서의 담당 |
|------|---------------------------|
| 건물 경비원 (Gateway) | "imagegen.novatech.local로 가시는 분이죠? 5층으로 올라가세요" (SNI 기반 층 배정) |
| 층 내부 안내원 (Pod) | "generate 원하시면 좌측, status 조회는 우측, health check는 뒤편" (경로 기반 처리) |

Gateway는 건물 입구에서 **어느 층(Service)으로 보낼지**만 결정한다. 층 내부 구조는 각 Pod가 알아서 한다.

---

### ❓ "그러면 무조건 도메인마다 서비스 1개씩인가? 경로로 여러 서비스를 못 나누나?"

Passthrough에서 **Gateway 레벨 경로 분기는 불가능**하다. 단 아래 3가지 설계 패턴이 있다.

#### 패턴 ① 서비스마다 전용 도메인 (가장 흔한 패턴)

```
imagegen.novatech.local  ──▶ imagegen Pod (내부에서 /generate, /status 등 처리)
auth.novatech.local      ──▶ auth Pod
payment.novatech.local   ──▶ payment Pod
```

TLSRoute 3개 (SNI 3개). 도메인마다 인증서 필요. **서비스 수가 많아질수록 도메인 관리 비용 증가**.
운영에서는 와일드카드 인증서(`*.novatech.local`)로 비용을 줄인다.

#### 패턴 ② 내부 TLS 프록시 경유 (경로 분기가 꼭 필요할 때)

```
secure.novatech.local
    │
    │ TLS Passthrough (SNI만 봄)
    ▼
내부 프록시 Pod (TLS 종료 + 경로 분기)
    │                         │
    ▼                         ▼
imagegen Pod            status Pod
```

단점: 내부 프록시 Pod가 TLS를 종료하므로 E2E 암호화가 프록시까지만 유지됨.
Passthrough를 쓰는 이유(E2E 암호화)가 반쪽짜리가 된다.
이걸 해결하려면 프록시 → backend 사이도 mTLS로 재암호화해야 한다 (복잡도 급증).

#### 패턴 ③ 서비스 메시 도입 (가장 완전한 E2E 암호화)

```
Client ──TLS 종료(Gateway)──▶ Pod A
                               │ mTLS (서비스 메시가 자동 암호화)
                               ▼
                              Pod B
```

Istio, Linkerd 등 서비스 메시는 **클러스터 내부 모든 Pod 간 통신에 mTLS를 자동 적용**한다.
이 경우 Gateway에서 TLS 종료해도 클러스터 내부 트래픽은 다시 암호화된다.
보안 컴플라이언스 요건이 "클라이언트 → Gateway"만이 아니라 "클러스터 내부도 암호화"일 때 사용.

---

### ❓ "그래서 TLS Passthrough는 언제 써야 하나? 언제 쓰면 안 되나?"

| 조건 | 추천 방식 |
|------|-----------|
| L7 경로 기반 라우팅 필요 + 보안 중요 | Gateway TLS 종료 + 내부 서비스 메시 mTLS |
| **컴플라이언스상 L7 LB 복호화 금지** | **TLS Passthrough** ← 이번 케이스 |
| 백엔드가 클라이언트 인증서를 직접 봐야 함 | TLS Passthrough |
| Gateway가 모르는 커스텀 프로토콜 (gRPC 커스텀 ALPN, DB 프로토콜 등) | TLS Passthrough |
| 일반적인 HTTP API 서비스 | Gateway TLS 종료 (HTTPRoute) |

**NovaTech ImageGen의 이유**: 모델 추론 요청에 PII(개인식별정보)가 포함될 수 있고,
보안 규정상 "L7 LB도 복호화 금지" → Passthrough가 유일한 선택.
단 서비스 1개이므로 경로 분기 문제가 없다.

---

### ❓ "Pod에 nginx + 앱 두 컨테이너를 넣으면 나쁜 설계 아닌가? 아니면 nginx가 다른 Pod로 포워딩하면 내부가 평문이잖아?"

이건 TLS Passthrough의 구조적 딜레마를 정확히 짚은 질문이다. 결론부터:

> **"앱 두 개를 한 Pod에 넣지 마라"는 규칙은 맞다. 단 TLS 처리는 앱 관심사가 아니라 인프라 관심사다.**
> **nginx → 다른 Pod로 포워딩하면 내부가 평문이 되는 건 설계 실수다. Passthrough를 쓸 이유가 없다.**

#### "여러 컨테이너를 한 Pod에" 규칙의 진짜 의미

"한 Pod에 컨테이너 여러 개 넣지 마라"는 규칙은 정확히 이렇게 정제된다:

```
❌ 금지: 서로 다른 앱 관심사를 한 Pod에
  Pod {
    mysql-container     ← 앱 관심사 (데이터 저장)
    api-server-container← 앱 관심사 (비즈니스 로직)
  }
  → 이유: 스케일링 단위가 달라야 함. DB는 1개인데 API는 10개가 필요하면?

✅ 허용: 인프라 관심사는 사이드카로
  Pod {
    api-server-container← 앱 관심사
    tls-proxy-container ← 인프라 관심사 (TLS, 라우팅, 관찰 가능성)
  }
  → 이유: tls-proxy는 api-server를 위해 존재. 독립 스케일할 이유가 없음.
           통신은 localhost. 네트워크 홉 없음. 다른 노드/Pod에서 접근 불가.
```

**Kubernetes 1.29부터 이 패턴을 `sidecarContainers`로 공식 표준화**했다.

---

#### 상황별 실제 구성법

TLS Passthrough를 실제로 쓸 수 있는 상황은 3가지다.

##### 상황 1️⃣ 앱 자체가 TLS를 처리 (가장 깔끔)

Pod 1개, Container 1개. nginx 불필요. 내부 통신 없음.

```
Client ──TLS──▶ Gateway (Passthrough) ──TLS──▶ Pod
                                                 │
                                        ┌────────┴─────────┐
                                        │   App Container   │
                                        │ (Go/Python/Java가 │
                                        │  직접 TLS 서빙)   │
                                        │  /generate 처리   │
                                        │  /status 처리     │
                                        └──────────────────┘
```

```python
# Python 예시: 앱이 직접 TLS 처리
import ssl, http.server

ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain('server.crt', 'server.key')

server = http.server.HTTPServer(('0.0.0.0', 443), MyHandler)
server.socket = ctx.wrap_socket(server.socket)
# /generate, /status 경로 분기는 MyHandler 내부에서 처리
```

nginx 없음. E2E 암호화 완벽. **가장 권장되는 단일 서비스 패턴.**

---

##### 상황 2️⃣ nginx 사이드카 + 앱이 같은 Pod (localhost 통신)

앱 프레임워크가 TLS를 직접 지원하지 않을 때 사용한다.

```
Pod {
  nginx container (port 443, TLS 종료) ──localhost:8080──▶ app container
}
        │
        └── localhost는 loopback. 네트워크 홉 없음.
            다른 노드/Pod에서 접근 자체가 불가능.
            "내부 네트워크를 못 믿는다"는 위협 모델 밖에 있음.
```

```
            외부 네트워크              │     Pod 내부 (같은 OS 네트워크 NS)
                                      │
Client ──TLS──▶ Gateway ──TLS──▶ nginx│──localhost──▶ app
                                      │    ↑ 여기서부터는
                                      │    NIC을 안 타고
                                      │    loopback만 탐
```

localhost 통신은 "내부 네트워크 불신" 위협 모델 밖이다. **사이드카는 인프라 관심사이므로 규칙 위반이 아니다.**

> 이게 Istio, Linkerd가 쓰는 Envoy 사이드카 패턴의 기반이다.

---

##### 상황 3️⃣ 서비스 메시 — "클러스터 내부도 암호화" 요건

nginx → 다른 Pod로 포워딩이 필요하다면? **그건 Passthrough를 쓸 이유가 없다.**
진짜 내부 Pod 간 암호화가 필요하면 **서비스 메시**를 써야 한다.

```
Client ──TLS──▶ Gateway (Passthrough) ──TLS──▶ Pod A (Envoy 사이드카)
                                                      │
                                               mTLS (Envoy 자동 처리)
                                                      │
                                                     Pod B (Envoy 사이드카)
```

- 모든 Pod에 Envoy가 자동 주입됨.
- Pod 간 통신은 자동 mTLS.
- 앱 코드는 TLS를 모름. Envoy가 투명하게 처리.
- Gateway Passthrough → Pod A → Pod B, **전 구간 암호화**.

---

#### 상황 선택 결정 트리

```
서비스가 완결된 단일 기능인가?
(e.g. 이미지 생성 API — 내부 라우팅 불필요)
         │
         ├── YES
         │     │
         │     ├── 앱이 TLS 직접 지원? → 상황 1️⃣ (앱 자체 TLS) ← 가장 깔끔
         │     │
         │     └── 앱이 TLS 미지원?   → 상황 2️⃣ (nginx 사이드카 + localhost) ← 다음으로 깔끔
         │
         └── NO (내부 여러 Pod로 라우팅 필요)
               │
               ├── 내부도 암호화 필요? → 상황 3️⃣ (서비스 메시)
               │
               └── 내부 암호화 불필요? → Passthrough 쓸 이유 없음.
                                         그냥 HTTPRoute (Gateway TLS 종료) 써라.
```

> **이 랩의 `imagegen` Pod**: nginx 단독 컨테이너가 직접 응답 (상황 1의 단순화 버전).
> 실제 프로덕션이라면 상황 1 (모델 앱이 TLS 직접 서빙) 또는 상황 2 (nginx 사이드카 + 모델 앱 localhost)로 구현한다.

---

### TLSRoute의 현재 상태 (Gateway API v1.5.0)

Gateway API **v1.5.0부터 TLSRoute가 v1alpha2 → v1으로 승격**되었다 (Experimental Channel 내에서).
구체적으로:

- ✅ **API 버전**: `gateway.networking.k8s.io/v1` 사용 (이전 v1alpha2는 deprecated)
- ⚠️ **Channel**: 여전히 **Experimental Channel**에 있음. Standard Channel로는 아직 못 올라옴.
- 이유: 프로토콜 정의는 안정적이지만, 구현 컨트롤러마다 mode 지원이 달라서 호환성 검증 중.

> 만약 `kubectl apply` 시 다음 경고가 보이면 v1alpha2를 쓰고 있다는 뜻이니 v1으로 업데이트하라:
> ```
> Warning: The v1alpha2 version of TLSRoute has been deprecated and will be removed in a future release.
> ```

NGINX Gateway Fabric은 TLSRoute를 지원하지만 **experimental features 플래그**를 켜야 한다.

---

## 📋 요구사항 명세 (체크리스트)

- [x] `mlops` 네임스페이스 생성.
- [x] 자체 서명 CA + 서버 인증서 (CN=`imagegen.novatech.local`) 생성.
- [x] 인증서를 K8s Secret으로 등록 (Pod가 마운트).
- [x] Pod (nginx 컨테이너)에서 443 포트로 HTTPS 직접 서빙. 응답은 "Hello from ImageGen TLS Pod!".
- [x] NGF 컨트롤러에 `--gateway-api-experimental-features` 플래그 추가 (TLSRoute 지원 활성화).
- [x] `Gateway` 리소스: listener `protocol: TLS`, `mode: Passthrough`, port 443.
- [x] `TLSRoute`: SNI=`imagegen.novatech.local` → Service `imagegen` (port 443).
- [x] `curl -v -k --resolve` 로 호출 시 백엔드의 자체 서명 인증서가 클라이언트에게 그대로 도달하는지 (Issuer/CN으로) 검증.

---

## 🚀 실행 절차

### 1) 인증서 생성

```bash
cd /home/mfdo/k8s_study/gateway-api-lab/03-mlops-secure-serving
bash setup-certs.sh
```

이 스크립트는 `./certs/` 디렉터리에:
- `ca.crt`, `ca.key`: 자체 서명 CA (학습용)
- `server.crt`, `server.key`: CA로 서명한 서버 인증서 (CN=`imagegen.novatech.local`, SAN 포함)

생성한다. 그리고 `mlops` NS 생성 + 인증서를 `imagegen-tls` Secret에 등록까지 한다.

### 2) NGF에 Experimental 플래그 활성화 + Pod / Gateway 배포

```bash
bash setup.sh
```

`setup.sh`는:
1. NGF 컨트롤러 Deployment에 `--gateway-api-experimental-features` 플래그가 없을 때만 `add` op으로 1회 추가. (재실행 시 이미 있으면 건너뜀 — ReplicaSet 변경 없음)
2. NGF 자연 rollout 대기. 실패하면 `reset-ngf.sh`를 호출해 scale 0→1 복구.
3. `01-secure-gateway.yaml` apply → ImageGen Pod (nginx TLS 서버) + Gateway listener (Passthrough).
4. NGF가 만든 데이터플레인 Service의 NodePort를 30443으로 패치 (호스트 8443 → 컨테이너 30443).
5. `02-imagegen-tlsroute.yaml` apply → TLSRoute.
6. TLSRoute Accepted=True 확인.

> ⚠️ rollout이 stuck되면 `bash reset-ngf.sh` 를 직접 실행하라.

### 3) 검증 ① — Gateway / TLSRoute Status

```bash
kubectl describe gateway -n nginx-gateway imagegen-gateway
```

`Listeners[0]`의 conditions:
```
- Type: Accepted        Status: True
- Type: Programmed      Status: True
- Type: ResolvedRefs    Status: True
- AttachedRoutes: 1
```

```bash
kubectl describe tlsroute -n mlops imagegen-route
```

`Status.Parents[0].Conditions`:
```
- Type: Accepted        Status: True
- Type: ResolvedRefs    Status: True
```

> 💡 TLSRoute가 안 보이면 NGF의 experimental flag가 안 켜진 것. setup.sh를 다시 돌리거나
> `kubectl -n nginx-gateway describe deploy nginx-gateway | grep experimental` 확인.

### 4) 검증 ② — 백엔드 Pod의 인증서가 정말 클라이언트까지 도달하는가? (가장 중요)

```bash
# -v: verbose, -k: 자체 서명 무시, --resolve: SNI 매핑
curl -vk --resolve imagegen.novatech.local:8443:127.0.0.1 \
  https://imagegen.novatech.local:8443/ 2>&1 | tee /tmp/imagegen-curl.log
```

출력에서 **TLS handshake 섹션**을 보라:

```
* Server certificate:
*  subject: CN=imagegen.novatech.local
*  issuer: CN=NovaTech-Lab-CA            ← 우리가 setup-certs.sh로 만든 자체 CA
*  ...
```

`issuer`가 **우리 자체 CA**인 것이 핵심이다. 만약 Gateway가 TLS를 종료했다면
issuer가 NGF의 default cert 또는 다른 cert가 됐을 것.

응답 본문도 확인:
```
< HTTP/1.1 200 OK
< Server: nginx/...
Hello from ImageGen TLS Pod!
```

→ Pod까지 트래픽이 도달했고, TLS는 클라이언트-Pod 간 직접 협상되었음을 입증.

### 5) 검증 ③ — openssl로 한 번 더 cross-check

```bash
echo | openssl s_client -connect 127.0.0.1:8443 \
  -servername imagegen.novatech.local 2>/dev/null \
  | openssl x509 -noout -subject -issuer
```

출력:
```
subject=CN=imagegen.novatech.local
issuer=CN=NovaTech-Lab-CA
```

두 줄 모두 우리가 만든 cert를 그대로 받아왔다는 증거다. Passthrough 검증 끝.

### 6) 검증 ④ — 음성 테스트 (negative test)

다른 SNI로 찌르면 어떻게 되는가?

```bash
curl -vk --resolve other.novatech.local:8443:127.0.0.1 \
  https://other.novatech.local:8443/ 2>&1 | grep -iE "(SSL|TLS|alert|fail)" | head -10
```

TLSRoute의 hostnames에 매칭되지 않으므로 NGF가 connection을 닫거나 reset 한다.
이는 Gateway가 SNI 기반 라우팅을 정확히 하고 있다는 또 다른 증거.

---

## ✅ 채점 포인트 (Self-Check)

1. **TLS Passthrough에서 path 기반 라우팅이 왜 불가능한가?**
   TLS 평문 필드는 SNI(hostname)뿐. path는 application data 안에 있어 암호화돼 있음.
   Gateway는 암호화된 본문을 열어볼 수 없으므로 path를 볼 방법이 없다.

2. **Gateway가 SNI를 보는 것은 "TLS 복호화"인가?**
   아니다. SNI는 TLS handshake의 `ClientHello`에 **평문**으로 들어있는 extension이다.
   복호화 없이도 읽을 수 있다. 이것이 Passthrough 라우팅의 기술적 기반이다.

3. **"도메인 1개 = 서비스 1개"인가? 같은 도메인에서 /generate, /status 등 여러 경로를 처리할 수 있는가?**
   가능하다. 단 경로 분기는 **Pod 내부**에서 일어난다.
   Gateway → 도메인 기반으로 Service까지 전달.
   Service → Pod에서 nginx/앱이 경로별 처리.
   
4. **TLS Passthrough에서 경로별로 다른 Pod로 라우팅하려면?**
   Gateway 레벨에서는 불가능하다. 3가지 선택:
   - 서비스마다 별도 도메인 (서브도메인 분리)
   - 내부 프록시 Pod 경유 (E2E 암호화는 반쪽짜리가 됨)
   - 서비스 메시 도입 (내부 mTLS 자동화)

5. **TLS Passthrough를 써야 하는 케이스 2가지를 말하라.**
   - 컴플라이언스상 L7 LB 복호화가 금지된 환경 (PII/PHI 처리)
   - 백엔드가 클라이언트 인증서를 직접 검증해야 하는 mTLS 구성

6. **"한 Pod에 컨테이너 여러 개 넣지 마라"는 규칙과 nginx 사이드카의 관계는?**
   - 금지 규칙의 대상은 **앱 관심사끼리** 묶는 것 (스케일링 단위가 달라지는 경우).
   - nginx(TLS 처리)는 **인프라 관심사**이므로 사이드카로 두는 것은 규칙 위반이 아니다.
   - Pod 내부 통신은 localhost(loopback). NIC을 타지 않아 "내부 네트워크 불신" 위협 모델 밖이다.

7. **"nginx → 다른 Pod로 포워딩"이 나쁜 이유는? 이 경우 올바른 선택은?**
   - Pod 간 통신이 평문이 되어 E2E 암호화가 깨짐. Passthrough를 쓰는 이유가 사라짐.
   - 올바른 선택: ① 단일 Pod로 완결 (상황 1, 2) 또는 ② 서비스 메시로 내부도 mTLS (상황 3).
   - 내부 암호화가 필요 없다면: 애초에 Passthrough 말고 HTTPRoute를 써라.

8. **운영 환경에서 자체 서명 CA를 쓰면 안 되는 이유는?**
   클라이언트가 CA를 신뢰해야 함. 자체 CA는 클라이언트가 모르므로 인증서 오류 발생.
   운영에서는 사내 PKI / cert-manager + Let's Encrypt 로 정식 cert 발급.

9. **Gateway의 `allowedRoutes.namespaces.selector`는 무엇의 라벨을 보는가? 라우트의 라벨인가, 네임스페이스의 라벨인가?**
   - **네임스페이스의 라벨**을 본다. 라우트의 라벨이 아니다.
   - 즉, TLSRoute가 mlops NS에 있다면 **mlops NS에 selector 라벨이 있어야** Gateway에 attach된다.
   - 이 설계의 보안적 의미:
     - NS 라벨은 보통 클러스터 관리자만 부여 가능 (권한 분리)
     - 만약 "라우트의 라벨"을 봤다면? 라우트를 만들 권한이 있는 누구나 라벨 붙여서 우회 가능
   - **Attached Routes: 0**이 떴다면 가장 먼저 NS 라벨을 의심하라.

---

## 🧹 정리 (Phase 3만)

```bash
# TLSRoute / Gateway / Pod / Service / ConfigMap 정리 (Secret은 보존)
bash cleanup.sh

# 인증서 Secret까지 함께 지우려면:
REMOVE_CERTS=yes bash cleanup.sh

# 로컬 cert 파일도 지우려면:
rm -rf ./certs
```

> `cleanup.sh`가 제거하지 않는 것: `mlops` 네임스페이스 자체, NGF 컨트롤러,
> Gateway API CRD, `--gateway-api-experimental-features` 플래그.
> 클러스터 전체를 초기화하려면 `kind delete cluster --name novatech`.

---

## 🔧 트러블슈팅

### ① NGF rollout stuck / "1 old replicas are pending termination"

**원인**: `--gateway-api-experimental-features` 플래그를 `replace-all-args` 방식으로 추가하면
매번 새 ReplicaSet이 생성되고, 수동 pod 삭제 시 구 RS가 pod를 재생성해 무한 pending이 된다.

**해결**:
```bash
bash reset-ngf.sh
```
scale 0 → 1 로 클린 재시작. 구 RS pod를 완전히 제거한 뒤 새 pod만 남긴다.

---

### ② Attached Routes: 0 (TLSRoute가 Gateway에 붙지 않음)

**체크리스트**:
```bash
# 1. mlops NS에 라벨이 있는가?
kubectl get ns mlops --show-labels
# → novatech.io/phase=3-mlops-tls 라벨이 있어야 한다.

# 없으면:
kubectl label ns mlops novatech.io/phase=3-mlops-tls --overwrite

# 2. TLSRoute가 존재하는가?
kubectl get tlsroute -n mlops

# 3. NGF experimental flag가 켜져 있는가?
kubectl -n nginx-gateway get deploy nginx-gateway \
  -o jsonpath='{.spec.template.spec.containers[0].args}' | tr ',' '\n'
# → "--gateway-api-experimental-features" 가 있어야 한다.
```

> Gateway의 `allowedRoutes.namespaces.selector`는 **네임스페이스** 라벨을 본다.
> TLSRoute 오브젝트의 라벨이 아니다. NS 라벨이 없으면 attach 자체가 안 된다.

---

### ③ NodePort 30443 충돌 오류

```
The Service 'imagegen-gateway-nginx' is invalid: spec.ports[0].nodePort:
  Invalid value: 30443: provided port is already allocated
```

**원인**: 다른 Service가 30443을 먼저 점유하고 있다.
```bash
kubectl get svc -A | grep 30443
```
ingress-nginx-controller가 30443을 쓰고 있다면 bootstrap.sh가 30444로 패치했는지 확인:
```bash
kubectl -n ingress-nginx get svc ingress-nginx-controller -o jsonpath='{.spec.ports[*].nodePort}'
```
30443이 보이면: `kubectl -n ingress-nginx patch svc ingress-nginx-controller --type=merge -p '{"spec":{"ports":[{"name":"http","port":80,"targetPort":"http","nodePort":30080},{"name":"https","port":443,"targetPort":"https","nodePort":30444}]}}'`

---

### ④ curl / openssl 연결은 되는데 응답이 없거나 `connection reset`

NGF data-plane nginx의 stream.conf에서 backend가 `connection-closed-server.sock`으로 연결되면
TLSRoute가 아직 프로그래밍되지 않은 것.

```bash
# NGF data-plane pod 이름 확인
kubectl -n nginx-gateway get pod -l "gateway.networking.k8s.io/gateway-name=imagegen-gateway"

# stream.conf 확인
kubectl -n nginx-gateway exec <POD> -c nginx -- cat /etc/nginx/stream-conf.d/stream.conf
# → upstream에 10.x.x.x:443 (실제 Pod IP) 가 있어야 한다.
```

실제 Pod IP가 없으면 TLSRoute Accepted / ResolvedRefs 조건을 다시 확인하라.
