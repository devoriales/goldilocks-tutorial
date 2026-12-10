# Lesson 10: Measuring Impact

> **Duration**: ~15 minutes | **Level**: Intermediate | [← Lesson 09](../09-production-considerations/) | [Cheatsheet →](../goldilocks-cheatsheet/)

## Overview

Goldilocks tells you *what* to change. This lesson focuses on quantifying *how much* it matters: reading VPA recommendation fields accurately, comparing recommendations to live usage correctly, and estimating the resource savings from applying them. These skills matter when you need to justify Goldilocks adoption to a team or management, or simply verify that it's doing anything useful.

**Prerequisites:** Completed Lessons 01 to 09, with the `metrics-app` namespace labelled and its VPAs showing recommendations. In the lab the VPAs have minutes of history: enough to read every field and run every command, while the numbers themselves only become meaningful on a cluster where the VPAs have a day or more. The PromQL part at the end is for your own cluster; the lab has no Prometheus.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The sample app's manifests are in `sample-app/`. Run the commands from the repo root.

---

## Learning Objectives

- Read every field in a VPA recommendation and understand what each one means
- Compare VPA targets against live pod usage without confusing the two
- Export all recommendations programmatically using `goldilocks summary`
- Estimate resource delta and translate it to a rough cost figure
- Identify when recommendation data is not yet stable enough to act on

---

## Understanding VPA Recommendation Fields

Usually within a minute of the namespace label (up to about 90 s), the Recommender populates the VPA's `status.recommendation` section, and it updates it every minute after that. Read it directly:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o json | \
  jq '.status.recommendation.containerRecommendations[]'
```

Example output, from a lab a few minutes after the label (your numbers will differ):

```json
{
  "containerName": "httpbin",
  "lowerBound":    { "cpu": "37m",    "memory": "100Mi" },
  "target":        { "cpu": "78m",    "memory": "100Mi" },
  "uncappedTarget":{ "cpu": "78m",    "memory": "100Mi" },
  "upperBound":    { "cpu": "23104m", "memory": "1823908019" }
}
```

What each field means:

| Field | What VPA puts here | Reliable after |
|---|---|---|
| `target` | P90 of observed usage plus a 15% safety margin (for memory: P90 of the daily peaks), then kept within `minAllowed`/`maxAllowed`. Use this for requests | 24 to 48h of representative load |
| `lowerBound` | P50 of usage plus 15%, scaled down while the history is short (it rises during the first hour). It is not a floor: the floors are `minAllowed` and the recommender's per-Pod minimum (15m / 100Mi in this tutorial) | 24h |
| `upperBound` | P95 of usage plus 15%, multiplied by `1 + 1/days of history`: effectively unbounded at first, x3 at 12 hours, x2 at a day, x1.14 at a week. The dashboard's Burstable column uses it as the limit | **about a week** |
| `uncappedTarget` | The target before `minAllowed`/`maxAllowed` are applied. The same as `target` when no `resourcePolicy` min/max is applied; it differs when a floor or ceiling is enforced (with Lesson 08's 25m / 128Mi policy, the frontend's `target` reads 25m / 128Mi while its `uncappedTarget` keeps 15m / 100Mi) | Same as `target` |

Memory comes back in several notations: `100Mi`, plain bytes (`1823908019`) or `k` units (`131072k`). They are all quantities Kubernetes accepts.

> ⚠️ **The `upperBound` shrinks for about a week.** Its multiplier is x2 after a day and x1.14 after a week, so before that it can be orders of magnitude higher than actual usage (many cores in the first minutes, as above). Never set pod limits to `upperBound` until the VPA has at least a week of data.

---

## Comparing Recommendation to Live Usage

A common mistake is treating `kubectl top` output and VPA `target` as if they're measuring the same thing. They are not:

| Source | What it shows | Time scope |
|---|---|---|
| `kubectl top pods` | CPU and memory right now, averaged over a short recent window (metrics-server scrapes every 15 s) | Single snapshot |
| VPA `target` | P90 of usage plus 15%, over the history the recommender holds (recent days weigh more) | Statistical summary |

This means `kubectl top` can read *lower* than the VPA `target` when you check during a quiet period, and that's correct behavior. VPA is sizing for your normal load pattern across many observations, not a single moment. An idle container shows the same effect for a different reason: it uses a few millicores, and its target is the recommender's 15m / 100Mi floor.

To check both side by side:

```bash
# Live usage
kubectl top pods -n metrics-app

