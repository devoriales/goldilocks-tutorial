# Right-Sizing Kubernetes: A Practical Goldilocks Tutorial

> A hands-on, 10-lesson tutorial for Kubernetes administrators who want data-driven resource recommendations instead of guesswork.

---

## Overview

Kubernetes resource requests and limits are deceptively difficult to tune. Set them too high and you waste money on unused capacity. Set them too low and you get OOMKills, CPU throttling, and unstable workloads. Most teams resort to guessing.

**Goldilocks** is an open-source tool by [Fairwinds](https://www.fairwinds.com/) that uses the Vertical Pod Autoscaler (VPA) to analyze your running workloads and recommend resource values that are just right.

This tutorial series walks you through a complete Goldilocks setup on a Kubernetes cluster, from understanding the problem to applying recommendations and configuring advanced options. The hands-on parts run in browser labs on devoriales.com, so nothing needs to be installed on your computer.

### Who Is This For?

- Kubernetes administrators managing cluster costs and stability
- DevOps engineers tired of guessing resource values
- Platform engineers who want to implement a systematic resource optimization workflow

### Prerequisites

- Basic familiarity with Kubernetes: Deployments, Services, `kubectl`
- No prior knowledge of VPA or Goldilocks required
- For the labs, a browser. To follow along on your own cluster instead: Kubernetes 1.36 to 1.38, kubectl, Helm 4, curl and jq

---

## The Scenario

> *Your team runs the **metrics platform** on Kubernetes. The frontend reserves 500m CPU and 512Mi memory it never uses. The API requests 10m CPU and 32Mi memory, less than it uses, so the scheduler packs nodes as if it were nearly free and it loses out whenever the CPU is busy. And nobody knows what the worker needs. Leadership wants costs down and stability up. Enter Goldilocks.*

Throughout these lessons you will:

1. **Meet** the lab environment: a one-node Kubernetes v1.37 cluster, and the metrics-server and VPA that Goldilocks depends on
2. **Understand** why resource misconfiguration is expensive and dangerous
3. **Learn** VPA fundamentals before automating with Goldilocks
4. **Install** metrics-server, the VPA and Goldilocks with Helm 4, at pinned versions
5. **Enable** namespace monitoring and watch VPA objects appear automatically
6. **Read** the Goldilocks dashboard and understand Guaranteed vs Burstable recommendations
7. **Apply** recommendations and verify QoS class changes
8. **Configure** advanced options: container exclusions, VPA bounds, update modes, on-by-default mode
9. **Plan** for production: how long recommendations take to settle, CI/CD integration, and multi-namespace strategy
10. **Measure** impact: read VPA recommendation fields accurately, compare to live usage, and estimate cost savings

---

## Lesson Index

| Lesson | Title | Duration | Topics |
|--------|-------|----------|--------|
| 01 | [Your Lab Environment](01-local-k8s-setup/) | ~10 min | The lab cluster, metrics-server, VPA components, pinned versions |
| 02 | [The Resource Requests Problem](02-intro-resource-problem/) | ~10 min | OOMKills, CPU throttling, QoS classes, cost implications |
| 03 | [VPA Fundamentals](03-vpa-fundamentals/) | ~15 min | VPA modes, manual VPA objects, reading raw recommendations, the recommender's floor |
| 04 | [Installing Goldilocks](04-install-goldilocks/) | ~15 min | Helm install from pinned charts, architecture overview |
| 05 | [Enabling Namespaces and Observing VPAs](05-enable-and-observe/) | ~15 min | Namespace label, automatic VPA creation, controller logs |
| 06 | [The Goldilocks Dashboard](06-goldilocks-dashboard/) | ~20 min | Opening the dashboard, reading columns, Guaranteed vs Burstable |
| 07 | [Applying Recommendations](07-applying-recommendations/) | ~20 min | kubectl set resources, QoS verification, goldilocks summary |
| 08 | [Advanced Configuration](08-advanced-configuration/) | ~15 min | Container exclusions, VPA bounds, update modes, on-by-default |
| 09 | [Production Considerations](09-production-considerations/) | ~15 min | History and upper bounds, CI/CD, multi-namespace |
| 10 | [Measuring Impact](10-measuring-impact/) | ~15 min | VPA recommendation fields, comparing to live usage, cost estimation |

The online course on devoriales.com adds three graded browser labs: after Lesson 04 (install the stack), after Lesson 06 (enable a namespace and read the recommendations) and after Lesson 08 (apply recommendations and configure Goldilocks).

**Reference:** [Goldilocks Cheatsheet](goldilocks-cheatsheet/): all commands and configuration options in one place

---

## Getting Started

### The Lab Environment

| Item | Details |
|------|---------|
| Cluster | One node, named `lab` (context `lab`, node `lab-control-plane`), Kubernetes v1.37 |
| Tools | kubectl v1.37.2, Helm 4 (v4.3.2), curl, jq |
| Files | This repo's scripts, Helm values and sample app; the labs fetch them for you |
| Your own cluster | Kubernetes 1.36 to 1.38 (the versions VPA 1.8 supports); the same scripts work there |

### Estimated Time

The ten lessons take about 2.5 hours (10 to 20 minutes each), plus the three labs. Each lab starts its own cluster, so there is nothing to keep running between sessions. On your own cluster, install the stack once and keep it for the whole series.

### Quick Start

From the repo root, against the cluster in your current kubectl context:

```bash
# Check kubectl, Helm 4, curl, jq and the Kubernetes version
bash scripts/verify-prerequisites.sh

# metrics-server v0.9.1, VPA 1.8.1 and Goldilocks v4.16.5, each download checked by sha256
bash scripts/install-stack.sh
bash scripts/verify-goldilocks.sh

# The metrics-app sample application: frontend, api, worker, load-generator
bash scripts/deploy-sample-app.sh
```

`bash scripts/cleanup.sh` removes all of it again and leaves the cluster.

---

## Tech Stack

| Tool | Version | Purpose |
|------|---------|---------|
| Kubernetes | v1.37 in the lab (1.36 to 1.38 supported) | One-node cluster `lab` |
| Helm | 4 (v4.3.2 in the lab) | Package manager |
| metrics-server | v0.9.1 (`components.yaml` release asset, with `--kubelet-insecure-tls` added) | Node and pod metrics for the VPA |
| VPA (kubernetes/autoscaler) | 1.8.1, upstream chart `vertical-pod-autoscaler` 0.18.0 | Underlying recommendation engine |
| Goldilocks | v4.16.5 (`us-docker.pkg.dev/fairwinds-ops/oss/goldilocks`) | Resource recommendation dashboard |
| Goldilocks Helm chart | 11.3.2, installed from this repo's release `charts-goldilocks-11.3.2` | Installation via Helm |
| Sample app images | nginx 1.30.9-alpine, go-httpbin 2.26.0, python 3.15.3-alpine, busybox 1.38.0 (tag and digest) | metrics-app |

Fairwinds publishes the Goldilocks chart only on `charts.fairwinds.com`. The release `charts-goldilocks-11.3.2` of this repo carries a byte-identical copy (sha256 `15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427`, the digest in Fairwinds' own chart index), so the labs can install it.

---

## Legend

- 🎯 **Goldilocks-managed**: resource or object created/managed by Goldilocks
- ⚠️ **Common pitfall**: mistakes learners frequently make
- ✅ **Verified working**: tested command or configuration
- 💡 **Best practice**: recommended approach for production

---

## Additional Resources

- [Goldilocks Cheatsheet](goldilocks-cheatsheet/): quick reference card
- **Online interactive course**: [devoriales.com: Goldilocks Tutorial](https://devoriales.com/quiz/21/goldilocks-tutorial): lessons with quiz questions and browser labs on devoriales.com
- [Goldilocks Documentation](https://goldilocks.docs.fairwinds.com/)
- [Goldilocks GitHub](https://github.com/FairwindsOps/goldilocks)
- [Vertical Pod Autoscaler](https://github.com/kubernetes/autoscaler/tree/master/vertical-pod-autoscaler)
- [Kubernetes QoS Classes](https://kubernetes.io/docs/concepts/workloads/pods/pod-qos/)
- [Fairwinds Blog: Introducing Goldilocks](https://www.fairwinds.com/blog/introducing-goldilocks-a-tool-for-recommending-resource-requests)
