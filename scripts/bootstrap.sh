#!/usr/bin/env bash
# One-time hand-off to GitOps: install Argo CD, seed the two secrets that cannot come from Git,
# apply the root Application. After this, every change goes through a pull request.
set -euo pipefail
cd "$(dirname "$0")/.."
CONTEXT=${CONTEXT:-k3d-acme-dev}
k() { kubectl --context "$CONTEXT" "$@"; }

echo "==> Argo CD (same chart, version and values as apps/argocd.yaml, which takes over after this)"
tmp=$(mktemp -d)
./scripts/template.sh "$tmp" argocd
k create namespace argocd --dry-run=client -o yaml | k apply -f - >/dev/null
k apply --server-side --force-conflicts -n argocd -f "$tmp/argocd.yaml" >/dev/null
k -n argocd rollout status deploy/argocd-repo-server --timeout=5m
k -n argocd rollout status deploy/argocd-server --timeout=5m
k -n argocd rollout status statefulset/argocd-application-controller --timeout=5m

echo "==> bootstrap secrets"
for ns in external-secrets monitoring; do
  k create namespace "$ns" --dry-run=client -o yaml | k apply -f - >/dev/null
  # Floci treats the access key as the account ID: 333333333333 is the simulated dev account.
  # On EKS this secret does not exist; controllers authenticate with Pod Identity instead.
  k -n "$ns" create secret generic floci-credentials \
    --from-literal=AWS_ACCESS_KEY_ID="${FLOCI_ACCOUNT:-333333333333}" \
    --from-literal=AWS_SECRET_ACCESS_KEY=test \
    --dry-run=client -o yaml | k apply -f - >/dev/null
done
if ! k -n monitoring get secret grafana-admin >/dev/null 2>&1; then
  k -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin \
    --from-literal=admin-password="$(openssl rand -base64 18)" >/dev/null
fi

echo "==> root application"
k apply -f root.yaml >/dev/null
echo "Argo CD now owns the cluster. Watch it with: make status"
