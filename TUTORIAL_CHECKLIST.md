# Tutorial Verification Checklist

Use this checklist to confirm each lesson completed successfully. Every checkbox corresponds to a command you can run to verify your state. Run the commands from the repo root.

---

## Prerequisites

Before the hands-on lessons (lesson 01 already runs the first checks):

- [ ] kubectl, Helm 4, curl and jq are available and the cluster answers: `bash scripts/verify-prerequisites.sh`
- [ ] The current context is the lab cluster: `kubectl config current-context` (shows `lab`; on your own cluster, your context)

---

## Lesson 01: Your Lab Environment

- [ ] Node ready: `kubectl get nodes` (`lab-control-plane`, STATUS = Ready, VERSION v1.37.0)
- [ ] Environment check passes: `bash scripts/verify-prerequisites.sh`

---

## Lesson 02: The Resource Requests Problem

No cluster required for this lesson.

- [ ] Read the lesson content
- [ ] Completed the quiz

---

## Lesson 03: VPA Fundamentals

- [ ] metrics-server and the VPA installed: `STOP_AFTER=vpa bash scripts/install-stack.sh` (or the whole stack with `bash scripts/install-stack.sh`)
- [ ] VPA CRDs installed: `kubectl get crd | grep autoscaling.k8s.io` (should show verticalpodautoscalers and verticalpodautoscalercheckpoints)
- [ ] VPA pods running: `kubectl get pods -n vpa` (should show recommender, updater, admission-controller)
- [ ] Metrics available: `kubectl top nodes` (should show CPU/memory usage, not an error)
- [ ] Sample app deployed: `kubectl get pods -n metrics-app` (all Running)
- [ ] Manual VPA created: `kubectl get vpa -n metrics-app` (shows `api-vpa-manual`)
- [ ] VPA recommendation appears: `kubectl describe vpa api-vpa-manual -n metrics-app | grep -A 5 "Recommendation"`

---

## Lesson 04: Installing Goldilocks

- [ ] Goldilocks namespace exists: `kubectl get ns goldilocks`
- [ ] Controller pod running: `kubectl get pods -n goldilocks | grep controller`
- [ ] Dashboard pod running: `kubectl get pods -n goldilocks | grep dashboard`
- [ ] Both pods Ready 1/1:
  ```bash
  kubectl get pods -n goldilocks
  # Expected:
  # goldilocks-controller-...   1/1   Running
  # goldilocks-dashboard-...    1/1   Running
  ```
- [ ] Stack check passes: `bash scripts/verify-goldilocks.sh`

---

## Lesson 05: Enabling Namespaces and Observing VPAs

- [ ] Namespace labeled: `kubectl get ns metrics-app --show-labels | grep goldilocks`
- [ ] VPAs created automatically:
  ```bash
  kubectl get vpa -n metrics-app
  # Expected: goldilocks-api, goldilocks-frontend, goldilocks-load-generator, goldilocks-worker
  ```
- [ ] VPA targets correct deployment: `kubectl describe vpa goldilocks-frontend -n metrics-app | grep "Name:"`

---

## Lesson 06: The Goldilocks Dashboard

- [ ] Dashboard answers: `kubectl get --raw /api/v1/namespaces/goldilocks/services/goldilocks-dashboard:80/proxy/health` (returns `OK`)
- [ ] Dashboard open: in the lab through the lab's dashboard link; on your own cluster with `kubectl -n goldilocks port-forward svc/goldilocks-dashboard 8080:80` and http://localhost:8080
- [ ] Dashboard shows the metrics-app namespace
- [ ] All 4 deployments visible (frontend, api, worker, load-generator)
- [ ] Recommendation columns populated (not blank)

---

## Lesson 07: Applying Recommendations

- [ ] Frontend resources updated: `kubectl describe deployment frontend -n metrics-app | grep -A 4 "Requests:"`
- [ ] Frontend rollout complete: `kubectl rollout status deployment/frontend -n metrics-app`
- [ ] Frontend QoS class is Guaranteed:
  ```bash
  kubectl get pod -n metrics-app -l app=frontend \
    -o jsonpath='{.items[0].status.qosClass}'
  # Expected: Guaranteed
  ```
