# Quiz for Lesson 03: VPA Fundamentals

## Question 1

**You want VPA recommendations without the VPA changing any pod's resources, neither running pods nor new ones. Which update mode should you use?**

- A. `Auto`: a separate mode that applies recommendations without restarts
- B. `Initial`: sets resources only when a pod is created
- C. `Off`: calculates recommendations but never applies them
- D. `InPlaceOrRecreate`: resizes running pods and never evicts them

## Question 2

**A few minutes after you create a VPA, its CPU `target` is `35m` and its `upperBound` is `13588m`. Which value is the better basis for the container's CPU request?**

- A. `upperBound`: it represents the worst-case usage
- B. `target`: it is the 90th percentile of usage plus a margin, while `upperBound` is multiplied by `1 + 1/days of history` and is huge while the history is short
- C. Neither: VPA recommendations are unreliable until the cluster is deleted and recreated
- D. `upperBound`: it is always the most accurate value

## Question 3

**Your VPA object targets a deployment named `api`, but the recommendation shows `Container Name: httpbin`. Why?**

- A. VPA made an error: it is targeting the wrong deployment
- B. VPA names containers by the deployment's selector labels, not the deployment name
- C. VPA tracks containers by `spec.containers[].name`, which is `httpbin` in the api deployment spec
- D. This happens when VPA is not properly configured with `targetRef`

## Question 4

**On the same Deployment you run an HPA that scales on CPU utilization and a VPA in `Recreate` mode. What happens?**

- A. They work together: HPA scales replicas, VPA scales resources per replica
- B. HPA takes priority; VPA recommendations are ignored
- C. They conflict: the VPA changes the CPU requests that the HPA's utilization percentage is calculated against, so each one moves the number the other reacts to
- D. Kubernetes automatically resolves the conflict using priority classes

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **C** | `Off` mode is advisory only: the recommender writes recommendations into the VPA object's status, and nothing changes any pod. Goldilocks creates its VPAs in `Off` mode by default for this reason. `Auto` (A) is not a separate mode: it is deprecated and means `Recreate`, which evicts pods. `Initial` (B) changes the requests of every new pod, for example on each rollout. `InPlaceOrRecreate` (D) changes running pods and evicts them when it cannot resize in place. |
| 2 | **B** | The `upperBound` is the 95th percentile plus a margin, multiplied by `1 + 1/days of history`: effectively unbounded with no history, ×2 after a day, ×1.14 after a week. In the first minutes it can be tens of cores (A and D). The `target` (90th percentile plus a 15% margin) is steadier much sooner. Recreating the cluster (C) only throws the history away. |
| 3 | **C** | VPA's `targetRef` points to the deployment, but recommendations are reported per container within that deployment. The container name comes from `spec.template.spec.containers[].name` in the deployment manifest. The api deployment runs go-httpbin in a container named `httpbin`, which is what VPA reports. Selector labels (B) and `targetRef` (D) only decide which pods the VPA covers. |
| 4 | **C** | The VPA documentation says not to use the VPA with an HPA on the same resource metric (CPU or memory). The HPA's CPU utilization is a percentage of the pods' CPU requests, and the VPA in `Recreate` mode changes those requests, so the two keep moving each other's input (A is wrong). Neither takes priority (B), and Kubernetes does not arbitrate between them (D). VPA on memory with HPA on CPU, or HPA on a custom metric, is fine. |
