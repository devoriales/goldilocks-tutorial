#!/usr/bin/env bash
# Checks the environment before the tutorial installs anything: kubectl and
# Helm are present, the cluster answers, its nodes are Ready and it runs a
# Kubernetes version the VPA 1.8 supports (1.36 to 1.38).
set -uo pipefail

FAILED=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILED=1; }
warn() { echo "  WARN: $1"; }

echo "Goldilocks tutorial: environment check"
echo ""

if command -v kubectl >/dev/null; then
  pass "kubectl $(kubectl version --client -o json 2>/dev/null | grep -m1 gitVersion | cut -d'"' -f4)"
else
  fail "kubectl not found"
fi

if command -v helm >/dev/null; then
  helm_version=$(helm version --template '{{.Version}}' 2>/dev/null)
  case "$helm_version" in
    v4.*) pass "Helm $helm_version" ;;
    *)    warn "Helm $helm_version: the lessons are written for Helm 4" ;;
  esac
else
  fail "helm not found"
fi

for tool in curl jq; do
  command -v "$tool" >/dev/null && pass "$tool" || warn "$tool not found (some lesson commands use it)"
done

if kubectl cluster-info >/dev/null 2>&1; then
  pass "the cluster answers (context $(kubectl config current-context))"
  server=$(kubectl version -o json 2>/dev/null | awk -F'"' '/"serverVersion"/{s=1} s && /"minor"/{print $4; exit}')
  minor=${server%%[!0-9]*}
  if [ -n "$minor" ] && [ "$minor" -ge 36 ] && [ "$minor" -le 38 ]; then
    pass "Kubernetes 1.$server (the VPA 1.8 supports 1.36 to 1.38)"
  else
    warn "Kubernetes 1.$server: the VPA 1.8 supports 1.36 to 1.38"
  fi
  not_ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 != "Ready"' | wc -l | tr -d ' ')
  [ "$not_ready" = 0 ] && pass "every node is Ready" || fail "$not_ready node(s) not Ready"
else
  fail "kubectl cannot reach a cluster"
fi

echo ""
if [ "$FAILED" -ne 0 ]; then
  echo "Environment check FAILED."
  exit 1
fi
echo "Environment check passed."
