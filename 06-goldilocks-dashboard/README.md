# Lesson 06: The Goldilocks Dashboard

> **Duration**: ~20 minutes | **Level**: Beginner | [← Lesson 05](../05-enable-and-observe/) | [Next →](../07-applying-recommendations/)

## Overview

The Goldilocks dashboard turns raw VPA numbers into a side-by-side view: your current resource settings next to the VPA's recommendations, with ready-to-paste YAML for both Guaranteed and Burstable QoS configurations.

**Prerequisites:** Completed Lesson 05 (namespace labeled, VPA objects have recommendations).

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The lab has this repo's files. Run every command below from the repo root.

---

## Learning Objectives

- Open the Goldilocks dashboard, in the lab and on your own cluster
- Read the comparison tables (current vs recommended)
- Understand what Guaranteed and Burstable YAML snippets mean
- Identify which Deployments are over-provisioned vs under-provisioned

---

## Step 1: Open the Dashboard

The dashboard is the Service `goldilocks-dashboard` in namespace `goldilocks`, port 80, which forwards to the dashboard container's port 8080.

**In the lab**, open the lab's dashboard link. The lab maps the dashboard to its port 80, so the link goes straight to it. The dashboard redirects `/` to `/namespaces`.

**On your own cluster**, forward a local port to the Service:

```bash
kubectl -n goldilocks port-forward svc/goldilocks-dashboard 8080:80
```

Leave it running in your terminal and open `http://localhost:8080` in a browser. You'll be redirected to `http://localhost:8080/namespaces`.

---

## Step 2: Navigate to the Namespace

The namespaces page lists all namespaces with the `goldilocks.fairwinds.com/enabled=true` label. You should see **metrics-app** listed.

Click **metrics-app** to open the dashboard for that namespace.

---

## What You'll See

The page path is:

```
/dashboard/metrics-app
```

The page shows one section per workload. Each section has:
- The workload name
- A **Guaranteed QoS** comparison table
- A **Burstable QoS** comparison table
- A copy-pasteable YAML snippet for each

---

## Reading the Comparison Tables

The table format is: **[current setting]** → [icon] → **[recommended value]**

- `=` icon: the current value equals the recommendation
- `<` icon (warning): current value is **lower** than recommended (under-provisioned)
- `>` icon (warning): current value is **higher** than recommended (over-provisioned)
- `!` icon (error): the value is not set

The Burstable table compares against a range instead of one number: the request against the lower bound, the limit against the upper bound. There `<` means below the lower bound, `>` above the upper bound, and `=` a request equal to the lower bound or a limit equal to the upper bound. A value between the two bounds that equals neither also gets `!`, so in the Burstable table `!` means "not set" or "between the bounds". Only the Guaranteed table uses `!` for "not set" alone.

Since v4.16.0 the dashboard also marks a container whose requests and limits already equal the target.

The numbers below are examples from the lab; your numbers will differ. The frontend's are the same everywhere (they are the recommender's floor); the api's and the worker's depend on the load your cluster saw.

### frontend: Over-Provisioned

```
Guaranteed QoS:
  CPU Request:    500m  >  15m
  CPU Limit:      500m  >  15m
  Memory Request: 512Mi >  100Mi
  Memory Limit:   512Mi >  100Mi
```

The frontend (nginx serving a static page) uses almost no CPU or memory. `15m / 100Mi` is the floor this tutorial sets on the recommender, so the real gap is larger still: the request is at least 33 times the CPU and 5 times the memory the frontend needs. The Goldilocks YAML for Guaranteed mode:

```yaml
resources:
  requests:
    cpu: 15m
    memory: 100Mi
  limits:
    cpu: 15m
    memory: 100Mi
```

### api: Under-Provisioned Requests

```
Guaranteed QoS:
  CPU Request:    10m   <  78m
  CPU Limit:      200m  >  78m
  Memory Request: 32Mi  <  100Mi
  Memory Limit:   128Mi >  100Mi
```

The api requests `10m` CPU but uses more under the load generator's traffic. It is **not** throttled: throttling comes from the CPU limit, and its limit of `200m` is well above what it uses. The low request does two other things. The scheduler reserves only 10m for each api Pod, so it can pack more onto the node than the node can serve, and when the node is busy the api's share of CPU follows its small request. A memory target of exactly `100Mi` is the floor again: the api uses less. The YAML for Guaranteed:

```yaml
resources:
  requests:
    cpu: 78m
    memory: 100Mi
  limits:
    cpu: 78m
    memory: 100Mi
```

### worker: Under-Provisioned CPU Request

