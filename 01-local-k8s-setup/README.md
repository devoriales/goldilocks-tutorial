# Lesson 01: Your Lab Environment

> **Duration**: ~10 minutes | **Level**: Beginner | [← All Lessons](../) | [Next →](../02-intro-resource-problem/)

## Overview

The hands-on parts of this tutorial run in browser labs on devoriales.com. Each lab opens a terminal on a Linux machine with its own Kubernetes cluster, so there is nothing to install on your computer.

This lesson describes that environment: the cluster and the tools in the terminal, the two components Goldilocks depends on (metrics-server and the Vertical Pod Autoscaler, VPA), the versions this tutorial pins, and how the stack gets installed.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> Every file a lesson names (scripts, Helm values, sample app manifests) is in this repo, and the commands run from the repo root. The labs fetch these files for you.

---

## Learning Objectives

- Know what the lab gives you: a one-node cluster named `lab`, kubectl, Helm 4, curl and jq
- Understand why metrics-server and the VPA are prerequisites for Goldilocks, and what each VPA component does
- Know why metrics-server needs `--kubelet-insecure-tls` on this cluster
- Know the pinned versions and where the install scripts are
- Check that the environment is ready

---

## Prerequisites

None for the labs: the terminal has everything the lessons use. To follow along on your own cluster instead, you need Kubernetes 1.36 to 1.38 (the versions VPA 1.8 supports), kubectl, Helm 4, curl and jq; the same scripts work there.

---

## The Lab Environment

| Item | In the lab |
|------|------------|
| Cluster | One node, named `lab`; kubectl context `lab`; node `lab-control-plane` |
| Kubernetes | v1.37 (server v1.37.0) |
| kubectl | v1.37.2 |
| Helm | Helm 4 (v4.3.2) |
| Other tools | curl, jq |
| Shell | bash |

The course has three labs, after Lessons 04, 06 and 08. Each lab starts a fresh cluster. The first lab starts with nothing installed: you install metrics-server, the VPA and Goldilocks yourself. The later labs start with what the lessons before them set up, so you do not need to keep anything running between sessions.

---

## What Goldilocks Needs: metrics-server and the VPA

Goldilocks measures nothing itself. The numbers on its dashboard pass through three components:

1. The kubelet on each node tracks the CPU and memory every container uses.
2. **metrics-server** collects those figures from every kubelet every 15 seconds and serves them through the Kubernetes Metrics API (`metrics.k8s.io`). `kubectl top` reads the same API.
3. The **VPA recommender** reads the Metrics API every minute, keeps a usage history per container, and writes a recommendation into the status of each `VerticalPodAutoscaler` object.

Goldilocks creates one VPA object per workload in the namespaces you enable, and its dashboard reads the recommendations back out of those objects. Without metrics-server the recommender has no data. Without the VPA's custom resource definitions (CRDs) Goldilocks cannot create its VPA objects.

The VPA has three components, each a Deployment in namespace `vpa`:

| Component | Role |
|-----------|------|
| `vpa-recommender` | Reads usage from the Metrics API, keeps the history, and calculates `lowerBound`, `target` and `upperBound` for every container a VPA object covers |
| `vpa-updater` | Applies recommendations to running Pods. In `Recreate` mode it evicts a Pod so it is recreated with the new values; in `InPlaceOrRecreate` mode it resizes the running Pod in place when it can and evicts it otherwise; in `InPlace` mode (alpha, off in this tutorial) it only resizes in place. It does nothing for VPAs in `Off` or `Initial` mode |
| `vpa-admission-controller` | A mutating admission webhook: when a Pod is created, it sets the Pod's requests (and limits, in proportion) from the recommendation, in every mode except `Off` |

Goldilocks creates its VPAs in `Off` mode by default, so with Goldilocks alone only the recommender does any work. The updater and the admission controller matter once you choose another update mode, which Lessons 03 and 08 cover.

The VPA chart also installs two CRDs: `verticalpodautoscalers.autoscaling.k8s.io` and `verticalpodautoscalercheckpoints.autoscaling.k8s.io`. They must exist before Goldilocks can create VPA objects.

> 💡 **The recommender's floor.** `manifests/00-vpa/values.yaml` starts the recommender with `--pod-recommendation-min-cpu-millicores=15` and `--pod-recommendation-min-memory-mb=100`: it never recommends less than 15m CPU and 100Mi memory per Pod. Lesson 03 explains why an idle container's recommendation is exactly this floor.

---

