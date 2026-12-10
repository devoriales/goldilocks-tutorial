# Lesson 07: Applying Recommendations

> **Duration**: ~20 minutes | **Level**: Beginner | [← Lesson 06](../06-goldilocks-dashboard/) | [Next →](../08-advanced-configuration/)

## Overview

In `Off` mode, the Goldilocks default, the VPA never changes your Deployments. That is intentional: you read the recommendations and apply them yourself. You'll patch two Deployments, wait for the rollout, and confirm the QoS class matches your intent.

**Prerequisites:** Completed Lesson 06 (recommendations visible in the dashboard).

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The lab has this repo's files. Run every command below from the repo root; the patched manifests are in `manifests/02-recommendations/`.

---

## Learning Objectives

- Choose between Guaranteed and Burstable QoS for different workload types
- Read the values from the VPA, then apply them via `kubectl patch` and Deployment manifests
- Verify the QoS class after a rollout
- Understand when NOT to apply what the dashboard shows as it is

---

## Choosing a QoS Strategy

Before applying any recommendation, decide which QoS class suits the workload:

| Workload Type | Recommended QoS | Rationale |
|--------------|-----------------|-----------|
| Stateless web server (nginx, static content) | **Guaranteed** | Consistent latency matters; CPU usage is low and predictable |
| API with variable load | **Burstable** | Can burst during traffic spikes; saves cost at idle |
| Background worker (batch, cron) | **Burstable** | Throughput > latency; burst when CPU is available |
| Database, stateful service | **Guaranteed** | Never allow resource contention; predictability critical |

BestEffort (no requests and no limits) is not in the table on purpose: a Pod with no requests gives the scheduler nothing to plan with, and under node pressure it is among the first Pods the kubelet evicts.

### The rule this tutorial uses

This is our rule, not a Kubernetes or Goldilocks one:

- **Guaranteed:** requests = limits = the VPA's `target`, for CPU and memory.
- **Burstable:** request = `target`, limit = 2 x `target`, for CPU and memory.

The dashboard's Burstable column suggests something else: request = `lowerBound`, limit = `upperBound`. Early on that is a poor choice on both sides. The `upperBound` is padded for short history (many cores in the first hours, still twice the 95th percentile after a day), so it limits nothing. The `lowerBound` is the 50th percentile plus a margin and keeps rising during the first hour; a memory request below normal use lets the node promise more memory than it has. Start from the `target`, and revisit the limit after a few days of history.

---

## Part 1: Apply Guaranteed QoS to the Frontend

The frontend (nginx) is over-provisioned at `500m CPU / 512Mi memory`. Since nginx serves a static page, its usage is low and predictable: Guaranteed QoS fits.

### Read the target from the VPA

```bash
kubectl -n metrics-app get vpa goldilocks-frontend \
  -o jsonpath='{.status.recommendation.containerRecommendations[0].target}'
```

Expected output:

```json
{"cpu":"15m","memory":"100Mi"}
```

`15m / 100Mi` is the recommender's floor (Lesson 04): nginx uses less, so its target is the floor on every cluster with this tutorial's settings. If yours differs, use your values in the patch below.

### Check current state

```bash
kubectl get deployment frontend -n metrics-app \
  -o jsonpath='{.spec.template.spec.containers[0].resources}'
```

Current output:

```json
{"limits":{"cpu":"500m","memory":"512Mi"},"requests":{"cpu":"500m","memory":"512Mi"}}
```

Current QoS class:

```bash
kubectl get pod -n metrics-app -l app=frontend \
  -o jsonpath='{.items[0].status.qosClass}'
# Output: Guaranteed  (requests == limits, but both are wrong)
```

### Apply the patch

```bash
kubectl patch deployment frontend -n metrics-app --type='json' -p='[
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/cpu","value":"15m"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"100Mi"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/cpu","value":"15m"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/memory","value":"100Mi"}
]'
```

The patch changes the Deployment's Pod template, so the Deployment rolls out new Pods with the new values and removes the old ones. Kubernetes can resize a running Pod in place (stable since Kubernetes 1.35), but that applies to a Pod you resize directly or one the VPA resizes in `InPlaceOrRecreate` mode; a change to a Deployment's template always rolls out new Pods.

### Wait for rollout

```bash
kubectl rollout status deployment/frontend -n metrics-app --timeout=60s
```

Expected output:

```
Waiting for deployment "frontend" rollout to finish: 1 out of 2 new replicas have been updated...
Waiting for deployment "frontend" rollout to finish: 1 old replicas are pending termination...
deployment "frontend" successfully rolled out
```

### Verify

Read the Pods only after `rollout status` has returned. Before that, Pods from the old ReplicaSet are still running with the old values, and `.items[0]` may be one of them.

```bash
kubectl get pods -n metrics-app -l app=frontend \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.qosClass}{"\t"}{.spec.containers[0].resources}{"\n"}{end}'
```

Expected (Pod names will differ):

```
frontend-6f8d9c7b54-7xq2m   Guaranteed   {"limits":{"cpu":"15m","memory":"100Mi"},"requests":{"cpu":"15m","memory":"100Mi"}}
frontend-6f8d9c7b54-kp4tz   Guaranteed   {"limits":{"cpu":"15m","memory":"100Mi"},"requests":{"cpu":"15m","memory":"100Mi"}}
```

Same class, different values. If an old Pod still shows up as `Terminating` with `500m`, run the command again a few seconds later.

---

## Part 2: Apply Burstable QoS to the API

The api (go-httpbin) gets steady traffic from the load generator and can see spikes in a real system. It makes sense to request what it uses and let it burst above that. With this tutorial's rule: request = target, limit = 2 x target.

### Read the recommendation for api

