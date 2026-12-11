#!/usr/bin/env bash
# Prints every Argo CD Application with its sync and health status; exits non-zero until all are Synced/Healthy.
set -euo pipefail
kubectl --context "${CONTEXT:-k3d-acme-dev}" -n argocd get applications.argoproj.io \
  -o custom-columns='NAME:.metadata.name,WAVE:.metadata.annotations.argocd\.argoproj\.io/sync-wave,SYNC:.status.sync.status,HEALTH:.status.health.status' \
  | tee /dev/stderr | awk 'NR>1 && ($3!="Synced" || $4!="Healthy") {bad=1} END {exit bad}'
