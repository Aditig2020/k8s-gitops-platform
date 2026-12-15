# Runbook

Each alert carries `app=saveaahar` and goes to the incident assistant, which posts its explanation to
Telegram and to its own page (`make assistant`). Start there, then use the steps below.

First look, for any alert:

```bash
make status
kubectl argo rollouts get rollout saveaahar-api -n saveaahar
kubectl -n saveaahar logs -l app.kubernetes.io/component=api --since=15m | grep -i error | tail
curl -s https://APP_HOST/version    # or: make app, then http://localhost:8081/version
```

| Alert | What it means | What to do |
|---|---|---|
| ErrorBudgetFastBurn | At this rate the month's error budget (0.5% of requests) is gone in about 2 days | Act now. If a release is in progress or just finished, abort or roll back (below). |
| ErrorBudgetSlowBurn | The budget will run out before the month ends | Look at errors by route in Grafana; plan a fix. |
| APIHighErrorRate | More than 5% of API calls fail | Check the rollout and the API logs. |
| APISlow | p95 latency above the target | Check the database pod's CPU and memory; check for a slow route in Grafana. |
| APIDown | Prometheus can't reach any API pod | `kubectl -n saveaahar get pods`, then describe the failing pod. |
| WorkerStalled / WorkerMissing | Expired food and stale claims are not being cleaned up, notifications not sent | Check the worker pod's logs; it restarts safely. |
| NotificationsFailing | Email, Telegram or push sends are failing | Check `saveaahar-notify` (secrets.md) and the provider's status. |
| FoodExpiringUnclaimed | Food is close to its pickup deadline with no volunteer | Not a system fault: tell volunteers or NGOs nearby. |

## Roll back

```bash
kubectl argo rollouts abort saveaahar-api -n saveaahar   # during a canary: all traffic to stable
```

Then make Git match: revert the release pull request in this repo, or set `image.tag` in
`gitops/envs/prod/saveaahar.yaml` back to the last good tag. Argo CD will otherwise retry the bad
version on its next sync.

After a demo with `make break`: `make fix`, then
`kubectl argo rollouts retry rollout saveaahar-api -n saveaahar`.

## Database

```bash
kubectl -n saveaahar exec -it saveaahar-postgres-0 -- psql -U saveaahar saveaahar
# Backup to your machine:
kubectl -n saveaahar exec saveaahar-postgres-0 -- pg_dump -U saveaahar saveaahar | gzip > saveaahar-$(date +%F).sql.gz
```
