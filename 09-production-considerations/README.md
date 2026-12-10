# Lesson 09: Production Considerations

> **Duration**: ~15 minutes | **Level**: Intermediate | [← Lesson 08](../08-advanced-configuration/) | [Next →](../10-measuring-impact/)

## Overview

The hardest part of using Goldilocks in production isn't installation. It is knowing when to trust a recommendation and when to override it. This lesson covers the practical rules that keep you from under-provisioning production workloads while still capturing real cost savings.

**Prerequisites:** Completed Lessons 01 to 08. Most of this lesson is reading; the commands run against the `metrics-app` VPAs from the earlier lessons.

---

## Learning Objectives

- Know how much history each recommendation field needs before you can trust it
- Build a safe workflow for applying recommendations in production
- Extract recommendations programmatically for CI/CD automation
- Know the scenarios where Goldilocks recommendations should never be blindly applied

---

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> This lesson needs no files from it; run the commands from the repo root as before.

---

## How Much History Each Field Needs

VPA's recommendation algorithm is a percentile model of observed usage. CPU usage goes into a histogram whose older samples count less (their weight halves every 24 hours); memory goes in as one peak per 24-hour interval, over 8 intervals (8 days). Each field is a percentile plus a 15% safety margin, and history changes them differently:

- **`target`** (the recommended request value): P90 of usage plus 15%. It settles quickly for steady load, but it has only seen the load of the time it has watched: useful after 24 to 48 hours of representative load.
- **`upperBound`** (what the dashboard's Burstable column uses as a limit): P95 plus 15%, **multiplied by `1 + 1/days of history`**. With no history it is effectively unbounded; it is x3 after 12 hours, x2 after a day and x1.14 after a week. That is why it starts in the tens of cores and shrinks for days.
- **`lowerBound`**: P50 plus 15%, scaled down for short history. It rises during the first hour.

The 8 days is the memory window, not a moment when everything snaps into place. In the lab, a few minutes after the namespace label, `upperBound` reads many cores for containers that use a few millicores: that is the multiplier at work on a few minutes of history.

**The practical rule:**

| History | Trust `target`? | Trust `upperBound`? | Action |
|----------|----------------|---------------------|--------|
| < 24h | ❌ | ❌ (x2 or more) | Wait |
| 1 to 7 days | ✅ (for requests) | ❌ (x2 down to x1.14) | Use `target` for requests; set limits yourself (this tutorial's rule from Lesson 07: 2 x target) |
| 8+ days | ✅ | ✅ (verify first) | Use both, and still sanity-check against known workload peaks |

Check how much history the recommender holds. It keeps it in one checkpoint object per VPA and container (`<vpa>-<container>`); `firstSampleStart` is where that history begins and `lastUpdateTime` is when the recommender last saved it:

```bash
kubectl get verticalpodautoscalercheckpoints -n metrics-app \
  -o custom-columns=NAME:.metadata.name,FIRST_SAMPLE:.status.firstSampleStart,UPDATED:.status.lastUpdateTime
```

In the lab the first sample is a few minutes old. That is enough to read the fields and practise applying them, not enough to trust `upperBound`.

---

## Workloads Where Recommendations Need Extra Care

Not all workloads are safe to resize based solely on recent history:

### Seasonal / Batch Workloads
A Black Friday traffic spike, a month-end report job, or a weekly sync: if VPA only saw off-peak usage, the recommendation will be insufficient for peak. Always cross-reference with known peak load patterns before applying.

### Startup-Sensitive Workloads
Some applications (JVM, Python with large imports) use significantly more CPU and memory at startup than at steady state. The `target` is a high percentile of usage over the whole history, so a peak that lasts only the first minutes of each Pod is a small part of it, and the target can sit below what startup needs. That can mean slow starts, or OOMKills at pod creation when the memory limit is close to the target.

**Mitigation:** Check resource usage in the first 2-3 minutes of pod startup separately, and add a buffer above VPA's `target` for memory.

### Stateful Services
Databases and caches often have memory usage patterns that grow over time (caches fill up, WAL grows). VPA's recommendation based on today's usage may be insufficient in 6 months.

### Low-Replica Deployments
Applying a recommendation by editing the Deployment rolls out new pods. With the default RollingUpdate strategy the new pod starts before the old one stops, so a rollout alone does not drop traffic, provided the new pod can be scheduled and has a readiness probe. Evictions are different: a node drain, or the VPA updater in `Recreate` or `InPlaceOrRecreate` mode, stops a running pod first. A single-replica deployment is down until its replacement is ready. A PodDisruptionBudget limits evictions (the updater respects it), not rollouts; with one replica it can only block them.

---

## Extracting Recommendations Programmatically

For CI/CD pipelines and GitOps workflows, you don't need the dashboard: you can read VPA recommendations directly from the Kubernetes API.

### Get the target recommendation for a specific deployment

```bash
kubectl get vpa goldilocks-frontend -n metrics-app \
  -o jsonpath='{.status.recommendation.containerRecommendations[0].target}'
```

Output for the idle frontend:

```json
{"cpu":"15m","memory":"100Mi"}
```

That is the recommender's floor (Lesson 05), not a measurement. If you kept Lesson 08's namespace policy, it reads `25m` / `128Mi`, the `minAllowed` you set.

### Get all recommendations

```bash
kubectl get vpa -n metrics-app -o json | \
  jq -r '.items[] | .metadata.name as $vpa
    | .status.recommendation.containerRecommendations[]?
    | "\($vpa | sub("^goldilocks-"; ""))/\(.containerName): cpu=\(.target.cpu) memory=\(.target.memory)"'
```

Example output (your numbers will differ; only the `15m` / `100Mi` floor is the same everywhere: the frontend's CPU and every container's memory):

```
api/httpbin: cpu=78m memory=100Mi
frontend/nginx: cpu=15m memory=100Mi
load-generator/load-generator: cpu=63m memory=100Mi
worker/worker: cpu=126m memory=100Mi
```

Memory can also come back in bytes or `k` units (`104857600`, `131072k`), depending on the value.

### CI/CD Integration Pattern

A common pattern in GitOps pipelines:

1. A scheduled job (e.g., weekly) runs a script that reads VPA recommendations
2. The script compares current deployment values against recommendations
3. If drift exceeds a threshold (e.g., current is >2× or <0.5× the recommendation), it opens a PR updating the manifest
4. A human reviews and merges the PR
5. The CD pipeline applies the change

This keeps humans in the loop while automating the discovery of drift.

---

## What to Do Before Applying to Production

Follow this checklist before applying any Goldilocks recommendation to a production deployment:

```
□ At least 24-48 h of history for request targets; about a week before upperBound
  is close to real use (x1.14) and memory's 8-day peak window is full
□ Observation window covered a representative traffic period (including weekly peaks)
□ Recommendation reviewed against known workload behavior (startup cost, seasonal peaks)
□ Memory reduction staged: apply in steps (e.g., 512Mi → 300Mi → 150Mi, with monitoring between)
□ A PodDisruptionBudget (PDB) is in place if the VPA will run in an evicting mode (Recreate, InPlaceOrRecreate) or nodes are drained; it limits evictions, not rollouts
□ Change applied outside business hours for latency-sensitive services
□ Rollback plan ready: kubectl rollout undo deployment/<name> -n <namespace>
□ Monitoring alert exists for OOMKill (exit code 137) and CrashLoopBackOff
```

---

## Monitoring Recommendations Over Time

After applying a recommendation, watch for:

```bash
# OOMKilled containers (exit code 137). A Deployment's Pod restarts the
# container and stays Running, so read the last termination, not the Pod phase.
kubectl get pods -n metrics-app \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.containerStatuses[0].lastState.terminated.reason}{"\t"}{.status.containerStatuses[0].lastState.terminated.exitCode}{"\n"}{end}'

# CrashLoopBackOff
kubectl get pods -n metrics-app | grep CrashLoopBackOff

# Recent restarts
kubectl get pods -n metrics-app \
  -o custom-columns="NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount"
```

On your own cluster, set up alerts in your monitoring stack (Prometheus + Alertmanager or Datadog) for:
- `kube_pod_container_status_last_terminated_reason{reason="OOMKilled"} > 0`
- `kube_pod_container_status_restarts_total` growing faster than expected

---

## Running Goldilocks Alongside Prometheus

The VPA recommender reads current usage from the Metrics API (metrics-server, the same source as `kubectl top`) and keeps its history in the checkpoint objects you listed above. It can load history from Prometheus instead (`--storage=prometheus` with `--prometheus-address`): when the recommender starts, it reads the last `--history-length` of usage (8 days by default), so it does not start from nothing after a restart or a fresh install. Goldilocks reads its recommendations from the VPAs, so it needs no change.

This is an advanced topic beyond this tutorial's scope (the lab has no Prometheus), but worth knowing: if your cluster runs Prometheus, see [running the recommender with Prometheus history](https://github.com/kubernetes/autoscaler/blob/vertical-pod-autoscaler-1.8.1/vertical-pod-autoscaler/docs/components.md#running-the-recommender) and the `history-*` and `prometheus-*` flags in the VPA's [flags reference](https://github.com/kubernetes/autoscaler/blob/vertical-pod-autoscaler-1.8.1/vertical-pod-autoscaler/docs/flags.md).

---

## Summary: When Goldilocks Works Best

✅ **Great fit:**
- Microservices with steady, observable traffic patterns
- Long-running deployments (a week or more of history)
- Teams who want data-driven starting points for resource values
- Clusters with over-provisioning problems (common in teams that set resources once and forget)

⚠️ **Use with care:**
- Seasonal workloads or infrequent batch jobs
- Services with memory that grows over months
- Single-replica production deployments (restart risk)
- Very new services (< 1 week old)

❌ **Goldilocks doesn't help:**
- Sizing a `Job` or `CronJob` from a few short runs. Goldilocks creates VPAs for them by default; skip them with `--ignore-controller-kind=Job,CronJob` (Lesson 08)
- Replacing domain knowledge about peak load requirements

---

## Verification

```bash
# Every Goldilocks VPA has a recommendation
kubectl wait --for=condition=RecommendationProvided vpa --all -n metrics-app --timeout=180s

# How much history the recommender holds, and when it last saved it
kubectl get verticalpodautoscalercheckpoints -n metrics-app \
  -o custom-columns=NAME:.metadata.name,FIRST_SAMPLE:.status.firstSampleStart,UPDATED:.status.lastUpdateTime

# No OOMKilled containers after your changes
kubectl get pods -n metrics-app \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.containerStatuses[0].lastState.terminated.reason}{"\n"}{end}'
```

---

## What's Next

In [Lesson 10](../10-measuring-impact/), you'll measure the impact: what each recommendation field means, how to compare it with live usage, and how to estimate the savings. The **[Cheatsheet](../goldilocks-cheatsheet/)** collects every command and pattern from this tutorial.
