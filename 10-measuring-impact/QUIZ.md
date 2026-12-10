# Quiz for Lesson 10: Measuring Impact

## Question 1

**You check `kubectl top pods -n production` and see a pod using 12m CPU. The VPA `target` for the same pod is 85m CPU. What is the most likely explanation?**

- A. The VPA recommendation is wrong: you should use `kubectl top` as the source of truth
- B. `kubectl top` shows usage right now, averaged over a short window; VPA `target` is a statistical estimate (P90 plus a 15% margin) over days of observation. The pod is in a quiet period right now but normally uses more CPU
- C. The VPA has corrupted data: reset it with `kubectl delete vpa`
- D. The pod's resource limit is throttling it to 12m

## Question 2

**You label a namespace for Goldilocks and check `upperBound` recommendations 15 minutes later. The `upperBound` for your API deployment, which uses about 60m CPU, is `cpu: 7`, which seems impossibly high. What is happening?**

- A. Goldilocks misconfigured the VPA: you need to reinstall
- B. `upperBound` is the 95th percentile of usage plus 15%, multiplied by `1 + 1/days of history`. After 15 minutes that multiplier is about 100; it falls to x2 after a day and x1.14 after a week. Do not use `upperBound` for limits until the VPA has about a week of history
- C. The API is actually using 7 CPU cores: check your container image
- D. `upperBound` always equals the node's total CPU capacity and should be ignored

## Question 3

**You want to export all Goldilocks recommendations across all namespaces as JSON for a cost report. Which command produces this output?**

- A. `kubectl get vpa --all-namespaces -o json`
- B. `goldilocks dashboard --format=json`
- C. `kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary`
- D. `helm get values goldilocks -n goldilocks --output json`

## Question 4

**A long-running worker Deployment processes a batch every night: it uses 4 CPU for 20 minutes, then stays near zero for the rest of the day. After two weeks, Goldilocks shows a CPU `target` of `40m` for it. Should you use 40m as its CPU request?**

- A. Yes: after two weeks the recommendation is converged, so it already covers the nightly batch
- B. Not on its own: the CPU `target` is the 90th percentile of all CPU samples plus 15%. The 20-minute batch is under 2% of each day's samples, so the target describes the quiet hours. Size the request or the limit for the batch yourself
- C. Yes: a lower request is always cheaper, and the container can always burst above its request during the batch
- D. No: Goldilocks does not create VPAs for workloads with spiky usage

## Question 5

**You write a PromQL query to calculate CPU savings by subtracting the VPA `target` from current pod requests. For one container the result is `-0.015` cores. What does this mean, and what should you do with this value when summing total savings?**

- A. A negative delta is a PromQL error: the metrics are mismatched and the query is broken
- B. The container's current CPU request is lower than the VPA recommendation: it is under-provisioned. Counting this as a negative saving would understate total savings; use `clamp_min(..., 0)` to treat under-provisioned containers as zero savings
- C. The VPA recommendation is wrong: discard the VPA object and start fresh
- D. Negative values mean the container has been CPU-throttled; apply the `abs()` function to get the real saving

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | `kubectl top` shows what the pod is doing right now, averaged over a short window (metrics-server scrapes every 15 seconds). VPA `target` is the 90th percentile of observed usage plus a 15% safety margin, over hours or days of history. During a quiet period, current usage can be far below the VPA target, and that is correct: VPA is sizing for typical load across many observations, not a single snapshot. A is wrong: `kubectl top` is a point-in-time metric, not a sizing tool. C is wrong: nothing points at corrupted data, and deleting a Goldilocks VPA only makes the controller create it again. D is wrong: a CPU limit caps usage at the limit, so a container limited to 12m could never have shown the VPA the usage behind an 85m target. |
| 2 | **B** | `upperBound` is padded for short history: the 95th percentile plus 15%, multiplied by `1 + 1/days of history`. With 15 minutes of history (about 0.01 days) the multiplier is about 100, so an API using 60m gets an upper bound of several cores. The padding shrinks as history grows: x3 after 12 hours, x2 after a day, x1.14 after a week. Wait about a week before relying on `upperBound` for container limits. A and C are wrong: the VPA is working as designed. D is wrong: `upperBound` is a statistical output, not the node capacity, and it can be larger than any node. |
| 3 | **C** | `goldilocks summary` is the documented CLI command that reads every VPA Goldilocks created, across all namespaces, and produces a JSON summary with each container's recommendation next to its current requests and limits: the same data the dashboard shows. Running it via `kubectl exec` against the controller pod uses the binary already present in the container without requiring a separate install. A (`kubectl get vpa -o json`) gives the raw VPA objects, every VPA in the cluster, without the workloads' current values: not the Goldilocks-summarized view. B is wrong: the dashboard has no `--format=json` flag (its JSON is served at `/api/<namespace>`). D is wrong: Helm values are configuration, not recommendations. |
| 4 | **B** | The CPU `target` is a percentile of all the CPU samples the recommender holds. A batch that runs 20 minutes a day is about 1.4% of the samples, so the 90th percentile lands in the quiet hours and the target ends up close to idle use. With a 40m request, the batch gets only a small share of CPU whenever the node is busy, and the scheduler packs the node as if the worker needed almost nothing. Size the request (or at least the limit) for the batch from what you know about it. A is wrong: more history does not change what the 90th percentile describes. C is wrong: bursting above the request uses spare CPU only; on a busy node the worker gets a share in proportion to its small request, and a CPU limit near 40m would throttle it. D is wrong: Goldilocks creates a VPA for every workload in a managed namespace, whatever its usage looks like. |
| 5 | **B** | A negative delta (current request minus VPA target < 0) means the VPA is recommending *more* than what the container currently requests: the container is under-provisioned. Under-provisioning is a risk to fix, not a saving to count. Including negative deltas in a sum would cause under-provisioned containers to offset the savings from over-provisioned ones, producing an understated (or negative) total. `clamp_min(..., 0)` replaces negative values with zero, so under-provisioned containers contribute nothing to the savings sum while over-provisioned ones contribute their full delta. A is wrong: a negative value is valid PromQL arithmetic. C is wrong: the VPA is working correctly. D is wrong: throttling comes from a CPU limit and has nothing to do with this subtraction, and `abs()` would misrepresent the under-provisioned delta as additional savings. |
