# Lesson 08: Advanced Configuration

> **Duration**: ~20 minutes | **Level**: Intermediate | [← Lesson 07](../07-applying-recommendations/) | [Next →](../09-production-considerations/)

## Overview

In lessons 02–07 you ran Goldilocks in its default opt-in mode — one label per namespace. In production you'll often want cluster-wide coverage with specific exclusions, filtered dashboard views, and minimum resource floors. This lesson covers the configuration knobs that matter at scale, including some that the official documentation undersells.

**Prerequisites:** Completed Lessons 01–07.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> Clone it to follow along: `git clone https://github.com/devoriales/goldilocks-tutorial.git`

---

## Learning Objectives

- Switch Goldilocks from opt-in to opt-out (on-by-default) mode
- Exclude system namespaces and specific workload types
- Filter sidecar containers from the dashboard
- Set durable minimum resource floors using namespace annotations
- Use the annotation model for per-namespace defaults and per-workload VPA mode overrides
- Understand what Goldilocks genuinely does NOT support

---

## Configuration Overview

Goldilocks configuration lives in three layers — understanding which layer does what prevents a lot of confusion:

| Layer | Configured via | Affects |
|-------|---------------|---------|
| Controller flags | Helm values (`controller.flags`) | Which namespaces and workload kinds get VPAs |
| Dashboard flags | Helm values (`dashboard.excludeContainers`) | What the UI shows |
| Annotations | On namespaces or individual workloads | Per-namespace defaults and per-workload overrides |

### The Two-Layer Annotation Model

Goldilocks reads annotations from two places, with workload-level annotations overriding namespace-level ones:

```
Namespace annotation  ──►  sets the default for all workloads in the namespace
Workload annotation   ──►  overrides the namespace default for that workload only
```

This means you can set `vpa-update-mode: Off` cluster-wide at the namespace level, and selectively enable `Auto` on individual deployments that are ready for it — without any Helm changes.

The officially documented keys:

**Annotations** (set with `kubectl annotate`):

| Annotation | Applies to | What it controls |
|---|---|---|
| `goldilocks.fairwinds.com/vpa-update-mode` | Namespace or Workload | VPA UpdateMode (Off, Auto, Recreate, InPlaceOrRecreate) |
| `goldilocks.fairwinds.com/vpa-resource-policy` | Namespace | JSON-encoded PodResourcePolicy (minAllowed, maxAllowed per container) |

**Labels** (set with `kubectl label`):

| Label | Applies to | What it controls |
|---|---|---|
| `goldilocks.fairwinds.com/exclude-containers` | Workload | Comma-separated container names to skip for this workload |

We'll use these throughout the lesson. The key insight: **annotating the namespace or workload is the durable way to customize Goldilocks behavior** — it survives reconciliation because Goldilocks reads these keys on every cycle.

---

## On-By-Default Mode

By default, Goldilocks only manages namespaces you explicitly label with `goldilocks.fairwinds.com/enabled=true`. For a large cluster with many teams this means constantly chasing new namespaces. The `on-by-default` flag inverts this so every namespace is managed unless you explicitly exclude it.

### Why you must pair it with exclusions

When `on-by-default` is enabled, Goldilocks manages **every namespace it can reach** — including system namespaces like `kube-system`, `goldilocks`, and `vpa`. These namespaces contain Deployments, DaemonSets, and other workload controllers that have unusual resource patterns (e.g., the VPA admission controller itself, CoreDNS, kube-proxy). Including them means:

- Your Goldilocks dashboard fills with system-component recommendations you'll never act on
- The VPA Recommender does extra work tracking resources you don't control
- Some system components have resource patterns that produce misleading recommendations

Always combine `on-by-default` with `exclude-namespaces`.

### Configuring on-by-default via Helm values

Add to your `values.yaml` (e.g., `manifests/01-goldilocks/values.yaml`):

```yaml
controller:
  flags:
    on-by-default: "true"
    exclude-namespaces: "kube-system,kube-public,goldilocks,vpa,cert-manager"
```

What each exclusion protects:

| Namespace | Why exclude it |
|---|---|
| `kube-system` | Core system components (CoreDNS, kube-proxy, metrics-server) — not your workloads |
| `kube-public` | Cluster info only, no meaningful workloads |
| `goldilocks` | Goldilocks itself — circular; VPA would try to right-size the right-sizer |
| `vpa` | VPA components — same circular problem |
| `cert-manager` | Certificate controllers with bursty, atypical resource patterns |

