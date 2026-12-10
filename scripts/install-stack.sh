#!/usr/bin/env bash
# Installs what Goldilocks needs, then Goldilocks, at the versions this tutorial
# pins: metrics-server v0.9.1, the VPA 1.8.1 (chart 0.18.0) and Goldilocks
# v4.16.5 (chart 11.3.2). Every file comes from a GitHub release and is checked
# against its sha256 before it is used.
#
#   bash scripts/install-stack.sh                # metrics-server, VPA, Goldilocks
#   STOP_AFTER=vpa bash scripts/install-stack.sh # metrics-server and VPA only
#
# Environment:
#   DOWNLOAD_DIR       where the files are kept (default: a temporary folder)
#   DASHBOARD_NODEPORT pin the dashboard Service to this NodePort (the lab's
#                      dashboard link uses 30080); unset keeps it ClusterIP
#   STOP_AFTER         metrics-server | vpa | goldilocks (default)
set -euo pipefail

MS_VERSION=v0.9.1
MS_URL=https://github.com/kubernetes-sigs/metrics-server/releases/download/$MS_VERSION/components.yaml
MS_SHA256=3c7f57cdbee0f57fb0259a150e8f6d6cb4f29d72d1aa5dce8803151dd6d4c2a1

VPA_CHART=vertical-pod-autoscaler-0.18.0.tgz
VPA_URL=https://github.com/kubernetes/autoscaler/releases/download/vertical-pod-autoscaler-chart-0.18.0/$VPA_CHART
VPA_SHA256=5857105146c7efa294edef0f41d1ad1f787b02360deb7487b23a064a84d15637

GL_CHART=goldilocks-11.3.2.tgz
GL_URL=https://github.com/devoriales/goldilocks-tutorial/releases/download/charts-goldilocks-11.3.2/$GL_CHART
GL_SHA256=15dc3e804f77266e2d7a77e4c0afff0a0816c3b407c70e1cd05a9244fe3ab427

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STOP_AFTER="${STOP_AFTER:-goldilocks}"

info() { echo "  -> $1"; }
ok()   { echo "  OK $1"; }
die()  { echo "  ERROR: $1" >&2; exit 1; }

for tool in kubectl helm curl; do
  command -v "$tool" >/dev/null || die "$tool is not installed."
done
if command -v sha256sum >/dev/null; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null; then
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
  die "neither sha256sum nor shasum is installed."
fi
kubectl cluster-info >/dev/null 2>&1 || die "kubectl cannot reach a cluster."

if [ -n "${DOWNLOAD_DIR:-}" ]; then
  mkdir -p "$DOWNLOAD_DIR"
  dir="$DOWNLOAD_DIR"
else
  dir="$(mktemp -d)"
  trap 'rm -rf "$dir"' EXIT
fi

# fetch <url> <file> <sha256>: download unless a file with the right sha256 is
# already there, then check it.
fetch() {
  local url=$1 file=$dir/$2 want=$3
  if [ ! -f "$file" ] || [ "$(sha256 "$file")" != "$want" ]; then
    info "Downloading $2"
    curl -fsSL -o "$file" "$url"
  fi
  [ "$(sha256 "$file")" = "$want" ] || die "$2 does not match its sha256; not using it."
  ok "$2 sha256 checked"
}

echo "== metrics-server $MS_VERSION"
fetch "$MS_URL" components.yaml "$MS_SHA256"
# The kubelet's serving certificate is self-signed (not signed by the cluster
# CA), so metrics-server must skip that TLS check. The flag goes right after
# --metric-resolution=15s; awk keeps it portable between GNU and BSD systems.
awk '{ print } /^ *- --metric-resolution=15s$/ { sub(/-.*/, "- --kubelet-insecure-tls"); print }' \
  "$dir/components.yaml" > "$dir/components-lab.yaml"
grep -q -- '- --kubelet-insecure-tls' "$dir/components-lab.yaml" || die "could not add --kubelet-insecure-tls."
kubectl apply -f "$dir/components-lab.yaml" >/dev/null
kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s >/dev/null
for _ in $(seq 1 60); do
  available=$(kubectl get apiservice v1beta1.metrics.k8s.io \
    -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null || true)
  [ "$available" = True ] && break
  sleep 2
done
[ "$available" = True ] || die "the metrics API (v1beta1.metrics.k8s.io) is not Available after 120 s."
ok "metrics-server ready, metrics API Available"
[ "$STOP_AFTER" = metrics-server ] && exit 0

echo "== VPA 1.8.1 (chart 0.18.0)"
fetch "$VPA_URL" "$VPA_CHART" "$VPA_SHA256"
helm upgrade --install vpa "$dir/$VPA_CHART" \
  --namespace vpa --create-namespace \
  --values "$REPO_ROOT/manifests/00-vpa/values.yaml" >/dev/null
for d in vpa-recommender vpa-updater vpa-admission-controller; do
  kubectl -n vpa rollout status "deployment/$d" --timeout=180s >/dev/null
done
ok "VPA recommender, updater and admission controller ready in namespace vpa"
[ "$STOP_AFTER" = vpa ] && exit 0

echo "== Goldilocks v4.16.5 (chart 11.3.2)"
fetch "$GL_URL" "$GL_CHART" "$GL_SHA256"
nodeport_args=()
if [ -n "${DASHBOARD_NODEPORT:-}" ]; then
  nodeport_args=(--set dashboard.service.type=NodePort)
fi
helm upgrade --install goldilocks "$dir/$GL_CHART" \
  --namespace goldilocks --create-namespace \
  --values "$REPO_ROOT/manifests/01-goldilocks/values.yaml" ${nodeport_args[@]+"${nodeport_args[@]}"} >/dev/null
if [ -n "${DASHBOARD_NODEPORT:-}" ]; then
  # The chart has no value for the node port, so it is set on the Service.
  kubectl -n goldilocks patch service goldilocks-dashboard \
    -p "{\"spec\":{\"ports\":[{\"port\":80,\"nodePort\":$DASHBOARD_NODEPORT}]}}" >/dev/null
fi
kubectl -n goldilocks rollout status deployment/goldilocks-controller --timeout=180s >/dev/null
kubectl -n goldilocks rollout status deployment/goldilocks-dashboard --timeout=180s >/dev/null
ok "Goldilocks controller and dashboard ready in namespace goldilocks"
