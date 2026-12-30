# Install the cluster with a script

[k8s-cluster.sh](k8s-cluster.sh) runs the steps from the [installation](install_kubernetes.md) and [networking](configure_cluster_networking.md) guides for you. You run it on your Mac, and it sets up the nodes over SSH.

It creates a cluster with one control-plane node and any number of workers. Without workers, it allows workloads on the control-plane node.

## Before you start

- Install Ubuntu Server on every node, with a static IP address and SSH access.
- Use the same user on every node. It needs sudo rights and the same password, or sudo without a password.
- Open the required Kubernetes ports between the nodes. The script does not change your firewall.
- [Install kubectl](install_kubectl_on_management_machine.md) on your Mac.

## Enter your values

```sh
./k8s-cluster.sh configure
```

The script asks for the name and IP address of each node, the first and last MetalLB address, and your other settings. It saves them in `cluster.conf`. Run it again or edit the file to change a value. Git ignores this file.

*example:*

```sh
CONTROL_PLANE="k8s-cp-1=192.168.8.201"
WORKERS="k8s-worker-1=192.168.8.202 k8s-worker-2=192.168.8.203"
METALLB_RANGE="192.168.8.220-192.168.8.229"
```

Use the static IP addresses you set when you installed Ubuntu. The script does not change the IP address of a node.

Choose a MetalLB range with free addresses outside your DHCP range. If a service in your Git repository asks for a fixed address with `metallb.io/loadBalancerIPs`, that address must be in this range.

## Check the nodes

This checks your values, SSH and sudo without changing the configuration of the nodes:

```sh
./k8s-cluster.sh check
```

## Install the cluster

```sh
./k8s-cluster.sh all
```

The script shows your values and asks for confirmation first. If a step fails, fix the problem and run the same command again. Nodes that are already in the cluster are not prepared or joined again.

You can also run one step at a time. See the list with:

```sh
./k8s-cluster.sh --help
```

## Use the cluster

The access file gets its own name, so your existing `~/.kube/config` stays as it is. Replace `homelab` with your cluster name:

```sh
export KUBECONFIG=~/.kube/homelab.config
kubectl get nodes
```

## Flux

As the last step, the script connects Flux to your GitHub repository. Flux then asks for a GitHub token. Do steps 3 and 4 of [Install and Configure FluxCD](install_flux.md) first. Use step 7 afterwards if your repository has SOPS secrets.

Flux applies everything in `FLUX_PATH` to the new cluster. Use a separate directory for each cluster, so two clusters do not run the same apps or claim the same IP addresses. To skip Flux, set `INSTALL_FLUX="no"` in `cluster.conf`.

## Add a worker later

Add the node to `WORKERS` in `cluster.conf` and run:

```sh
./k8s-cluster.sh prepare
./k8s-cluster.sh join
```

The script does not upgrade or remove a cluster. To start over, see [Reset cluster](reset_cluster.md).
