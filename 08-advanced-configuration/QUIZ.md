# Quiz for Lesson 08: Advanced Configuration

## Question 1

**You enable `on-by-default: true` on your cluster but forget to set `exclude-namespaces`. What happens?**

- A. Nothing: `on-by-default` only affects unlabeled namespaces, and system namespaces have no workloads
- B. Goldilocks creates VPA objects for all workload types in system namespaces like `kube-system`, adding noise to the dashboard and unnecessary load on the VPA recommender
- C. The controller crashes: `on-by-default` requires `exclude-namespaces` to be set
- D. VPA recommender starts evicting pods in system namespaces to apply recommendations

## Question 2

**You want to exclude the `load-generator` Deployment from Goldilocks recommendations while keeping all other Deployments in the same namespace active. How do you do this in Goldilocks v4.16.5?**

- A. Add annotation `goldilocks.fairwinds.com/enabled=false` to the Deployment
- B. Add annotation `goldilocks.fairwinds.com/vpa-update-mode=Off` to the Deployment
- C. This is not directly supported: you must either move the deployment to a separate namespace or accept the VPA and ignore its recommendations
- D. Set `controller.flags.ignore-deployments=load-generator` in Helm values

## Question 3

**You add a `resourcePolicy.containerPolicies[].minAllowed` directly to a VPA object created by Goldilocks. Seconds later the `minAllowed` is gone. What is the correct, durable way to set a minimum resource floor in Goldilocks?**

- A. VPA deleted it: `minAllowed` is not supported on VPAs in `Off` mode
- B. Set the `goldilocks.fairwinds.com/vpa-resource-policy` annotation on the **namespace**: Goldilocks reads this annotation every reconcile and applies the policy to every VPA it manages in that namespace
- C. Create a separate, manually-managed VPA for the same Deployment alongside the Goldilocks one
- D. Patch `minAllowed` using `kubectl apply --force` to prevent Goldilocks from overwriting it

## Question 4

**Your cluster runs an `envoy` sidecar in every pod. The Goldilocks dashboard shows two recommendation rows per deployment: one for your app container and one for `envoy`. How do you hide the sidecar recommendations from the dashboard for every workload?**

- A. Add `envoy` to `controller.flags.ignore-controller-kind`
- B. Label each pod with `goldilocks.fairwinds.com/exclude-containers=envoy`
- C. Add `envoy` to `dashboard.excludeContainers` in Helm values (keeping the default `linkerd-proxy,istio-proxy`): this filters the container from the dashboard UI without affecting the underlying VPA objects
- D. This is not configurable: Goldilocks always shows all containers

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | With `on-by-default: true`, Goldilocks manages every namespace that is not excluded or labelled `enabled=false`, and creates VPAs for all top-level workload controllers of the Pods it finds there: Deployments, DaemonSets, StatefulSets, and others. System namespaces like `kube-system` contain CoreDNS (a Deployment), kube-proxy (a DaemonSet), and metrics-server, all of which get VPAs. This is mostly harmless because Goldilocks creates its VPAs in `Off` mode by default, but it adds noise and spends VPA Recommender capacity on components you'll never tune. Always pair `on-by-default` with `exclude-namespaces` listing at minimum `kube-system,goldilocks,vpa`. A is wrong: system namespaces do have workloads. C is wrong: the controller does not crash. D is wrong: the VPAs are in `Off` mode, so the VPA updater evicts nothing. |
| 2 | **C** | Goldilocks v4.16.5 has no key that opts an individual workload out of management. The controller creates a VPA for every top-level controller of the Pods in a managed namespace; there is no per-workload "skip me" signal. A is wrong: `enabled` is read only as a **namespace label**, so on a Deployment it does nothing. B is wrong: `vpa-update-mode=Off` sets the VPA to recommendation-only mode, which is already the default; the VPA and its recommendation stay. D is wrong: there is no such flag (`ignore-controller-kind` skips a whole kind, such as every Deployment). Goldilocks does support per-workload VPA mode overrides (`vpa-update-mode`) and hiding containers from the dashboard (the `exclude-containers` **annotation** on the workload), but neither disables management. The practical options are: (1) move the deployment to a separate unmanaged namespace, or (2) accept the VPA and ignore its recommendations. |
| 3 | **B** | The Goldilocks controller owns the VPAs it creates. On every reconcile (triggered by pod and namespace events in the namespace), it rewrites the whole VPA spec from the namespace and the workload. A direct `kubectl patch` on the VPA is undone at the next event, usually within seconds; on a quiet namespace it can survive longer, which is why it can look like it worked. The durable solution is the `goldilocks.fairwinds.com/vpa-resource-policy` annotation (a JSON-encoded PodResourcePolicy) on the **namespace**, or on one workload to override the namespace's policy. Goldilocks reads it on each reconcile and writes the policy into every VPA it manages there. A is wrong: `minAllowed` works in every update mode; Goldilocks removed it, not the VPA. C is wrong: two VPAs targeting the same Deployment have undefined behavior, and Goldilocks still manages its own VPA object. D is wrong: `--force` does not prevent a controller from updating an object it owns. |
| 4 | **C** | The `dashboard.excludeContainers` Helm value takes a comma-separated list of container names to hide from the UI. Its default is already `linkerd-proxy,istio-proxy`; adding `envoy` removes the sidecar rows from all deployments across all namespaces. This is a dashboard-level filter only: the VPA recommendations are still computed and stored in the VPA objects; they just aren't displayed. A is wrong: `ignore-controller-kind` takes workload kinds such as `DaemonSet`, not container names. B is wrong: Goldilocks v4.16.5 reads `exclude-containers` only from the **workload's annotations**; a label, on a pod or anywhere else, is ignored. To hide a sidecar for one workload only, annotate it: `kubectl annotate deployment api -n metrics-app goldilocks.fairwinds.com/exclude-containers=envoy`. D is wrong: both the Helm value and the annotation exist. Neither stops the VPA computing the sidecar; for that, give the container `"mode": "Off"` in a `vpa-resource-policy`. |
