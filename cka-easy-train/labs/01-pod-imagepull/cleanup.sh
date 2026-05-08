#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
kubectl delete -f "${SCRIPT_DIR}/manifest.yaml" --ignore-not-found
echo "✅ Lab 01 정리 완료"
