SHELL := /bin/bash

.PHONY: help up up-prod down status argocd argocd-password grafana grafana-password prometheus \
        app rollout break fix assistant admin mail logs lint set-host server capacity why why-app resync

NS ?= saveaahar
API_POD = $$(kubectl -n $(NS) get pod -l app.kubernetes.io/name=saveaahar,app.kubernetes.io/component=api \
            --field-selector=status.phase=Running -o name | head -1)

help: ## Show the commands
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-17s %s\n", $$1, $$2}'

up: ## Laptop: create the kind cluster, install Argo CD and sync everything from Git
	./scripts/bootstrap.sh

up-prod: ## Server: install Argo CD on the cluster your kubectl points at (k3s on Oracle Cloud)
	ENV=prod ./scripts/bootstrap.sh

capacity: ## Server: ask Oracle whether a free Arm server is available right now (creates nothing)
	./scripts/check-capacity.sh

server: ## Server: create the Oracle server, retrying every 5 minutes while Oracle is out of Arm capacity
	@cd infra/oracle && until terraform apply -auto-approve; do \
	  echo "Not created yet (often 'Out of host capacity'). Trying again in 5 minutes. Ctrl+C stops."; sleep 300; done

set-host: ## Server: put the app's address into the prod config. HOST=name.duckdns.org for a fixed name, else Terraform's sslip.io name
	@host="$(HOST)"; test -n "$$host" || host="$$(terraform -chdir=infra/oracle output -raw app_host)"; \
	  test -n "$$host" || { echo "No app_host yet. Run terraform apply in infra/oracle first, or pass HOST=..."; exit 1; }; \
	  f=gitops/envs/prod/saveaahar.yaml; cur="$$(sed -n 's/^  host: //p' "$$f")"; cur="$$(printf '%s' "$$cur" | sed 's/[.]/\\./g')"; \
	  sed -E "s/APP_HOST|$$cur/$$host/g" "$$f" > "$$f.new" && mv "$$f.new" "$$f"; \
	  echo "Address set to $$host. Now commit and push: git commit -am 'Set live address' && git push"

down: ## Laptop: delete the local cluster
	kind delete cluster --name gitops

status: ## Argo CD apps, SaveAahar pods and the API rollout
	kubectl -n argocd get applications
	kubectl -n $(NS) get pods
	@kubectl -n $(NS) get rollout saveaahar-api 2>/dev/null || echo "(The API rollout shows up once Argo Rollouts and SaveAahar have synced.)"

why: ## Argo CD's own reason for each app, to see why one is stuck
	kubectl -n argocd get applications -o custom-columns='NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,PROBLEM:.status.conditions[*].message,LAST SYNC:.status.operationState.message'

resync: ## SaveAahar only: stop a stuck sync, reload from Git and sync again
	-kubectl -n argocd patch application saveaahar --type merge -p '{"status":{"operationState":{"phase":"Terminating"}}}'
	sleep 15
	kubectl -n argocd annotate application saveaahar argocd.argoproj.io/refresh=hard --overwrite
	sleep 10
	kubectl -n argocd patch application saveaahar --type merge -p '{"operation":{"sync":{}}}'

why-app: ## SaveAahar only: each resource that didn't sync, its pods, and recent warnings
	@kubectl -n argocd get application saveaahar -o jsonpath='{range .status.operationState.syncResult.resources[*]}{.status}{"  "}{.kind}/{.name}{"  "}{.message}{"\n"}{end}' | grep -v '^Synced' || true
	kubectl -n $(NS) get pods
	@kubectl -n $(NS) get events --field-selector type=Warning --sort-by=.lastTimestamp | tail -15

argocd: ## Argo CD UI on http://localhost:8080 (user admin)
	kubectl -n argocd port-forward svc/argocd-server 8080:80

argocd-password: ## Print the first Argo CD admin password
	@kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

grafana: ## Grafana on http://localhost:3000 (user admin), with the SaveAahar dashboard
	kubectl -n monitoring port-forward svc/kps-grafana 3000:80

grafana-password: ## Print the Grafana admin password
	@kubectl -n monitoring get secret kps-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo

prometheus: ## Prometheus on http://localhost:9090
	kubectl -n monitoring port-forward svc/kps-prometheus 9090:9090

app: ## SaveAahar on http://localhost:8081
	kubectl -n $(NS) port-forward svc/saveaahar-web 8081:80

assistant: ## The AI incident assistant's page on http://localhost:8000
	kubectl -n incident-assistant port-forward svc/incident-assistant 8000:8000

rollout: ## Watch the API canary step by step (needs the kubectl argo rollouts plugin)
	kubectl argo rollouts get rollout saveaahar-api -n $(NS) --watch

