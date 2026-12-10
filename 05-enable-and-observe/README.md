# Lesson 05: Enable and Observe

> **Duration**: ~15 minutes | **Level**: Beginner | [← Lesson 04](../04-install-goldilocks/) | [Next →](../06-goldilocks-dashboard/)

## Overview

Goldilocks is opt-in per namespace. You add a single label to the `metrics-app` namespace, watch Goldilocks create VPA objects within seconds, and read the first recommendations from the command line, usually within a minute.

**Prerequisites:** Completed Lesson 04 (metrics-server, the VPA and Goldilocks installed and running).

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The lab has this repo's files. Run every command below from the repo root; the sample app's manifests are in `sample-app/`.

---

## Learning Objectives

- Understand Goldilocks's namespace label mechanism
- Label a namespace and observe VPA objects appear automatically
- Read VPA recommendations from `kubectl` output, and tell the recommender's floor from a measurement
- Understand what the controller creates vs what you create manually

---

## The Activation Label

Goldilocks uses a single Kubernetes namespace label as its trigger:

```
goldilocks.fairwinds.com/enabled=true
```

When the Goldilocks controller detects this label on a namespace, it:
1. Lists the namespace's top-level workloads, whether or not they have running Pods: every Deployment, StatefulSet, DaemonSet and CronJob, and every Job or ReplicaSet with no owner
2. Creates a `VerticalPodAutoscaler` object for each workload
3. Names each VPA: `goldilocks-<workload-name>`
4. Sets the VPA's update mode to `Off` by default. A namespace or workload can ask for another mode (Lesson 08); this lesson keeps the default.

When you remove the label, the controller deletes those VPA objects.

---

## Step 1: Deploy the Sample App

The sample app has four Deployments in the `metrics-app` namespace:

| Deployment | Replicas | Requests | Limits | What it does |
|---|---|---|---|---|
| `frontend` | 2 | 500m / 512Mi | 500m / 512Mi | nginx serving a static page; far more than it uses |
| `api` | 2 | 10m / 32Mi | 200m / 128Mi | go-httpbin answering the load generator |
| `worker` | 1 | 50m / 32Mi | 1000m / 128Mi | a Python loop using about 100m CPU, steadily |
| `load-generator` | 1 | 10m / 8Mi | 100m / 32Mi | busybox calling `frontend` and `api` every 0.2 s |

If the app is not running yet, deploy it:

```bash
bash scripts/deploy-sample-app.sh
```

The script waits for all four Deployments to roll out. Check the Pods:

```bash
kubectl get pods -n metrics-app
```

Expected (Pod name suffixes and ages will differ):

```
NAME                              READY   STATUS    RESTARTS   AGE
api-6b9c7d5f8-4kxzp               1/1     Running   0          2m
api-6b9c7d5f8-r7m2q               1/1     Running   0          2m
frontend-7d4b8c6f9d-h5wnt         1/1     Running   0          2m
frontend-7d4b8c6f9d-vq8sj         1/1     Running   0          2m
load-generator-5f6d9b7c4-2lbxd    1/1     Running   0          2m
worker-84c5d7b6f-mt9zk            1/1     Running   0          2m
```

---

## Step 2: Label the Namespace

```bash
kubectl label namespace metrics-app goldilocks.fairwinds.com/enabled=true
```

Confirm the label was applied:

```bash
kubectl get namespace metrics-app --show-labels
```

Expected output:

```
NAME          STATUS   AGE   LABELS
metrics-app   Active   5m    app.kubernetes.io/part-of=metrics-app-tutorial,goldilocks.fairwinds.com/enabled=true,kubernetes.io/metadata.name=metrics-app
```

---

## Step 3: Watch VPA Objects Appear

Within a second or two, Goldilocks creates a VPA for each Deployment. Watch it happen:

```bash
kubectl get vpa -n metrics-app --watch
```

You'll see the VPA objects appear:

```
NAME                        MODE   CPU   MEM   PROVIDED   AGE
goldilocks-api              Off                           2s
goldilocks-frontend         Off                           2s
goldilocks-load-generator   Off                           2s
goldilocks-worker           Off                           2s
```

