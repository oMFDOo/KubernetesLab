#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

[[ "${1:-}" == "--skip-namespace" ]] || \
  kubectl apply -f "${ROOT_DIR}/common/00-namespaces.yaml"

kubectl apply -f "${SCRIPT_DIR}/manifest.yaml"
echo "✅ Lab 01 배포 완료. README.md 의 Task 를 진행하세요."