```
Guaranteed QoS:
  CPU Request:    50m   <  126m
  CPU Limit:      1000m >  126m
  Memory Request: 32Mi  <  100Mi
  Memory Limit:   128Mi >  100Mi
```

The worker runs a steady loop that uses about `100m` CPU and requests only `50m`. Its `1000m` limit means it is never throttled; like the api, it loses out when the node is busy and misleads the scheduler. The YAML for Guaranteed:

```yaml
resources:
  requests:
    cpu: 126m
    memory: 100Mi
  limits:
    cpu: 126m
    memory: 100Mi
```

---

## Guaranteed vs Burstable YAML

The dashboard generates two YAML snippets per workload:

### Guaranteed QoS

Requests equal limits, for CPU and memory, in every container. Kubernetes reserves a Pod's requests whatever its QoS class; what Guaranteed adds is that the Pod is the last candidate for the kernel's OOM killer when the node runs out of memory, and when it requests whole CPUs it can get exclusive CPUs on nodes that use the static CPU manager policy. A Guaranteed container is still OOM-killed when it exceeds its own memory limit.

```yaml
resources:
  requests:
    cpu: 78m       # = VPA target
    memory: 100Mi  # = VPA target
  limits:
    cpu: 78m       # = requests
    memory: 100Mi  # = requests
```

**Best for:** Latency-sensitive services, databases, anything that needs predictable performance.

### Burstable QoS

Requests are set to the VPA's `lowerBound` and limits to its `upperBound`. The Pod can use more than its request, up to the limit, when the node has CPU or memory to spare. Example from the api a few minutes after the label:

```yaml
resources:
  requests:
    cpu: 37m         # = VPA lowerBound
    memory: 100Mi    # = VPA lowerBound
  limits:
    cpu: 23104m      # = VPA upperBound (padded for short history, see below)
    memory: 1557Mi
```

> ⚠️ **Burstable limits are unrealistically high early on.** The `upperBound` is the 95th percentile plus a 15% margin, multiplied by `1 + 1/days of history`. With minutes of history that factor is huge, so the limit is several cores, even tens of cores in the first minutes; at 12 hours it is x3, at 24 hours x2, and after a week x1.14. Memory history is kept as one peak per 24 hours over 8 days. The `lowerBound` moves too: it starts low and rises during the first hour. Do not copy these limits; Lesson 07 sets requests and limits from the `target` instead.

**Best for:** Batch jobs, background workers, services with variable load.

---

## The Cost Estimation Feature

Goldilocks can add cost estimates to the dashboard. To do that it fetches prices from `insights.fairwinds.com` (the dashboard flag `--enable-cost`, on by default). The lab cannot reach that service, so this tutorial's values file turns the flag off (`dashboard.flags.enable-cost: false` in `manifests/01-goldilocks/values.yaml`) and the dashboard does not offer cost estimates.

---

## Verification

The dashboard also serves its data as JSON at `/api/<namespace>`. Reach it through the API server's service proxy, which needs no port-forward and works the same in the lab and on your own cluster:

```bash
# Dashboard is healthy
kubectl get --raw /api/v1/namespaces/goldilocks/services/goldilocks-dashboard:80/proxy/health
# Should print: OK

# Workloads the dashboard shows for metrics-app
kubectl get --raw /api/v1/namespaces/goldilocks/services/goldilocks-dashboard:80/proxy/api/metrics-app \
  | jq '.Namespaces["metrics-app"].workloads | keys'
```

Expected output:

```json
[
  "api",
  "frontend",
  "load-generator",
  "worker"
]
```

One workload's recommendation, as the dashboard sees it:

```bash
kubectl get --raw /api/v1/namespaces/goldilocks/services/goldilocks-dashboard:80/proxy/api/metrics-app \
  | jq '.Namespaces["metrics-app"].workloads.frontend.containers.nginx | {requests, limits, target}'
```

---

## Stop the Port-Forward

On your own cluster, press `Ctrl+C` in the terminal running the port-forward when you are done. The dashboard Pod keeps running, and you can port-forward again any time.

---

## Practice in the Lab

The second lab of the [Goldilocks course on devoriales.com](https://devoriales.com/quiz/21/goldilocks-tutorial) follows this lesson. You turn Goldilocks on for `metrics-app` and read the first recommendations from the VPA and on the dashboard, opened with the lab's dashboard link. Each step is checked when you finish it.

---

## What's Next

In [Lesson 07](../07-applying-recommendations/), you'll take the recommendations and apply them to the actual Deployments. Each change rolls out new Pods with the new resource settings, and you'll verify their QoS class.