## Why metrics-server Needs `--kubelet-insecure-tls` Here

metrics-server connects to each kubelet over HTTPS and, by default, verifies the kubelet's serving certificate against the cluster's certificate authority (CA). On the lab cluster the kubelet's serving certificate is self-signed, not signed by the cluster CA, so that check fails and the Metrics API never becomes available.

The `--kubelet-insecure-tls` flag skips the check. The upstream `components.yaml` for v0.9.1 does not include it, so `scripts/install-stack.sh` adds it right after `--metric-resolution=15s` before applying the file:

```yaml
        # metrics-server container args (excerpt)
        - --metric-resolution=15s
        - --kubelet-insecure-tls    # added: the kubelet's serving certificate is self-signed
```

The metrics-server README marks this flag "for testing purposes only". On a production cluster, give the kubelets serving certificates signed by the cluster CA instead.

---

## Pinned Versions

| Component | Version | Source | Namespace |
|-----------|---------|--------|-----------|
| Kubernetes | v1.37 (server v1.37.0, kubectl v1.37.2) | The lab cluster | |
| Helm | v4.3.2 | The lab terminal | |
| metrics-server | v0.9.1 | Release asset `components.yaml`, image `registry.k8s.io/metrics-server/metrics-server:v0.9.1` | `kube-system` |
| VPA | 1.8.1 | Upstream chart `vertical-pod-autoscaler` 0.18.0 (a GitHub release asset of kubernetes/autoscaler), values `manifests/00-vpa/values.yaml` | `vpa` |
| Goldilocks | v4.16.5 | Chart 11.3.2, image `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5`, values `manifests/01-goldilocks/values.yaml` | `goldilocks` |
| Sample app | nginx 1.30.9-alpine, go-httpbin 2.26.0, python 3.15.3-alpine, busybox 1.38.0 | `sample-app/`, every image pinned by tag and digest | `metrics-app` |

Fairwinds publishes the Goldilocks chart only on `charts.fairwinds.com`, which the labs cannot reach. This repo's release `charts-goldilocks-11.3.2` carries a byte-identical copy: its sha256, `15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427`, equals the digest in Fairwinds' own chart index. Installs and upgrades in this tutorial always use that file, never an unpinned chart name.

---

## How the Stack Gets Installed

From the repo root, one script installs all three components at the pinned versions:

```bash
# Downloads components.yaml, the VPA chart and the Goldilocks chart from GitHub
# releases, checks each file's sha256, then installs metrics-server, the VPA and Goldilocks
bash scripts/install-stack.sh

# Checks the metrics API, the three VPA components and their floor, and Goldilocks
bash scripts/verify-goldilocks.sh
```

`STOP_AFTER=vpa bash scripts/install-stack.sh` stops after metrics-server and the VPA. The sample app has its own script, `bash scripts/deploy-sample-app.sh`, which Lesson 03 uses.

To see each command and what it does, Lesson 04 walks through the installs step by step, and the first lab has you run them on its empty cluster.

---

## Checks

Confirm the cluster and the tools:

```bash
kubectl config current-context
# lab

kubectl get nodes
```

Expected output (the age differs):

```
NAME                STATUS   ROLES           AGE   VERSION
lab-control-plane   Ready    control-plane   2m    v1.37.0
```

Run the environment check from the repo root:

```bash
bash scripts/verify-prerequisites.sh
```

Expected output in the lab:

```
Goldilocks tutorial: environment check

  PASS: kubectl v1.37.2
  PASS: Helm v4.3.2
  PASS: curl
  PASS: jq
  PASS: the cluster answers (context lab)
  PASS: Kubernetes 1.37 (the VPA 1.8 supports 1.36 to 1.38)
  PASS: every node is Ready

Environment check passed.
```

Once metrics-server runs, the node's usage is visible:

```bash
kubectl top nodes
```

Example output (your values differ):

```
NAME                CPU(cores)   CPU(%)   MEMORY(bytes)   MEMORY(%)
lab-control-plane   451m         11%      595Mi           7%
```

If you see `error: Metrics API not available` right after installing metrics-server, wait 30 seconds and try again: the API is served only once the metrics-server Pod is ready and has collected its first samples. `kubectl get apiservice v1beta1.metrics.k8s.io` shows `True` in its `AVAILABLE` column when it is ready.

All checks should pass before continuing to Lesson 02. ✅

---

## What's Next

In [Lesson 02](../02-intro-resource-problem/), you'll see why resource requests and limits are hard to get right, and what goes wrong when they are too high or too low.