Apply via Helm upgrade:

```bash
helm upgrade goldilocks fairwinds-stable/goldilocks \
  --namespace goldilocks \
  --version 10.4.0 \
  -f manifests/01-goldilocks/values.yaml \
  --wait
```

> ⚠️ **Tip:** Keep exclusions in `values.yaml`, not inline `--set-string` flags. Inline `--set-string` **overrides** what's in the values file for that key — so if you add `--set-string 'controller.flags.exclude-namespaces=kube-system'` alongside `-f values.yaml`, you get only `kube-system` excluded regardless of what the file says.

Verify the flags are active:

```bash
kubectl describe deployment goldilocks-controller -n goldilocks | grep -A 10 "Command:"
```

Expected — controller starts with both flags:

```
Command:
  /goldilocks
  controller
  -v2
  --exclude-namespaces=kube-system,kube-public,goldilocks,vpa,cert-manager
  --on-by-default=true
```

---

## Excluding Specific Controller Kinds

By default, Goldilocks creates VPAs for **all top-level workload controllers** it discovers in a namespace — Deployment, StatefulSet, DaemonSet, ReplicaSet, and others. It does not filter by kind out of the box. If you run `kubectl get vpa -n metrics-app`, you'll see one VPA per controller regardless of kind.

The `--ignore-controller-kind` flag **narrows** that scope — it does not expand it:

```bash
# Ignore DaemonSets cluster-wide
helm upgrade goldilocks fairwinds-stable/goldilocks \
  --namespace goldilocks \
  -f manifests/01-goldilocks/values.yaml \
  --set 'controller.flags.ignore-controller-kind=DaemonSet'
```

### When to ignore DaemonSets

DaemonSets run exactly one pod per node. VPA recommendations for them tell you what each node's copy needs — which is useful! However, you cannot evict DaemonSet pods to apply changes (VPA's Updater does not support DaemonSets). Since Goldilocks uses VPA in `Off` mode (recommendation only), the recommendations are harmless but may add noise if your DaemonSets are infrastructure components you don't plan to tune.

Available kinds you can pass to `ignore-controller-kind`: `Deployment`, `DaemonSet`, `StatefulSet`, `ReplicaSet`, `CronJob`.

---

## Filtering Sidecar Containers from the Dashboard

In service mesh environments (Istio, Linkerd), every pod has a sidecar proxy container. Goldilocks will show recommendations for sidecars alongside your app containers, which adds noise. The dashboard supports an exclusion list:

```yaml
dashboard:
  excludeContainers: "linkerd-proxy,istio-proxy,envoy"
```

Apply:

```bash
helm upgrade goldilocks fairwinds-stable/goldilocks \
  --namespace goldilocks \
  -f manifests/01-goldilocks/values.yaml
```

This only affects what the **dashboard displays** — the underlying VPA objects still track the sidecar containers.

> 💡 **Note:** This is a cluster-wide dashboard filter. To exclude a sidecar from VPA tracking on a specific workload only, label the workload (this is a label, not an annotation):
> ```bash
> kubectl label deployment api -n metrics-app \
>   goldilocks.fairwinds.com/exclude-containers=istio-proxy
> ```

---

## Setting Minimum Resource Floors

VPA may recommend very low values (e.g., `1m` CPU) for idle containers. In practice you often want a minimum floor — no container should run with less than `10m` CPU or `32Mi` memory regardless of VPA's suggestion.

### The wrong way: kubectl patch

You might try patching the VPA directly:

```bash
# ⚠️ This will be overwritten — do NOT use this as your solution
kubectl patch vpa goldilocks-api -n metrics-app --type='merge' -p='{
  "spec": {
    "resourcePolicy": {
      "containerPolicies": [
        {
          "containerName": "*",
          "minAllowed": {"cpu": "10m", "memory": "32Mi"}
        }
      ]
    }
  }
}'
```

This does not work durably. Goldilocks owns the VPA spec and overwrites it on every reconcile cycle (triggered by Kubernetes events — typically within seconds of a pod event in the namespace). Your `resourcePolicy` disappears silently.

### The right way: namespace annotation

Annotate the **namespace** with `vpa-resource-policy`. Goldilocks reads this on every reconcile and writes the policy into every VPA it manages in that namespace:

```bash
kubectl annotate namespace metrics-app \
  'goldilocks.fairwinds.com/vpa-resource-policy={"containerPolicies":[{"containerName":"*","minAllowed":{"cpu":"10m","memory":"32Mi"}}]}'
```