# VPA recommendation targets for all containers in the api VPA
kubectl get vpa goldilocks-api -n metrics-app \
  -o jsonpath='{.status.recommendation.containerRecommendations[*].target}'
```

To check what is currently *requested* (what Kubernetes uses for scheduling):

```bash
kubectl get deployment api -n metrics-app \
  -o jsonpath='{.spec.template.spec.containers[0].resources}'
```

When live usage is consistently *above* the VPA `target`, the load has grown, or the workload is bursty and the history may be too short to have captured the peaks.

---

## Checking Recommendation Freshness

The VPA's status has no "last updated" field. Its `RecommendationProvided` condition has a `lastTransitionTime`, but that only changes when the condition flips between True and False, so on a healthy VPA it stays at the moment the first recommendation arrived. The refresh time is on the recommender's checkpoint objects (one per VPA and container), which it saves in its one-minute loop:

```bash
kubectl get verticalpodautoscalercheckpoints -n metrics-app \
  -o custom-columns=NAME:.metadata.name,UPDATED:.status.lastUpdateTime
```

`UPDATED` should move forward every minute or two. If it stops while pods are running normally, check the VPA Recommender:

```bash
kubectl logs -n vpa deploy/vpa-recommender --tail=50
```

Common causes of stale recommendations: the VPA Recommender has insufficient memory, metrics-server is unhealthy, or the pod has been restarting and accumulating fragmented history.

---

## Exporting All Recommendations at Once

The Goldilocks CLI `summary` command reads every VPA Goldilocks created, in every namespace, and outputs one JSON object with each container's recommendation next to its current requests and limits: the same data the dashboard uses. Containers hidden with the `exclude-containers` annotation (Lesson 08) are left out.

```bash
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary
```

The command also prints a short Fairwinds Insights advert after the JSON. It goes to stderr, so a pipe to `jq` sees only the JSON.

Pipe through `jq .` to explore the structure, then use `jq` filters to extract what you need. The top level is `{"Namespaces": {...}}`, each namespace has a `workloads` map keyed by workload name, and each workload a `containers` map. For example, to list every workload with a recommendation, per namespace:

```bash
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary | \
  jq '.Namespaces | map_values(.workloads | keys)'
```

> ⚠️ The `goldilocks summary` command is documented as supported but its JSON schema is not formally versioned. Inspect the actual output with `jq .` before building automation on top of it: field names may differ across Goldilocks versions.

---

## Estimating Resource Savings

Savings come from over-provisioned workloads where current requests exceed VPA `target`. The `frontend` deployment in `metrics-app` is a good example: the sample app sets it to `500m` CPU and `512Mi` with requests equal to limits (Guaranteed QoS). If you right-sized it in Lesson 07, `bash scripts/deploy-sample-app.sh` puts the original values back (it re-applies the manifests in `sample-app/`), or follow along with the example values.

### Step 1: Get current requests

```bash
kubectl get deployment frontend -n metrics-app \
  -o jsonpath='{.spec.template.spec.containers[0].resources.requests}'
```

Example: `{"cpu":"500m","memory":"512Mi"}`

### Step 2: Get VPA target

```bash
kubectl get vpa goldilocks-frontend -n metrics-app \
  -o jsonpath='{.status.recommendation.containerRecommendations[0].target}'
