# Scripts

Helper scripts for the Goldilocks tutorial. Run them with **bash** from the repo root.
They work in the course's lab (a one-node Kubernetes 1.37 cluster named `lab` with
kubectl, Helm 4, curl and jq) and on any cluster running Kubernetes 1.36 to 1.38.

```bash
bash scripts/<script-name>.sh
```

## `verify-prerequisites.sh`

Checks kubectl and Helm 4, curl and jq, that the cluster answers, that every node is
Ready, and that the Kubernetes version is one the VPA 1.8 supports (1.36 to 1.38).

## `install-stack.sh`

Installs, in order, everything at the pinned versions:

1. metrics-server v0.9.1 from its release `components.yaml`, with
   `--kubelet-insecure-tls` added (the kubelet's serving certificate is self-signed);
   waits until the Metrics API is Available.
2. The VPA 1.8.1 from the upstream chart 0.18.0, release `vpa` in namespace `vpa`, with
   `manifests/00-vpa/values.yaml` (one replica each, recommender floor 15m / 100Mi).
3. Goldilocks v4.16.5 from chart 11.3.2 (this repo's release asset), release
   `goldilocks` in namespace `goldilocks`, with `manifests/01-goldilocks/values.yaml`.

Every download is checked against its sha256 before it is used. The script uses
`helm upgrade --install`, so running it again is safe.

| Variable | Effect |
|---|---|
| `STOP_AFTER=metrics-server` or `vpa` | Stop after that component (Lesson 04 installs Goldilocks by hand) |
| `DOWNLOAD_DIR=<dir>` | Keep the downloads there (default: a temporary folder, removed afterwards) |
| `DASHBOARD_NODEPORT=30080` | Make the dashboard Service a NodePort on that port (the lab's dashboard link uses 30080). Leave it unset on a shared cluster: the dashboard has no login |

## `verify-goldilocks.sh`

Checks the installed stack: the Metrics API is Available and metrics-server is v0.9.1;
the VPA CRDs exist, the three VPA Deployments are ready on 1.8.1 and the recommender has
the floor flags; the Goldilocks controller and dashboard are ready on v4.16.5; the
dashboard answers `/health` through the API server's service proxy.

## `deploy-sample-app.sh`

Deploys `metrics-app` (frontend, api, worker, load-generator) and waits until every
Deployment has rolled out. The namespace is created **without** the Goldilocks label;
adding it is the exercise in Lesson 05.

## `cleanup.sh`

Removes the sample app, Goldilocks, the VPA (including its CRDs, and with them every VPA
object) and metrics-server. The cluster itself stays. Asks first; `--yes` skips the
question.