# Demo: ship a release where 60% of API calls fail. The canary's analysis sees the errors and
# Argo Rollouts rolls back by itself; the SLO alert fires and the assistant explains why.
# This patches the Argo CD app directly so the demo needs no commit. In prod, change
# config.faults in gitops/envs/prod/saveaahar.yaml through a pull request instead.
# It also turns on the sample traffic (off in prod), because with no requests there are no errors to alert on.
break: ## Release a faulty version (RATE=0.6) and watch it roll back
	kubectl -n argocd patch application saveaahar --type json -p \
	  '[{"op":"add","path":"/spec/sources/0/helm/parameters","value":[{"name":"config.faults.errorRate","value":"$(or $(RATE),0.6)","forceString":true},{"name":"traffic.enabled","value":"true","forceString":true}]}]'
	@echo "Faulty release started, with sample traffic so the errors show up. Watch it with: make rollout"
	@echo "The alert reaches Telegram a few minutes later. Run make fix when you're done."

fix: ## Remove the demo fault again
	kubectl -n argocd patch application saveaahar --type json -p \
	  '[{"op":"remove","path":"/spec/sources/0/helm/parameters"}]' || true
	@echo "Fault removed. If the rollout was aborted, retry it: kubectl argo rollouts retry rollout saveaahar-api -n $(NS)"

logs: ## Follow the API's logs
	kubectl -n $(NS) logs -f -l app.kubernetes.io/name=saveaahar,app.kubernetes.io/component=api --max-log-requests 6

# The password is typed at a hidden prompt and passed over stdin, so it never shows up in
# shell history, process lists or the cluster's events.
admin: ## Create your SaveAahar admin account: make admin EMAIL=you@example.com NAME="Your Name"
	@test -n "$(EMAIL)" || { echo 'Usage: make admin EMAIL=you@example.com NAME="Your Name"'; exit 1; }
	@read -rs -p "Admin password (12+ characters): " pw; echo; \
	  printf '%s\n' "$$pw" | kubectl -n $(NS) exec -i $(API_POD) -- sh -c \
	  'IFS= read -r ADMIN_PASSWORD; export ADMIN_PASSWORD; exec node dist/cli/create-admin.js --email "$$1" --name "$$2"' \
	  sh "$(EMAIL)" "$(or $(NAME),SaveAahar Admin)"

# Mail settings for SaveAahar's sign-up and password-reset codes (any SMTP service; Brevo by default).
# The SMTP key is typed at a hidden prompt and sent over stdin, so it never shows up in shell history
# or process lists. Other keys already in the secret (Telegram, web push) are kept.
mail: ## Turn on email codes: make mail LOGIN=your-login@smtp-brevo.com FROM=you@example.com (asks for the SMTP key)
	@test -n "$(LOGIN)" && test -n "$(FROM)" || { echo 'Usage: make mail LOGIN=your-login@smtp-brevo.com FROM=you@example.com'; exit 1; }
	@kubectl get --raw /readyz --request-timeout=5s >/dev/null 2>&1 || { echo "Can't reach the server. In another terminal, open the tunnel and leave it running:"; echo "  ssh -N -L 6443:127.0.0.1:6443 ubuntu@<server IP>"; exit 1; }
	@read -rs -p "SMTP key (hidden as you type): " key; echo; \
	  test -n "$$key" || { echo "No key typed, nothing changed."; exit 1; }; \
	  kubectl -n $(NS) get secret saveaahar-notify >/dev/null 2>&1 || kubectl -n $(NS) create secret generic saveaahar-notify >/dev/null; \
	  printf '%s' "$$key" | python3 -c 'import json, sys; h, p, u, f = sys.argv[1:]; print(json.dumps({"stringData": {"smtp-host": h, "smtp-port": p, "smtp-user": u, "smtp-from": "SaveAahar <" + f + ">", "smtp-password": sys.stdin.read().strip()}}))' \
	    "$(or $(SMTP_HOST),smtp-relay.brevo.com)" "$(or $(SMTP_PORT),587)" "$(LOGIN)" "$(FROM)" \
	  | kubectl -n $(NS) patch secret saveaahar-notify --type merge --patch-file /dev/stdin >/dev/null && echo "Mail settings saved."
	kubectl argo rollouts restart saveaahar-api -n $(NS)
	@echo "The API pods restart one by one and pick up the settings (watch with: make rollout)."
	@echo "Then join SaveAahar with a test account: a 6-digit code should arrive by email."

lint: ## Check YAML, the shell script, the root chart and the Terraform files
	yamllint -c .yamllint.yaml .
	shellcheck scripts/*.sh
	helm lint gitops/root
	terraform -chdir=infra/oracle fmt -check -recursive
