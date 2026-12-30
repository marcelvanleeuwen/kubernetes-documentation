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

## References

- [Install and set up kubectl on macOS](https://kubernetes.io/docs/tasks/tools/install-kubectl-macos/)
- [kubectl shell completion](https://kubernetes.io/docs/tasks/tools/install-kubectl-macos/#enable-shell-autocompletion)
- [kubectl on Homebrew](https://formulae.brew.sh/formula/kubernetes-cli)