```

Example: `{"cpu":"15m","memory":"100Mi"}`, the recommender's floor, because nginx serving a static page uses less than that (`25m` / `128Mi` if you kept Lesson 08's namespace policy).

### Step 3: Calculate delta

```
CPU delta:    500m  - 15m   = 485m  per pod
Memory delta: 512Mi - 100Mi = 412Mi per pod
```

Multiply by replica count:

```bash
kubectl get deployment frontend -n metrics-app -o jsonpath='{.spec.replicas}'
```

### Step 4: Estimate cost impact

The formula is straightforward; the inputs depend on your cloud provider:

```
monthly_cpu_savings  = delta_cpu_cores × replicas × price_per_core_per_hour  × 730
monthly_mem_savings  = delta_mem_gb    × replicas × price_per_gb_per_hour     × 730
```

> ⚠️ **Important caveats about this estimate:**
>
> - Instance pricing is per **node**, not per pod. Savings only materialize when over-provisioning is preventing the cluster autoscaler from removing nodes or reducing node size.
> - CPU and memory requests control **schedulable capacity**: what Kubernetes uses to decide where to place pods. Reducing them improves bin-packing density (more pods per node), which is where the real cost reduction comes from.
> - The estimate above is a ceiling. Your actual savings depend on node utilization patterns, autoscaler behavior, and instance pricing.

---

## When Recommendation Data Is Not Ready

Do not use recommendations as-is when:

| Situation | Why the data is unreliable | What to do instead |
|---|---|---|
| VPA has < 24h of data | `target` has seen less than a day of load | Wait |
| VPA has < 8 days of data | `upperBound` is still padded (x2 at a day, x1.14 at a week) and memory's 8-day peak window is not full | Use `target` only; ignore `upperBound` |
| Pod restarts frequently | Metric history is fragmented across short-lived pod runs | Fix the crash loop first |
| CronJob or Job | Each run is a new Pod and the VPA sees only a few short runs | Size it from its runs; skip the kinds with `ignore-controller-kind=Job,CronJob` |
| A long-running Pod with a short daily spike | The CPU `target` is a percentile of all samples; a 20-minute spike is under 2% of a day, so the target describes the quiet hours | Size for the spike yourself (request or limit) |
| Only a few hours of load at constant rate | VPA may not have seen any load variation | Verify with `kubectl top` during different load periods |

---

## Cost Estimation with PromQL (Optional, on your own cluster)

If your cluster has Prometheus scraping kube-state-metrics, you can calculate projected savings directly in PromQL instead of doing the arithmetic manually. kube-state-metrics removed its built-in VPA metrics in v2.9.0. Today the VPA's recommendation reaches Prometheus only through a **CustomResourceState** config, and kube-state-metrics needs RBAC to `list` and `watch` `verticalpodautoscalers.autoscaling.k8s.io` and `customresourcedefinitions.apiextensions.k8s.io`.

This config, in the shape of the kube-state-metrics documentation's VPA example, exposes the `target` for CPU and memory under one metric name (`kube_customresource_` is the default prefix):

```yaml
kind: CustomResourceStateMetrics
spec:
  resources:
    - groupVersionKind:
        group: autoscaling.k8s.io
        kind: "VerticalPodAutoscaler"
        version: "v1"
      labelsFromPath:
        verticalpodautoscaler: [metadata, name]
        namespace: [metadata, namespace]
        target_kind: [spec, targetRef, kind]
        target_name: [spec, targetRef, name]
      metrics:
        - name: "verticalpodautoscaler_status_recommendation_containerrecommendations_target"
          help: "Target memory resources the VerticalPodAutoscaler recommends for the container."
          commonLabels:
            unit: "byte"
            resource: "memory"
          each:
            type: Gauge
            gauge:
              path: [status, recommendation, containerRecommendations]
              labelsFromPath:
                container: [containerName]
              valueFrom: [target, memory]
        - name: "verticalpodautoscaler_status_recommendation_containerrecommendations_target"
          help: "Target cpu resources the VerticalPodAutoscaler recommends for the container."
          commonLabels:
            unit: "core"
            resource: "cpu"
          each:
            type: Gauge
            gauge:
              path: [status, recommendation, containerRecommendations]
              labelsFromPath:
                container: [containerName]
              valueFrom: [target, cpu]
