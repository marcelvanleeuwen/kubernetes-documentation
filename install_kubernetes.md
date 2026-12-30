# Install Kubernetes on bare metal

## Before you start

- A compatible Linux host. This guide uses Ubuntu Server 26.04 LTS.
- 4GB or more RAM
- 2 CPUs or more for control plane machines
- Full network connectivity
- Unique hostname, MAC address
- Required Kubernetes ports must be open between the control-plane and worker nodes

## Operating system

Ubuntu Server 26.04 LTS

### Install Ubuntu Server:

Prepare every control-plane and worker node with these steps before creating or joining the cluster.

- Install Ubuntu Server
- Configure a static IP address during installation
- Set the timezone

  ```sh
  sudo timedatectl set-timezone Europe/Amsterdam
  ```

- Reboot
- Login
- Update Ubuntu Server

### Update Ubuntu Server:

```sh
sudo apt-get update && sudo apt-get upgrade -y
```
Reboot the node if a kernel update was installed.

### Set hostname:

```sh
sudo hostnamectl set-hostname "new-hostname"
```
*example: k8s-cp-1*

Check the hostname

```sh
hostname
```

### Disable Linux Swap:

```sh
sudo swapoff -a
```
```sh
sudo sed -i '/\sswap\s/ s/^\(.*\)$/#\1/g' /etc/fstab
```
```sh
swapon --show
```
If the command returns no output, swap is disabled successfully.

### Prepare the container runtime

Load these kernel modules and make sure they load again after a reboot.

```sh
echo -e "overlay\nbr_netfilter" | sudo tee /etc/modules-load.d/containerd.conf > /dev/null
```

```sh
sudo modprobe overlay
```

```sh
sudo modprobe br_netfilter
```

### Set network parameters

These settings stay in place after a reboot:

```sh
echo -e "net.bridge.bridge-nf-call-iptables = 1\nnet.ipv4.ip_forward = 1\nnet.bridge.bridge-nf-call-ip6tables = 1" | sudo tee /etc/sysctl.d/99-kubernetes-cri.conf > /dev/null
```

### Apply the settings without rebooting

```sh
sudo sysctl --system
```

### Install containerd:

```sh
sudo apt-get update
sudo apt-get install -y containerd
```

### Configure containerd:

Check whether `SystemdCgroup` is set to `true`.

```sh
sudo containerd config dump | grep SystemdCgroup
```

If the output does not show `SystemdCgroup = true`, run:

```sh
sudo mkdir -p /etc/containerd
```
```sh
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
```
```sh
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
```

Kubernetes uses the CRI plugin to communicate with containerd. Make sure this plugin is enabled.

Check the disabled plugins:

```sh
sudo containerd config dump | grep disabled_plugins
```

If `cri` appears in the list, remove only that entry from `disabled_plugins` in `/etc/containerd/config.toml`:

```sh
sudo nano /etc/containerd/config.toml
```

Keep any other entries. Restart containerd using the commands below.

Enable and restart containerd, then check the settings.

```sh
sudo systemctl enable containerd
sudo systemctl restart containerd
```

```sh
sudo containerd config dump | grep SystemdCgroup
```

### Add Kubernetes repository:

This guide uses Kubernetes v1.38. For another minor version, change the version in the repository URLs below.

```sh
sudo apt-get install -y ca-certificates curl gpg
```
```sh
sudo mkdir -p -m 755 /etc/apt/keyrings
```
```sh
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.38/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
```
```sh
echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.38/deb/ /' | sudo tee /etc/apt/sources.list.d/kubernetes.list
```

Check that the repository was added:

```sh
cat /etc/apt/sources.list.d/kubernetes.list
```

*example: deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.38/deb/ /*

Update the package index.

```sh
sudo apt update
```

### Install Kubernetes packages:

```sh
sudo apt install -y kubelet kubeadm kubectl
```
```sh
sudo apt-mark hold kubelet kubeadm kubectl
```
```sh
sudo systemctl enable --now kubelet
```
Run the following command only on the first control-plane node.
```sh
sudo kubeadm init --pod-network-cidr=10.244.0.0/16
```
The pod network CIDR 10.244.0.0/16 is used by Flannel. Do not use a range that overlaps with your local network.

After setup, kubeadm shows a `kubeadm join` command. Save it to add worker nodes later. The token expires after 24 hours. If it expires, create a new join command on the control-plane node.

On the control-plane node, configure kubectl for your regular user.

```sh
mkdir -p $HOME/.kube
```
```sh
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
```
```sh
sudo chown $(id -u):$(id -g) $HOME/.kube/config
```

If you are logged in as root, set this environment variable instead:

```sh
export KUBECONFIG=/etc/kubernetes/admin.conf
```

*example: error: error loading config file "/etc/kubernetes/admin.conf": open /etc/kubernetes/admin.conf: permission denied*

If you accidentally set KUBECONFIG as a regular user, you may get a permission error. Remove it with:

```sh
unset KUBECONFIG
```

Install Flannel by following the [Configure cluster networking](configure_cluster_networking.md#install-the-flannel-cni-plugin) guide, then continue with adding worker nodes.

### Add a worker node to the cluster:

Complete all node preparation steps on the worker node before joining it to the cluster.

If you saved the kubeadm join command displayed during kubeadm init, use that command on the worker node.

If you no longer have the command, or if its token has expired, generate a new join command on the control-plane node:

```sh
sudo kubeadm token create --print-join-command
```
Copy the generated kubeadm join command and run it on the worker node to add it to the cluster.

On the control-plane node or your management computer, check that the worker joined:

```sh
kubectl get nodes
```

## References

- [Installing kubeadm](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/)
- [Creating a cluster with kubeadm](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/)
- [Container runtimes](https://kubernetes.io/docs/setup/production-environment/container-runtimes/)
- [Flannel installation](https://github.com/flannel-io/flannel#deploying-flannel-manually)
