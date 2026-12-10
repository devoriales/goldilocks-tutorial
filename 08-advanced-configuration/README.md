# Lesson 08: Advanced Configuration

> **Duration**: ~20 minutes | **Level**: Intermediate | [← Lesson 07](../07-applying-recommendations/) | [Next →](../09-production-considerations/)

## Overview

In lessons 05 to 07 you ran Goldilocks in its default opt-in mode: one label per namespace. In production you'll often want cluster-wide coverage with specific exclusions, filtered dashboard views, and minimum resource floors. This lesson covers the configuration knobs that matter at scale, including one the official documentation gets wrong for v4.16.5 (`exclude-containers` is read from an annotation, not a label).

**Prerequisites:** Completed Lessons 01 to 07: Goldilocks v4.16.5 running in namespace `goldilocks`, the sample app in `metrics-app` with the Goldilocks label and recommendations on its VPAs.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The Helm values are in `manifests/01-goldilocks/values.yaml` and the recommender's floor in `manifests/00-vpa/values.yaml`. Run the commands from the repo root.

---

## Learning Objectives

- Switch Goldilocks from opt-in to opt-out (on-by-default) mode, and opt a namespace out
- Exclude system namespaces and specific workload kinds
- Filter sidecar containers from the dashboard
- Set durable minimum resource floors with the `vpa-resource-policy` annotation
- Use the annotation model for per-namespace defaults and per-workload VPA mode overrides
- Understand what Goldilocks genuinely does NOT support

---

## Configuration Overview

Goldilocks configuration lives in three layers. Knowing which layer does what prevents a lot of confusion:

| Layer | Configured via | Affects |
|-------|---------------|---------|
| Controller flags | Helm values (`controller.flags`) | Which namespaces and workload kinds get VPAs |
| Dashboard flags | Helm values (`dashboard.flags`, `dashboard.excludeContainers`) | What the UI shows |
| Annotations and labels | On namespaces or individual workloads | Per-namespace defaults and per-workload overrides |

### The Two-Layer Annotation Model

Goldilocks reads its keys from two places, and a key on the workload overrides the same key on its namespace:

```
Namespace annotation  ──►  sets the default for all workloads in the namespace
Workload annotation   ──►  overrides the namespace default for that workload only
```

So you can keep `vpa-update-mode: Off` on the namespace and switch one Deployment that is ready for it to `InPlaceOrRecreate`, without any Helm changes.

The keys Goldilocks v4.16.5 reads:

**Annotations** (set with `kubectl annotate`):

