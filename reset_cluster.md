# Reset Kubernetes cluster

## Before you start

**Warning:** Resetting every node takes the cluster offline. Back up the cluster state and any persistent workload data you need before you start. Check the hostname before running a reset on a node.

If you are resetting a worker in a cluster you want to keep, drain it from a machine that has access to the cluster:

```sh
kubectl drain <node-name> --ignore-daemonsets
```

If the drain stops because of local pod data or an eviction restriction, review the error before continuing.

## Reset the node

Run this on each node you intend to reset:

```sh
sudo kubeadm reset
```

Check the output for errors before continuing. On a control-plane node with stacked etcd, the reset removes that node's local etcd member. If you use external etcd, its data remains in place and may be picked up if you rebuild using the same endpoints.

If you drained a worker from a cluster you are keeping, remove its old Node object after the reset:

```sh
kubectl delete node <node-name>
```

## Clean up leftover configuration

Kubeadm leaves the CNI configuration in `/etc/cni/net.d`. If you are switching CNI plugins, back up that directory if needed, then remove the old configuration on the reset node:

```sh
sudo rm -rf /etc/cni/net.d
```

For leftover network interfaces or other plugin-specific state, follow your CNI plugin's cleanup instructions. Kube-proxy rules can usually stay in place. If you need to remove them, use the cleanup procedure in the kubeadm reset reference below.

Kubeadm also leaves your user's kubeconfig in place. If it contains entries for a cluster you retired, remove those entries and keep any contexts you still use.

## References

- [kubeadm reset](https://kubernetes.io/docs/reference/setup-tools/kubeadm/kubeadm-reset/)
- [kubeadm reset workflow](https://kubernetes.io/docs/reference/setup-tools/kubeadm/implementation-details/#kubeadm-reset-workflow-internal-design)
- [kubectl drain](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_drain/)
