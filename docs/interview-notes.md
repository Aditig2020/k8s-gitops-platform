# Interview notes

Short answers to the questions this project tends to raise. Say it in your own words.

**Where the app came from.** SaveAahar started as a college team project (five members; my part was
database management and deployment). It never went live then. I rebuilt it and launched it, and built the
platform, CI/CD, monitoring and incident tooling around it.

## Why these choices

**Why GitOps with Argo CD?** The cluster's state is whatever is in Git. Every change is a reviewed pull
request, rollback is a revert, and Argo CD fixes drift on its own (self-heal). Nobody needs cluster
credentials in CI: CI only pushes images and opens pull requests.

**Why is the chart in the app repo but the values here?** The app team owns how the app is deployed; the
platform owns where and with what settings. Argo CD's multi-source applications combine the chart from one
repo with values from another, so neither team edits the other's repo.

**Why canary and not blue-green?** Blue-green switches everyone at once, so a bad version hits all users
before you know. A canary sends part of the traffic first and Prometheus judges it on real requests. (I have
run blue-green at work; this project shows the canary side.)

**How does the automatic rollback work?** Argo Rollouts runs an AnalysisTemplate in the background from the
first canary step. It queries Prometheus every 30 s for the new pods only (filtered by the rollout's
pod-template-hash label): success rate must stay at 95% or more and p95 latency at 0.75 s or less. A second
failed check aborts the rollout and traffic returns to the stable pods (one is allowed for a blip).

**Why does the analysis pass when there is no data?** Right after the canary starts there may be no
requests yet. Failing on "no data" would block every quiet release, so empty results count as passing and
the background analysis keeps checking as traffic arrives.

**What are burn-rate alerts?** The SLO is 99.5% of API requests succeeding over 30 days, so the error
budget is 0.5%. A fast-burn alert fires when errors in both the last 5 minutes and the last hour are 14.4
times the budget rate (the month's budget gone in about two days). Using two windows means it fires fast
but stops quickly once fixed. A slow-burn alert uses 6× over 30 minutes and 6 hours.

**How are secrets handled?** Never in Git in plain text. Bootstrap makes random ones in the cluster; on the
live server, Sealed Secrets lets encrypted secrets live in Git. CI uses GitHub's OIDC token for signing,
so there is no long-lived signing key.

**What does the supply chain look like?** Trivy scans each image and fails the build on fixable high or
critical issues. Images are built for amd64 and arm64, signed with cosign (keyless), and get an SBOM and a
provenance attestation. Actions and scanner versions are pinned; Trivy is pinned to releases published
after the March 2026 compromise of its GitHub Action.

**Why k3s on Oracle?** It is the only always-free option with enough memory for Argo CD, Prometheus and
Loki. k3s is a certified Kubernetes in one binary and ships Traefik and local storage. The Kubernetes API
is not exposed: I reach it through an SSH tunnel, and only ports 80 and 443 are public.

**How is the app made safe to run with several replicas?** The API is stateless. Background work (expiring
food, releasing stale claims, sending notifications) runs in a separate worker that takes jobs from an
outbox table with `FOR UPDATE SKIP LOCKED`, so two workers never send the same notification. Migrations run
once per release in a Job that holds a Postgres advisory lock.

**How do you stop two volunteers claiming the same food?** The claim is a single conditional UPDATE
(`WHERE status = 'available'`); the second request updates no rows and gets a 409. A metric counts these
conflicts.

**What does the AI assistant actually do?** Alertmanager sends it the alert. It gathers evidence from
Prometheus and the Kubernetes API (running versions, rollout state, errors by route, recent pod events),
redacts anything that looks like a secret, then asks a local model (Ollama) for a plain-language
explanation. Without a model it falls back to rules, so it always answers.

## Numbers to know

- API: Fastify on Node 22, Postgres 16; 58 API tests, 31 web tests.
- Canary: 50% for 90 s, then 100%; analysis every 30 s, 4 checks, 1 failure allowed.
- SLO 99.5%; alerts at 14.4× and 6× burn.
- Live server: 2 Arm cores, 12 GB memory, free.
