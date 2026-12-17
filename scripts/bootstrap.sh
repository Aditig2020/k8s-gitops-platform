#!/usr/bin/env bash
# Installs Argo CD and hands everything else to GitOps.
#   ENV=local (default): creates a kind cluster on your laptop.
#   ENV=prod: uses the cluster your current kubectl context points at (k3s on Oracle Cloud).
# Safe to run again: each step skips work that is already done.
set -euo pipefail

ENV="${ENV:-local}"
ARGOCD_CHART_VERSION="${ARGOCD_CHART_VERSION:-10.20.11}"
CLUSTER="${CLUSTER:-gitops}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

say() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
die() { echo "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "Missing $1. See docs/setup-mac.md."; }

case "$ENV" in
  local) for t in docker kind kubectl helm git openssl; do need "$t"; done
         docker info >/dev/null 2>&1 || die "Docker is not running. Start Docker Desktop first." ;;
  prod)  for t in kubectl helm git openssl; do need "$t"; done ;;
  *)     die "ENV must be local or prod" ;;
esac

# Work out repo URLs and image paths from your git remote, so a renamed account still works.
remote="$(git -C "$ROOT" remote get-url origin)"
slug="$(sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##' <<<"$remote")"
owner="${slug%%/*}"
owner_lc="$(tr '[:upper:]' '[:lower:]' <<<"$owner")"
platform_url="https://github.com/${slug}.git"
saveaahar_url="https://github.com/${owner}/saveaahar.git"
assistant_url="https://github.com/${owner}/ai-incident-assistant.git"
echo "Environment:    $ENV"
echo "Platform repo:  $platform_url"
echo "App repo:       $saveaahar_url"
echo "Assistant repo: $assistant_url"

say "Cluster"
if [[ "$ENV" == local ]]; then
  if kind get clusters | grep -qx "$CLUSTER"; then
    echo "kind cluster '$CLUSTER' already exists"
  else
    kind create cluster --config "$ROOT/kind-config.yaml" --name "$CLUSTER"
  fi
  kubectl config use-context "kind-$CLUSTER" >/dev/null
else
  ctx="$(kubectl config current-context)"
  echo "Using kubectl context '$ctx'"
  kubectl get nodes -o wide
  if grep -q "APP_HOST" "$ROOT/gitops/envs/prod/saveaahar.yaml"; then
    die "Put your app's address in place of APP_HOST in gitops/envs/prod/saveaahar.yaml, push it, then run again."
  fi
fi

say "Argo CD"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null
helm upgrade --install argocd argo/argo-cd --version "$ARGOCD_CHART_VERSION" \
  --namespace argocd --create-namespace --wait --timeout 10m \
  --set configs.params."server\.insecure"=true \
  --set dex.enabled=false --set notifications.enabled=false

say "Secrets (made here with random values, never stored in Git)"
for ns in saveaahar incident-assistant; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
done
if kubectl -n saveaahar get secret saveaahar-secrets >/dev/null 2>&1; then
  echo "Secret saveaahar/saveaahar-secrets already exists"
else
  kubectl -n saveaahar create secret generic saveaahar-secrets \
    --from-literal=db-password="$(openssl rand -hex 24)" \
    --from-literal=jwt-secret="$(openssl rand -hex 32)"
  echo "Created Secret saveaahar/saveaahar-secrets (database password and login signing key)"
fi
if kubectl -n incident-assistant get secret telegram >/dev/null 2>&1; then
  echo "Secret incident-assistant/telegram already exists"
elif [[ -n "${TELEGRAM_BOT_TOKEN:-}" && -n "${TELEGRAM_CHAT_ID:-}" ]]; then
  kubectl -n incident-assistant create secret generic telegram \
    --from-literal=bot-token="$TELEGRAM_BOT_TOKEN" --from-literal=chat-id="$TELEGRAM_CHAT_ID"
  echo "Created Secret incident-assistant/telegram"
else
  echo "No Telegram secret yet. The assistant still works and shows incidents on its page."
  echo "To get Telegram messages, run this yourself (the values stay on your machine):"
  echo "  kubectl -n incident-assistant create secret generic telegram --from-literal=bot-token=... --from-literal=chat-id=..."
fi

addons=false
[[ "$ENV" == prod ]] && addons=true
# LOGS=false leaves out Loki and Alloy (about 0.5 GB of memory), for the smaller 1-core, 6 GB server.
logs="${LOGS:-$addons}"
[[ "$logs" == true || "$logs" == false ]] || die "LOGS must be true or false"

say "Root app (app of apps)"
cat <<YAML | kubectl apply -f -
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root
  namespace: argocd
spec:
  project: default
  source:
    repoURL: ${platform_url}
    targetRevision: main
    path: gitops/root
    helm:
      valuesObject:
        env: ${ENV}
        repoURL: ${platform_url}
        saveaahar:
          repoURL: ${saveaahar_url}
          imageRegistry: ghcr.io/${owner_lc}
        incidentAssistant:
          repoURL: ${assistant_url}
          imageRepository: ghcr.io/${owner_lc}/ai-incident-assistant
        sealedSecrets: { enabled: ${addons} }
        certManager: { enabled: ${addons} }
        logs: { enabled: ${logs} }
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  # "make break" sets a demo fault straight on the saveaahar app. Without this, Argo CD would undo it.
  ignoreDifferences:
    - group: argoproj.io
      kind: Application
      name: saveaahar
      jqPathExpressions: [".spec.sources[0].helm.parameters"]
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [RespectIgnoreDifferences=true]
YAML

say "Done. Argo CD is now syncing everything from Git (about 3 to 5 minutes)."
if [[ "$ENV" == local ]]; then
cat <<'TXT'
Next:
  make status        # watch the apps turn Synced and Healthy
  make app           # SaveAahar on http://localhost:8081 (demo logins in the README)
  make argocd        # Argo CD UI on http://localhost:8080 (user admin, password: make argocd-password)
  make grafana       # Grafana on http://localhost:3000 (user admin, password: make grafana-password)
  make break         # release a faulty version and watch the canary roll back
TXT
else
cat <<'TXT'
Next:
  make status        # watch the apps turn Synced and Healthy
  The certificate takes a minute or two after the app is up. Then open your APP_HOST address.
  make admin EMAIL=you@example.com   # create your SaveAahar admin account
TXT
fi
