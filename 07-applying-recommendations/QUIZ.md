# Quiz: Lesson 07, Applying Recommendations

## Question 1

**You apply Goldilocks's Guaranteed recommendation to your nginx Deployment, reducing memory from `512Mi` to `100Mi`. Within 5 minutes all pods restart with `OOMKilled`. What happened, and what should you do?**

- A. Goldilocks made an error: it always recommends too little memory
- B. The recommendation reflects the usage the VPA has seen so far, which may not include peak load. Roll back with `kubectl rollout undo`, then reduce memory in steps or wait for more history (the recommender keeps one memory peak per day for 8 days)
- C. OOMKilled means the memory request is too low: increase only the request, not the limit
- D. nginx requires at least 256Mi: the recommendation is incorrect for this image

## Question 2

**You apply Burstable QoS with `requests: 19m CPU` and `limits: 9658m CPU`, copied directly from the dashboard's Burstable section after 3 hours of data. What is the risk?**

- A. No risk: the limit is just a ceiling and won't affect normal operation
- B. The limit is so high it provides no meaningful protection against runaway processes; a bug or spike could use more than 9 CPUs and starve other pods on the same node
- C. Kubernetes will reject limits above 8 cores per container
- D. The pod will be evicted immediately because the limit exceeds node capacity

## Question 3

**The Goldilocks VPA for your Deployment is in `Off` mode, the default. What happens to the Deployment's resources if the VPA recommendation changes after you've already patched it?**

- A. Goldilocks automatically updates your Deployment with the new recommendation
- B. Nothing: in `Off` mode the VPA only recommends; you must read the new values and apply them yourself
- C. The pod is evicted and restarted with the new VPA recommendation
- D. A Kubernetes Event is created warning you that your values are out of date

## Question 4

**You want to apply recommendations to a StatefulSet in a labeled namespace. You open the Goldilocks dashboard, but the StatefulSet doesn't appear. What do you do?**

- A. Add the `goldilocks.fairwinds.com/enabled` label to the StatefulSet itself
- B. Create a VPA object manually with `updateMode: "Off"` targeting the StatefulSet, then read `kubectl describe vpa` for recommendations
- C. Goldilocks creates VPAs for StatefulSets too: check that the namespace carries the label and that the StatefulSet has running Pods
- D. Switch the StatefulSet's VPA to `Auto` mode, since `Off` mode doesn't support StatefulSets

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | VPA recommendations come from observed usage. If the nginx Deployment saw little traffic during that window, `100Mi` may fit that load and not the peak. Roll back (`kubectl rollout undo`), then reduce more slowly, for example 512Mi, 300Mi, 150Mi, 100Mi with monitoring between steps, or wait for more history. C is wrong: an OOM kill happens when a container exceeds its memory **limit**; the request never kills anything. A and D are wrong: the recommendation follows what was measured, and the fix is more measurement, not a fixed minimum. |
| 2 | **B** | A CPU limit of `9658m` (nearly 10 cores) is effectively no limit on most nodes. The limit exists to stop one container starving others, and an `upperBound` padded for short history (about x9 after 3 hours: `1 + 1/days of history`) defeats that. This tutorial's rule sets the limit to 2 x `target` instead. C is wrong: Kubernetes has no such cap. D is wrong: a limit above node capacity is accepted; only requests must fit on a node. |
| 3 | **B** | In `Off` mode, Goldilocks's default, the VPA observes and recommends and never applies. Goldilocks keeps the VPA up to date, but your Deployment keeps the values you set until you apply new ones. A namespace or workload can ask Goldilocks for another update mode (Lesson 08), and then the VPA updater does change Pods. |
| 4 | **C** | The Goldilocks controller creates a VPA for every top-level workload whose Pods run in a labeled namespace, StatefulSets included. If one is missing, the namespace is not labeled or the StatefulSet has no running Pods (for example it is scaled to 0). A is wrong: the label goes on the namespace; there is no per-workload enable label. B is wrong: once Goldilocks makes its own VPA, the Pods would match two VPAs, which has undefined behavior. D is wrong: `Off` works for any workload, and `Auto` is a deprecated alias of `Recreate`. |
