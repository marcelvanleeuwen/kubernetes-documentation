# Install and Configure FluxCD

Flux keeps a Kubernetes cluster in sync with a Git repository. You change a file in Git, and Flux applies it to the cluster. This is called GitOps.

I run these commands from my Mac. The examples use my repository `marcelvanleeuwen/gitops` and the folder `clusters/production`. Replace them with your own.

Did you use my [installation script](install_with_script.md)? It runs steps 2 and 5 for you. You still need the Flux CLI from step 3 and the token from step 4.

## 1. Before you start

You need:

- A working Kubernetes cluster with a pod network. See [Install Kubernetes on bare metal](install_kubernetes.md) and [Configure cluster networking](configure_cluster_networking.md).
- Admin access to the cluster.
- Homebrew, Git and [kubectl](install_kubectl_on_management_machine.md) on your Mac.
- A GitHub account.

You do not install anything on the nodes yourself.

## 2. Connect your Mac to the cluster

Skip this step if kubectl already works on your Mac.

Copy the config from your control-plane node. Replace `USER` and `SERVER_IP` with your own. If `homelab.yaml` already exists, choose another name.

```bash
mkdir -p "$HOME/.kube"
scp USER@SERVER_IP:~/.kube/config "$HOME/.kube/homelab.yaml"
chmod 600 "$HOME/.kube/homelab.yaml"
export KUBECONFIG="$HOME/.kube/homelab.yaml"
```

The `export` only works in the current terminal. Add the line to `~/.zshrc` to use it in every new terminal.

This file gives admin access to your cluster. Do not put it in Git.

Check the connection:

```bash
kubectl config current-context
kubectl get nodes
kubectl get pods -A
```

The nodes should show `Ready`. The Flannel and CoreDNS pods should be running.

## 3. Install the Flux CLI

```bash
brew install fluxcd/tap/flux
flux --version
flux check --pre
```

`flux check --pre` checks if your cluster can run Flux. Fix any errors before you continue.

## 4. Prepare GitHub

Create a private repository named `gitops`, or use one you already have.

Then create a [fine-grained token](https://github.com/settings/personal-access-tokens/new):

1. Give it a name and an expiration date.
2. Select your account as the **Resource owner**.
3. Under **Repository access**, select only `gitops`.
4. Set **Administration** to **Read and write**.
5. Set **Contents** to **Read and write**.
6. Click **Generate token** and copy it. GitHub shows it only once.

Flux uses this token once, to add its files and an SSH deploy key to the repository. After that, the cluster uses the deploy key.

## 5. Install Flux

```bash
flux bootstrap github \
  --owner=marcelvanleeuwen \
  --repository=gitops \
  --branch=main \
  --path=clusters/production \
  --personal \
  --token-auth=false
```

Paste the token when Flux asks for it and press **Enter**. You will not see any characters.

| Option | Meaning |
|---|---|
| `--owner` | Your GitHub username |
| `--repository` | The name of the repository |
| `--branch` | The branch Flux follows |
| `--path` | The folder for this cluster |
| `--personal` | The repository belongs to a personal account, not an organization |
| `--token-auth=false` | Use an SSH deploy key instead of the token |

Flux applies everything in the `--path` folder. Use a different folder for each cluster.

Flux creates the folder if it does not exist and adds these files:

```text
gitops/
└── clusters/
    └── production/
        └── flux-system/
            ├── gotk-components.yaml
            ├── gotk-sync.yaml
            └── kustomization.yaml
```

## 6. Check Flux

```bash
flux check
flux get sources git
flux get kustomizations
```

`READY` should show `True`. If it does not, look at the errors:

```bash
flux logs --level=error
kubectl get events -n flux-system --sort-by=.lastTimestamp
```

## 7. Add the SOPS key

Skip this step if you do not use SOPS to encrypt secrets in your repository.

Flux needs your private age key to read the secrets. Replace the path with your own key file. Do not put this file in Git.

```bash
kubectl create secret generic sops-age \
  --namespace=flux-system \
  --from-file=age.agekey=/path/to/age.agekey
flux reconcile kustomization flux-system --with-source
```

The name `sops-age` must be the same as `decryption.secretRef.name` in your Flux Kustomization.

## 8. Make your first change

Test Flux by creating a namespace from Git.

Clone the repository:

```bash
brew install gh
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
gh repo clone marcelvanleeuwen/gitops
cd gitops
```

If you already have a clone, open that folder and get the new files:

```bash
git switch main
git pull --ff-only origin main
```

Create `clusters/production/demo-namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: gitops-demo
```

Create `clusters/production/kustomization.yaml`. If the file already exists, only add the `demo-namespace.yaml` line.

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ./flux-system
  - ./demo-namespace.yaml
```

Keep the `./flux-system` line. Flux needs it to manage itself.

Check the files, then push them:

```bash
kubectl kustomize ./clusters/production
git add clusters/production/demo-namespace.yaml clusters/production/kustomization.yaml
git commit -m "Add demo namespace"
git push origin main
```

Flux checks Git on a schedule. To apply the change now:

```bash
flux reconcile kustomization flux-system --with-source
kubectl get namespace gitops-demo
```

From now on, make your changes in Git. Flux can undo changes you make directly in the cluster. If you remove a file from Git, Flux can also delete that resource from the cluster.

## 9. Problems

### Connection refused on localhost:8080

kubectl does not know which cluster to use. Set your config again:

```bash
export KUBECONFIG="$HOME/.kube/homelab.yaml"
kubectl get nodes
```

### Invalid header field value for Authorization

The token contains a wrong character, often a line break. Copy it again and restart step 5. If you set `GITHUB_TOKEN` before, remove it first:

```bash
unset GITHUB_TOKEN
```

### 403 Permission denied

If you see this in step 5, check the repository and permissions of your token. If you see it with `git push`, log in to GitHub again:

```bash
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
```

### Secret "sops-age" not found

Flux cannot read your encrypted secrets. Add the key from step 7.

### Flux pods stay Pending

Look under `Events` for the reason:

```bash
kubectl get pods -n flux-system
kubectl describe pod POD_NAME -n flux-system
```

On a cluster with only a control-plane node, the control-plane taint can block the pods. Add a worker, or allow normal workloads on the control-plane node:

```bash
kubectl taint node NODE_NAME node-role.kubernetes.io/control-plane:NoSchedule-
```

## 10. Remove Flux

Check that you are using the right cluster first:

```bash
kubectl config current-context
flux uninstall --namespace=flux-system
```

Your apps keep running, but Flux no longer updates them. The files and deploy key on GitHub stay there.

## References

- [Flux: Installation](https://fluxcd.io/flux/installation/)
- [Flux: GitHub bootstrap](https://fluxcd.io/flux/installation/bootstrap/github/)
- [Flux: Kustomizations](https://fluxcd.io/flux/components/kustomize/kustomizations/)
- [Flux: SOPS](https://fluxcd.io/flux/guides/mozilla-sops/)
- [Flux: Uninstall](https://fluxcd.io/flux/installation/uninstall/)
