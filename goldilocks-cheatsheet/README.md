# Goldilocks Cheatsheet

> Quick reference for every command and pattern in this tutorial. | [← Lesson 10](../10-measuring-impact/)

Run every command from the root of this repo. In the lab, the cluster, kubectl, Helm 4, curl and jq are ready; on your own cluster (Kubernetes 1.36 to 1.38) the same commands and scripts work.

---

## Pinned Stack

| Component | Version | Installed from |
|---|---|---|
| Kubernetes (lab) | v1.37 (one-node cluster `lab`, node `lab-control-plane`) | the lab |
| Helm | 4 (v4.3.2 in the lab) | the lab |
| metrics-server | v0.9.1, namespace `kube-system` | release asset `components.yaml` + `--kubelet-insecure-tls` |
| VPA | 1.8.1 (chart `vertical-pod-autoscaler` 0.18.0), release `vpa`, namespace `vpa` | GitHub release asset, `manifests/00-vpa/values.yaml` |
| Goldilocks | v4.16.5 (chart 11.3.2), release `goldilocks`, namespace `goldilocks` | this repo's release asset, `manifests/01-goldilocks/values.yaml` |

---

## Install the Stack

```bash
# Check kubectl, Helm 4, curl, jq and the cluster
bash scripts/verify-prerequisites.sh

# Everything in one go (each download is checked against its sha256)
bash scripts/install-stack.sh
bash scripts/verify-goldilocks.sh
```

The same steps by hand:

```bash
# metrics-server v0.9.1. The kubelet's serving certificate is self-signed (not
# signed by the cluster CA), so add --kubelet-insecure-tls after --metric-resolution=15s
curl -fsSLO https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
echo "3c7f57cdbee0f57fb0259a150e8f6d6cb4f29d72d1aa5dce8803151dd6d4c2a1  components.yaml" | sha256sum -c -
awk '{ print } /^ *- --metric-resolution=15s$/ { sub(/-.*/, "- --kubelet-insecure-tls"); print }' \
  components.yaml > components-lab.yaml
kubectl apply -f components-lab.yaml
kubectl -n kube-system rollout status deployment/metrics-server

# VPA 1.8.1 (upstream chart 0.18.0): recommender, updater, admission controller
curl -fsSLO https://github.com/kubernetes/autoscaler/releases/download/vertical-pod-autoscaler-chart-0.18.0/vertical-pod-autoscaler-0.18.0.tgz
echo "5857105146c7efa294edef0f41d1ad1f787b02360deb7487b23a064a84d15637  vertical-pod-autoscaler-0.18.0.tgz" | sha256sum -c -
helm install vpa ./vertical-pod-autoscaler-0.18.0.tgz \
  --namespace vpa --create-namespace \
  --values manifests/00-vpa/values.yaml \
  --wait

# Goldilocks v4.16.5 (chart 11.3.2, an unmodified copy of the chart Fairwinds publishes)
curl -fsSLO https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/goldilocks-11.3.2.tgz
echo "15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427  goldilocks-11.3.2.tgz" | sha256sum -c -
helm install goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks --create-namespace \
  --values manifests/01-goldilocks/values.yaml \
  --wait

# Verify
kubectl get apiservice v1beta1.metrics.k8s.io   # AVAILABLE True
kubectl top nodes
kubectl get deploy -n vpa                        # vpa-recommender, vpa-updater, vpa-admission-controller
kubectl get pods -n goldilocks \
  -o jsonpath='{range .items[*]}{.spec.containers[0].image}{"\n"}{end}'
# Must show: us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5
```

**What `manifests/01-goldilocks/values.yaml` sets:**
```yaml
image:
  repository: us-docker.pkg.dev/fairwinds-ops/oss/goldilocks   # quay.io has no v4.15+ tags
  tag: v4.16.5
dashboard:
  replicaCount: 1
  flags:
    enable-cost: false        # cost data comes from insights.fairwinds.com, unreachable from the lab
  excludeContainers: "linkerd-proxy,istio-proxy"
vpa:
  enabled: false              # VPA installed on its own (already the chart default)
metrics-server:
  enabled: false              # same
```

