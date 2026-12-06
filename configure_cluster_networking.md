# Configure cluster networking

This guide continues the [Kubernetes installation](install_kubernetes.md) with kubeadm. It uses Flannel for pod networking and MetalLB in Layer 2 mode for LoadBalancer services.

## Before you start

Run these commands from a machine with working kubectl access. Check that you are using the right cluster:

```sh
kubectl config current-context
```

The cluster must use `10.244.0.0/16` as its pod network for the Flannel manifest below. If you chose another range, change the network in the manifest before applying it. The pod network must not overlap with your LAN.

Install only one pod network plugin. This guide assumes no other CNI is installed. The nodes need the `br_netfilter` module, the required CNI binaries, and firewall rules that allow the Flannel backend traffic. The installation guide covers the node preparation.

## Install the Flannel CNI plugin

Download a specific release so the same file can be used again later:

```sh
mkdir -p ~/kubernetes-manifests
curl -fL https://github.com/flannel-io/flannel/releases/download/v0.28.11/kube-flannel.yml -o ~/kubernetes-manifests/kube-flannel.yml
kubectl apply -f ~/kubernetes-manifests/kube-flannel.yml
```

Check the Flannel pods and nodes:

```sh
kubectl rollout status daemonset/kube-flannel-ds -n kube-flannel --timeout=180s
kubectl get pods -n kube-flannel
kubectl get nodes
```

Flannel pods should be Running and nodes should become Ready. If they do not, check the pod logs and node configuration before continuing.

## Install MetalLB

MetalLB gives Services of type LoadBalancer an IP address on your LAN. This guide uses the native manifest for a simple Layer 2 setup.

### IPVS mode (only if your cluster uses it)

IPVS stands for IP Virtual Server. It is a Linux feature that kube-proxy can use to send Service traffic to the pods behind it. Other kube-proxy modes include iptables and nftables. You do not need to switch to IPVS for MetalLB.

If your cluster already uses IPVS mode, MetalLB needs `strictARP: true` so other nodes do not answer ARP requests for addresses that MetalLB is advertising. See the [kube-proxy documentation](https://kubernetes.io/docs/reference/networking/virtual-ips/#proxy-mode-ipvs) for more about the modes.

For IPVS, edit the kube-proxy configuration:

```sh
kubectl edit configmap kube-proxy -n kube-system
```

Set `strictARP: true` under `ipvs`, then restart kube-proxy and wait for it:

```sh
kubectl rollout restart daemonset/kube-proxy -n kube-system
kubectl rollout status daemonset/kube-proxy -n kube-system --timeout=180s
```

### Install MetalLB 0.16.2

```sh
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.16.2/config/manifests/metallb-native.yaml
```

If your cluster enforces Pod Security restrictions, the `metallb-system` namespace needs the privileged policy for the speaker pods. See the [MetalLB installation guide](https://metallb.io/installation/).

### Warning: a cluster with only one control-plane node

A kubeadm control-plane node normally has a taint that blocks regular workloads. If you have not added a worker node, the MetalLB controller can stay Pending. The speaker may also wait for the `memberlist` secret, which the controller creates.

Check the pod events and node taints first:

```sh
kubectl describe pods -n metallb-system
kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints
```

If the events show that the control-plane taint is blocking the controller, add a worker node. For a single-node homelab, you can instead allow workloads on the control-plane node by removing that specific taint. Replace `YOUR_NODE_NAME` with your node name:

```sh
kubectl taint node YOUR_NODE_NAME node-role.kubernetes.io/control-plane:NoSchedule-
```

This also allows other workloads on that node. Do not remove unrelated taints. If the command says the taint was not found, check the pod events rather than repeating it. See [control-plane node isolation](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/#control-plane-node-isolation).

### Check that MetalLB is ready

Wait for the controller and speakers before configuring the IP pool:

```sh
kubectl rollout status deployment/controller -n metallb-system --timeout=180s
kubectl rollout status daemonset/speaker -n metallb-system --timeout=180s
kubectl get pods -n metallb-system
```

**Continue only when the controller and speaker pods are ready.** If the wait commands time out, check their Events. Applying the IP pool before the controller is ready can cause a webhook `connection refused` error. If you already hit that error, retry the configuration after MetalLB is ready.

Check the installed controller image:

```sh
kubectl get deployment controller -n metallb-system -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

## Configure a MetalLB IP address pool

Choose unused addresses on your LAN, outside DHCP and any other reserved addresses. The range below is an example. Replace it with addresses that are free on your own network. Do not copy your whole LAN subnet into the pool.

Create the configuration file:

```sh
nano ~/kubernetes-manifests/metallb-config.yaml
```

```yaml
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: lan-pool
  namespace: metallb-system
spec:
  addresses:
    - "192.168.5.220-192.168.5.229"
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: lan-advertisement
  namespace: metallb-system
spec:
  ipAddressPools:
    - lan-pool
```

Save the file and apply it:

```sh
kubectl apply -f ~/kubernetes-manifests/metallb-config.yaml
kubectl get ipaddresspools,l2advertisements -n metallb-system
```

The output should show `lan-pool` and `lan-advertisement`. MetalLB uses the pool to assign addresses and the L2 advertisement to make them reachable on your LAN.

## Test MetalLB with an example service

Use these names only if you do not already have an nginx deployment or service in the current namespace:

```sh
kubectl create deployment nginx --image=nginx
kubectl expose deployment nginx --type=LoadBalancer --port=80
kubectl get service nginx --watch
```

Wait until EXTERNAL-IP shows an address from `lan-pool`, then stop watching with Ctrl+C. Open `http://EXTERNAL-IP` in your browser, replacing EXTERNAL-IP with the assigned address. This checks that the service is reachable, not just that an address was assigned.

Remove the test resources afterwards:

```sh
kubectl delete service nginx
kubectl delete deployment nginx
```

## Optional: remove Flannel

This is not part of the installation. Removing Flannel interrupts pod networking. Only do this when you intend to remove the CNI or rebuild the cluster.

Use the same manifest you installed:

```sh
kubectl delete -f ~/kubernetes-manifests/kube-flannel.yml
```

## References

- [Flannel installation](https://github.com/flannel-io/flannel#deploying-flannel-manually)
- [MetalLB installation](https://metallb.io/installation/)
- [MetalLB configuration](https://metallb.io/configuration/)
