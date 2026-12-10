# Quiz — Lesson 10: Measuring Impact

## Question 1

**You check `kubectl top pods -n production` and see a pod using 12m CPU. The VPA `target` for the same pod is 85m CPU. What is the most likely explanation?**

- A. The VPA recommendation is wrong — you should use `kubectl top` as the source of truth
- B. `kubectl top` shows instantaneous usage at this moment; VPA `target` is a statistical estimate (~P90) over days of observation. The pod is in a quiet period right now but normally uses more CPU
- C. The VPA has corrupted data — reset it with `kubectl delete vpa`
- D. The pod's resource limit is throttling it to 12m

## Question 2

**You deploy Goldilocks on a Monday morning and check `upperBound` recommendations that afternoon. The `upperBound` for your API deployment is `cpu: 32`, which seems impossibly high. What is happening?**

- A. Goldilocks misconfigured the VPA — you need to reinstall
- B. `upperBound` stabilizes after ~8 days of data covering a full weekly cycle. With only a few hours of history, the high-percentile model hasn't converged and produces unreliable values. Do not use `upperBound` for limits until the VPA has a full week of history
- C. The API is actually using 32 CPU cores — check your container image
- D. `upperBound` always equals the node's total CPU capacity and should be ignored

## Question 3

**You want to export all Goldilocks recommendations across all namespaces as JSON for a cost report. Which command produces this output?**

- A. `kubectl get vpa --all-namespaces -o json`
- B. `goldilocks dashboard --format=json`
- C. `kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary`
- D. `helm get values goldilocks -n goldilocks --output json`

## Question 4

**Your cluster runs a CronJob that processes batch data every night, spiking to 4 CPU for 20 minutes then dropping to near zero. Goldilocks recommends `cpu: 3800m` for this workload. Should you apply this recommendation?**

- A. Yes — Goldilocks has been running for 2 weeks so the recommendation is converged and trustworthy
- B. No — VPA `target` is a ~P90 of observed usage. For a CronJob that spikes then idles, P90 may reflect the spike period, which would over-provision the workload during the other 23+ hours per day. Use `ignore-controller-kind=CronJob` or set limits manually based on observed peak duration
- C. Yes — a higher recommendation is always safer than a lower one
- D. No — Goldilocks does not support CronJobs and will produce invalid recommendations for them

## Question 5

**You write a PromQL query to calculate CPU savings by subtracting the VPA `target` from current pod requests. For one container the result is `-0.015` cores. What does this mean, and what should you do with this value when summing total savings?**

- A. A negative delta is a PromQL error — the metrics are mismatched and the query is broken
- B. The container's current CPU request is lower than the VPA recommendation — it is under-provisioned. Counting this as a negative saving would understate total savings; use `clamp_min(..., 0)` to treat under-provisioned containers as zero savings
- C. The VPA recommendation is wrong — discard the VPA object and start fresh
- D. Negative values mean the container has been CPU-throttled; apply the `abs()` function to get the real saving

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | `kubectl top` captures a single instant — whatever the pod happens to be doing at the moment you run the command. VPA `target` is approximately the 90th percentile of observed usage accumulated over hours or days of history. During a quiet period, current usage can be far below the VPA target, and that is correct: VPA is sizing for typical load across many observations, not a single snapshot. A is wrong — `kubectl top` is a point-in-time metric, not a sizing tool. D is wrong — CPU throttling affects actual execution time, not the metric value reported by `kubectl top`. |
| 2 | **B** | `upperBound` models the high end of the usage distribution, which requires enough data to sample worst-case behavior — typically a full weekly cycle (~8 days) to capture weekday vs. weekend patterns, daily load peaks, and unusual events. With only hours of data, the model extrapolates from a tiny sample and produces unrealistically large values. Always wait for at least 8 days before relying on `upperBound` for setting container limits. A and C are wrong — the VPA is working as designed. D is wrong — `upperBound` is a statistical model output, not the node capacity. |
| 3 | **C** | `goldilocks summary` is the officially documented CLI command that queries all VPA objects labeled for Goldilocks use across all namespaces and produces a JSON summary — the same data the dashboard aggregates. Running it via `kubectl exec` against the controller pod uses the binary already present in the container without requiring a separate install. A (`kubectl get vpa -o json`) gives raw VPA specs, not the Goldilocks-summarized view. B is wrong — the dashboard has no `--format=json` flag. D is wrong — Helm values are configuration, not recommendations. |
| 4 | **B** | VPA `target` is a percentile of observed usage over the history window. For a workload that spikes briefly and is otherwise idle, the 90th percentile likely falls somewhere in the spike range — because 10% of metric samples could easily be during the spike. This produces a recommendation that would massively over-provision the workload during the other 23+ hours per day when it's idle. The correct approach is to either exclude CronJobs from Goldilocks management with `--ignore-controller-kind=CronJob` or manually set resource requests and limits based on the known peak duration. D is partially wrong — Goldilocks does create VPAs for CronJobs, but the recommendations are unreliable for spike-and-idle patterns. |
| 5 | **B** | A negative delta (current request minus VPA target < 0) means the VPA is recommending *more* than what the container currently requests — the container is under-provisioned. Under-provisioning is a risk to fix, not a saving to count. Including negative deltas in a sum would cause under-provisioned containers to offset the savings from over-provisioned ones, producing an understated (or negative) total. `clamp_min(..., 0)` replaces negative values with zero, so under-provisioned containers contribute nothing to the savings sum while over-provisioned ones contribute their full delta. A is wrong — a negative value is valid PromQL arithmetic. C is wrong — the VPA is working correctly. D is wrong — `abs()` would misrepresent the under-provisioned delta as additional savings. |
