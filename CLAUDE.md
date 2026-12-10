# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Purpose

Educational tutorial repository teaching Kubernetes resource right-sizing with **Fairwinds Goldilocks** (v4.16.5). It is the companion repo of the devoriales.com course "Right-Sizing Kubernetes Resources with Goldilocks" (course 21), whose hands-on parts run in browser labs. Target audience: Kubernetes administrators who are beginners to resource optimization.

## Tutorial Series

This repo is a 10-lesson tutorial series: the lab environment, the resource problem, VPA fundamentals, installing Goldilocks, enabling namespaces, reading dashboard recommendations, applying them, advanced configuration, production considerations and measuring impact.
Sample app: `metrics-app`, four Deployments with intentionally wrong resource settings.
See `.taskmaster/docs/prd.txt` for the full lesson plan.
Use Task Master MCP tools to track implementation progress.

## Architecture

- Each lesson lives in its own subdirectory (e.g., `02-intro-resource-problem/`). Lesson 01 ("Your Lab Environment") keeps the folder name `01-local-k8s-setup/` so existing links keep working
- Each subdirectory is a self-contained **Docsify** site: `index.html` (Docsify loader) + `README.md` (content) + `QUIZ.md` (quiz)
- No build step: Docsify renders Markdown client-side from CDN (`//cdn.jsdelivr.net/npm/docsify@4`)
- The `index.html` references `README.md` via `homepage: 'README.md'` in Docsify config
- Docsify theme color: `#f5a623` (golden, matching the Goldilocks brand)
- `scripts/` installs and checks the stack (`install-stack.sh`, `verify-prerequisites.sh`, `verify-goldilocks.sh`, `deploy-sample-app.sh`, `cleanup.sh`); `manifests/` holds the Helm values and the Lesson 07 examples; `sample-app/` the metrics-app manifests. Lessons point at these paths; commands run from the repo root

## Critical Technical Details

- **Lab cluster**: one node, named `lab` (context `lab`, node `lab-control-plane`), Kubernetes v1.37 (server v1.37.0, kubectl v1.37.2), Helm 4 (v4.3.2), curl and jq. Never name the tool that creates the cluster. Lessons give no install steps for tools; on their own cluster readers need Kubernetes 1.36 to 1.38 (what VPA 1.8 supports)
- **metrics-server**: v0.9.1 from the release asset `components.yaml` (sha256 `3c7f57cdbee0f57fb0259a150e8f6d6cb4f29d72d1aa5dce8803151dd6d4c2a1`), with `--kubelet-insecure-tls` added after `--metric-resolution=15s`, because the kubelet's serving certificate is self-signed (not signed by the cluster CA). Namespace `kube-system`
- **VPA**: 1.8.1 from the upstream chart `vertical-pod-autoscaler` 0.18.0 (GitHub release asset of kubernetes/autoscaler, sha256 `5857105146c7efa294edef0f41d1ad1f787b02360deb7487b23a064a84d15637`), release `vpa` in namespace `vpa`, values `manifests/00-vpa/values.yaml`: Deployments `vpa-recommender`, `vpa-updater`, `vpa-admission-controller`, one replica each. Install it BEFORE Goldilocks
- **Recommender floor**: `--pod-recommendation-min-cpu-millicores=15`, `--pod-recommendation-min-memory-mb=100` (upstream default 25m / 250Mi). An idle container's recommendation is this floor, not a measurement
- **Goldilocks**: v4.16.5, chart 11.3.2, image `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5`, release `goldilocks` in namespace `goldilocks`, values `manifests/01-goldilocks/values.yaml` (1 dashboard replica, `enable-cost: false`). The old `quay.io/fairwinds/goldilocks` path has no v4.15 or later tags
- **Chart mirror**: the Goldilocks chart is only published on `charts.fairwinds.com`, which the labs cannot reach. Install it from the byte-identical copy on this repo's release: `https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/goldilocks-11.3.2.tgz` (sha256 `15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427`, equal to Fairwinds' index digest). Upgrades use the same file, never an unpinned chart name or `helm repo add`
- **Dashboard**: Service `goldilocks-dashboard` port 80 to container port 8080. In the lab it opens through the lab's dashboard link; on your own cluster: `kubectl -n goldilocks port-forward svc/goldilocks-dashboard 8080:80`
- **Sample app namespace**: `metrics-app`
- **Namespace label to enable Goldilocks**: `goldilocks.fairwinds.com/enabled=true`
- **VPA naming convention**: Goldilocks creates a VPA named `goldilocks-<workload-name>` for every top-level workload of the pods in a labelled namespace (Deployment, StatefulSet, DaemonSet, CronJob...), in `Off` mode by default

