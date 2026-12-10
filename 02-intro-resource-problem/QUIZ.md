# Quiz for Lesson 02: The Resource Requests Problem

## Question 1

**A container's memory use reaches its memory limit. What happens?**

- A. The container slows down until memory usage drops below the limit
- B. The container is OOMKilled and restarted by Kubernetes
- C. The pod is migrated to a node with more memory
- D. The container keeps running and the limit is raised automatically

## Question 2

**Your api pod has `requests.cpu: 10m` and `limits.cpu: 200m`, and it uses about 150m CPU under load. What does the low `10m` request cause?**

- A. The kernel throttles the container to 10m CPU
- B. The container is OOMKilled repeatedly
- C. The scheduler counts the pod as needing only 10m, so it can overpack the node, and when the node's CPU is busy the pod gets a small share of it
- D. The pod fails to schedule because no node has 150m CPU free

## Question 3

**A deployment has `requests.cpu: 500m, requests.memory: 512Mi` and `limits.cpu: 500m, limits.memory: 512Mi` in its only container. What QoS class is assigned?**

- A. BestEffort
- B. Burstable
- C. Guaranteed
- D. Critical

## Question 4

**A node runs short of memory and the kubelet starts evicting pods. None of the pods has a custom Priority. Which pod is most likely to be evicted first?**

- A. A Guaranteed pod using less memory than it requests
- B. A Burstable pod using less memory than it requests
- C. A BestEffort pod (no requests or limits)
- D. All pods are evicted at the same time

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | Memory limits are enforced by the kernel's OOM killer. When a container's memory use reaches its limit and the kernel cannot reclaim enough, it kills the process with SIGKILL (exit code 137 = 128 + 9). Kubernetes sees the container as failed and restarts it. Memory cannot be throttled the way CPU is (A); Kubernetes never moves a running pod (C) or raises a limit by itself (D). |
| 2 | **C** | A request never throttles a container (A): only the CPU limit does, and 150m is below the 200m limit. Requests never cause OOM kills either (B). The scheduler places pods by their requests, not by their usage, so a 10m request fits almost anywhere (D). The real cost of the low request is that the scheduler treats the pod as nearly free, and under CPU contention the kernel shares CPU time in proportion to requests, so this pod gets very little. |
| 3 | **C** | When every container has CPU and memory requests, each equal to its limit, Kubernetes assigns the Guaranteed QoS class. Such a pod is the last candidate when the node runs short of memory, though it is still OOM-killed if it exceeds its own limit. In this case the values are probably wrong anyway: 500m CPU and 512Mi memory for an idle nginx. There is no QoS class called Critical (D). |
| 4 | **C** | The kubelet ranks pods for eviction by whether their memory use exceeds their requests, then by Priority, then by how far use exceeds requests. It does not use the QoS class directly, but a BestEffort pod has no request, so any memory it uses exceeds it and it ranks first. The Guaranteed (A) and Burstable (B) pods here use less than they request, so they rank after it. Eviction goes pod by pod until the node is out of pressure, not all at once (D). |
