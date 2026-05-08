#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found
kubectl delete pv cache-pv --ignore-not-found
kubectl delete storageclass train-ssd --ignore-not-found
echo "✅ Lab 05 정리 완료"
