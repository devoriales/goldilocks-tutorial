# Lesson 02: The Resource Requests Problem

> **Duration**: ~10 minutes | **Level**: Beginner | [← Lesson 01](../01-local-k8s-setup/) | [Next →](../03-vpa-fundamentals/)

## Overview

Before we install any tools, we need to understand *why* Kubernetes resource configuration is so difficult to get right, and what happens when we get it wrong.

Meet the **metrics-app team**. They run three services on Kubernetes:

- **frontend**: an nginx web server that barely uses any CPU or memory
- **api**: an HTTP API (go-httpbin, a Go service) that handles data requests
- **worker**: a background job that does a steady stream of computation

Their cluster is slow, their bills are high, and their pods keep getting killed.

---

## Learning Objectives

By the end of this lesson you will:

- Understand what resource requests and limits control in Kubernetes
- Know the difference between an OOMKill and CPU throttling, and which setting causes each
- Understand the three QoS classes and what they change under memory pressure
- See why over-provisioning costs money and under-provisioning causes instability

---

## Prerequisites

- [Lesson 01: Your Lab Environment](../01-local-k8s-setup/)
- No cluster needed: this lesson is reading only.

> **Companion repo**: [github.com/devoriales/goldilocks-tutorial](https://github.com/devoriales/goldilocks-tutorial)
> The sample app this lesson describes is in `sample-app/`; each Deployment's comments explain its settings.

---

## What Are Resource Requests and Limits?

Every container in Kubernetes can declare two things:

**`requests`**: the amount of CPU and memory the scheduler uses to *place* the pod on a node. The scheduler adds up the requests of the pods already on each node and places the new pod only where the node's allocatable capacity still has room for its requests. Actual usage plays no part in that decision.

**`limits`**: the maximum CPU and memory the container is *allowed* to use. Exceeding these has different consequences for CPU and for memory.

```yaml
resources:
  requests:
    cpu: 100m      # Request 100 millicores (0.1 CPU core)
    memory: 128Mi  # Request 128 MiB of memory
  limits:
    cpu: 500m      # Allow up to 500 millicores
    memory: 256Mi  # Allow up to 256 MiB
```

> 💡 **CPU is measured in millicores**: `1000m` = 1 CPU core. `100m` = 10% of one core.

**Limits cause throttling and OOM kills; requests never do.** A request decides where a pod is placed and how much of a busy CPU it gets.

---

## Two Very Different Failure Modes

### OOMKill: The Memory Problem

Memory limits are **hard**. If a container's memory use reaches its memory limit, the kernel's Out Of Memory (OOM) killer may kill the process to free memory. Kubernetes then restarts the container. You'll see this as `OOMKilled` in `kubectl describe pod`.

```bash
# Detecting an OOMKill
kubectl describe pod <pod-name> | grep -A 5 "Last State"
# Last State: Terminated
#   Reason: OOMKilled
#   Exit Code: 137
```

The memory **request** plays no part in this. Picture the api with a memory limit of `32Mi` and a service that needs more than that under load: each time it crosses `32Mi` the kernel kills it, users see errors, and engineers get paged at 3am. In the sample app the api's limit is `128Mi` and it uses far less than that, so this does not happen. Its problem is CPU: it requests `10m` and uses several times that under the load generator's steady traffic, so the scheduler counts it as smaller than it is and may place more pods on the node than its CPU can serve.

> ⚠️ **Common mistake**: Setting memory limits too low "to save resources." The pod will run fine until load increases, then start OOMKilling. This is especially painful in production.

---

### CPU Throttling: The Silent Slowdown

CPU limits are a **hard cap enforced by throttling**: the container slows down but keeps running. When a container uses up its CPU limit within a scheduling period (100 ms by default), the kernel's CFS (Completely Fair Scheduler) bandwidth control pauses it until the next period.

Only the **limit** throttles. The metrics-app's `api` requests only `10m` CPU (1% of one core) and uses more than that under the load generator's traffic, but its limit is `200m`, so it is not throttled. The low request causes two other problems:

- The scheduler counts the api as needing `10m`, so it packs the node as if the api were nearly free.
- When the node's CPU is busy, the kernel shares CPU time in proportion to the requests. A `10m` request gets a very small share, so the api slows down exactly when the node is under pressure. No alerts fire; engineers don't notice until users complain.

```bash
# kubectl top shows a short average of CPU use per pod
kubectl top pod -n metrics-app
# Usage that sits close to the limit is a hint that the container is throttled
```

`kubectl top` averages over a short window, so a container can be throttled in bursts while its average stays below the limit. The kernel counts throttled periods in the container's cgroup file `cpu.stat` (`nr_throttled`); with Prometheus, the same counter is `container_cpu_cfs_throttled_periods_total`.

> ⚠️ **Common mistake**: Setting CPU limits too low and wondering why the app is slow even though "CPU usage is low in the dashboard." Throttling reduces usage metrics while degrading performance.

---

### Over-Provisioning: The Hidden Tax

The metrics-app's `frontend` (nginx) requests `500m` CPU and `512Mi` memory. nginx serving a static page uses a few millicores of CPU and a few MiB of memory.

The scheduler sees `500m` reserved on a node. That capacity is unavailable for other pods, even though it's never used. At scale, this forces you to add more nodes to handle the same workload.

The cost: if your cluster runs 50 nginx pods at 500m CPU each, that's 25 reserved CPU cores that sit idle.

---

## QoS Classes: Who Goes First Under Memory Pressure

Kubernetes gives every pod a **Quality of Service (QoS) class**, determined by its resource configuration. When a node runs short of memory, two different mechanisms pick victims:

- **The kubelet evicts pods** when the node crosses an eviction threshold. It ranks pods by whether their memory use exceeds their requests, then by pod Priority, then by how far use exceeds requests. It does not rank by QoS class directly, but a BestEffort pod has no request, so any memory it uses is above it.
- **The kernel OOM killer** acts when memory runs out before the kubelet can react. It picks a process by its `oom_score`, which the kubelet biases by QoS class through `oom_score_adj`.

So the QoS class is a good estimate of the order, not a guarantee:

| QoS Class | When Assigned | Under Memory Pressure | Best For |
|-----------|--------------|-------------------|----------|
| `BestEffort` | No requests or limits in any container | Usually evicted first; the OOM killer's first choice (`oom_score_adj` 1000) | Batch jobs, testing |
| `Burstable` | At least one request or limit, but not Guaranteed | In between; the lower the memory request, the higher its `oom_score_adj` (2 to 999) | Variable workloads |
| `Guaranteed` | Every container has CPU and memory requests, each equal to its limit | Usually evicted last; the OOM killer's last choice (`oom_score_adj` -997) | Production services |

```bash
# Check QoS class of a running pod
kubectl get pod <pod-name> -o jsonpath='{.status.qosClass}'
```

The metrics-app's `frontend` has Guaranteed QoS (requests equal limits for CPU and memory), so it is the last candidate when the node runs short of memory. That protection has a limit: a Guaranteed container that exceeds its own `512Mi` memory limit is still OOM-killed. And the settings are wrong: the guarantee is for 500m CPU that nginx never uses.

---

## The Right-Sizing Problem

You know the three failure modes. But how do you know the *right* values?

**The guessing approach** (what most teams do):
- Copy values from the internet or a colleague
- Set something "large enough" to be safe
- Never revisit it

**The data approach** (what Goldilocks enables):
- Run your workload
- Observe actual CPU and memory usage over time
- Set requests based on measured baselines

This is what the **Vertical Pod Autoscaler (VPA)** does, and Goldilocks puts a dashboard on top of it so you can see the recommendations without reading raw YAML.

---

## Verification

No cluster required for this lesson. Confirm your understanding by answering the quiz.

---

## What's Next

In [Lesson 03](../03-vpa-fundamentals/), you'll learn how the VPA works by creating a VPA object by hand for the metrics-app's api and reading its raw recommendation, before Goldilocks automates the process.
