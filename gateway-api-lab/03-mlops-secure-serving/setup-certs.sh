#!/usr/bin/env bash
# setup-certs.sh - 학습용 자체 서명 CA + 서버 인증서 생성, K8s Secret 등록.
#
# 운영에서는 cert-manager + 사내 PKI 또는 Let's Encrypt를 써야 한다.
# 여기서는 TLS Passthrough가 작동하는지 검증하는 게 목적이므로 자체 서명으로 충분.
set -euo pipefail
cd "$(dirname "$0")"

CERT_DIR="./certs"
DOMAIN="imagegen.novatech.local"
NS="mlops"

log() { echo -e "\033[1;36m[certs]\033[0m $*"; }

mkdir -p "${CERT_DIR}"
cd "${CERT_DIR}"

# ---------------------------------------------------------------
# 1. 자체 서명 CA 생성
# ---------------------------------------------------------------
if [ ! -f ca.key ]; then
  log "Self-signed CA 생성..."
  openssl genrsa -out ca.key 4096 2>/dev/null
  openssl req -x509 -new -nodes -key ca.key \
    -sha256 -days 3650 -out ca.crt \
    -subj "/CN=NovaTech-Lab-CA/O=NovaTech-Lab" 2>/dev/null
else
  log "CA 이미 존재. 재사용."
fi

# ---------------------------------------------------------------
# 2. 서버 인증서 생성 (CN + SAN with DNS:imagegen.novatech.local)
# ---------------------------------------------------------------
if [ ! -f server.crt ]; then
  log "서버 인증서 (CN=${DOMAIN}) 생성..."
  openssl genrsa -out server.key 2048 2>/dev/null

  cat > server.csr.cnf <<EOF
[req]
default_bits = 2048
prompt = no
default_md = sha256
distinguished_name = dn
req_extensions = req_ext

[dn]
CN = ${DOMAIN}
O = NovaTech-MLOps

[req_ext]
subjectAltName = @alt_names

[alt_names]
DNS.1 = ${DOMAIN}
DNS.2 = imagegen.mlops.svc.cluster.local
EOF

  openssl req -new -key server.key -out server.csr -config server.csr.cnf 2>/dev/null

  cat > server.ext.cnf <<EOF
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
subjectAltName = @alt_names
[alt_names]
DNS.1 = ${DOMAIN}
DNS.2 = imagegen.mlops.svc.cluster.local
EOF

  openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
    -out server.crt -days 365 -sha256 -extfile server.ext.cnf 2>/dev/null
else
  log "서버 인증서 이미 존재. 재사용."
fi

cd ..

# ---------------------------------------------------------------
# 3. K8s Secret 등록
# ---------------------------------------------------------------
log "네임스페이스 ${NS} 준비..."
# 1) 네임스페이스 생성 (이미 있으면 무시)
kubectl create ns "${NS}" 2>/dev/null || log "${NS} 이미 존재."

# 2) 라벨 부여 (Gateway의 allowedRoutes.namespaces.selector가 이 라벨을 본다)
#    --overwrite로 idempotent하게 만든다.
kubectl label ns "${NS}" novatech.io/phase=3-mlops-tls --overwrite

# 3) 검증: 라벨이 정말 붙었는지 확인 (없으면 TLSRoute가 attach 안 됨)
LABEL=$(kubectl get ns "${NS}" -o jsonpath='{.metadata.labels.novatech\.io/phase}')
if [ "${LABEL}" != "3-mlops-tls" ]; then
  echo "❌ NS ${NS}에 라벨이 안 붙었다. 진단:"
  kubectl get ns "${NS}" --show-labels
  exit 1
fi
log "라벨 확인 OK: novatech.io/phase=${LABEL}"

log "Secret 'imagegen-tls' 생성/갱신 (server.crt, server.key)..."
kubectl -n "${NS}" create secret tls imagegen-tls \
  --cert=${CERT_DIR}/server.crt \
  --key=${CERT_DIR}/server.key \
  --dry-run=client -o yaml | kubectl apply -f -

log "Secret 'imagegen-ca' 생성/갱신 (ca.crt, 검증용)..."
kubectl -n "${NS}" create secret generic imagegen-ca \
  --from-file=ca.crt=${CERT_DIR}/ca.crt \
  --dry-run=client -o yaml | kubectl apply -f -

log "✅ 인증서 / Secret 준비 완료."
log "다음 단계: bash setup.sh"
