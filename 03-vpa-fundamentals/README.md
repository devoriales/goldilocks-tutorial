# Lesson 03: VPA Fundamentals

> **Duration**: ~15 minutes | **Level**: Beginner | [← Lesson 02](../02-intro-resource-problem/) | [Next →](../04-install-goldilocks/)

## Overview

Goldilocks is a dashboard on top of the VPA, not a replacement for it. Before installing Goldilocks, you'll see how a VPA object is built by hand and what its raw recommendation looks like. This teaches you what Goldilocks is doing behind the scenes.

---

## Learning Objectives

- Understand VPA update modes and when each is appropriate
- Create a `VerticalPodAutoscaler` object by hand
- Read raw VPA recommendations and understand each field, including the recommender's floor
- Know why Goldilocks creates its VPAs in `Off` mode by default

---

## Prerequisites

- [Lesson 01: Your Lab Environment](../01-local-k8s-setup/) and [Lesson 02: The Resource Requests Problem](../02-intro-resource-problem/)
- Read this lesson first; you build this VPA yourself in the second lab, which starts with metrics-server, the VPA and the sample app running.
- On your own cluster, run from the repo root: `bash scripts/install-stack.sh` and `bash scripts/deploy-sample-app.sh`.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The commands below run from the repo root. The sample app is in `sample-app/`, the recommender's settings in `manifests/00-vpa/values.yaml`.

---

## VPA vs HPA: Two Different Problems

**HPA (Horizontal Pod Autoscaler)** adds or removes *pod replicas* based on load. It scales out.

**VPA (Vertical Pod Autoscaler)** adjusts the *resource requests and limits* of pods. It scales up.

They solve different problems and can be used together, with one rule from the VPA's documentation: **do not let the VPA and the HPA both act on CPU or memory for the same workload.** HPA's CPU and memory utilization targets are percentages of the pods' requests, and the VPA changes those requests, so each one moves the number the other reacts to. VPA on memory with HPA on CPU, or HPA on a custom metric, is fine.

---

## VPA Update Modes

Every VPA object has an `updatePolicy.updateMode` that controls how (or whether) recommendations are applied. On VPA 1.8.1:

| Mode | Behavior | Safe for Production? |
|------|----------|---------------------|
| `Off` | Calculates recommendations, never applies them | ✅ Yes: read-only |
| `Initial` | The admission controller sets requests when a pod is created; running pods never change | ✅ Usually |
| `Recreate` | The default when `updateMode` is not set. The updater evicts pods whose requests are out of line with the recommendation, and they are recreated with the new values | ⚠️ Causes restarts |
| `InPlaceOrRecreate` | GA since VPA 1.6. The updater resizes a running pod in place when it can, and evicts it when it cannot | ⚠️ Fewer restarts, but still evicts when a resize is not possible |
| `InPlace` | Alpha since VPA 1.7. Resizes in place only, never evicts. Needs the admission controller's `InPlace` feature gate; without it the VPA is refused when you create it | ⚠️ Not enabled in this tutorial |
| `Auto` | **Deprecated.** Means `Recreate`; the API accepts it with a deprecation warning | ⚠️ Name `Recreate` instead |

In-place pod resize is stable since Kubernetes 1.35, so on the lab's v1.37 `InPlaceOrRecreate` changes a running pod's CPU and memory without restarting it when it can.

> 💡 **Goldilocks creates its VPAs in `Off` mode unless you ask otherwise.** By default it only reads recommendations and never evicts or resizes your pods, which makes it safe to run on any cluster, including production. Lesson 08 shows how a namespace or a workload asks for another mode.

---

## Deploy the Sample App

If the metrics-app is not running yet, deploy it from the repo root:

```bash
bash scripts/deploy-sample-app.sh

# Or manually:
kubectl apply -f sample-app/namespace.yaml
kubectl apply -f sample-app/frontend/
kubectl apply -f sample-app/api/
kubectl apply -f sample-app/worker/
kubectl apply -f sample-app/load-generator/
```

Wait for all pods to be Running:

```bash
kubectl get pods -n metrics-app
```

Expected output (pod names and ages differ). All pods should show `Running`:

```
NAME                              READY   STATUS    RESTARTS   AGE
api-7d9c5b6f4d-2kq8x              1/1     Running   0          2m
api-7d9c5b6f4d-9vbnt              1/1     Running   0          2m
frontend-6b8f7c9d5c-hm4zr         1/1     Running   0          2m
frontend-6b8f7c9d5c-wq7lp         1/1     Running   0          2m
load-generator-5f4d8b7c6b-x2c9j   1/1     Running   0          2m
worker-84c6d9f7b8-tl5mn           1/1     Running   0          2m
```

---

## Create a Manual VPA Object

Create a VPA for the `api` deployment in `Off` mode:

```bash
kubectl apply -f - <<'EOF'
apiVersion: autoscaling.k8s.io/v1
kind: VerticalPodAutoscaler
metadata:
  name: api-vpa-manual
  namespace: metrics-app
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: api
  updatePolicy:
    updateMode: "Off"
  resourcePolicy:
    containerPolicies:
    - containerName: "*"
      minAllowed:
        cpu: 25m
        memory: 128Mi
EOF
```

