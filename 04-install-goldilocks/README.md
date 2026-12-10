# Lesson 04: Installing Goldilocks

> **Duration**: ~20 minutes | **Level**: Beginner | [← Lesson 03](../03-vpa-fundamentals/) | [Next →](../05-enable-and-observe/)

## Overview

Goldilocks does not measure anything itself. It creates VPA objects and shows what the VPA recommends, and the VPA's recommender computes those numbers from the metrics API that metrics-server serves. So the install has three parts, in this order: metrics-server, the VPA, then Goldilocks with its two components, a **controller** that creates VPA objects and a **dashboard** that shows their recommendations in a web UI.

Every file comes from a pinned GitHub release, and you check its sha256 before you use it. A file whose checksum does not match is not the file this tutorial was tested with, and you do not install it.

**Prerequisites:** Completed Lesson 01 (Your lab environment) and Lesson 03 (VPA objects, modes and recommendations); lesson 01 describes the VPA's recommender, updater and admission controller. The lab has `kubectl`, Helm 4, `curl`, `jq` and `sha256sum`. To follow along on your own cluster, use Kubernetes 1.36 to 1.38 (the range VPA 1.8 supports) with the same commands.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The lab has this repo's files. Run every command below from the repo root: the Helm values files are `manifests/00-vpa/values.yaml` and `manifests/01-goldilocks/values.yaml`.

---

## Learning Objectives

- Install metrics-server v0.9.1, the VPA 1.8.1 and Goldilocks v4.16.5 from pinned files, checking each file's sha256
- Know why metrics-server needs `--kubelet-insecure-tls` on this cluster and what the VPA's floor flags do
- Understand the difference between the Goldilocks controller and dashboard
- Know where the Goldilocks image lives since v4.15.0
- Verify the installation is healthy

---

## How Goldilocks Works

```
┌─────────────────────────────────────────────────────────┐
│  Your Cluster                                           │
│                                                         │
│  ┌──────────────────┐    creates    ┌───────────────┐   │
│  │ Goldilocks       │ ────────────► │ VPA objects   │   │
│  │ Controller       │               │ (Off mode)    │   │
│  └──────────────────┘               └───────┬───────┘   │
│                                             │           │
│                                      reads  │           │
│                                             ▼           │
│  ┌──────────────────┐    reads    ┌────────────────┐    │
│  │ Goldilocks       │ ──────────► │ VPA            │    │
│  │ Dashboard        │             │ Recommendations│    │
│  └──────────────────┘             └────────────────┘    │
└─────────────────────────────────────────────────────────┘
```

1. You label a namespace with `goldilocks.fairwinds.com/enabled=true`
2. The **controller** sees the label and creates a VPA object for each workload in that namespace (Deployment, StatefulSet, DaemonSet, CronJob and so on), in `Off` mode by default
3. The VPA's recommender reads the Pods' usage from the metrics API and computes recommendations
4. The **dashboard** reads the VPA objects and shows the recommendations as a web UI

---

## Step 1: Install metrics-server v0.9.1

metrics-server publishes one manifest per release, `components.yaml`. Download it and check it:

```bash
curl -fsSLO https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
echo "3c7f57cdbee0f57fb0259a150e8f6d6cb4f29d72d1aa5dce8803151dd6d4c2a1  components.yaml" | sha256sum -c -
```

Expected output:

```
components.yaml: OK
```

### Add `--kubelet-insecure-tls`

metrics-server reads usage from every node's kubelet over HTTPS and, by default, checks the kubelet's serving certificate against the cluster's certificate authority. On the lab cluster the kubelet's serving certificate is self-signed, not signed by the cluster CA, so that check fails and metrics-server reports no metrics. The `--kubelet-insecure-tls` flag skips the check. The metrics-server README marks it "for testing purposes only"; on a production cluster, have the kubelets' serving certificates signed by the cluster CA instead.

The flag goes into the container's argument list, on a new line after `--metric-resolution=15s`. This `awk` command prints every line and, after the `--metric-resolution=15s` line, prints a copy of it with the argument replaced, so the indentation matches:

