# Quiz for Lesson 01: Your Lab Environment

## Question 1

**Why does the metrics-server install in this tutorial add `--kubelet-insecure-tls`?**

- A. To allow metrics-server to scrape metrics from all namespaces
- B. The kubelet's serving certificate on this cluster is self-signed, not signed by the cluster CA, so metrics-server cannot verify it
- C. To enable Prometheus metrics export from metrics-server
- D. The flag is required in every Kubernetes cluster

## Question 2

**VPA installs three components: recommender, updater and admission controller. Which one generates the resource recommendations that Goldilocks displays?**

- A. The updater: it applies recommendations to running Pods
- B. The admission controller: it intercepts Pod creation requests
- C. The recommender: it reads usage from the Metrics API, keeps a history and calculates the recommended values
- D. All three generate recommendations independently

## Question 3

**Which VPA component sets a Pod's requests from the recommendation when the Pod is created, in every update mode except `Off`?**

- A. The recommender
- B. The updater
- C. The admission controller
- D. metrics-server

## Question 4

**Right after installing metrics-server, `kubectl top nodes` returns `error: Metrics API not available`. What should you do first?**

- A. Reinstall metrics-server: the installation failed
- B. Wait 30 seconds and try again: the Metrics API is available only once the metrics-server Pod is ready
- C. Check whether the VPA is running: the error comes from the VPA, not metrics-server
- D. Remove `--kubelet-insecure-tls` and reinstall

## Question 5

**Why does this tutorial install Goldilocks from `goldilocks-11.3.2.tgz` on the tutorial repo's GitHub release instead of adding the `charts.fairwinds.com` Helm repository?**

- A. The copy is a modified chart with lab-specific defaults
- B. Fairwinds publishes the chart only on `charts.fairwinds.com`, which the labs cannot reach; the copy is byte-identical, checked by its sha256
- C. Helm 4 can no longer install charts from a chart repository
- D. Fairwinds stopped publishing the Goldilocks chart

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | metrics-server verifies each kubelet's serving certificate against the cluster CA by default. On the lab cluster the kubelet's serving certificate is self-signed, so the check fails and the Metrics API never becomes available. The flag skips that check. It has nothing to do with namespaces (A) or Prometheus (C), and it is not needed on a cluster whose kubelets have serving certificates signed by the cluster CA (D); the metrics-server README calls it "for testing purposes only". |
| 2 | **C** | The recommender reads CPU and memory usage from the Metrics API (served by metrics-server), keeps a history per container and writes `lowerBound`, `target` and `upperBound` into each VPA object's status. Goldilocks reads those values for its dashboard. The updater (A) and the admission controller (B) only apply recommendations, and only when a VPA's mode asks for it. |
| 3 | **C** | The admission controller is a mutating webhook: when a Pod is created it sets the Pod's requests (and limits, in proportion) from the recommendation, in `Initial`, `Recreate`, `InPlaceOrRecreate` and `InPlace` mode. The recommender (A) only calculates; the updater (B) acts on running Pods, by resizing or evicting them; metrics-server (D) only serves usage figures. |
| 4 | **B** | metrics-server registers the API `v1beta1.metrics.k8s.io`, which becomes available once its Pod is ready and has collected its first samples. Waiting briefly and retrying is the right first step; `kubectl get apiservice v1beta1.metrics.k8s.io` shows when it is `True`. Reinstalling (A) changes nothing, the VPA does not serve this API (C), and removing the TLS flag (D) would keep the API from ever becoming available on this cluster. |
| 5 | **B** | The Goldilocks chart is published only on `charts.fairwinds.com`, which the labs cannot reach. The repo's release carries a byte-identical copy of `goldilocks-11.3.2.tgz`, and its sha256 equals the digest in Fairwinds' own chart index. The chart is not modified (A), Helm 4 still installs from chart repositories (C), and Fairwinds still publishes the chart (D). |
