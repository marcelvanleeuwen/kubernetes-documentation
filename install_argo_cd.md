# Install Argo CD

## Install the command-line tool

On your Mac, run:

```sh
brew install argocd
```

## Install Argo CD in the cluster

```sh
kubectl create namespace argocd
```
```sh
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

## Connect to Argo CD

Use port forwarding to connect from your computer without exposing the service on the network:

```sh
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Argo CD creates an initial password for the `admin` account. It is stored in the `argocd-initial-admin-secret` Secret in the `argocd` namespace. Show it with:

```sh
argocd admin initial-password -n argocd
```

Log in from the terminal:

```sh
argocd login localhost:8080 --insecure
```

## Add a repository

Replace the example repository address and key path with your own:

```sh
argocd repo add git@github.com:repo/repo.git --ssh-private-key-path ~/.ssh/id_ed25519 --upsert
```