```bash
awk '{ print } /^ *- --metric-resolution=15s$/ { sub(/-.*/, "- --kubelet-insecure-tls"); print }' \
  components.yaml > components-lab.yaml
grep -n -e '--metric-resolution' -e '--kubelet-insecure-tls' components-lab.yaml
```

Expected output:

```
140:        - --metric-resolution=15s
141:        - --kubelet-insecure-tls
```

You can make the same change by hand in an editor: add `- --kubelet-insecure-tls` under `- --metric-resolution=15s`, at the same indentation.

### Apply and wait for the metrics API

```bash
kubectl apply -f components-lab.yaml
kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s
kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=120s
```

The last command waits until the API server can reach metrics-server through the `v1beta1.metrics.k8s.io` APIService. Then ask for node metrics:

```bash
kubectl top nodes
```

Example output (your numbers will differ):

```
NAME                CPU(cores)   CPU(%)   MEMORY(bytes)   MEMORY(%)
lab-control-plane   451m         11%      595Mi           7%
```

If `kubectl top` answers `metrics not available yet`, wait 15 seconds: metrics-server scrapes every 15 seconds and needs one scrape first.

---

## Step 2: Install the VPA 1.8.1

The VPA project publishes a Helm chart as a GitHub release asset. Chart 0.18.0 installs VPA 1.8.1:

```bash
curl -fsSLO https://github.com/kubernetes/autoscaler/releases/download/vertical-pod-autoscaler-chart-0.18.0/vertical-pod-autoscaler-0.18.0.tgz
echo "5857105146c7efa294edef0f41d1ad1f787b02360deb7487b23a064a84d15637  vertical-pod-autoscaler-0.18.0.tgz" | sha256sum -c -

helm install vpa ./vertical-pod-autoscaler-0.18.0.tgz \
  --namespace vpa \
  --create-namespace \
  --values manifests/00-vpa/values.yaml \
  --wait
```

`--wait` makes Helm 4 wait until the Deployments are ready before it reports `STATUS: deployed`.

The values file `manifests/00-vpa/values.yaml` does three things:

- `fullnameOverride: vpa` names the Deployments `vpa-recommender`, `vpa-updater` and `vpa-admission-controller` (without it they are `vpa-vertical-pod-autoscaler-recommender` and so on).
- One replica of each component. The chart runs two, which a one-node lab does not need.
- Two **floor flags** on the recommender:

```yaml
recommender:
  extraArgs:
    - --pod-recommendation-min-cpu-millicores=15
    - --pod-recommendation-min-memory-mb=100
```

The recommender never recommends less than a per-Pod minimum, split between the Pod's containers. The upstream defaults are 25m CPU and 250Mi memory; this tutorial sets 15m and 100Mi, the values Fairwinds' own VPA chart uses. Remember these two numbers: an idle container's recommendation is exactly 15m / 100Mi, and that is the floor, not a measurement of the container.

> 💡 **No certificate step.** The VPA's admission controller is a webhook, and the API server only calls it over TLS. The upstream install script generates that certificate with `openssl`; this chart generates the CA and the certificate itself when Helm renders it, so there is nothing to run by hand.

Check the three components and the two CRDs:

```bash
kubectl get deployments -n vpa
kubectl get crd | grep autoscaling.k8s.io
```

Expected output (ages will differ):

```
NAME                       READY   UP-TO-DATE   AVAILABLE   AGE
vpa-admission-controller   1/1     1            1           45s
vpa-recommender            1/1     1            1           45s
vpa-updater                1/1     1            1           45s

verticalpodautoscalercheckpoints.autoscaling.k8s.io   2026-12-10T09:14:02Z
verticalpodautoscalers.autoscaling.k8s.io             2026-12-10T09:14:02Z
```

---

## Step 3: Install Goldilocks v4.16.5

The Goldilocks chart 11.3.2 is published only on `charts.fairwinds.com`, which the lab cannot reach. This repo's GitHub release carries a byte-identical copy: its sha256 is the same digest Fairwinds lists for the chart in its own chart index.