**The recommender's floor** (`manifests/00-vpa/values.yaml`): per Pod, split between its containers, the VPA never recommends less than **15m CPU / 100Mi memory** (`--pod-recommendation-min-cpu-millicores=15`, `--pod-recommendation-min-memory-mb=100`; the upstream defaults are 25m / 250Mi). An idle container's recommendation is this floor, not a measurement.

---

## Deploy the Sample App

```bash
bash scripts/deploy-sample-app.sh
kubectl get pods -n metrics-app
# frontend (2), api (2), worker (1), load-generator (1), all Running
```

---

## Enable a Namespace

```bash
# Activate Goldilocks for a namespace
kubectl label namespace <ns> goldilocks.fairwinds.com/enabled=true

# Confirm label applied
kubectl get namespace <ns> --show-labels

# VPAs appear within seconds: goldilocks-<workload>, one per workload with running Pods
kubectl get vpa -n <ns>

# First recommendations: usually within a minute, up to about 90 s
kubectl wait --for=condition=RecommendationProvided vpa --all -n <ns> --timeout=180s

# Deactivate (Goldilocks deletes the VPAs it made)
kubectl label namespace <ns> goldilocks.fairwinds.com/enabled-

# Opt a namespace out even under on-by-default or include-namespaces
kubectl label namespace <ns> goldilocks.fairwinds.com/enabled=false --overwrite
```

---

## Read Recommendations

```bash
# Summary table (all VPAs in namespace)
kubectl get vpa -n <ns>
# Columns: NAME  MODE  CPU  MEM  PROVIDED  AGE  (CPU and MEM: first container's target)

# Full recommendation detail
kubectl describe vpa goldilocks-<workload> -n <ns>
# Look for: Recommendation → Container Recommendations

# Machine-readable: target CPU and memory for first container
kubectl get vpa goldilocks-<workload> -n <ns> \
  -o jsonpath='{.status.recommendation.containerRecommendations[0].target}'

# Every container's target in the namespace
kubectl get vpa -n <ns> -o json | \
  jq -r '.items[] | .metadata.name as $vpa
    | .status.recommendation.containerRecommendations[]?
    | "\($vpa | sub("^goldilocks-"; ""))/\(.containerName): cpu=\(.target.cpu) memory=\(.target.memory)"'

# When the recommender last refreshed each recommendation (the VPA has no such field)
kubectl get verticalpodautoscalercheckpoints -n <ns> \
  -o custom-columns=NAME:.metadata.name,FIRST_SAMPLE:.status.firstSampleStart,UPDATED:.status.lastUpdateTime

# Everything Goldilocks knows, as JSON
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary | jq .
```

---

## Open the Dashboard

In the lab, open the dashboard with the lab's dashboard link. On your own cluster:

```bash
kubectl -n goldilocks port-forward svc/goldilocks-dashboard 8080:80
# Open: http://localhost:8080
```

Dashboard URLs (on your own cluster, through the port-forward):
- Namespace list: `http://localhost:8080/namespaces`
- Namespace detail: `http://localhost:8080/dashboard/<namespace>`

JSON for one namespace, through the API server (no port needed, works in the lab too):

```bash
kubectl get --raw /api/v1/namespaces/goldilocks/services/goldilocks-dashboard:80/proxy/api/<ns> | jq .
```

---

## Manual VPA (Off Mode)

For a workload in a namespace Goldilocks does not manage. Never next to a Goldilocks VPA: two VPAs for one workload have undefined behavior.

```bash
kubectl apply -f - <<'EOF'
apiVersion: autoscaling.k8s.io/v1
kind: VerticalPodAutoscaler
metadata:
  name: my-vpa
  namespace: <ns>
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment      # or StatefulSet, DaemonSet, CronJob
    name: <workload>
  updatePolicy:
    updateMode: "Off"
  resourcePolicy:
    containerPolicies:
    - containerName: "*"
      minAllowed:         # above the 15m / 100Mi floor, or it changes nothing
        cpu: 25m
        memory: 128Mi
EOF
```

---

## VPA Update Modes (VPA 1.8.1)