- [ ] API QoS class is Burstable:
  ```bash
  kubectl get pod -n metrics-app -l app=api \
    -o jsonpath='{.items[0].status.qosClass}'
  # Expected: Burstable
  ```

---

## Lesson 08: Advanced Configuration

- [ ] VPA resource policy annotation applied: `kubectl describe ns metrics-app | grep goldilocks`
- [ ] Goldilocks VPA reflects ContainerPolicies: `kubectl describe vpa goldilocks-api -n metrics-app | grep -A 8 "Container Policies"`

---

## Lesson 09: Production Considerations

- [ ] Read the lesson content

---

## Lesson 10: Measuring Impact

- [ ] goldilocks summary produces valid JSON:
  ```bash
  kubectl exec -n goldilocks deploy/goldilocks-controller -- /goldilocks summary | jq . > /dev/null && echo "Valid JSON"
  ```

---

## Lesson 10: Measuring Impact

- [ ] Read the lesson content
- [ ] Completed the quiz

---

## Common Troubleshooting

### VPA objects not appearing after namespace label

```bash
# Check the label was applied
kubectl get ns metrics-app --show-labels

# Check Goldilocks controller logs
kubectl logs -n goldilocks -l app.kubernetes.io/component=controller --tail=30

# Force a reconcile by removing and re-adding the label
kubectl label ns metrics-app goldilocks.fairwinds.com/enabled-
kubectl label ns metrics-app goldilocks.fairwinds.com/enabled=true
```

### `kubectl top` returns "Metrics API not available"

```bash
# Verify metrics-server has --kubelet-insecure-tls
kubectl get deployment metrics-server -n kube-system -o yaml | grep kubelet-insecure-tls

# Check metrics API availability
kubectl get apiservice v1beta1.metrics.k8s.io -o yaml | grep "status" -A 5
```

### Goldilocks image pull fails

```bash
# Verify you are using the new registry path (not quay.io)
kubectl describe pod -n goldilocks -l app.kubernetes.io/name=goldilocks | grep "Image:"
# Must show: us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5
```

### VPA recommendations look unrealistic (e.g., 100T memory)

This is normal for early recommendations. The `upperBound` is multiplied by `1 + 1/days of history`: effectively unbounded at first, ×3 after 12 hours, ×2 after 24 hours and ×1.14 after a week. The `target` is steadier much sooner; the `lowerBound` rises during the first hour.

### Cluster cleanup and restart

```bash
# Remove the sample app, Goldilocks, the VPA and metrics-server (the cluster stays)
bash scripts/cleanup.sh

# Then install again
bash scripts/install-stack.sh
bash scripts/deploy-sample-app.sh
```

In the devoriales.com labs, ending the lab removes its cluster; the next lab starts a fresh one.

---

## FAQ

**Q: Do I need to complete lessons in order?**
A: Yes. Lessons 03-10 build on the stack and the sample app from the lessons before them. Each devoriales.com lab starts with what the lessons before it set up.

**Q: Can I use my own Kubernetes cluster instead of the labs?**
A: Yes, with Kubernetes 1.36 to 1.38 (the versions VPA 1.8 supports), kubectl, Helm 4, curl and jq. The same scripts install the stack: `bash scripts/install-stack.sh`. The dashboard opens with `kubectl -n goldilocks port-forward svc/goldilocks-dashboard 8080:80`.

**Q: Why does the dashboard show no recommendations at first?**
A: The recommender runs every minute and metrics-server collects usage every 15 seconds, so the first recommendation usually arrives within a minute of the namespace label, and can take up to about 90 s. Wait for it with `kubectl wait --for=condition=RecommendationProvided vpa --all -n metrics-app --timeout=180s`.

**Q: What is the difference between Guaranteed and Burstable recommendations?**
A: See Lesson 06. Short answer: Guaranteed sets requests == limits (stable, predictable, reserves more), Burstable sets requests < limits (reserves less, lets the container use more up to its limit, which is where CPU throttling starts).
