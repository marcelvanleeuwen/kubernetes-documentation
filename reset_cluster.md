# Reset Kubernetes cluster

**Warning:** These commands permanently remove the node's Kubernetes configuration and local workload data.

### Reset the nodes

Run these steps on each control-plane and worker node you want to reset:

```sh
sudo kubeadm reset -f
```

```sh
sudo systemctl stop kubelet
```

```sh
sudo rm -rf /etc/kubernetes
```

```sh
sudo rm -rf /var/lib/etcd
```

The command above removes etcd data. Run it only on control-plane nodes, where that data is stored.

```sh
sudo rm -rf /var/lib/kubelet
```

```sh
sudo rm -rf /var/lib/cni
```
```sh
sudo rm -rf /etc/cni
```

```sh
sudo rm -rf $HOME/.kube
```

### Remove the CNI network interfaces

```sh
sudo ip link delete cni0 2>/dev/null
```

```sh
sudo ip link delete flannel.1 2>/dev/null
```

```sh
sudo ip link delete kube-ipvs0 2>/dev/null
```

### Clear iptables rules

**Warning:** These commands remove all iptables rules on the node, including rules used by other services.

```sh
sudo iptables -F
```

```sh
sudo iptables -t nat -F
```

```sh
sudo iptables -t mangle -F
```

```sh
sudo iptables -X
```

### Reboot each node

```sh
sudo reboot
```