## Docsify CDN Scripts: SRI Decision

All `index.html` files load Docsify and plugins from `cdn.jsdelivr.net` without Subresource Integrity (SRI) hashes. This is intentional:
- URLs use semver ranges (`@4`, `@2`): SRI hashes would break on any jsDelivr patch update
- The tutorial is served locally (`npx serve` / `python3 -m http.server`), not as a public website
- Matches the pattern of the Traefik reference tutorial in this repo family

If publishing to a public URL in the future, pin exact CDN versions and compute SRI hashes.

## Serving Locally

```bash
# The whole series from the repo root (index.html is the lesson index):
python3 -m http.server 3000
# or one lesson:
python3 -m http.server 3000 --directory 02-intro-resource-problem
# or: npx serve 02-intro-resource-problem
# Then open http://localhost:3000
```

## Content Conventions

- **Legend system**: 🎯 Goldilocks-managed resource | ⚠️ Common pitfall | ✅ Verified working | 💡 Best practice
- All YAML examples must be valid Kubernetes manifests with correct `apiVersion`, `kind`, and `metadata`
- Every shell command must be tested and working (no aspirational or untested commands)
- Every lesson README has a navigation line at the top: `> **Duration**: ~X minutes | **Level**: Beginner | [← Previous](../XX/) | [Next →](../XX/)`
- Code examples in lessons must include comments explaining the "Use Case" or "Why"

## Sample App: metrics-app

Four intentionally mis-sized Deployments to generate educational Goldilocks recommendations. Every image is pinned by tag and digest; deploy with `bash scripts/deploy-sample-app.sh`.

| Deployment | Image | Settings | QoS |
|---------|-------|---------|-----|
| `frontend` | nginx 1.30.9-alpine | 2 replicas; requests = limits = 500m / 512Mi; over-provisioned (nginx uses a few millicores and MiB) | Guaranteed |
| `api` | go-httpbin 2.26.0 (a maintained Go port of httpbin), container `httpbin`, port 8080 behind Service `api` port 80 | 2 replicas; requests 10m / 32Mi, limits 200m / 128Mi; requests below what it uses | Burstable |
| `worker` | python 3.15.3-alpine | 1 replica; steady ~100m CPU; requests 50m / 32Mi, limits 1000m / 128Mi | Burstable |
| `load-generator` | busybox 1.38.0 | 1 replica; steady requests to frontend and api every 0.2 s; requests 10m / 8Mi, limits 100m / 32Mi | Burstable |

The worker has no Service: Goldilocks finds workloads from their pods, so a Service makes no difference.

## Accuracy and Fact-Checking

**Accuracy is the top priority.** Readers are Kubernetes administrators who will run these commands in their clusters.

- Never use the old `quay.io/fairwinds/goldilocks` registry path; always use `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks`
- Throttling comes from CPU limits, never from requests; an OOM kill comes from the memory limit, never from the request. None of the sample app's containers is throttled at its limit
- Never quote fixed recommendation numbers as what the reader will see, except the floor (15m / 100Mi). The first recommendation arrives about a minute after the namespace is labelled
- Early recommendations need caveats: `upperBound` is multiplied by `1 + 1/days of history` (×3 at 12 h, ×2 at 24 h, ×1.14 after a week); memory keeps one peak per 24 h over 8 days. Never quote "8 days to converge" without the multipliers
- VPA update modes (1.8.1): `Off`, `Initial`, `Recreate` (default when unset), `InPlaceOrRecreate`, `InPlace` (alpha, needs a feature gate), `Auto` (deprecated, means `Recreate`). Do not teach `Auto` as current, and never suggest an evicting mode for production without explaining the pod disruption risk
- Verify all `kubectl` command output examples match what the learner will actually see
- When uncertain: check https://goldilocks.docs.fairwinds.com/ or https://github.com/FairwindsOps/goldilocks at tag v4.16.5

## When Adding or Editing Lessons

1. Each lesson folder: `NN-kebab-case/` with `index.html`, `README.md`, `QUIZ.md`
2. Copy `index.html` from an existing lesson, update: `<title>`, `<meta name="description">`, `window.$docsify.name`
3. README.md structure: Overview → Learning Objectives → Prerequisites → Content → Verification → What's Next
4. QUIZ.md structure: 4-5 practical questions, answers section with explanations
5. The "Back to All Lessons" button in `index.html` navigates to `../`: keep this relative path