```bash
kubectl -n metrics-app get vpa goldilocks-api \
  -o jsonpath='{.status.recommendation.containerRecommendations[0]}' | jq
```

Example output (your numbers will differ, and `upperBound` falls the longer the api runs):

```json
{
  "containerName": "httpbin",
  "lowerBound": {
    "cpu": "25m",
    "memory": "100Mi"
  },
  "target": {
    "cpu": "50m",
    "memory": "100Mi"
  },
  "uncappedTarget": {
    "cpu": "50m",
    "memory": "100Mi"
  },
  "upperBound": {
    "cpu": "2334m",
    "memory": "1557Mi"
  }
}
```

With that target, the values compare like this:

| | Current | Guaranteed (target) | Dashboard Burstable (lowerBound / upperBound) | This tutorial's Burstable (target / 2 x target) |
|-|---------|---------------|---------------------------|------------------|
| CPU request / limit | 10m / 200m | 50m / 50m | 25m / 2334m | 50m / 100m |
| Memory request / limit | 32Mi / 128Mi | 100Mi / 100Mi | 100Mi / 1557Mi | 100Mi / 200Mi |

> ⚠️ **Do not use the raw `upperBound` for limits early on.** A limit of more than two cores for a container that uses a few dozen millicores protects nothing. The `upperBound` is multiplied by `1 + 1/days of history` (x2 after a day, x1.14 after a week), so it stays far above real use for days.

### Apply the Burstable configuration

Put your own target and twice your target into the patch. With the example values:

```bash
kubectl patch deployment api -n metrics-app --type='json' -p='[
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/cpu","value":"50m"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"100Mi"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/cpu","value":"100m"},
  {"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/memory","value":"200Mi"}
]'
```

### Wait for rollout

```bash
kubectl rollout status deployment/api -n metrics-app --timeout=60s
```

### Verify QoS is Burstable

Again, only after `rollout status` has returned:

```bash
kubectl get pods -n metrics-app -l app=api \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.qosClass}{"\n"}{end}'
# Output: both api Pods Burstable (requests < limits)
```

---

## The Alternative: Edit the Manifest File

The `kubectl patch` approach is useful for one-off changes, but for production you should update the Deployment YAML file and commit the change to version control.

This repo has both patched Deployments in `manifests/02-recommendations/`. Each file is the full Deployment from `sample-app/` with only the `resources` changed, and a comment that shows the command to read your own target first. The frontend file uses the floor:

```bash
cat manifests/02-recommendations/frontend-patched.yaml
```

```yaml
        resources:
          requests:
            cpu: 15m
            memory: 100Mi
          limits:
            cpu: 15m
            memory: 100Mi
```

The api file carries the values the lab's api settled on, with this tutorial's Burstable rule:

```yaml
        resources:
          requests:
            cpu: 50m
            memory: 100Mi
          limits:
            cpu: 100m
            memory: 200Mi
```

If your targets differ, edit the file first. Then apply both:

```bash
kubectl apply -f manifests/02-recommendations/frontend-patched.yaml
kubectl apply -f manifests/02-recommendations/api-patched.yaml
```

If the values in a file equal what you already patched, `kubectl apply` reports the Deployment as `configured` (it records the applied manifest) but the Pod template does not change, so no new Pods roll out.

Committing resource changes to version control matters for another reason: whenever a Pod is replaced, Kubernetes creates the new one from the values in the Deployment spec. With the VPA in `Off` mode nothing else sets them. Goldilocks only advises; you must write the values into your manifests.

---

## Verify All Pods Are Healthy

```bash
kubectl get pods -n metrics-app
```

Expected: all Pods Running (names and ages will differ):

```
NAME                              READY   STATUS    RESTARTS   AGE
api-7c5d8b9f6-gk2wn               1/1     Running   0          30s
api-7c5d8b9f6-t9rxl               1/1     Running   0          20s
frontend-6f8d9c7b54-7xq2m         1/1     Running   0          50s
frontend-6f8d9c7b54-kp4tz         1/1     Running   0          57s
load-generator-5f6d9b7c4-2lbxd    1/1     Running   0          22m
worker-84c5d7b6f-mt9zk            1/1     Running   0          22m
```

Check QoS for every Pod:

```bash
kubectl get pods -n metrics-app \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.qosClass}{"\n"}{end}'
```

Expected:

```
api-7c5d8b9f6-gk2wn               Burstable
api-7c5d8b9f6-t9rxl               Burstable
frontend-6f8d9c7b54-7xq2m         Guaranteed
frontend-6f8d9c7b54-kp4tz         Guaranteed
load-generator-5f6d9b7c4-2lbxd    Burstable
worker-84c5d7b6f-mt9zk            Burstable
```

---

## Rollback if Something Goes Wrong

If a Pod fails after you apply new resources (for example `OOMKilled` soon after a memory reduction, because it went over its new memory limit):

```bash
kubectl rollout undo deployment/frontend -n metrics-app
```

This restores the previous Deployment spec. Always monitor for a few minutes after applying new resource values, especially memory reductions.

---

## Practice in the Lab

The third lab of the [Goldilocks course on devoriales.com](https://devoriales.com/quiz/21/goldilocks-tutorial) comes after Lesson 08 and practises this lesson and the next. It starts with recommendations ready for `metrics-app`: you right-size `frontend` as Guaranteed and `api` as Burstable from the VPA's numbers, and each step is checked when you finish it.

---

## What's Next

In [Lesson 08](../08-advanced-configuration/), you'll explore advanced Goldilocks configuration: on-by-default mode, skipping workload types, hiding sidecar containers from the dashboard, durable minimum recommendations with a resource policy, and per-workload update modes.
