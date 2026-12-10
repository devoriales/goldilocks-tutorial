#!/usr/bin/env bash
# Deploys the metrics-app sample application (frontend, api, worker,
# load-generator) into namespace metrics-app and waits until it is rolled out.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/sample-app"
APP_NS=metrics-app   # the manifests name this namespace

info() { echo "  -> $1"; }
die()  { echo "  ERROR: $1" >&2; exit 1; }

[ -d "$APP_DIR" ] || die "sample-app/ not found at $APP_DIR"

# The namespace is created WITHOUT the Goldilocks label: adding it is Lesson 05.
info "Creating namespace $APP_NS"
kubectl apply -f "$APP_DIR/namespace.yaml" >/dev/null

for component in frontend api worker load-generator; do
  info "Deploying $component"
  kubectl apply -f "$APP_DIR/$component/" >/dev/null
done

info "Waiting for the four Deployments to roll out (up to 180 s each)"
for d in frontend api worker load-generator; do
  kubectl -n "$APP_NS" rollout status "deployment/$d" --timeout=180s >/dev/null
done

echo ""
kubectl get pods -n "$APP_NS"
echo ""
echo "Next (Lesson 05): kubectl label namespace $APP_NS goldilocks.fairwinds.com/enabled=true"
