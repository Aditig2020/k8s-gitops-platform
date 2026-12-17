# Go live on Oracle Cloud (free)

This puts SaveAahar on the internet at `https://saveaahar.<your-ip>.sslip.io`, with a real HTTPS
certificate, on one Arm server from Oracle's Always Free tier.

**Know before you start**

- Oracle asks for a card when you sign up, to check you are a real person. Always Free resources are not
  charged. Stay on the free tier (don't upgrade to Pay As You Go) unless you want to pay for extras.
- Since June 2026 the Always Free Arm allowance is **2 cores and 12 GB of memory** in total. The
  Terraform here refuses larger sizes so you can't go over by mistake.
- Your home region is permanent and Always Free servers must be in it. Mumbai (`ap-mumbai-1`) or
  Hyderabad (`ap-hyderabad-1`) are closest to you.
- Arm capacity is sometimes short. If `terraform apply` says "Out of host capacity", try another
  availability domain or try again later.
- Oracle can reclaim an Always Free server that sits almost idle for a week. A busy cluster usually stays
  above that line; check the server's CPU graph in the console now and then.
- sslip.io turns the IP inside the name into the address, so no domain is needed, but the name changes
  with the server. For a fixed free name, add one at duckdns.org pointing at the server's IP and run
  `make set-host HOST=yourname.duckdns.org`. A domain you own works the same way.

## 0. Before you start (on your Mac)

1. Install the tools from step 1 of [setup-mac.md](setup-mac.md). For going live you need `terraform`,
   `oci-cli`, `kubectl`, `helm` and `kubeseal`; Docker and kind are only for the laptop cluster.
2. Make the three container images public, so the server can download them without a password:
   GitHub profile > **Packages** > `saveaahar-api`, `saveaahar-web` and `ai-incident-assistant` >
   **Package settings** > **Change visibility** > **Public**.
3. Clone this repo and work inside it:
   `git clone https://github.com/Aditig2020/k8s-gitops-platform.git && cd k8s-gitops-platform`

## 1. Account and API key (in the Oracle console)

1. Sign up at oracle.com/cloud/free and pick your home region.
2. Top right: **Profile > My profile > API keys > Add API key > Generate API key pair**. Download the
   private key, then click **Add**.
3. Oracle shows a "Configuration file preview". Save it as `~/.oci/config` on your Mac and set
   `key_file=` to where you saved the private key. Then run `chmod 600 ~/.oci/config ~/.oci/*.pem`.
4. Check it works: `oci iam region list` prints a list of regions.

These keys stay on your Mac. Never commit them or paste them anywhere.

## 2. Create the server

```bash
ssh-keygen -t ed25519            # only if you don't have ~/.ssh/id_ed25519 yet
cd infra/oracle
cp terraform.tfvars.example terraform.tfvars
# Fill in tenancy_ocid (Profile > Tenancy), region, and admin_cidr = your IP followed by /32
curl -s https://checkip.amazonaws.com
terraform init
terraform apply                   # read the plan, then type yes
```

To see whether Oracle has room before you try, run `make capacity`. It asks Oracle, without creating
anything, and shows AVAILABLE or OUT_OF_HOST_CAPACITY for the 2-core and 1-core sizes.

If it stops with **Out of host capacity**, Oracle has no free Arm server in your region right now. The network
is already made, so only the server is left. From the repo's top folder, run `make server`: it retries every
5 minutes until Oracle has room (leave the terminal open; it can take hours). If it still hasn't worked after
a day, set `ocpus = 1` and `memory_gb = 6` in `terraform.tfvars`, which is easier to get, and raise them
again later with another `terraform apply`. On the smaller server, leave out the log stack in step 5 by
running `LOGS=false make up-prod`; metrics, alerts and dashboards still work.

### Use trial credits while the free Arm server is full

New Oracle accounts also get a Free Trial: US$300 of credit for 30 days from the day you signed up. The
credit can pay for a server that Always Free doesn't cover, so you can go live on a paid AMD server now
and move to the free Arm server once Oracle has room. Know this first:

- **Don't upgrade your account.** Without an upgrade nothing is billed to your card. Oracle says there is
  no way to downgrade again.
- **The paid server is temporary.** When the trial ends (30 days, or sooner if the credit runs out), paid
  servers keep running through a 30-day grace period and are then deleted. Move to the free server
  before that.
- The console shows how much credit and how many trial days are left. Check it once after the first day.

Steps:

1. Run `make capacity` and pick a paid shape that shows AVAILABLE, `VM.Standard.E5.Flex` first.
2. In `infra/oracle/terraform.tfvars` set `shape = "VM.Standard.E5.Flex"` (or `"VM.Standard.E4.Flex"`),
   `ocpus = 2` and `memory_gb = 12`, then run `make server`.
3. Carry on with steps 3 to 5 below. The images are built for both Arm and x86, so nothing else changes.

Moving to the free server later:

1. Run `make capacity` every day or two. When `VM.Standard.A1.Flex` shows AVAILABLE, set
   `shape = "VM.Standard.A1.Flex"` in `terraform.tfvars` and run `make server`. Terraform deletes the paid
   server and makes the free one. The app is offline until step 3 below is done.
2. The new server has a new IP. Sign in at duckdns.org and put the new IP on your name, so the address
   stays the same. Then do steps 3 and 5 again: connect to the new cluster and run `make up-prod`
   (with `LOGS=false` on 1 core). With no DuckDNS name, `make set-host` swaps in the new sslip.io address,
   and anywhere you shared the old one, like the portfolio, needs the new one.

Terraform prints `public_ip`, `app_host`, `ssh` and `kube_tunnel`. k3s installs itself on first boot,
which takes about three minutes.

## 3. Reach the cluster

The Kubernetes API is not open to the internet. You reach it through SSH. From the repo's top folder:

```bash
IP="$(terraform -chdir=infra/oracle output -raw public_ip)"
mkdir -p ~/.kube
scp ubuntu@"$IP":.kube/config ~/.kube/saveaahar-prod   # works about 3 minutes after the server starts
ssh -N -L 6443:127.0.0.1:6443 ubuntu@"$IP"              # leave this running in its own terminal
```

Then, in a second terminal (also in the repo's top folder):

```bash
export KUBECONFIG=~/.kube/saveaahar-prod
kubectl get nodes                                  # one node, Ready
```

`export` only lasts for the terminal you type it in. If kubectl says "localhost:8080 was refused", that
terminal doesn't have it yet: run the `export` line there again. Steps 4 and 5 use the same terminal.

## 4. Give the app its address

From the repo's top folder:

```bash
make set-host                                   # writes Terraform's app_host into gitops/envs/prod/saveaahar.yaml
# or, with a free DuckDNS name pointing at the server: make set-host HOST=yourname.duckdns.org
git commit -am "Set live address" && git push
```

## 5. Install the platform

Optional, for incident alerts on Telegram: type these first in the same terminal, with your bot's token and
your chat id. They go straight into the cluster and are never saved in Git.

```bash
# zsh, the Mac's default shell. The token isn't shown as you type or saved in your shell history.
read -rs "TELEGRAM_BOT_TOKEN?Telegram bot token: "; echo; export TELEGRAM_BOT_TOKEN
export TELEGRAM_CHAT_ID=YOUR_CHAT_ID
```

Adding Telegram after the platform is already installed: type the two lines above, then

```bash
kubectl -n incident-assistant create secret generic telegram \
  --from-literal=bot-token="$TELEGRAM_BOT_TOKEN" --from-literal=chat-id="$TELEGRAM_CHAT_ID"
kubectl -n incident-assistant rollout restart deployment
unset TELEGRAM_BOT_TOKEN
```

Then:

```bash
make up-prod
make status          # wait until every application is Synced and Healthy (5 to 10 minutes)
```

The certificate arrives a minute or two after the app is up. Then open `https://APP_HOST`.

## 6. Your admin account

The live site has no demo accounts. Create your own admin (you type the password at a hidden prompt):

```bash
make admin EMAIL=you@example.com NAME="Your Name"
```

## 7. Releases from now on

Every push to `main` in the SaveAahar repo builds signed images. If you added the `GITOPS_REPO_TOKEN`
secret to the SaveAahar repo (see its README), the release workflow also opens a pull request here with
the new tag. Merge it and the canary starts. Without the token, change `image.tag` in
`gitops/envs/prod/saveaahar.yaml` yourself.

## Remove everything

```bash
cd infra/oracle && terraform destroy
```
