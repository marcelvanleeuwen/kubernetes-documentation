# Tips & Tricks

### Set a node role label

```sh
kubectl label node k8s-worker node-role.kubernetes.io/worker=worker
```

### Create a join command

Run this on the control-plane node:

```sh
kubeadm token create --print-join-command --ttl 0
```

Run the resulting command on the node you want to add.

### Install Homebrew

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

```sh
#Homebrew pad toevoegen (voor ARM Macs = Apple Silicon)
eval "$(/opt/homebrew/bin/brew shellenv)"
```

### Add a kubectl alias

Add this to `~/.zshrc`:

```sh
alias k='kubectl'
```

#### Show the etcd configuration

```sh
sudo cat /etc/kubernetes/manifests/etcd.yaml
```

#### Show the kube-scheduler configuration

```sh
sudo cat /etc/kubernetes/manifests/kube-scheduler.yaml
```

#### Show the kube-controller-manager configuration

```sh
sudo cat /etc/kubernetes/manifests/kube-controller-manager.yaml
```

#### Check whether kubelet is running

```sh
ps aux | grep kubelet
```
