# Lesson 10: Measuring Impact

> **Duration**: ~15 minutes | **Level**: Intermediate | [← Lesson 09](../09-production-considerations/) | [Cheatsheet →](../goldilocks-cheatsheet/)

## Overview

Goldilocks tells you *what* to change. This lesson focuses on quantifying *how much* it matters: reading VPA recommendation fields accurately, comparing recommendations to live usage correctly, and estimating the resource savings from applying them. These skills matter when you need to justify Goldilocks adoption to a team or management — or simply verify that it's doing anything useful.

**Prerequisites:** Completed Lessons 01–09. Your `metrics-app` namespace should have VPAs with at least 24 hours of history for `target` to be meaningful.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> Clone it to follow along: `git clone https://github.com/devoriales/goldilocks-tutorial.git`

---

## Learning Objectives

- Read every field in a VPA recommendation and understand what each one means
- Compare VPA targets against live pod usage without confusing the two
- Export all recommendations programmatically using `goldilocks summary`
- Estimate resource delta and translate it to a rough cost figure
- Identify when recommendation data is not yet stable enough to act on

---

## Understanding VPA Recommendation Fields

Once a VPA has enough metric history, the Recommender populates its `status.recommendation` section. Read it directly:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o json | \
  jq '.status.recommendation.containerRecommendations[]'
```

Example output:

```json
{
  "containerName": "httpbin",
  "lowerBound":    { "cpu": "11m",  "memory": "131072k" },
  "target":        { "cpu": "25m",  "memory": "262144k" },
  "uncappedTarget":{ "cpu": "25m",  "memory": "262144k" },
  "upperBound":    { "cpu": "1",    "memory": "2Gi" }
}
```

What each field means:

| Field | What VPA puts here | Reliable after |
|---|---|---|
| `target` | ~P90 of observed usage over the history window — use this for requests | 24–48h of representative load |
| `lowerBound` | Conservative floor; VPA won't recommend below this | 24h |
| `upperBound` | High-percentile ceiling of observed usage — use this for limits (Burstable QoS) | **~8 days** |
| `uncappedTarget` | The same as `target` when no `resourcePolicy` min/max is applied; diverges when a floor or ceiling is enforced | Same as `target` by default |

> ⚠️ **The `upperBound` is not stable for approximately 8 days.** Before that it can be orders of magnitude higher than actual usage, because it models worst-case usage across a full weekly cycle. Never set pod limits to `upperBound` until the VPA has at least a week of data.

---

## Comparing Recommendation to Live Usage

A common mistake is treating `kubectl top` output and VPA `target` as if they're measuring the same thing. They are not:

| Source | What it shows | Time scope |
|---|---|---|
| `kubectl top pods` | Instantaneous CPU and memory at this moment | Single snapshot |
| VPA `target` | ~P90 of usage observed over days of history | Statistical summary |

This means `kubectl top` can read *lower* than the VPA `target` when you check during a quiet period — and that's correct behavior. VPA is sizing for your normal load pattern across many observations, not a single moment.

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

When live usage is consistently *above* the VPA `target`, the workload is bursty and the history window may be too short to have captured the peaks.

---

## Checking Recommendation Freshness

VPAs expose a condition that tells you when the Recommender last updated the recommendation:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o json | \
  jq '.status.conditions[] | select(.type == "RecommendationProvided")'
```

Check `lastTransitionTime`. If it hasn't updated in over an hour despite pods running normally, check the VPA Recommender:

```bash
kubectl logs -n vpa deploy/vpa-recommender --tail=50
```

Common causes of stale recommendations: the VPA Recommender has insufficient memory, metrics-server is unhealthy, or the pod has been restarting and accumulating fragmented history.

---

## Exporting All Recommendations at Once

The Goldilocks CLI `summary` command queries every labeled namespace and outputs a JSON object of all VPA recommendations — the same data the dashboard uses:

```bash
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary
```

Pipe through `jq .` to explore the structure, then use `jq` filters to extract what you need. For example, to list every namespace and workload with a recommendation:

```bash
kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary | \
  jq 'keys'
```

> ⚠️ The `goldilocks summary` command is documented as supported but its JSON schema is not formally versioned. Inspect the actual output with `jq .` before building automation on top of it — field names may differ across Goldilocks versions.

---

## Estimating Resource Savings

Savings come from over-provisioned workloads where current requests exceed VPA `target`. The `frontend` deployment in `metrics-app` is a good example — it's intentionally set to `500m` CPU with requests equal to limits (Guaranteed QoS).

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

Example: `{"cpu":"45m","memory":"52428k"}`

### Step 3: Calculate delta

```
CPU delta:    500m  - 45m  = 455m  per pod
Memory delta: 512Mi - ~50Mi = ~462Mi per pod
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
> - CPU and memory requests control **schedulable capacity** — what Kubernetes uses to decide where to place pods. Reducing them improves bin-packing density (more pods per node), which is where the real cost reduction comes from.
> - The estimate above is a ceiling. Your actual savings depend on node utilization patterns, autoscaler behavior, and instance pricing.

---

## When Recommendation Data Is Not Ready

Do not use recommendations as-is when:

| Situation | Why the data is unreliable | What to do instead |
|---|---|---|
| VPA has < 24h of data | `target` hasn't converged | Wait |
| VPA has < 8 days of data | `upperBound` is unstable | Use `target` only; ignore `upperBound` |
| Pod restarts frequently | Metric history is fragmented across short-lived pod runs | Fix the crash loop first |
| CronJob or scheduled batch | Spike-then-idle pattern inflates P90 | Exclude with `ignore-controller-kind=CronJob` or set limits manually |
| Only a few hours of load at constant rate | VPA may not have seen any load variation | Verify with `kubectl top` during different load periods |

---

## Cost Estimation with PromQL (Optional)

If your cluster has Prometheus scraping kube-state-metrics v2.6+ with VPA resource collection enabled, you can calculate projected savings directly in PromQL instead of doing the arithmetic manually.

First verify the VPA metrics are being exposed:

```bash
kubectl port-forward -n monitoring svc/kube-state-metrics 8080:8080
curl -s http://localhost:8080/metrics | grep kube_verticalpodautoscaler_status_recommendation
```

If you see output, the metrics are available. The two metrics used below are:

| Metric | What it represents |
|---|---|
| `kube_pod_container_resource_requests` | Current resource request per pod container (`resource="cpu"/"memory"`, `unit="core"/"byte"`) |
| `kube_verticalpodautoscaler_status_recommendation_containerrecommendations_target` | VPA `target` recommendation per container (`resource`, `unit` match above) |

### CPU savings per pod container (in cores)

```promql
clamp_min(
  kube_pod_container_resource_requests{namespace="metrics-app", resource="cpu", unit="core"}
  - on(namespace, container) group_left()
    kube_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
      namespace="metrics-app", resource="cpu", unit="core"
    },
  0
)
```

`clamp_min(..., 0)` discards negative values. A negative delta means the pod is *under-provisioned* relative to the VPA target — that's a risk to fix, not a saving to count.

### Estimated monthly CPU savings across all pods (USD)

Replace `0.048` with your actual price per core-hour:

```promql
sum(
  clamp_min(
    kube_pod_container_resource_requests{namespace="metrics-app", resource="cpu", unit="core"}
    - on(namespace, container) group_left()
      kube_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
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
      kube_verticalpodautoscaler_status_recommendation_containerrecommendations_target{
        namespace="metrics-app", resource="memory", unit="byte"
      },
    0
  )
) / 1073741824 * 0.006 * 730
```

> ⚠️ **These numbers are ceilings, not guarantees:**
> - Prices vary by cloud provider, region, and instance family — always replace the placeholder values.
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

# Check when recommendations were last updated
kubectl get vpa goldilocks-api -n metrics-app -o json | \
  jq '.status.conditions[] | select(.type == "RecommendationProvided")'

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