```bash
curl -fsSLO https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/goldilocks-11.3.2.tgz
echo "15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427  goldilocks-11.3.2.tgz" | sha256sum -c -

helm install goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --create-namespace \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

Look for `STATUS: deployed` in Helm's output. A later `helm upgrade` uses the same file path, never an unpinned chart name, so the chart version cannot move under you.

### What the values file sets

The settings in `manifests/01-goldilocks/values.yaml`:

```yaml
image:
  repository: us-docker.pkg.dev/fairwinds-ops/oss/goldilocks
  tag: v4.16.5

dashboard:
  replicaCount: 1
  flags:
    enable-cost: false

vpa:
  enabled: false
metrics-server:
  enabled: false
```

- `image` is the chart's default image. It is written out so the version is visible in the repo.
- `dashboard.replicaCount: 1`: the chart runs two dashboard replicas by default; one is enough here.
- `enable-cost: false`: the dashboard's cost estimates fetch prices from `insights.fairwinds.com`, which the lab cannot reach. With the flag off, the dashboard does not offer them.
- `vpa.enabled` and `metrics-server.enabled`: the chart bundles optional sub-charts for both. They are already off by default; the file sets them so the intent is explicit. Turning `vpa.enabled` on would install Fairwinds' VPA chart (VPA 1.7.1) next to the VPA 1.8.1 from step 2.

> ⚠️ **The image registry moved in v4.15.0.** Fairwinds moved the Goldilocks image from `quay.io/fairwinds/goldilocks` to `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks`. `quay.io` has no v4.15 or later tags, so an old values file that still points `image.repository` at `quay.io` fails with `ImagePullBackOff`. Chart 11.x uses the new registry by default.

---

## Step 4: Verify the Installation

### Check pods are Running

```bash
kubectl get pods -n goldilocks
```

Expected output (Pod name suffixes and ages will differ):

```
NAME                                     READY   STATUS    RESTARTS   AGE
goldilocks-controller-7c9f6d8b5d-x2lqp   1/1     Running   0          40s
goldilocks-dashboard-5b8d7f6c9-kq7tm     1/1     Running   0          40s
```

One controller and one dashboard, each `1/1 Running`. If either shows `ImagePullBackOff`, see the troubleshooting section below.

### Check the service

```bash
kubectl get svc -n goldilocks
```

Example output:

```
NAME                   TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE
goldilocks-dashboard   ClusterIP   10.96.142.31   <none>        80/TCP    40s
```

The Service listens on port 80 and forwards to the dashboard container's port 8080.

### Confirm the image

```bash
kubectl get pods -n goldilocks \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.containers[0].image}{"\n"}{end}'
```

Expected output:

```
goldilocks-controller-7c9f6d8b5d-x2lqp   us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5
goldilocks-dashboard-5b8d7f6c9-kq7tm     us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5
```

### Verify with the built-in script

```bash
bash scripts/verify-goldilocks.sh
```

It checks the metrics API, the VPA's CRDs, components and floor flags, and both Goldilocks Deployments, and asks the dashboard's `/health` through the API server:

```
Goldilocks tutorial: stack check

metrics-server
  PASS: metrics API v1beta1.metrics.k8s.io is Available
  PASS: metrics-server image registry.k8s.io/metrics-server/metrics-server:v0.9.1
VPA
  PASS: CRD verticalpodautoscalers.autoscaling.k8s.io
  PASS: CRD verticalpodautoscalercheckpoints.autoscaling.k8s.io
  PASS: vpa-recommender ready (registry.k8s.io/autoscaling/vpa-recommender:1.8.1)
  PASS: vpa-updater ready (registry.k8s.io/autoscaling/vpa-updater:1.8.1)
  PASS: vpa-admission-controller ready (registry.k8s.io/autoscaling/vpa-admission-controller:1.8.1)
  PASS: recommender floor 15m CPU / 100Mi memory
Goldilocks
  PASS: goldilocks-controller ready (us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5)
  PASS: goldilocks-dashboard ready (us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5)
  PASS: dashboard /health answers OK

