# k8s-gitops-platform

A small Kubernetes platform run entirely from Git. Argo CD installs everything in this repo and keeps
the cluster matching it. It runs **[SaveAahar](https://github.com/Aditig2020/saveaahar)**, a food rescue app,
with canary releases that roll back by themselves when the new version is unhealthy, SLO alerts, logs,
and an **[AI incident assistant](https://github.com/Aditig2020/ai-incident-assistant)** that explains each alert.

The same repo runs two ways:

| | Laptop (`local`) | Live (`prod`) |
|---|---|---|
| Cluster | kind in Docker Desktop | k3s on one Oracle Cloud Always Free Arm server |
| Created by | `make up` | Terraform in `infra/oracle`, then `make up-prod` |
| Address | `make app` → http://localhost:8081 | `https://saveaahar.<ip>.sslip.io` with a Let's Encrypt certificate |
| Extras | demo data, a traffic generator | HTTPS (cert-manager), encrypted secrets (Sealed Secrets), logs (Loki + Alloy) |
| Cost | free | free (inside the Always Free allowance) |

## How it fits together

```mermaid
flowchart LR
  dev[Push to saveaahar] --> ci[GitHub Actions: tests, scans, signed images]
  ci --> ghcr[(GHCR images)]
  ci -->|pull request: new image tag| repo[This repo: gitops/envs/prod]
  repo -->|merge| argo[Argo CD]
  argo --> rollout[Argo Rollouts canary]
  rollout -->|50% then 100%| app[SaveAahar API]
  prom[Prometheus] -->|success rate, p95 latency| rollout
  prom --> am[Alertmanager] -->|app=saveaahar| ai[AI incident assistant]
  ai --> tg[Telegram]
  app --> prom
  app -->|logs| alloy[Alloy] --> loki[Loki] --> grafana[Grafana]
  prom --> grafana
```

**What happens on a release**

1. A commit to the SaveAahar repo is tested, scanned with Trivy, built for amd64 and arm64, signed with
   cosign and pushed to GHCR with an SBOM.
2. The release workflow opens a pull request here that changes `image.tag` in
   `gitops/envs/prod/saveaahar.yaml`. Merging it is the release.
3. Argo CD syncs. Argo Rollouts sends half the traffic to the new version while Prometheus checks its
   success rate (95% or better) and p95 latency (0.75 s or better) every 30 seconds.
4. If either check fails, the rollout aborts and all traffic goes back to the old version. No one has to
   be awake.
5. If users were affected, the error budget burn alert fires. The assistant gathers the evidence
   (which version is running, the rollout state, errors by route) and explains it on Telegram.

## Layout

```
gitops/
  root/                 the "app of apps" chart Argo CD starts from
  platform/             shared values: monitoring, logs, certificate issuers
  envs/local|prod/      per-environment values for every app (the release PRs change these)
infra/oracle/           Terraform: network, firewall and the k3s server
scripts/bootstrap.sh    installs Argo CD and the root app (ENV=local or ENV=prod)
Makefile                every day-to-day command: make help
docs/                   setup, going live, secrets, runbook, interview notes
```

The SaveAahar chart lives in the app repo (`deploy/helm/saveaahar`), because the app team owns it. This
repo owns each environment's values. Argo CD's multi-source applications put the two together.

## Try it on your laptop

Set up once: [docs/setup-mac.md](docs/setup-mac.md). Then:

```bash
make up          # kind cluster + Argo CD + everything else, about 5 minutes
make status      # wait until every app is Synced and Healthy
make app         # SaveAahar on http://localhost:8081, log in as volunteer@demo.saveaahar.in / password123
make grafana     # the SaveAahar dashboard (user admin, password: make grafana-password)
```

### The rollback demo

```bash
make rollout     # in one terminal: watch the canary
make break       # in another: release a version where 60% of API calls fail
```

The canary reaches 50%, the analysis fails, the rollout aborts and traffic goes back to the healthy
version. Grafana shows the canary's success rate drop and the error budget being spent; the assistant's
page (`make assistant`) shows its explanation. `make fix` removes the fault.

## Go live

[docs/go-live-oracle.md](docs/go-live-oracle.md) walks through the Oracle account, `terraform apply`,
and `make up-prod`. Secrets: [docs/secrets.md](docs/secrets.md). When an alert fires:
[docs/runbook.md](docs/runbook.md).

## Checks on every change

`.github/workflows/ci.yml` lints the YAML and the bootstrap script, renders exactly what Argo CD will
apply for both environments (including the SaveAahar chart with each environment's values), validates
it with kubeconform against the Kubernetes and CRD schemas, and runs `terraform validate`.
