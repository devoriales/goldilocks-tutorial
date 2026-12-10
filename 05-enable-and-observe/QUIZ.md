# Quiz: Lesson 05, Enable and Observe

## Question 1

**What label do you add to a namespace to activate Goldilocks?**

- A. `app.kubernetes.io/managed-by=goldilocks`
- B. `goldilocks.fairwinds.com/enabled=true`
- C. `vpa.kubernetes.io/enabled=true`
- D. `fairwinds.com/goldilocks=enabled`

## Question 2

**You label the `payments` namespace and wait 5 minutes, but `kubectl get vpa -n payments` returns "No resources found." The VPA CRDs are installed and the Goldilocks controller pod is Running. What is the most likely cause?**

- A. `payments` runs only StatefulSets, and Goldilocks creates VPAs only for Deployments
- B. No Pods are running in `payments`, for example because every workload is scaled to 0: Goldilocks finds workloads from their running Pods
- C. Goldilocks requires 10 minutes after labeling before creating VPAs
- D. The `payments` namespace needs a matching label on each Deployment

## Question 3

**After labeling a namespace, the VPA `PROVIDED` column is still empty a few seconds later. What should you do?**

- A. Delete and recreate the VPA objects: they failed to initialize
- B. Restart the VPA recommender pod
- C. Wait. The first recommendation needs a recommender run with metrics for the Pods, which usually takes under a minute and can take up to about 90 s (the recommender runs every minute, metrics-server scrapes every 15 seconds). `kubectl wait --for=condition=RecommendationProvided vpa --all -n <namespace>` waits for it
- D. Increase the metrics-server scrape interval

## Question 4

**The `db` namespace runs a StatefulSet named `postgres` with one running replica. You label the namespace with `goldilocks.fairwinds.com/enabled=true`. What does Goldilocks create?**

- A. Nothing: Goldilocks creates VPAs only for Deployments, so you must write a VPA for `postgres` by hand
- B. A VPA named `goldilocks-postgres` that targets the StatefulSet, in `Off` mode by default
- C. One VPA per Pod, named `goldilocks-postgres-0` and so on
- D. A VPA in `Recreate` mode, because StatefulSets cannot use `Off` mode

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | The exact label is `goldilocks.fairwinds.com/enabled=true`. The controller reads the value as a boolean: `true` turns the namespace on, `false` explicitly opts it out. Labels with any other key are ignored. |
| 2 | **B** | Goldilocks lists the Pods running in a labeled namespace and creates a VPA for each Pod's top-level workload. With no running Pods there is nothing to find, so no VPA appears until a workload runs again. A is wrong: StatefulSets get VPAs too. C is wrong: VPAs appear within a second or two of the label. D is wrong: the label goes on the namespace only. |
| 3 | **C** | A VPA with no recommendation yet is normal right after labeling. The recommender needs usage samples from metrics-server and runs once a minute, so the first recommendation usually arrives within a minute of the label, and can take up to about 90 s. Recreating the VPAs (A) or restarting the recommender (B) only starts the wait again, and a longer scrape interval (D) makes it slower. |
| 4 | **B** | Goldilocks creates a VPA for every top-level workload of the Pods in a labeled namespace, StatefulSets included, named `goldilocks-<workload>` and in `Off` mode unless you ask for another mode. A is wrong, and a hand-made VPA next to Goldilocks's would give the Pods two VPAs, which has undefined behavior. C is wrong: the VPA targets the workload, not each Pod. D is wrong: `Off` works for any workload. |
