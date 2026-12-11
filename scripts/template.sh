#!/usr/bin/env bash
# Renders the Helm-sourced Applications in apps/ exactly as Argo CD will (chart, version, release name,
# values), into a scratch directory. Used by CI for schema checks and by bootstrap for Argo CD itself.
# Nothing it writes is committed.
#   template.sh <out-dir> [app-name]
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?output dir}; only=${2:-}
mkdir -p "$out"
for f in apps/*.yaml; do
  [ "$(yq '.kind' "$f")" = Application ] || continue
  [ "$(yq '.spec.sources | length' "$f")" -gt 0 ] || continue
  name=$(yq '.metadata.name' "$f")
  [ -n "$only" ] && [ "$only" != "$name" ] && continue
  repo=$(yq '.spec.sources[0].repoURL' "$f")
  chart=$(yq '.spec.sources[0].chart' "$f")
  ver=$(yq '.spec.sources[0].targetRevision' "$f")
  release=$(yq '.spec.sources[0].helm.releaseName' "$f")
  ns=$(yq '.spec.destination.namespace' "$f")
  args=()
  for v in $(yq '.spec.sources[0].helm.valueFiles[]?' "$f"); do args+=(--values "${v#\$values/}"); done
  if [ "$(yq '.spec.sources[0].helm.valuesObject' "$f")" != null ]; then
    mkdir -p "$out/values"
    yq '.spec.sources[0].helm.valuesObject' "$f" > "$out/values/$name.yaml"; args+=(--values "$out/values/$name.yaml")
  fi
  if [[ $repo == *://* ]]; then ref=(--repo "$repo" "$chart"); else ref=("oci://$repo/$chart"); fi
  echo "templating $name ($chart $ver)" >&2
  helm template "$release" "${ref[@]}" --version "$ver" --namespace "$ns" --include-crds \
    --kube-version 1.34.0 "${args[@]}" > "$out/$name.yaml"
done
