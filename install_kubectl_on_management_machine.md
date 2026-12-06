# Install kubectl on management machine

## Install kubectl on macOS

Run these commands on your Mac to install kubectl and check its version.

```sh
brew install kubectl
```
```sh
kubectl version --client
```

## Set up your shell

Check which shell you use:

```sh
echo $SHELL
```

If you use zsh, add command completion:

```sh
echo 'source <(kubectl completion zsh)' >> ~/.zshrc
source ~/.zshrc
```

Add `k` as a short name for `kubectl`:

```sh
echo 'alias k=kubectl' >> ~/.zshrc
source ~/.zshrc
```
