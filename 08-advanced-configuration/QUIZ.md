# Quiz — Lesson 08: Advanced Configuration

## Question 1

**You enable `on-by-default: true` on your cluster but forget to set `exclude-namespaces`. What happens?**

- A. Nothing — `on-by-default` only affects unlabeled namespaces, and system namespaces have no workloads
- B. Goldilocks creates VPA objects for all workload types in system namespaces like `kube-system`, adding noise to the dashboard and unnecessary load on the VPA recommender
- C. The controller crashes — `on-by-default` requires `exclude-namespaces` to be set
- D. VPA recommender starts evicting pods in system namespaces to apply recommendations

## Question 2

**You want to exclude the `load-generator` Deployment from Goldilocks recommendations while keeping all other Deployments in the same namespace active. How do you do this in Goldilocks v4.15.x?**

- A. Add annotation `goldilocks.fairwinds.com/enabled=false` to the Deployment
- B. Add annotation `goldilocks.fairwinds.com/vpa-update-mode=Off` to the Deployment
- C. This is not directly supported — you must either move the deployment to a separate namespace or accept the VPA and ignore its recommendations
- D. Set `controller.flags.ignore-deployments=load-generator` in Helm values

## Question 3

**You add a `resourcePolicy.containerPolicies[].minAllowed` directly to a VPA object created by Goldilocks. Seconds later the `minAllowed` is gone. What is the correct, durable way to set a minimum resource floor in Goldilocks?**

- A. VPA deleted it — `minAllowed` is not supported on VPAs in `Off` mode
- B. Set the `goldilocks.fairwinds.com/vpa-resource-policy` annotation on the **namespace** — Goldilocks reads this annotation every reconcile and applies the policy to every VPA it manages in that namespace
- C. Create a separate, manually-managed VPA for the same Deployment alongside the Goldilocks one
- D. Patch `minAllowed` using `kubectl apply --force` to prevent Goldilocks from overwriting it

## Question 4

**Your cluster uses Istio. Every pod has a `istio-proxy` sidecar. The Goldilocks dashboard shows two recommendation rows per deployment — one for your app container and one for `istio-proxy`. How do you hide the sidecar recommendations from the dashboard?**

- A. Add `istio-proxy` to `controller.flags.ignore-controller-kind`
- B. Label each pod with `goldilocks.fairwinds.com/exclude-containers=istio-proxy`
- C. Set `dashboard.excludeContainers=istio-proxy` in Helm values — this filters the container from the dashboard UI without affecting the underlying VPA objects
- D. This is not configurable — Goldilocks always shows all containers

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | With `on-by-default: true`, Goldilocks monitors every namespace it can reach and creates VPAs for all top-level workload controllers it discovers — Deployments, DaemonSets, StatefulSets, and others. System namespaces like `kube-system` contain CoreDNS (a Deployment), kube-proxy (a DaemonSet), and metrics-server, all of which get VPAs. This is mostly harmless since Goldilocks uses recommendation-only mode, but it adds noise and wastes VPA Recommender capacity on components you'll never tune. Always pair `on-by-default` with `exclude-namespaces` listing at minimum `kube-system,goldilocks,vpa`. A is wrong — system namespaces do have workloads. C is wrong — the controller does not crash. D is wrong — Goldilocks uses VPA in `Off` mode and never evicts pods. |
| 2 | **C** | Goldilocks v4.15.x has no annotation that completely opts an individual workload out of management. The controller discovers all top-level controllers in a namespace and creates VPAs for them — there is no per-workload "skip me" signal. It does support per-workload VPA mode overrides (`vpa-update-mode` annotation on the workload) and per-workload container exclusions (`exclude-containers` label on the workload), but neither disables management entirely. The practical options are: (1) move the deployment to a separate unmanaged namespace, or (2) accept the VPA and ignore its recommendations. Option B (`vpa-update-mode=Off`) would set the VPA to recommendation-only mode, which is already the default — it does not exclude the deployment. |
| 3 | **B** | The Goldilocks controller is the authoritative owner of the VPAs it creates. On every reconcile (triggered by Kubernetes events — pod updates, namespace changes), it overwrites the VPA spec to match what it expects. A direct `kubectl patch` on the VPA will be silently undone within seconds. The durable solution is to annotate the **namespace** with `goldilocks.fairwinds.com/vpa-resource-policy` (a JSON-encoded PodResourcePolicy). Goldilocks reads this annotation each reconcile and writes the policy into every VPA it manages in that namespace, making it survive reconciliation. C is wrong — creating a separate VPA for the same workload creates a conflict (two VPAs targeting the same Deployment); Goldilocks will still manage its own VPA object. D is wrong — `--force` does not prevent a controller from updating an object it owns. |
| 4 | **C** | The `dashboard.excludeContainers` Helm value takes a comma-separated list of container names to hide from the UI. Setting it to `istio-proxy` (or `linkerd-proxy,istio-proxy` for mixed mesh environments) removes sidecar rows from all deployments across all namespaces. This is a dashboard-level filter only — the VPA recommendations are still computed and stored in the VPA objects; they just aren't displayed. To exclude a sidecar from VPA tracking on a specific workload, use the `goldilocks.fairwinds.com/exclude-containers` **label** (not annotation — use `kubectl label`, not `kubectl annotate`) on the Deployment instead. |
