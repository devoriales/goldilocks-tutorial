# Manifests

Supporting files for the Goldilocks tutorial, at the versions the lessons use:
metrics-server v0.9.1, VPA 1.8.1 (chart 0.18.0), Goldilocks v4.16.5 (chart 11.3.2),
Kubernetes 1.37.

## Install order

```
00-metrics-server/  -> first: the Metrics API the VPA reads usage from
00-vpa/             -> second: VPA CRDs and the recommender (Helm values)
01-goldilocks/      -> third: Goldilocks (Helm values)
02-recommendations/ -> examples for Lesson 07 (before/after resources)
```

`scripts/install-stack.sh` runs the first three in order and checks the sha256 of
every download.

## 00-metrics-server

How metrics-server v0.9.1 is installed from its release `components.yaml`, and why it
needs `--kubelet-insecure-tls` on the lab's cluster. See
[`00-metrics-server/README.md`](00-metrics-server/README.md).

## 00-vpa

Helm values for the upstream VPA chart 0.18.0: short Deployment names, one replica of
each component, and the recommender's floor (15m CPU / 100Mi memory). See
[`00-vpa/README.md`](00-vpa/README.md).

## 01-goldilocks

Helm values used in Lesson 04. The Goldilocks chart is only published on
charts.fairwinds.com; this repo's release `charts-goldilocks-11.3.2` carries an
unmodified copy (Apache-2.0, sha256 equal to Fairwinds' own index):

```bash
curl -fsSLO https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/goldilocks-11.3.2.tgz
echo "15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427  goldilocks-11.3.2.tgz" | sha256sum -c -
helm install goldilocks ./goldilocks-11.3.2.tgz \
  --namespace goldilocks --create-namespace \
  --values manifests/01-goldilocks/values.yaml \
  --wait
```

## 02-recommendations

`frontend-patched.yaml` (Guaranteed: requests = limits = the VPA target) and
`api-patched.yaml` (Burstable: request = target, limit = 2 x target). The values are
examples from the lab; read your own VPA's target first (Lesson 07).