| Mode | What it does |
|---|---|
| `Off` | Recommends only. The Goldilocks default |
| `Initial` | Sets requests when a Pod is created; never changes a running Pod |
| `Recreate` | Evicts Pods to apply new values. The default when `updateMode` is unset |
| `InPlaceOrRecreate` | Resizes a running Pod in place when it can (Kubernetes 1.35+), else evicts it. GA since VPA 1.6 |
| `InPlace` | Alpha: needs the admission controller's `InPlace` feature gate, refused otherwise |
| `Auto` | **Deprecated**, means `Recreate`; the API answers with a deprecation warning |

Every mode except `Off` needs the admission controller (it sets requests on new Pods); `Recreate`, `InPlaceOrRecreate` and `InPlace` also need the updater, which acts on running Pods. This tutorial's install runs both.

---

## Apply Recommendations

This tutorial's rule (ours, not a Kubernetes or Goldilocks rule): read the VPA's `target`, then

**Guaranteed QoS** (requests = limits = VPA target):
```bash
kubectl patch deployment <name> -n <ns> --type='json' -p='[
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/cpu","value":"<target-cpu>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"<target-mem>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/cpu","value":"<target-cpu>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/memory","value":"<target-mem>"}
]'
```

**Burstable QoS** (requests = VPA target, limits = 2 x target):
```bash
kubectl patch deployment <name> -n <ns> --type='json' -p='[
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/cpu","value":"<target-cpu>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"<target-mem>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/cpu","value":"<2x-target-cpu>"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/memory","value":"<2x-target-mem>"}
]'
```

The dashboard's Burstable column suggests request = `lowerBound` and limit = `upperBound`; early on `upperBound` is many cores, so it is a poor limit. Examples of both shapes: `manifests/02-recommendations/frontend-patched.yaml` and `api-patched.yaml`.

**Watch rollout and verify** (changing the template rolls out new Pods):
```bash
kubectl rollout status deployment/<name> -n <ns>
kubectl get pod -n <ns> -l app=<name> \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.qosClass}{"\n"}{end}'
# Expected: Guaranteed or Burstable on every Pod

# Rollback if needed
kubectl rollout undo deployment/<name> -n <ns>
```

---

## Advanced Configuration

Every `helm upgrade` uses the pinned chart file and the values file. Inline `--set` values split on commas, so a list needs `\,`.

```bash
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

On-by-default needs the flag on the controller **and** the dashboard (in `values.yaml`):
```yaml
controller:
  flags:
    on-by-default: "true"
    exclude-namespaces: "kube-system,kube-public,kube-node-lease,local-path-storage,goldilocks,vpa"
dashboard:
  flags:
    enable-cost: false
    on-by-default: true
```

```bash
# Ignore controller kinds cluster-wide (exact kind names)
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --set-string 'controller.flags.ignore-controller-kind=Job\,CronJob' \
  --wait

# Manage listed namespaces in addition to the labelled ones
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --set-string 'controller.flags.include-namespaces=production\,staging' \
  --wait

# Hide sidecar containers from the dashboard, cluster-wide
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --set-string 'dashboard.excludeContainers=linkerd-proxy\,istio-proxy\,envoy' \
  --wait

# Verify active controller flags
kubectl describe deployment goldilocks-controller -n goldilocks | grep -A 10 "Command:"
```

Keys on namespaces and workloads (a workload's key overrides its namespace's):

```bash
# Durable floor for every Goldilocks VPA in a namespace (a kubectl patch on the VPA is reverted)
kubectl annotate namespace <ns> \
  'goldilocks.fairwinds.com/vpa-resource-policy={"containerPolicies":[{"containerName":"*","minAllowed":{"cpu":"25m","memory":"128Mi"}}]}'

# Update mode for one workload: Off, Initial, Recreate, InPlaceOrRecreate, InPlace (auto = Recreate)
kubectl annotate deployment <name> -n <ns> \
  goldilocks.fairwinds.com/vpa-update-mode=InPlaceOrRecreate

