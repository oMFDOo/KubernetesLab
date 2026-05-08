# Lab 06 — Solution

## 진단

```bash
SA=system:serviceaccount:lab-06-rbac:viewer-sa
NS=lab-06-rbac

kubectl auth can-i list pods --as=$SA -n $NS
# no                                       ← 두 결함이 합쳐진 결과 (Role 부족 + Binding 오타)

kubectl -n $NS get role viewer-role -o yaml | tail -8
# rules:
# - apiGroups: [""]
#   resources: ["pods"]
#   verbs: ["get"]                         ← 결함 1: list/watch 누락

kubectl -n $NS get rolebinding viewer-binding -o jsonpath='{.subjects[0].name}'; echo
# viwer-sa                                 ← 결함 2: 오타
```

## 수정 (Role + RoleBinding 동시에)

### Role 보강

```bash
kubectl apply -f 01-fix-role.yaml
# 또는
kubectl -n $NS patch role viewer-role --type=json -p='[
  {"op":"replace","path":"/rules/0/verbs","value":["get","list","watch"]},
  {"op":"add","path":"/rules/-","value":{"apiGroups":[""],"resources":["configmaps"],"verbs":["get","list"]}}
]'
```

### RoleBinding subject 수정

```bash
kubectl apply -f 02-fix-rolebinding.yaml
# 또는 (가장 빠름)
kubectl -n $NS patch rolebinding viewer-binding --type=json \
  -p='[{"op":"replace","path":"/subjects/0/name","value":"viewer-sa"}]'
```

## 검증

```bash
for v in get list watch; do
  echo -n "pods $v: "
  kubectl auth can-i $v pods --as=$SA -n $NS
done
# yes / yes / yes

kubectl auth can-i list configmaps --as=$SA -n $NS
# yes

kubectl -n $NS exec viewer-shell -- kubectl get pods -n $NS
# Pod 목록 출력
```

---

## 핵심 학습 정리

| 개념 | 한 줄 요약 |
|---|---|
| RBAC 4구성 | SA + Role(권한 정의) + RoleBinding(연결) + Namespace |
| `kubectl auth can-i --as=` | RBAC 디버깅 표준. 권한 체크에 별도 Pod 안 띄워도 됨 |
| `--list` 플래그 | SA 의 *모든* 권한 한 번에 조회 |
| RoleBinding immutable | `roleRef` 는 immutable, `subjects` 는 patch 가능 |
| apiGroup 의 함정 | core API = `""`, apps = `"apps"`, rbac = `"rbac.authorization.k8s.io"` |
| Role vs ClusterRole | Role = 단일 ns, ClusterRole = 전역 (Node, PV, ClusterRoleBinding 등) |

## 자주 쓰는 RBAC API Group 목록

| 리소스 | apiGroup |
|---|---|
| Pod, Service, ConfigMap, Secret, Namespace | `""` (core) |
| Deployment, ReplicaSet, StatefulSet, DaemonSet | `apps` |
| Job, CronJob | `batch` |
| Ingress, NetworkPolicy | `networking.k8s.io` |
| Role, RoleBinding, ClusterRole, ClusterRoleBinding | `rbac.authorization.k8s.io` |
| StorageClass, PV (cluster-scope) | `storage.k8s.io` |

## Cheat Sheet

```bash
# 임시로 SA 하나 생성 + Role + RoleBinding 한 번에
kubectl -n my-ns create sa my-sa
kubectl -n my-ns create role my-role --verb=get,list,watch --resource=pods,configmaps
kubectl -n my-ns create rolebinding my-bind --role=my-role --serviceaccount=my-ns:my-sa

# 권한 한 줄 체크
kubectl auth can-i list pods --as=system:serviceaccount:my-ns:my-sa -n my-ns
```
