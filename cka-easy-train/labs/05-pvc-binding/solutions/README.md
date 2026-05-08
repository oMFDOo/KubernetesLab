# Lab 05 — Solution

## 진단

```bash
kubectl -n lab-05-pvc get pvc,pod
# pvc/cache-pvc   Pending   ...   standard
# pod/cache-app   Pending

kubectl get pv cache-pv
# CAPACITY=2Gi, STORAGECLASS=train-ssd, STATUS=Available

kubectl -n lab-05-pvc describe pvc cache-pvc | tail -5
# Events: ...no persistent volumes available for this claim and no storage class is set
```

→ PVC `storageClassName=standard` ≠ PV `train-ssd`, PVC 5Gi > PV 2Gi.

## 수정 절차 (3단계)

### 1단계 — Pod 삭제 (PVC finalizer 풀기)

```bash
kubectl -n lab-05-pvc delete pod cache-app
```

> 💡 PVC 에는 `pv-protection` finalizer 가 있어, *마운트 중인 Pod 가 있으면*
> PVC 가 `Terminating` 에서 멈춘다. Pod 먼저.

### 2단계 — PVC 재생성

```bash
kubectl -n lab-05-pvc delete pvc cache-pvc
kubectl apply -f 01-fix-pvc.yaml
```

### 3단계 — Pod 재생성

```bash
kubectl -n lab-05-pvc apply -f ../manifest.yaml
# manifest.yaml 안의 PVC/SC/PV 는 이미 존재하므로 'unchanged' 표시되고
# Pod 만 새로 생성됨
```

## 검증

```bash
kubectl -n lab-05-pvc get pvc cache-pvc
# cache-pvc   Bound   cache-pv   2Gi   RWO   train-ssd

kubectl -n lab-05-pvc exec cache-app -- cat /data/hello.txt
# hello
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| PV ↔ PVC 4 매칭 | storageClassName / accessModes / capacity ≥ requests / selector |
| PVC immutable 필드 | accessModes / storageClassName / volumeMode / selector |
| PVC requests.storage | 확장만 가능 (`allowVolumeExpansion: true` SC), 축소 불가 |
| volumeBindingMode | `Immediate`(즉시) vs `WaitForFirstConsumer`(Pod 스케줄 후) |
| PVC 삭제 finalizer | 마운트 중 Pod 가 있으면 Terminating 으로 멈춤 → Pod 먼저 |

## Cheat Sheet — PV/PVC 매칭 한 줄 비교

```bash
kubectl get pv,pvc -A -o custom-columns=\
KIND:.kind,NAME:.metadata.name,SC:.spec.storageClassName,\
SIZE:.spec.capacity.storage,REQ:.spec.resources.requests.storage,\
MODE:.spec.accessModes,STATUS:.status.phase
```

## 응용 — PV ↔ PVC 매칭 안 되는 다른 시나리오

| 증상 | 원인 |
|---|---|
| PVC `Pending`, PV `Available` | storageClass 불일치 / size 초과 / accessModes 불일치 (이번 랩) |
| PVC `Pending`, PV 없음 | `provisioner` 동적 프로비저닝 실패 — SC/스토리지 백엔드 문제 |
| PVC `Bound` 인데 Pod `Pending` | nodeAffinity 불일치 (WaitForFirstConsumer + topology 제약) |
| PVC `Lost` | 바인딩됐던 PV 가 삭제됨 → PVC 재생성 |