# Hide containers of one workload from the dashboard and summary: an ANNOTATION
# (a label is ignored). The VPA still recommends them.
kubectl annotate deployment <name> -n <ns> \
  goldilocks.fairwinds.com/exclude-containers=istio-proxy

# Stop the VPA computing one container: mode Off in the workload's resource policy
kubectl annotate deployment <name> -n <ns> \
  'goldilocks.fairwinds.com/vpa-resource-policy={"containerPolicies":[{"containerName":"istio-proxy","mode":"Off"}]}'

# Remove a key
kubectl annotate deployment <name> -n <ns> goldilocks.fairwinds.com/vpa-update-mode-
```

There is no key that opts one workload out of a managed namespace.

---

## Cleanup

```bash
# Removes metrics-app, Goldilocks, the VPA (and its CRDs) and metrics-server; leaves the cluster
bash scripts/cleanup.sh
```

---

## QoS Class Reference

| Class | Condition | Kernel OOM killer (`oom_score_adj`) |
|-------|-----------|------------------|
| `Guaranteed` | every container has CPU and memory requests equal to its limits | -997: last candidate |
| `Burstable` | not Guaranteed, at least one request or limit set | 2 to 999, by memory request |
| `BestEffort` | no requests or limits at all | 1000: first candidate |

A Guaranteed container is still OOM-killed when it exceeds its own memory limit. Under node pressure the kubelet evicts by usage over requests, then Priority, not by QoS class.

Check a pod's QoS class:
```bash
kubectl get pod <pod> -n <ns> -o jsonpath='{.status.qosClass}'
```

---

## VPA Recommendation Fields

| Field | What it is | Use for |
|-------|---------|---------|
| `lowerBound` | P50 of usage + 15%, scaled down while history is short | The dashboard's Burstable request |
| `target` | P90 of usage + 15% (memory: of daily peaks), within `minAllowed`/`maxAllowed` | Guaranteed requests and limits; Burstable requests |
| `uncappedTarget` | The target before `minAllowed`/`maxAllowed` | Diagnostic |
| `upperBound` | P95 of usage + 15%, x `1 + 1/days of history` (x3 at 12 h, x2 at 24 h, x1.14 at a week) | Burstable limits **after about a week of data only** |

---

## Common Pitfalls

| Problem | Cause | Fix |
|---------|-------|-----|
| `ImagePullBackOff` on Goldilocks pods | Image from `quay.io/fairwinds/goldilocks`, which has no v4.15+ tags | Use the chart's default `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks` |
| Downloading the chart from `charts.fairwinds.com` fails in the lab | The lab cannot reach that host | Install from `./goldilocks-11.3.2.tgz` (this repo's release asset) |
| metrics API not Available, `kubectl top` fails | metrics-server without `--kubelet-insecure-tls` on a cluster with self-signed kubelet certificates | Apply `components.yaml` with the flag added (see Install) |
| `kubectl top nodes` fails right after install | API registration takes ~30s | Wait and retry |
| No VPAs appear after labeling | No running Pods in the namespace (a workload scaled to 0 gets none), its kind is in `ignore-controller-kind`, or the controller is not running | `kubectl get pods -n <ns>`, `kubectl get pods -n goldilocks` |
| `PROVIDED: False` | First recommendation usually comes within a minute, up to about 90 s; longer means the recommender gets no metrics | Wait with `kubectl wait` (above); check `kubectl top pods -n <ns>` |
| Every target is 15m / 100Mi | Idle containers sit at the recommender's floor | Expected; only busy containers rise above it |
| `minAllowed` disappears from a Goldilocks VPA | The controller rewrites the VPA spec on every reconcile | Use the `vpa-resource-policy` annotation |
| `exclude-containers` has no effect | Set as a label | Set it as an annotation on the workload |
| `Warning: ... "Auto" mode is deprecated` | `updateMode: Auto` | Name the mode: `Recreate` or `InPlaceOrRecreate` |
| VPA with `InPlace` refused | Alpha mode, admission controller feature gate off | Use `InPlaceOrRecreate` |
| VPA upperBound is unrealistically large | Short history: x2 after a day, huge in the first hours | Use `target` for requests; set limits yourself (2 x target) |