Or in your namespace manifest:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: metrics-app
  annotations:
    goldilocks.fairwinds.com/vpa-resource-policy: >
      { "containerPolicies": [ { "containerName": "*", "minAllowed": {
      "cpu": "10m", "memory": "32Mi" }, "maxAllowed": { "cpu": "2",
      "memory": "2Gi" } } ] }
```

Verify the resource policy was applied to a VPA:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o jsonpath='{.spec.resourcePolicy}' | jq .
```

### When you'd still use an admission controller

If you want to enforce resource minimums at the **Deployment** level (not the VPA level) — for example, to prevent developers from shipping a Deployment with zero resource requests — use OPA/Gatekeeper or Kyverno. That is a different concern from influencing VPA recommendations.

---

## Per-Workload VPA Mode Overrides

The same two-layer model applies to VPA update mode. Your namespace might have the default `Off` mode, but one deployment is ready for `Auto`. Instead of creating a separate manual VPA, annotate the Deployment:

```bash
kubectl annotate deployment frontend -n metrics-app \
  goldilocks.fairwinds.com/vpa-update-mode=Auto
```

Goldilocks reads the annotation and sets that deployment's VPA to `updateMode: Auto` on the next reconcile. Remove the annotation to revert to the namespace default.

> ⚠️ **Think carefully before enabling `Auto` or `Recreate` mode.** These modes allow VPA to evict pods to apply new resource values. In production, pod disruption should be deliberate and controlled. VPA `Auto` mode is covered in Lesson 09.

---

## Include-Namespaces for Scoped Rollout

If you want Goldilocks to only manage specific namespaces regardless of labels, use `include-namespaces`:

```bash
helm upgrade goldilocks fairwinds-stable/goldilocks \
  --namespace goldilocks \
  -f manifests/01-goldilocks/values.yaml \
  --set-string 'controller.flags.include-namespaces=production,staging'
```

When `include-namespaces` is set, only those namespaces are monitored — the namespace label is ignored. This is useful for a controlled rollout: start with `staging`, verify behavior, then add `production`.

---

## What Goldilocks Supports and Does Not Support

Understanding the real boundaries prevents wasted effort:

| Feature | Supported? | How / Notes |
|---------|-----------|-------------|
| Per-workload VPA mode override | ✅ | `goldilocks.fairwinds.com/vpa-update-mode` annotation on the workload |
| Per-namespace resource policy (minAllowed/maxAllowed) | ✅ | `goldilocks.fairwinds.com/vpa-resource-policy` annotation on the namespace |
| Excluding specific containers per workload | ✅ | `goldilocks.fairwinds.com/exclude-containers` **label** on the workload |
| StatefulSet VPA management | ✅ Default | Managed automatically alongside Deployments |
| DaemonSet VPA management | ✅ Default | VPAs created; Off-mode recommendations are advisory only |
| Automatic resource patching | ❌ Intentional | Goldilocks is always advisory — it never modifies your Deployments |
| Completely excluding one workload from a namespace | ❌ | No "skip this workload" annotation; restructure namespaces if needed |

The one thing you cannot do: tell Goldilocks to completely ignore one Deployment while managing everything else in the same namespace. There is no per-workload "enabled=false" annotation. Your options are (1) move the workload to a separate namespace that lacks the Goldilocks label, or (2) accept the VPA and ignore its recommendations.

---

## Reset to Default Configuration

To return to the simple configuration from earlier lessons:

```bash
helm upgrade goldilocks fairwinds-stable/goldilocks \
  --namespace goldilocks \
  --version 10.4.0 \
  -f manifests/01-goldilocks/values.yaml \
  --wait
```

---

## Verification

```bash
# Check active controller flags
kubectl describe deployment goldilocks-controller -n goldilocks | grep -A 10 "Command:"

# Helm release status
helm list -n goldilocks

# VPAs still present (all kinds)
kubectl get vpa -n metrics-app

# Verify a resource policy annotation was applied
kubectl get vpa goldilocks-api -n metrics-app -o jsonpath='{.spec.resourcePolicy}' | jq .
```

---

## What's Next

In [Lesson 09](../09-production-considerations/), you'll learn how to use Goldilocks safely in production: the 8-day convergence rule, CI/CD integration patterns, multi-cluster considerations, and when to trust (or distrust) a recommendation.