```

How you pass it depends on how you run kube-state-metrics (the prometheus-community Helm chart takes it under `customResourceState.config`). The metric name is whatever your config's `name:` says, after the prefix.

First verify the VPA metrics are being exposed:

```bash
kubectl port-forward -n monitoring svc/kube-state-metrics 8080:8080
curl -s http://localhost:8080/metrics | grep kube_customresource_verticalpodautoscaler_status_recommendation
```

If you see output, the metrics are available. The two metrics used below are:

| Metric | What it represents |
|---|---|
| `kube_pod_container_resource_requests` | Current resource request per pod container (`resource="cpu"/"memory"`, `unit="core"/"byte"`) |
| `kube_customresource_verticalpodautoscaler_status_recommendation_containerrecommendations_target` | VPA `target` recommendation per container (`resource`, `unit` match above), from the config above |

### CPU savings per pod container (in cores)

```promql
clamp_min(
  kube_pod_container_resource_requests{namespace="metrics-app", resource="cpu", unit="core"}
  - on(namespace, container) group_left()
    kube_customresource_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
      namespace="metrics-app", resource="cpu", unit="core"
    },
  0
)
```

`clamp_min(..., 0)` discards negative values. A negative delta means the pod is *under-provisioned* relative to the VPA target: that's a risk to fix, not a saving to count.

The join matches a pod's container to the VPA recommendation by namespace and **container name**. That works in `metrics-app`, where every container name is different. If two workloads in a namespace both have a container named `nginx`, the right-hand side has two series per match and Prometheus refuses the query ("many-to-many matching not allowed"). Then join through the workload instead (the `target_name` label above, with `kube_pod_owner` and `kube_replicaset_owner` to map each pod to its Deployment), or query one workload at a time.

### Estimated monthly CPU savings across all pods (USD)

Replace `0.048` with your actual price per core-hour:

```promql
sum(
  clamp_min(
    kube_pod_container_resource_requests{namespace="metrics-app", resource="cpu", unit="core"}
    - on(namespace, container) group_left()
      kube_customresource_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
        namespace="metrics-app", resource="cpu", unit="core"
      },
    0
  )
) * 0.048 * 730
```

### Estimated monthly memory savings (USD)

Replace `0.006` with your actual price per GiB-hour. The `/1073741824` converts bytes to GiB:

```promql
sum(
  clamp_min(
    kube_pod_container_resource_requests{namespace="metrics-app", resource="memory", unit="byte"}
    - on(namespace, container) group_left()
      kube_customresource_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
        namespace="metrics-app", resource="memory", unit="byte"
      },
    0
  )
) / 1073741824 * 0.006 * 730
```

> ⚠️ **These numbers are ceilings, not guarantees:**
> - Prices vary by cloud provider, region, and instance family: always replace the placeholder values.
> - Savings only materialize if the cluster autoscaler can reclaim nodes when requests shrink. Over-provisioned requests waste schedulable capacity; reducing them improves bin-packing density, which is where the real cost reduction comes from.
> - The `on(namespace, container) group_left()` join produces one row per pod. During a rolling update, old and new pods briefly coexist, producing duplicate rows. Use `sum()` to aggregate, as shown in the queries above.

---

## Verification

```bash
# Check VPA status for all workloads in the namespace
kubectl get vpa -n metrics-app

# Read the full recommendation for the frontend
kubectl get vpa goldilocks-frontend -n metrics-app -o json | \
  jq '.status.recommendation.containerRecommendations[]'

# Check when recommendations were last refreshed
kubectl get verticalpodautoscalercheckpoints -n metrics-app \
  -o custom-columns=NAME:.metadata.name,UPDATED:.status.lastUpdateTime

# Export all recommendations as JSON
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary | jq .

# Compare current requests vs recommendation target (manual)
kubectl get deployment frontend -n metrics-app \
  -o jsonpath='{.spec.template.spec.containers[0].resources.requests}'
kubectl get vpa goldilocks-frontend -n metrics-app \
  -o jsonpath='{.status.recommendation.containerRecommendations[0].target}'
```

---

## What's Next

See the [Cheatsheet](../goldilocks-cheatsheet/) for a quick-reference summary of every command and configuration covered in this tutorial series.
