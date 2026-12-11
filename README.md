# acme-platform

Cluster add-ons and tenant onboarding for the Acme reference platform, reconciled by **Argo CD**.
This is the middle tier of the three GitOps repos:

| Repo | Owns | Changed by |
|---|---|---|
| [acme-infrastructure](https://github.com/yashpatilofficial/acme-infrastructure) | AWS accounts, network, EKS, data stores (Terraform) | platform team |
| **acme-platform** (this repo) | everything installed into the cluster once, and the guardrails each tenant gets | platform team |
| [acme-deployments](https://github.com/yashpatilofficial/acme-deployments) | the services' manifests and image tags | service teams and the image updater |

## How it is wired

```
scripts/bootstrap.sh ──▶ Argo CD + root.yaml
                              │
                     Application "platform" (apps/)
   wave -5  argocd (Argo CD manages its own upgrades)
   wave -4  istio-base (CRDs) · kube-prometheus-stack (CRDs, Prometheus, Grafana, Alertmanager)
   wave -3  istiod · external-secrets · kyverno
   wave -2  istio-ingress gateway · loki · alloy
   wave -1  istio-config · external-secrets-config · kyverno-policies · observability-config
   wave 10  tenants ──▶ namespace, quota, mesh policy, AppProject, Application ──▶ acme-deployments
```

Each wave waits until the previous one is **Healthy**, not just applied, because of the Application
health check in `values/argo-cd.yaml`.

## Decisions

| Concern | Choice | Why |
|---|---|---|
| Helm | **Argo CD renders the charts**: each add-on is a multi-source Application (pinned chart + `values/` from this repo) | no vendor output in Git; an upgrade is a one-line version bump (Renovate). CI templates every chart with its values and schema-checks the result, and `argocd app diff` shows the effect before sync |
| Mesh | Istio 1.30 sidecar mode, mesh-wide `STRICT` mTLS, default-deny `AuthorizationPolicy` per tenant | identity-based access between workloads; only the ingress gateway may call `acme-api` |
| Admin port | `9090` is `PERMISSIVE` and GET-only for `/metrics`, `/healthz` and `/readyz` | kubelet probes and Prometheus sit outside the mesh |
| Secrets | External Secrets `ClusterSecretStore` → AWS Secrets Manager, restricted to `acme.io/tenant` namespaces | no secret values in Git; rotation happens in AWS |
| Policy | Kyverno 1.20 CEL policies: registry allow-list, no `latest`, requests and limits required, mesh injection required, **cosign keyless signature from the shared CI workflow** | the cluster only runs what CI built, scanned and signed |
| Tenancy | `AppProject acme`: one source repo, one namespace, no cluster-scoped kinds, cannot touch quota or mesh policy | service teams ship freely inside a box the platform owns |
| Metrics | kube-prometheus-stack; ServiceMonitors and PodMonitors discovered cluster-wide | tenants add their own scrape targets |
| Logs | Alloy DaemonSet → Loki single binary → S3 bucket `acme-dev-logs` | logs live in object storage, not on nodes |
| SLOs | 99.5% availability for `acme-api` with multi-window burn-rate alerts; dashboards provisioned from Git | alerting on user impact, not CPU |

## Local run (Floci + k3d)

Prerequisites: `acme-infrastructure` applied (`make up` there creates Floci resources and the `k3d-acme-dev` cluster).

```bash
make bootstrap      # Argo CD, two bootstrap secrets, root application
make wait           # until every Application is Synced and Healthy
make grafana        # http://localhost:3000
make argocd-ui      # http://localhost:8081
```

Only two secrets are created outside Git: `floci-credentials` (emulator keys; on EKS this is
replaced by Pod Identity) and the generated Grafana admin password.

## Checks

```bash
make validate       # kustomize build + kubeconform for every directory
make test-policies  # Kyverno CLI tests: good and bad pods/namespaces
./scripts/template.sh /tmp/charts   # see exactly what Argo CD will render, without committing it
```

CI runs the same checks on every pull request.
