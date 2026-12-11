SHELL := /bin/bash
CONTEXT ?= k3d-acme-dev
export CONTEXT
SCHEMAS := -schema-location default -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
KUBECONFORM := kubeconform -strict -summary -kubernetes-version 1.34.0 $(SCHEMAS) -skip CustomResourceDefinition

.PHONY: validate test-policies bootstrap status wait grafana argocd-ui

validate:        ## same checks as CI: Helm apps templated with their values, Kustomize dirs built
	tmp=$$(mktemp -d) && ./scripts/template.sh $$tmp && $(KUBECONFORM) $$tmp/*.yaml
	for d in addons/*/base addons/*/overlays/* apps tenants; do \
	  echo "--- $$d"; kubectl kustomize $$d | $(KUBECONFORM) || exit 1; done

test-policies:
	kyverno test addons/kyverno-policies/tests

bootstrap:       ## install Argo CD on the current cluster and hand over to Git
	./scripts/bootstrap.sh

status:
	./scripts/status.sh

wait:            ## block until every Application is Synced/Healthy (max 20 min)
	for i in $$(seq 1 120); do ./scripts/status.sh 2>/dev/null && exit 0; sleep 10; done; ./scripts/status.sh

grafana:
	@echo "admin password: $$(kubectl --context $(CONTEXT) -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d)"
	kubectl --context $(CONTEXT) -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80

argocd-ui:
	@echo "admin password: $$(kubectl --context $(CONTEXT) -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
	kubectl --context $(CONTEXT) -n argocd port-forward svc/argocd-server 8081:80
