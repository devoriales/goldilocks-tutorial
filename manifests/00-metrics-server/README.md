# Installing metrics-server

The VPA recommender reads CPU and memory usage from the Kubernetes Metrics API
(`metrics.k8s.io`). metrics-server provides that API. Install it first.

This tutorial uses **metrics-server v0.9.1** from its GitHub release:

```bash
curl -fsSLO https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
echo "3c7f57cdbee0f57fb0259a150e8f6d6cb4f29d72d1aa5dce8803151dd6d4c2a1  components.yaml" | sha256sum -c -
```

## Why `--kubelet-insecure-tls`

metrics-server scrapes each node's kubelet over HTTPS and, by default, checks the
kubelet's serving certificate against the cluster's certificate authority. On the
lab's cluster (and on many test clusters) that certificate is self-signed, so the
check fails and the Metrics API never becomes available. The flag skips that one
check. On a production cluster, give the kubelets serving certificates signed by the
cluster CA instead of using the flag.

Add the flag after `--metric-resolution=15s`, then apply:

```bash
awk '{ print } /^ *- --metric-resolution=15s$/ { sub(/-.*/, "- --kubelet-insecure-tls"); print }' \
  components.yaml > components-lab.yaml
kubectl apply -f components-lab.yaml
kubectl -n kube-system rollout status deployment/metrics-server
```

## Verify

```bash
# The API service is registered and Available (about 20 seconds after the rollout)
kubectl get apiservice v1beta1.metrics.k8s.io

# Usage per node and per Pod
kubectl top nodes
kubectl top pods -A
```

`scripts/install-stack.sh` does all of this, and then installs the VPA and Goldilocks.