Stack check passed.
```

---

## The One-Command Path

`scripts/install-stack.sh` runs steps 1 to 3 for you: it downloads the three files, refuses any whose sha256 does not match, adds `--kubelet-insecure-tls` with the same `awk` line, and installs the VPA and Goldilocks with the same values files. It uses `helm upgrade --install`, so running it a second time is safe.

```bash
bash scripts/install-stack.sh
bash scripts/verify-goldilocks.sh
```

Use it to rebuild the stack quickly, or on your own cluster. `STOP_AFTER=vpa bash scripts/install-stack.sh` stops after the VPA.

---

## Understanding the Two Components

### Controller

The controller watches for namespaces labeled with `goldilocks.fairwinds.com/enabled=true`. When it finds one, it:
- Creates a `VerticalPodAutoscaler` object for each top-level workload there: every Deployment, StatefulSet, DaemonSet and CronJob, and every Job or ReplicaSet with no owner. It lists the workloads themselves, so a workload scaled to 0 still gets a VPA, which reports `NoPodsMatched` and no recommendation until a Pod runs.
- Names each VPA `goldilocks-<workload-name>`
- Sets the VPA's update mode to `Off` (the VPA only recommends and never touches a Pod), unless the namespace or workload asks for another mode (Lesson 08)
- Deletes the VPA if the workload is removed or the label is removed

### Dashboard

The dashboard is a read-only web UI that:
- Lists the namespaces that carry the Goldilocks label
- For each namespace, shows each workload's current resource requests and limits
- Displays the VPA's `lowerBound`, `target` and `upperBound` recommendations
- Generates copy-pasteable YAML for both Guaranteed and Burstable configurations

---

## Helm Chart Version Note

The chart version, the chart's `appVersion` and the image it runs are three different numbers:

| Chart version | `appVersion` in Chart.yaml | Image tag the chart runs |
|--------------|-----------------|---------------|
| 11.3.2 | v4.16.3 | v4.16.5 |

`helm list -n goldilocks` shows the `appVersion`, v4.16.3. Chart 11.3.2's own `values.yaml` sets `image.tag: v4.16.5`, so the Pods run v4.16.5, and our values file sets the same tag. The image check in step 4 tells you what is running; `helm list` does not.

---

## Troubleshooting

### A download fails its sha256 check

`sha256sum -c` prints `FAILED` and exits non-zero. Delete the file and download it again. If it still fails, do not install it: the file is not the one this tutorial pins.

### The metrics API is not Available

```bash
kubectl -n kube-system logs deploy/metrics-server
```

A line about failing to verify the kubelet's x509 certificate means `--kubelet-insecure-tls` is missing. Check `components-lab.yaml` with the `grep` from step 1 and apply it again.

### `ImagePullBackOff` on goldilocks pods

```bash
kubectl describe pod -n goldilocks -l app.kubernetes.io/name=goldilocks
# Look for: "Failed to pull image"
```

If the image in the error starts with `quay.io/fairwinds/goldilocks`, something overrode the chart's registry. Check the values Helm used:

```bash
helm get values goldilocks -n goldilocks
```

`image.repository` must be `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks`.

### Controller pod running but no VPAs appear

This is expected: the controller only creates VPAs after you label a namespace. That step comes in Lesson 05.

### The dashboard lists no namespaces

Same cause. The dashboard lists only namespaces labeled with `goldilocks.fairwinds.com/enabled=true`, and none is labeled yet.

---

## Verification Checklist

```bash
# Metrics API served by metrics-server
kubectl get apiservice v1beta1.metrics.k8s.io
# AVAILABLE should be: True

# VPA components, one replica each
kubectl get deployments -n vpa

# Goldilocks controller and dashboard Running
kubectl get pods -n goldilocks

# Correct image
kubectl get pods -n goldilocks \
  -o jsonpath='{range .items[*]}{.spec.containers[0].image}{"\n"}{end}'
# Both lines should be: us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5

# Helm releases healthy
helm list -n vpa
helm list -n goldilocks
# STATUS should be: deployed

# Everything at once
bash scripts/verify-goldilocks.sh
```

---

## Practice in the Lab

The first lab of the [Goldilocks course on devoriales.com](https://devoriales.com/quiz/21/goldilocks-tutorial) starts from an empty one-node cluster named `lab`. You install metrics-server, the VPA and Goldilocks from the pinned files, and each step is checked when you finish it.

---

## What's Next

In [Lesson 05](../05-enable-and-observe/), you'll label the `metrics-app` namespace to activate Goldilocks, watch it create VPA objects, and read the first recommendations.
