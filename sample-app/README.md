# metrics-app: Sample Application

`metrics-app` is a four-workload demo application with **intentionally wrong resource
settings**, so Goldilocks has something to recommend. Every image is pinned by tag and
digest, and every workload runs at a steady rate, so the VPA's recommendations settle
instead of jumping around.

## The workloads

| Deployment | Image | Replicas | Requests | Limits | QoS class | What is wrong |
|---|---|---|---|---|---|---|
| `frontend` | `nginx:1.30.9-alpine` | 2 | 500m / 512Mi | 500m / 512Mi | Guaranteed | **Over-provisioned**: serving a small page uses a few millicores and a few Mi |
| `api` | `ghcr.io/mccutchen/go-httpbin:2.26.0` | 2 | 10m / 32Mi | 200m / 128Mi | Burstable | **Under-requested**: steady traffic uses more CPU than 10m, and 32Mi is below the VPA's 100Mi floor |
| `worker` | `python:3.15.3-alpine` | 1 | 50m / 32Mi | 1000m / 128Mi | Burstable | **Mis-sized**: uses about 100m all the time, twice its request, with a limit ten times that |
| `load-generator` | `busybox:1.38.0` | 1 | 10m / 8Mi | 100m / 32Mi | Burstable | Sends one request to `frontend` and two to `api`, then waits 0.2 s, forever |

The api runs [go-httpbin](https://github.com/mccutchen/go-httpbin), a maintained Go port
of httpbin with the same endpoints (`/get`, `/bytes/<n>`, ...). It replaces the
`kennethreitz/httpbin` image, which was last built in 2018 and exists for amd64 only.
go-httpbin listens on port 8080; the `api` Service maps port 80 to it.

## Why these settings

### Over-provisioned frontend

Kubernetes schedules Pods by their **requests**. A frontend replica that requests 500m
CPU and 512Mi memory takes that much of the node's allocatable capacity whether nginx
uses it or not. Goldilocks will recommend the VPA's floor for it (15m CPU / 100Mi
memory in this tutorial, see `manifests/00-vpa/values.yaml`), because nginx uses less
than that.

### Under-requested api

A CPU **request** does not slow a container down; only a CPU **limit** does (the kernel
throttles a container that reaches it). The api's 200m limit is well above what it
uses, so it is not throttled. What the low requests do:

- the scheduler counts the api as needing almost nothing, so it can pack the node with
  more Pods than it can really serve;
- when the node is busy, CPU is shared in proportion to requests, so the api gets a
  small share;
- a memory request never causes an OOM kill (exceeding the memory **limit** does), but
  a Pod using far more memory than it requests is among the first the kubelet evicts
  when the node runs short of memory.

Goldilocks will recommend raising both requests.

### Mis-sized worker

The worker does 10 ms of work every 100 ms, about 100m of CPU, all the time. It requests
half of that, and its 1000m limit is ten times what it uses. It is never throttled; it
is simply counted as smaller than it is. Its recommendation sits above the floor, so it
shows what a recommendation for a busy container looks like.

## Deploying

```bash
# Everything at once, waiting for each rollout
bash scripts/deploy-sample-app.sh

# Or by hand, in order
kubectl apply -f sample-app/namespace.yaml
kubectl apply -f sample-app/frontend/
kubectl apply -f sample-app/api/
kubectl apply -f sample-app/worker/
kubectl apply -f sample-app/load-generator/

kubectl get pods -n metrics-app
```

## The Goldilocks label

The namespace is created **without** the `goldilocks.fairwinds.com/enabled=true` label.
Adding it is the exercise in Lesson 05. Goldilocks finds workloads from their running
Pods, so it creates a VPA for each of the four Deployments once the label is there; no
Service is needed for that (the worker has none).

## Expected Pods

```
NAME                              READY   STATUS    RESTARTS   AGE
api-<hash>                        1/1     Running   0          40s
api-<hash>                        1/1     Running   0          40s
frontend-<hash>                   1/1     Running   0          40s
frontend-<hash>                   1/1     Running   0          40s
load-generator-<hash>             1/1     Running   0          40s
worker-<hash>                     1/1     Running   0          40s
```