`autoscaling.k8s.io/v1` is the current VPA API version; `v1beta2` is deprecated.

The `resourcePolicy.containerPolicies` block sets a minimum for this VPA: it never recommends less than `25m` CPU or `128Mi` memory for any container of the api, even if actual usage is lower.

### The Recommender's Floor

The recommender already has a minimum of its own. It never recommends less than a per-pod floor, split between the pod's containers. This tutorial sets that floor to **15m CPU and 100Mi memory** in `manifests/00-vpa/values.yaml` (the flags `--pod-recommendation-min-cpu-millicores=15` and `--pod-recommendation-min-memory-mb=100`, the values Fairwinds' own VPA chart uses). Without those flags the upstream default is 25m and 250Mi.

Two consequences:

- A `minAllowed` at or below the floor changes nothing. That is why this VPA uses `25m` / `128Mi`: both are above the floor, so you can see the policy at work.
- For a container that uses less than the floor, the recommendation **is** the floor. A `15m` / `100Mi` recommendation on an idle container is a setting, not a measurement.

---

## Read the Raw Recommendation

The recommender runs every minute and metrics-server collects usage every 15 seconds, so the first recommendation usually arrives within a minute, and can take up to about 90 s. Wait for it:

```bash
kubectl wait --for=condition=RecommendationProvided vpa --all -n metrics-app --timeout=180s
```

Then inspect the VPA object:

```bash
kubectl describe vpa api-vpa-manual -n metrics-app
```

Look for the `Recommendation` section. Example output from the lab a few minutes after the VPA was created (your numbers will differ, except where the floor or `minAllowed` sets them):

```
Recommendation:
  Container Recommendations:
    Container Name:  httpbin
    Lower Bound:
      Cpu:     37m
      Memory:  128Mi
    Target:
      Cpu:     78m
      Memory:  128Mi
    Uncapped Target:
      Cpu:     78m
      Memory:  100Mi
    Upper Bound:
      Cpu:     23104m
      Memory:  2223415703
```

In this example the api's memory use is below the floor, so the recommender's own result is `100Mi` (the `Uncapped Target`), and `minAllowed` lifts the target to `128Mi`.

### Understanding Each Field

The recommender keeps a histogram of each container's usage. CPU usage is sampled every minute; memory keeps one peak per 24 hours, over 8 days. Older samples count less (half-life 24 hours).

| Field | How it is calculated | Where Goldilocks shows it |
|-------|---------|----------|
| `lowerBound` | 50th percentile + 15% margin, scaled down while the history is short, so it rises during the first hour | Request in the Burstable column |
| `target` | 90th percentile + 15% margin (for memory, of the daily peaks) | Request and limit in the Guaranteed column |
| `uncappedTarget` | The target before this VPA's `minAllowed` / `maxAllowed` | Not shown: compare it with `target` to see the policy at work |
| `upperBound` | 95th percentile + 15% margin, multiplied by `1 + 1/days of history` | Limit in the Burstable column |

None of the three goes below the recommender's floor.

> ⚠️ **The upper bound is unrealistically high early on.** With no history the multiplier is effectively unbounded, so in the first minutes `upperBound` can be tens of cores and gigabytes for a container that uses a few millicores. The multiplier falls to ×3 after 12 hours of history, ×2 after 24 hours and ×1.14 after a week. `target` is steadier much sooner. Lesson 09 covers how long to collect history before you trust each value.

### Container Name vs Deployment Name

Notice the VPA reports `Container Name: httpbin`, not `api`. VPA tracks individual containers by their `spec.containers[].name`: the container name in the deployment spec, not the deployment name.

Check your api deployment to confirm:

```bash
kubectl get deployment api -n metrics-app \
  -o jsonpath='{.spec.template.spec.containers[0].name}'
# Output: httpbin
```

---

## What Goldilocks Adds

Reading raw VPA output via `kubectl describe` works, but it has limitations:

- You must query each VPA object individually
- Memory values often appear in bytes or `k` units rather than `Mi` (the recommender can round them with `--round-memory-bytes`)
- There's no visual comparison between current settings and recommendations
- You can't see all namespaces at once

Goldilocks solves all of this with a web dashboard. In Lesson 04, you'll install it.

---

## Cleanup

Delete the manual VPA. Goldilocks creates its own VPAs in Lesson 05, and two VPAs for the same workload have undefined behavior:

```bash
kubectl delete vpa api-vpa-manual -n metrics-app
```

---

## Verification

```bash
# Confirm the manual VPA is gone
kubectl get vpa -n metrics-app
# Should return: No resources found in metrics-app namespace.

# Confirm sample app is still running
kubectl get pods -n metrics-app
# All pods should be Running
```

---

## What's Next

In [Lesson 04](../04-install-goldilocks/), you'll install Goldilocks with Helm. Once you label a namespace, Goldilocks creates a VPA object (in `Off` mode by default) for every workload in it, whether a Deployment, StatefulSet, DaemonSet or CronJob, with no manual YAML.
