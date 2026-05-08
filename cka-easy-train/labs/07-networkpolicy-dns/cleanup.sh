#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found
kubectl -n lab-07-netpol delete networkpolicy allow-frontend-to-backend allow-backend-from-frontend --ignore-not-found
echo "✅ Lab 07 정리 완료"
