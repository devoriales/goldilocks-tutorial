#!/usr/bin/env bash
# Checks the installed stack: the metrics API, the VPA 1.8.1 (CRDs, three
# components, the recommender's floor) and Goldilocks v4.16.5 (controller,
# dashboard, the dashboard answering through the API server).
set -uo pipefail

FAILED=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILED=1; }

GL_NS=goldilocks
VPA_NS=vpa

echo "Goldilocks tutorial: stack check"
echo ""

echo "metrics-server"
available=$(kubectl get apiservice v1beta1.metrics.k8s.io \
  -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null)
[ "$available" = True ] && pass "metrics API v1beta1.metrics.k8s.io is Available" \
  || fail "metrics API not Available (kubectl -n kube-system logs deploy/metrics-server)"
ms_image=$(kubectl -n kube-system get deploy metrics-server -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
case "$ms_image" in
  *:v0.9.1*) pass "metrics-server image $ms_image" ;;
  *)         fail "metrics-server image is '$ms_image', expected v0.9.1" ;;
esac

echo "VPA"
for crd in verticalpodautoscalers verticalpodautoscalercheckpoints; do
  kubectl get crd "$crd.autoscaling.k8s.io" >/dev/null 2>&1 \
    && pass "CRD $crd.autoscaling.k8s.io" || fail "CRD $crd.autoscaling.k8s.io missing"
done
for d in vpa-recommender vpa-updater vpa-admission-controller; do
  ready=$(kubectl -n "$VPA_NS" get deploy "$d" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
  image=$(kubectl -n "$VPA_NS" get deploy "$d" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
  if [ "${ready:-0}" -ge 1 ] && [ "${image##*:}" = 1.8.1 ]; then
    pass "$d ready ($image)"
  else
    fail "$d not ready or not 1.8.1 (image '$image')"
  fi
done
args=$(kubectl -n "$VPA_NS" get deploy vpa-recommender -o jsonpath='{.spec.template.spec.containers[0].args}' 2>/dev/null)
case "$args" in
  *pod-recommendation-min-cpu-millicores=15*pod-recommendation-min-memory-mb=100*)
    pass "recommender floor 15m CPU / 100Mi memory" ;;
  *) fail "recommender floor flags not set (see manifests/00-vpa/values.yaml)" ;;
esac

echo "Goldilocks"
for d in goldilocks-controller goldilocks-dashboard; do
  ready=$(kubectl -n "$GL_NS" get deploy "$d" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
  image=$(kubectl -n "$GL_NS" get deploy "$d" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
  if [ "${ready:-0}" -ge 1 ] && [ "$image" = us-docker.pkg.dev/fairwinds-ops/oss/goldilocks:v4.16.5 ]; then
    pass "$d ready ($image)"
  else
    fail "$d not ready or not v4.16.5 (image '$image')"
  fi
done
health=$(kubectl get --raw "/api/v1/namespaces/$GL_NS/services/goldilocks-dashboard:80/proxy/health" 2>/dev/null)
[ "$health" = OK ] && pass "dashboard /health answers OK" || fail "dashboard /health did not answer OK"

echo ""
if [ "$FAILED" -ne 0 ]; then
  echo "Stack check FAILED."
  exit 1
fi
echo "Stack check passed."
