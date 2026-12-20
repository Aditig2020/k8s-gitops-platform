# Secrets

No password, token or key is ever committed in plain text.

| Secret | Namespace | Keys | Made by |
|---|---|---|---|
| `saveaahar-secrets` | saveaahar | `db-password`, `jwt-secret` | `scripts/bootstrap.sh`, random values |
| `saveaahar-notify` (optional) | saveaahar | `smtp-host`, `smtp-port`, `smtp-user`, `smtp-password`, `smtp-from` (or `smtp-url`), `telegram-bot-token`, `vapid-public-key`, `vapid-private-key` | you (`make mail` for the email keys); any key can be left out |
| `telegram` (optional) | incident-assistant | `bot-token`, `chat-id` | you, see setup-mac.md |

Missing optional keys simply turn that notification channel off. With the email keys set, new
SaveAahar accounts confirm their email with a 6-digit code, and "Forgot password?" works.

## Email codes with Brevo (free plan, 300 emails a day)

1. In Brevo, add and confirm the sender address you want the codes to come from.
2. Under SMTP & API, SMTP tab, generate an SMTP key and copy your SMTP login (it ends in `smtp-brevo.com`).
3. With kubectl pointing at the cluster:

```bash
make mail LOGIN=your-login@smtp-brevo.com FROM=you@example.com
```

It asks for the SMTP key at a hidden prompt, saves the settings and restarts the API pods.
Run it again after moving to a new server.

## Making them by hand

Type these yourself in your terminal. The values never pass through GitHub or a chat:

```bash
kubectl -n saveaahar create secret generic saveaahar-notify \
  --from-literal=smtp-url='smtps://USER:PASSWORD@smtp.example.com:465' \
  --from-literal=telegram-bot-token='...'
```

## Keeping them in Git, encrypted (live server)

The live environment runs the Sealed Secrets controller. A SealedSecret can only be decrypted by that
controller, so it is safe to commit:

```bash
kubectl -n saveaahar create secret generic saveaahar-notify --dry-run=client -o yaml \
  --from-literal=smtp-url='...' \
| kubeseal --controller-namespace kube-system --controller-name sealed-secrets-controller -o yaml \
> gitops/envs/prod/sealed-secrets/saveaahar-notify.yaml
git add gitops/envs/prod/sealed-secrets/saveaahar-notify.yaml && git commit -m "Add notification settings"
```

Argo CD's `app-secrets` application applies everything in that folder.

Back up the controller's key once (`kubectl -n kube-system get secret -l
sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > sealed-secrets-key.yaml`) and keep that file
somewhere safe and offline. Without it, a rebuilt cluster can't read the committed secrets.

## The app's own safety

- Passwords are hashed with bcrypt; login sessions are signed JWTs in an HttpOnly cookie.
- A volunteer sees a donor's phone number only after claiming that donor's food, and only if the donor
  allowed it.
- Logs pass through redaction in the incident assistant before anything is sent to a model or Telegram.
