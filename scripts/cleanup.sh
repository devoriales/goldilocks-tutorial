#!/usr/bin/env bash
# Removes what the tutorial installed: the sample app, Goldilocks, the VPA and
# metrics-server. The cluster itself is left alone.
#   bash scripts/cleanup.sh        # asks first
#   bash scripts/cleanup.sh --yes  # does not ask
set -uo pipefail

if [ "${1:-}" != --yes ]; then
  read -rp "Remove metrics-app, Goldilocks, the VPA and metrics-server from context '$(kubectl config current-context)'? [y/N] " answer
  case "$answer" in [Yy]*) ;; *) echo "Cancelled."; exit 0 ;; esac
fi

kubectl delete namespace metrics-app --ignore-not-found
helm uninstall goldilocks --namespace goldilocks 2>/dev/null || true
kubectl delete namespace goldilocks --ignore-not-found
helm uninstall vpa --namespace vpa 2>/dev/null || true
kubectl delete namespace vpa --ignore-not-found
# The VPA chart keeps its CRDs on uninstall (crds.keep: true), so they are
# deleted here, which also deletes every VPA object left in the cluster.
kubectl delete crd verticalpodautoscalers.autoscaling.k8s.io \
  verticalpodautoscalercheckpoints.autoscaling.k8s.io --ignore-not-found
kubectl delete -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml --ignore-not-found
echo "Cleanup complete."