Press `Ctrl+C` to exit the watch.

The first recommendations usually arrive within a minute of the label, and can take up to about 90 s, because the recommender runs once a minute and metrics-server scrapes every 15 seconds. Wait for them instead of guessing:

```bash
kubectl wait --for=condition=RecommendationProvided vpa --all -n metrics-app --timeout=180s
kubectl get vpa -n metrics-app
```

Example output (your numbers will differ for the api, load-generator and worker; the frontend's CPU and every `MEM` value are the floor):

```
NAME                        MODE   CPU    MEM     PROVIDED   AGE
goldilocks-api              Off    78m    100Mi   True       58s
goldilocks-frontend         Off    15m    100Mi   True       58s
goldilocks-load-generator   Off    63m    100Mi   True       58s
goldilocks-worker           Off    126m   100Mi   True       58s
```

> 💡 The `CPU` and `MEM` columns show the `target` of the **first container** only; a Pod with a sidecar has more numbers than this view shows. `MEM` can also appear in other units, such as plain bytes (`104857600` is 100Mi) or `k`. `kubectl describe vpa` lists every container, and the Goldilocks dashboard shows everything in human-readable units.

---

## Step 4: Inspect a Recommendation

Let's look at the **frontend** Deployment. Its manifest sets requests at `500m CPU / 512Mi memory`, intentionally over-provisioned. What does the VPA recommend?

```bash
kubectl describe vpa goldilocks-frontend -n metrics-app
```

Look for the `Recommendation` section. Example output:

```
Recommendation:
  Container Recommendations:
    Container Name:  nginx
    Lower Bound:
      Cpu:     15m
      Memory:  100Mi
    Target:
      Cpu:     15m
      Memory:  100Mi
    Uncapped Target:
      Cpu:     15m
      Memory:  100Mi
    Upper Bound:
      Cpu:     51847m
      Memory:  36077725696
```

**Reading this:**
- The frontend container (named `nginx`) is set to `500m CPU / 512Mi memory`
- `15m CPU / 100Mi memory` is the **recommender's floor** from Lesson 04 (`manifests/00-vpa/values.yaml`), not a measurement. nginx serving a static page uses less than that, so the recommender cannot go lower and every field sits at the floor. These two numbers are the same on every cluster with this floor.
- Even the floor is 33 times below the CPU request and 5 times below the memory request, so the frontend is over-provisioned by at least that much
- `Uncapped Target` is the target before any `minAllowed` or `maxAllowed` in the VPA's resource policy; with no policy it equals `Target`
- The `Upper Bound` is huge on purpose. The recommender multiplies it by `1 + 1/days of history`: with minutes of history that is a very large factor, at 12 hours it is x3, at 24 hours x2, after a week x1.14. It falls the whole time the Pods run. Read the `Target` today, and leave the upper bound alone until it has days of history.

---

## Step 5: Inspect the Worker Recommendation

The `worker` Pod runs a Python loop that keeps about 100m of CPU busy. Let's see what the VPA makes of it:

```bash
kubectl describe vpa goldilocks-worker -n metrics-app
```

Example output (your numbers will differ):

```
Recommendation:
  Container Recommendations:
    Container Name:  worker
    Lower Bound:
      Cpu:     55m
      Memory:  100Mi
    Target:
      Cpu:     126m
      Memory:  100Mi
    Uncapped Target:
      Cpu:     126m
      Memory:  100Mi
    Upper Bound:
      Cpu:     63891m
      Memory:  15297653846
```

Here the CPU numbers are measurements. The target is a high percentile of the worker's observed usage (the 90th) plus a 15% safety margin. The lower bound starts well below the target and **rises** during the first hour, as the recommender trusts its short history more (in the lab it went from 55m to 75m over the next few minutes), while the upper bound falls. The memory target is the 100Mi floor again: the worker uses less.

The worker's manifest requests `50m CPU` and allows up to `1000m`. It is **not** throttled: throttling comes from the CPU limit, and 1000m is far above the roughly 100m it uses. The problem is the request. The scheduler places Pods by their requests, so it reserves 50m for a Pod that needs about 100m and can pack the node tighter than it can serve. And when the node is busy, CPU is shared in proportion to requests, so the worker gets less than it needs and slows down. This is the sort of gap Goldilocks is designed to surface.

---

## Inspect the VPA Object Goldilocks Created

Goldilocks-managed VPAs have specific labels that identify their source:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o yaml
```

Notice the metadata labels and the spec:

```yaml
metadata:
  labels:
    creator: Fairwinds
    source: goldilocks
  name: goldilocks-api
  namespace: metrics-app
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: api
  updatePolicy:
    updateMode: "Off"
```

The `creator: Fairwinds` and `source: goldilocks` labels let you distinguish Goldilocks-managed VPAs from any manual VPAs you create. `updateMode: "Off"` is Goldilocks's default: the VPA computes recommendations and never changes a Pod.

---

## What Gets a VPA and What Doesn't

The Goldilocks controller creates a VPA for **every top-level workload** in a labeled namespace: Deployments, StatefulSets, DaemonSets, CronJobs, and Jobs or ReplicaSets with no owner. A Deployment's Pods belong to a ReplicaSet owned by the Deployment, so the VPA targets the Deployment, not the ReplicaSet.

Two things to know:

- **Running Pods are not required.** The controller lists the workloads themselves, so a workload scaled to 0 still gets a VPA. That VPA reports `NoPodsMatched` and has no recommendation until a Pod runs. A workload created at 0 replicas after the label gets its VPA on the next reconcile, which follows a Pod or namespace change. Whether a workload has a Service does not matter.
- **Skipping works by workload type.** The controller flag `--ignore-controller-kind` skips whole types (for example `Job,CronJob`; Lesson 08). There is no label that opts out a single workload.

Do not add your own VPA for a workload in a labeled namespace: Goldilocks already made one, and two VPAs that match the same Pods have undefined behavior.

---

## Disable Goldilocks for a Namespace

To stop Goldilocks from managing a namespace, remove the label:

```bash
kubectl label namespace metrics-app goldilocks.fairwinds.com/enabled-
```

> The trailing `-` removes the label. Within seconds, Goldilocks deletes all the VPA objects it created in that namespace. Your Deployments and Pods are unaffected.

Setting the label to `false` also takes the namespace out, and it is the way to opt a namespace out when the controller runs in on-by-default mode (Lesson 08):

```bash
kubectl label namespace metrics-app goldilocks.fairwinds.com/enabled=false --overwrite
```

For this tutorial, keep the label in place: the dashboard in Lesson 06 needs it.

---

## Verification Checklist

```bash
# Namespace has the label
kubectl get namespace metrics-app --show-labels | grep goldilocks

# Four VPA objects exist (one per Deployment)
kubectl get vpa -n metrics-app
# Should show: goldilocks-api, goldilocks-frontend, goldilocks-load-generator, goldilocks-worker

# Every VPA has a recommendation
kubectl wait --for=condition=RecommendationProvided vpa --all -n metrics-app --timeout=180s

# All VPAs are in Off mode (the Goldilocks default: recommend only)
kubectl get vpa -n metrics-app -o jsonpath='{range .items[*]}{.metadata.name}{": "}{.spec.updatePolicy.updateMode}{"\n"}{end}'
# Every line should end with: Off
```

---

## Practice in the Lab

The second lab of the [Goldilocks course on devoriales.com](https://devoriales.com/quiz/21/goldilocks-tutorial) comes after Lesson 06 and practises this lesson and the next. It starts with the stack installed and the sample app running in an unlabeled `metrics-app`: you turn Goldilocks on and read the first recommendations from the VPA and on the dashboard. Each step is checked when you finish it.

---

## What's Next

In [Lesson 06](../06-goldilocks-dashboard/), you'll open the Goldilocks dashboard and use the web UI to view recommendations, compare them to current settings, and read the YAML it generates.
