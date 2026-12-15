# Set up your Mac

Everything here is free. You need about 8 GB of free memory for the local cluster.

## 1. Tools

Install [Homebrew](https://brew.sh) if you don't have it, then:

```bash
brew install --cask docker                   # Docker Desktop (free for personal use)
brew install kind kubectl helm jq
brew install argoproj/tap/kubectl-argo-rollouts
brew install kubeseal                        # only for the live server's secrets
brew install hashicorp/tap/terraform oci-cli # only for going live on Oracle Cloud
```

Open Docker Desktop once and, under **Settings > Resources**, give it at least 4 CPUs and 8 GB of memory.

## 2. Make the images pullable

GitHub keeps new container images private. kind pulls without signing in, so make each package public
once, after its first release has run:

1. Open your GitHub profile > **Packages**.
2. For `saveaahar-api`, `saveaahar-web` and `ai-incident-assistant`: **Package settings** >
   **Change visibility** > **Public**.

## 3. Start it

```bash
git clone https://github.com/Aditig2020/k8s-gitops-platform.git
cd k8s-gitops-platform
make up
make status   # repeat until every application shows Synced and Healthy
```

`make help` lists every command.

## 4. Optional: a local AI model

The assistant works without a model, using built-in rules. For written explanations from a local model:

```bash
brew install ollama
ollama serve &               # leave it running
ollama pull llama3.2:3b
```

The local environment already points the assistant at Ollama on your Mac.

## 5. Optional: Telegram alerts

Run this yourself, with your bot token and chat id. The values stay on your Mac and in the cluster:

```bash
kubectl -n incident-assistant create secret generic telegram \
  --from-literal=bot-token=YOUR_BOT_TOKEN --from-literal=chat-id=YOUR_CHAT_ID
kubectl -n incident-assistant rollout restart deploy/incident-assistant
```

## Clean up

```bash
make down   # deletes the kind cluster and everything in it
```