| Annotation | Applies to | What it controls |
|---|---|---|
| `goldilocks.fairwinds.com/vpa-update-mode` | Namespace or Workload | VPA update mode: `Off` (the default), `Initial`, `Recreate`, `InPlaceOrRecreate`, `InPlace`. `auto` is accepted and becomes `Recreate` (the VPA's `Auto` mode is deprecated). Also read from a label. |
| `goldilocks.fairwinds.com/vpa-resource-policy` | Namespace or Workload | JSON-encoded PodResourcePolicy (`minAllowed`, `maxAllowed`, `mode` per container). A workload's policy replaces its namespace's. Also read from a label. |
| `goldilocks.fairwinds.com/exclude-containers` | Workload | Comma-separated container names to hide from the dashboard and `goldilocks summary` for this workload. Read **only** from annotations; the VPA still recommends those containers. |

**Labels** (set with `kubectl label`):

| Label | Applies to | What it controls |
|---|---|---|
| `goldilocks.fairwinds.com/enabled` | Namespace | `true` turns Goldilocks on for the namespace; `false` opts it out, even under on-by-default or include-namespaces |

We'll use these throughout the lesson. **Annotating the namespace or workload is the durable way to customize Goldilocks behavior**: Goldilocks reads these keys on every reconcile and rewrites each VPA from them, so they survive where a hand edit of the VPA does not.

---

## On-By-Default Mode

By default, Goldilocks only manages namespaces you explicitly label with `goldilocks.fairwinds.com/enabled=true`. For a large cluster with many teams this means constantly chasing new namespaces. The `on-by-default` flag inverts this so every namespace is managed unless you explicitly exclude it.

### Why you must pair it with exclusions

When `on-by-default` is enabled, Goldilocks manages **every namespace it can reach**, including system namespaces like `kube-system`, `goldilocks`, and `vpa`. These namespaces contain Deployments, DaemonSets, and other workload controllers that have unusual resource patterns (e.g., the VPA admission controller itself, CoreDNS, kube-proxy). Including them means:

- Your Goldilocks dashboard fills with system-component recommendations you'll never act on
- The VPA Recommender does extra work tracking resources you don't control
- Some system components have resource patterns that produce misleading recommendations

Always combine `on-by-default` with `exclude-namespaces`.

### Configuring on-by-default via Helm values

The flag goes on the controller **and** on the dashboard. The controller's flag decides which namespaces get VPAs; the dashboard has its own flag, and without it the dashboard lists only labelled namespaces. Edit `manifests/01-goldilocks/values.yaml`: give `controller` these flags, and add `on-by-default` next to the `enable-cost` flag that is already under `dashboard.flags`:

```yaml
controller:
  enabled: true
  flags:
    on-by-default: "true"
    exclude-namespaces: "kube-system,kube-public,kube-node-lease,local-path-storage,goldilocks,vpa,cert-manager"

dashboard:
  flags:
    enable-cost: false
    on-by-default: true
```

What each exclusion protects:

| Namespace | Why exclude it |
|---|---|
| `kube-system` | Core system components (CoreDNS, kube-proxy, metrics-server), not your workloads |
| `kube-public` | Cluster info only, no meaningful workloads |
| `kube-node-lease` | Node heartbeat Lease objects, no Pods |
| `local-path-storage` | The lab cluster's volume provisioner; on your own cluster, list your storage add-ons instead |
| `goldilocks` | Goldilocks itself: circular, VPA would try to right-size the right-sizer |
| `vpa` | VPA components: same circular problem |
| `cert-manager` | Certificate controllers with bursty, atypical resource patterns (harmless to list when it is not installed) |

The controller decides each namespace in this order: the `enabled` label wins (a namespace labelled `enabled=true` is managed even if it is in the exclude list, and `enabled=false` opts it out), then `include-namespaces` (below), then `exclude-namespaces`, then `on-by-default`. To opt one namespace out without touching Helm:

```bash
kubectl label namespace <namespace> goldilocks.fairwinds.com/enabled=false
```

Goldilocks deletes the VPAs it made there. The dashboard, with its own `on-by-default`, lists every namespace that is not labelled `enabled=false`; it has no exclude list of its own, so that label is also how you take a namespace off the dashboard.

Apply via Helm upgrade, from the same pinned chart file you installed in Lesson 04. If `goldilocks-11.3.2.tgz` is no longer in the repo root, download it again and check it first:

```bash
curl -fsSLO https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/goldilocks-11.3.2.tgz
echo "15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427  goldilocks-11.3.2.tgz" | sha256sum -c -
```

```bash
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

Every `helm upgrade` in this lesson names that file. A chart name from a repository (`fairwinds-stable/goldilocks` without `--version`) would move you to whatever chart is newest there.

> **In the course's lab:** the lab installs the dashboard Service as a NodePort so the lab's port button reaches it. Add `--set dashboard.service.type=NodePort` to every `helm upgrade` there. An upgrade with only the values files turns the Service back into a ClusterIP, and the port button stops reaching the dashboard.

> ⚠️ **Tip:** Keep exclusions in `values.yaml`, not inline `--set-string` flags. Inline `--set-string` **overrides** what's in the values file for that key, so if you add `--set-string 'controller.flags.exclude-namespaces=kube-system'` alongside `--values values.yaml`, you get only `kube-system` excluded regardless of what the file says. Inline values also split on commas: a list needs `\,` between its items.

Verify the flags are active:

```bash
kubectl describe deployment goldilocks-controller -n goldilocks | grep -A 10 "Command:"
```

Expected: the controller starts with both flags (Helm writes them in alphabetical order):

```
Command:
  /goldilocks
  controller
  -v2
  --exclude-namespaces=kube-system,kube-public,kube-node-lease,local-path-storage,goldilocks,vpa,cert-manager
  --on-by-default=true
```

---

## Excluding Specific Controller Kinds

By default, Goldilocks creates VPAs for **all top-level workload controllers** of the Pods in a namespace: Deployment, StatefulSet, DaemonSet, CronJob, a Job or ReplicaSet that has no owner, and others. It lists the workloads themselves, so a workload scaled to 0 still gets a VPA, which reports `NoPodsMatched` and no recommendation until a Pod runs. If you run `kubectl get vpa -n metrics-app`, you'll see one VPA per controller regardless of kind.

The `--ignore-controller-kind` flag **narrows** that scope; it does not expand it:

```bash
# Ignore DaemonSets cluster-wide
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --set 'controller.flags.ignore-controller-kind=DaemonSet' \
  --wait
```

Goldilocks deletes the VPAs it had made for the kinds you ignore.

### When to ignore DaemonSets

DaemonSets run exactly one pod per node. VPA recommendations for them tell you what each node's copy needs, which is useful. In `Off` mode (the Goldilocks default) the recommendations change nothing, but they add noise if your DaemonSets are infrastructure components you don't plan to tune.

Pass any top-level controller kind, spelled as in its `kind:` field (the match is exact), for example `Deployment`, `StatefulSet`, `DaemonSet`, `ReplicaSet`, `Job` or `CronJob`. Several kinds go in one comma-separated value: in `values.yaml` as `ignore-controller-kind: "Job,CronJob"`, or inline as `--set-string 'controller.flags.ignore-controller-kind=Job\,CronJob'`.

---

## Filtering Sidecar Containers from the Dashboard

In service mesh environments (Istio, Linkerd), every pod has a sidecar proxy container. Goldilocks will show recommendations for sidecars alongside your app containers, which adds noise. The dashboard has an exclusion list, `dashboard.excludeContainers`. The chart's default is already `linkerd-proxy,istio-proxy`; to add another sidecar, change it in `manifests/01-goldilocks/values.yaml`:

```yaml
dashboard:
  excludeContainers: "linkerd-proxy,istio-proxy,envoy"
```

Apply:

```bash
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

This only affects what the **dashboard displays**. The underlying VPA objects still track the sidecar containers.

> 💡 **Note:** This is a cluster-wide dashboard filter. To hide a container for one workload only, **annotate** the workload. Goldilocks v4.16.5 reads this key only from the workload's annotations; a label with the same key is ignored (and a label value cannot hold a comma anyway):
> ```bash
> kubectl annotate deployment api -n metrics-app \
>   goldilocks.fairwinds.com/exclude-containers=istio-proxy
> ```
> This too hides the container from the dashboard and from `goldilocks summary` only: the VPA still computes a recommendation for it. To stop the VPA computing it, give that container `"mode": "Off"` in the workload's `vpa-resource-policy` (next section), for example `{"containerPolicies":[{"containerName":"istio-proxy","mode":"Off"}]}`.

---

## Setting Minimum Resource Floors

The VPA recommender already has a floor: per Pod, split between its containers, it never recommends less than 15m CPU and 100Mi memory in this tutorial (the flags in `manifests/00-vpa/values.yaml`; the upstream default is 25m and 250Mi). That is why an idle container's recommendation is 15m / 100Mi. The floor is cluster-wide. In practice you often want a higher minimum for some workloads: no container in `metrics-app` should run with less than `25m` CPU or `128Mi` memory, regardless of VPA's suggestion. That is a `minAllowed` in the VPA's `resourcePolicy`. A `minAllowed` below the recommender's floor changes nothing.

### The wrong way: kubectl patch

You might try patching the VPA directly:

```bash
# ⚠️ This will be overwritten. Do NOT use this as your solution
kubectl patch vpa goldilocks-api -n metrics-app --type='merge' -p='{
  "spec": {
    "resourcePolicy": {
      "containerPolicies": [
        {
          "containerName": "*",
          "minAllowed": {"cpu": "25m", "memory": "128Mi"}
        }
      ]
    }
  }
}'
```

This does not work durably. Goldilocks owns the VPA spec and rewrites the whole spec on every reconcile, and a reconcile runs on every pod or namespace event in the namespace. Your `resourcePolicy` disappears silently on the next reconcile: after 6 seconds in one lab run and 52 seconds in another. On a namespace where nothing changes for a while, the patch survives until the next event, which is why it can look like it worked.

### The right way: namespace annotation

Annotate the **namespace** with `vpa-resource-policy`. Goldilocks reads this on every reconcile and writes the policy into every VPA it manages in that namespace:

```bash
kubectl annotate namespace metrics-app \
  'goldilocks.fairwinds.com/vpa-resource-policy={"containerPolicies":[{"containerName":"*","minAllowed":{"cpu":"25m","memory":"128Mi"}}]}'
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
      "cpu": "25m", "memory": "128Mi" }, "maxAllowed": { "cpu": "2",
      "memory": "2Gi" } } ] }
```

The same annotation on a **workload** overrides the namespace's policy for that workload's VPA. It replaces the namespace policy rather than merging with it, so repeat the `"*"` entry if you still want the floor there.

Verify the resource policy was applied to a VPA:

```bash
kubectl get vpa goldilocks-api -n metrics-app -o jsonpath='{.spec.resourcePolicy}' | jq .
```

Then look at the recommendations. Every container whose target was below 25m / 128Mi now has a `target` of at least that, while `uncappedTarget` keeps the recommender's own number:

```bash
kubectl get vpa goldilocks-frontend -n metrics-app -o json | \
  jq '.status.recommendation.containerRecommendations[] | {containerName, target, uncappedTarget}'
```

### When you'd still use an admission controller

If you want to enforce resource minimums at the **Deployment** level (not the VPA level), for example to prevent developers from shipping a Deployment with zero resource requests, use OPA/Gatekeeper or Kyverno. That is a different concern from influencing VPA recommendations.

---

## Per-Workload VPA Mode Overrides

The same two-layer model applies to VPA update mode. Your namespace might have the default `Off` mode, but one deployment is ready to have its Pods resized by the VPA. Instead of creating a separate manual VPA, annotate the Deployment:

```bash
kubectl annotate deployment frontend -n metrics-app \
  goldilocks.fairwinds.com/vpa-update-mode=InPlaceOrRecreate
```

Goldilocks reads the annotation and sets that deployment's VPA to `updateMode: InPlaceOrRecreate` on the next reconcile. Annotating a Deployment is neither a Pod nor a namespace event, so that can take a while: in the lab the VPA was still `Off` 60 seconds later. Check the VPA before you rely on the new mode. Remove the annotation to revert to the namespace default, which also lands on the next reconcile:

```bash
kubectl annotate deployment frontend -n metrics-app goldilocks.fairwinds.com/vpa-update-mode-
```

Name the mode you want. `auto` is accepted, but Goldilocks turns it into `Recreate`, and the VPA API itself marks `Auto` as deprecated. `InPlace` is alpha: the VPA admission controller refuses it unless its `InPlace` feature gate is on, which it is not in this tutorial's install. Any other value falls back to `Off`, with a warning in the controller's log.

A mode other than `Off` only does something while the rest of the VPA runs: the **updater** acts on running Pods (on a one-minute loop) and the **admission controller** sets requests on every new Pod. This tutorial's VPA install runs both. On Kubernetes 1.35 and later, which includes the lab's v1.37, `InPlaceOrRecreate` resizes a running Pod in place when it can (same Pod, no restart) and evicts it otherwise. A resized Pod keeps its new values, but the Deployment's template does not change: the next rollout starts Pods with the template's values, and the admission controller corrects them again only while the mode is not `Off`.

> ⚠️ **Think carefully before enabling `Recreate` or `InPlaceOrRecreate`.** These modes let the VPA change running workloads, and `Recreate` evicts Pods to do it. In production, pod disruption should be deliberate and controlled. Lesson 03 compares the update modes.

---

## Include-Namespaces for Scoped Rollout

If you want Goldilocks to manage specific namespaces without labelling them, use `include-namespaces`:

```bash
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --set-string 'controller.flags.include-namespaces=production\,staging' \
  --wait
```

The listed namespaces are managed **in addition to** every namespace labelled `enabled=true`; the label still counts. A namespace labelled `enabled=false` stays out even if it is on the list. The dashboard's namespace list still shows only labelled namespaces unless the dashboard runs with its own `on-by-default`. This is useful for a controlled rollout: start with `staging`, verify behavior, then add `production`.

---

## What Goldilocks Supports and Does Not Support

Understanding the real boundaries prevents wasted effort:

| Feature | Supported? | How / Notes |
|---------|-----------|-------------|
| Per-workload VPA mode override | ✅ | `goldilocks.fairwinds.com/vpa-update-mode` annotation (or label) on the workload |
| Resource policy (minAllowed/maxAllowed) per namespace or per workload | ✅ | `goldilocks.fairwinds.com/vpa-resource-policy` annotation (or label) on the namespace or the workload |
| Hiding specific containers per workload | ✅ | `goldilocks.fairwinds.com/exclude-containers` **annotation** on the workload; dashboard and `summary` only, the VPA still recommends them |
| Opting a namespace out under on-by-default | ✅ | `goldilocks.fairwinds.com/enabled=false` label on the namespace |
| StatefulSet VPA management | ✅ Default | Managed automatically alongside Deployments |
| DaemonSet, Job and CronJob VPA management | ✅ Default | VPAs created; Off-mode recommendations are advisory only; skip a kind with `ignore-controller-kind` |
| Automatic resource patching | ❌ Intentional | Goldilocks never edits your Deployments. With a mode other than `Off`, the VPA's updater and admission controller change Pods, never the Deployment |
| Completely excluding one workload from a namespace | ❌ | No "skip this workload" annotation; restructure namespaces if needed |

You cannot tell Goldilocks to completely ignore one Deployment while managing everything else in the same namespace. There is no per-workload "enabled=false" annotation. Your options are (1) move the workload to a separate namespace that lacks the Goldilocks label, or (2) accept the VPA and ignore its recommendations.

---

## Reset to Default Configuration

To return to the simple configuration from earlier lessons, undo your edits to `manifests/01-goldilocks/values.yaml` (remove the `on-by-default`, `exclude-namespaces` and `envoy` changes), then upgrade without any `--set`:

```bash
helm upgrade goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

A `helm upgrade` without `--reuse-values` uses only the values you pass, so the earlier `--set` flags are gone too. Annotations live on your namespaces and workloads, not in Helm; remove the ones you added with `kubectl annotate ... <key>-`.

---

## Verification

```bash
# Check active controller flags
kubectl describe deployment goldilocks-controller -n goldilocks | grep -A 10 "Command:"

# Helm release status (chart goldilocks-11.3.2, app version v4.16.3: the chart's
# label; the image it runs is v4.16.5)
helm list -n goldilocks

# VPAs still present (all kinds), with their update mode and resource policy
kubectl get vpa -n metrics-app \
  -o custom-columns=NAME:.metadata.name,MODE:.spec.updatePolicy.updateMode,POLICY:.spec.resourcePolicy

# Verify a resource policy annotation was applied
kubectl get vpa goldilocks-api -n metrics-app -o jsonpath='{.spec.resourcePolicy}' | jq .
```

---

## What's Next

In [Lesson 09](../09-production-considerations/), you'll learn how to use Goldilocks safely in production: how long a recommendation needs before you can trust each field, CI/CD integration patterns, and when to trust (or distrust) a recommendation.
