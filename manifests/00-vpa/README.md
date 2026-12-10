# Installing the VPA (Vertical Pod Autoscaler)

Install the VPA **before** Goldilocks. Goldilocks creates VPA objects; without the VPA
CRDs those creates fail, and without the recommender no VPA ever gets a
recommendation.

This tutorial uses **VPA 1.8.1** from the Kubernetes project's own Helm chart,
`vertical-pod-autoscaler` **0.18.0**, published as a GitHub release asset. VPA 1.8
supports Kubernetes 1.36 to 1.38.

```bash
curl -fsSLO https://github.com/kubernetes/autoscaler/releases/download/vertical-pod-autoscaler-chart-0.18.0/vertical-pod-autoscaler-0.18.0.tgz
echo "5857105146c7efa294edef0f41d1ad1f787b02360deb7487b23a064a84d15637  vertical-pod-autoscaler-0.18.0.tgz" | sha256sum -c -

helm install vpa ./vertical-pod-autoscaler-0.18.0.tgz \
  --namespace vpa --create-namespace \
  --values manifests/00-vpa/values.yaml \
  --wait
```

What [`values.yaml`](values.yaml) sets:

| Value | Why |
|---|---|
| `fullnameOverride: vpa` | Deployments are named `vpa-recommender`, `vpa-updater` and `vpa-admission-controller` |
| `replicas: 1` for each component | The chart runs 2 of each by default; one is enough on a one-node cluster |
| `recommender.extraArgs`: `--pod-recommendation-min-cpu-millicores=15`, `--pod-recommendation-min-memory-mb=100` | The recommender never recommends less than this per Pod (split between the Pod's containers). The upstream default is 25m / 250Mi. This tutorial uses 15m / 100Mi, the values Fairwinds' own VPA chart sets, so an idle container's recommendation is exactly **15m / 100Mi**: that is the floor, not a measurement |

The chart generates the admission controller's webhook certificate itself; no
`openssl` step is needed.

## Components

| Deployment | Role |
|---|---|
| `vpa-recommender` | Reads usage from the Metrics API every minute and writes a recommendation (target, lowerBound, upperBound) into each VPA's status |
| `vpa-updater` | For VPAs in `Recreate`, `InPlaceOrRecreate` or `InPlace` mode, applies the recommendation to running Pods: `Recreate` evicts them so they are recreated, `InPlaceOrRecreate` resizes them in place when it can and evicts otherwise, `InPlace` (alpha, needs a feature gate) only resizes. Does nothing for `Off` and `Initial` |
| `vpa-admission-controller` | Sets a Pod's requests when it is created, for every mode except `Off` |

Goldilocks creates its VPAs in `Off` mode by default, so with Goldilocks alone only the
recommender does work. The other two run so the lessons can show the other modes.

## Verify

```bash
kubectl get pods -n vpa
kubectl get crd verticalpodautoscalers.autoscaling.k8s.io verticalpodautoscalercheckpoints.autoscaling.k8s.io
kubectl -n vpa get deploy vpa-recommender -o jsonpath='{.spec.template.spec.containers[0].args}'
```

`scripts/install-stack.sh` installs metrics-server, then the VPA, then Goldilocks, and
checks the sha256 of every download.
