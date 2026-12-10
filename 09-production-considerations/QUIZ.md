# Quiz for Lesson 09: Production Considerations

## Question 1

**A VPA object was created 15 minutes ago for a worker that uses about 60m CPU. The dashboard shows a Burstable recommendation with a CPU limit of `6600m`. Should you apply this limit?**

- A. Yes: Goldilocks generates safe limits regardless of data age
- B. No: the `upperBound` used for Burstable limits is multiplied by `1 + 1/days of history`, about x100 after 15 minutes. Set the limit yourself from the `target` instead (this tutorial's rule: 2 x target)
- C. Yes: a high limit is conservative and therefore always safer
- D. No: Burstable QoS should never be used in production

## Question 2

**Your e-commerce platform has a Deployment that handles 10× normal traffic every Saturday. VPA has been running for 10 days, but the data window covered only one Saturday. The recommendation looks low. What should you do?**

- A. Trust the recommendation: 10 days is more than the 8-day window, so the recommendation has converged
- B. The recommendation may underestimate Saturday peak. Add a buffer above the VPA `target` based on your historical peak-to-average ratio, and monitor closely on the next Saturday after applying
- C. Disable Goldilocks for this deployment: seasonal workloads are not supported
- D. Switch the VPA to `Recreate` mode so it can adjust automatically during the Saturday spike

## Question 3

**You want to integrate Goldilocks into a GitOps pipeline so that out-of-date resource settings automatically open a PR. What is the correct data source for this automation?**

- A. The Goldilocks dashboard HTML: scrape the web UI for recommendation values
- B. The VPA object's `.status.recommendation.containerRecommendations` field via the Kubernetes API: this is the authoritative machine-readable source
- C. The Goldilocks controller logs: it emits recommendation events you can parse
- D. The metrics-server API: you can calculate optimal values directly from live usage

## Question 4

**A JVM application (`java -jar app.jar`) uses 2 Gi of memory at startup and drops to 512Mi at steady state. VPA has been running for 14 days and recommends `512Mi`. If you apply `requests: 512Mi, limits: 512Mi` (Guaranteed), what will happen?**

- A. The pod starts successfully: JVM's memory usage at startup doesn't count toward the limit
- B. The pod will likely be OOMKilled during startup: JVM memory usage peaks well above 512Mi during class loading and JIT compilation, exceeding the limit before steady state is reached
- C. The pod starts fine: Kubernetes allows 10% burst above the limit at startup
- D. The pod will be throttled during startup, then run normally: this is expected Guaranteed behavior

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | The `upperBound` is the 95th percentile of usage plus a 15% margin, multiplied by `1 + 1/days of history`. With 15 minutes of history (about 0.01 days) that multiplier is about 100, so a worker using 60m gets an upper bound of several cores. It shrinks as history grows: x3 after 12 hours, x2 after a day, x1.14 after a week. The `target` (P90 plus 15%) is usable much sooner, but treat it cautiously in the first 24 hours too. Until the history is mature, set limits yourself; this tutorial uses 2 x `target`. A is wrong: the value depends on how much history the VPA has. C is wrong: a limit of many cores on a small node caps nothing, so it gives no protection against a runaway container. D is wrong: Burstable is a normal choice in production. |
| 2 | **B** | VPA models usage based on what it observed. With one Saturday in the window, the distribution is skewed toward weekday usage, and the CPU histogram weighs older samples less (their weight halves every 24 hours), so last Saturday counts for little by Friday. The recommendation for requests may be accurate for normal traffic but insufficient for peak. Calculate a multiplier (e.g., if Saturday CPU is 10× average weekday, and VPA recommends 50m, your Saturday-safe value is ~500m). Add a buffer and monitor the next Saturday. This is a case where domain knowledge must supplement VPA data. A is wrong: the 8 days is the memory peak window, and covering it says nothing about whether the window held a representative peak. C is wrong: Goldilocks makes a recommendation for the workload; it just needs your judgment. D is wrong: `Recreate` applies the same low recommendation, evicting Pods to do it, and the recommender does not react within the spike. |
| 3 | **B** | The `.status.recommendation.containerRecommendations` field on each VPA object is the canonical machine-readable source. It contains `lowerBound`, `target`, `uncappedTarget`, and `upperBound` in structured JSON/YAML. Scripts can query this with `kubectl get vpa -o json` and process it with jq. Scraping the dashboard HTML is fragile (UI can change), and log parsing is unreliable. D is wrong: metrics-server holds only current usage, not the history a recommendation needs. |
| 4 | **B** | JVM startup is resource-intensive: class loading, JIT compilation, and heap initialization can temporarily use several times the steady-state memory. VPA records memory as one peak per day over an 8-day window, and older samples weigh less, so a startup peak from a Pod started 14 days ago barely counts. If the memory limit is set to `512Mi` (the steady-state value), the kernel OOM-kills the process when it goes over that limit during startup, before the app ever serves a request. For JVM workloads, always add a startup buffer: either set limits to the observed startup peak (e.g., 2Gi), or use `Burstable` QoS with a higher limit and lower request. A and C are wrong: the limit applies from the first byte, with no burst allowance. D is wrong: throttling is how a CPU limit is enforced; going over a memory limit ends in an OOM kill. |
