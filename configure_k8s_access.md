# Configure Kubernetes Access on macOS

Copy the Kubernetes config from your server to your Mac, then check that kubectl can connect.

## Before you start

You need:
- kubectl installed on your Mac.
- SSH access to the server. This example uses `192.168.8.201`.
- A working `~/.kube/config` file in the server user's home folder.

## Create the local folder

Create `.kube` in your home folder to store the config:

```sh
mkdir -p ~/.kube
```

## Copy the config

Copy the file from the server to your Mac. Replace the username and IP address with your own:

```sh
scp sysopmarcel@192.168.8.201:~/.kube/config ~/.kube/config
```

## Set file permissions

Allow only your user account to read and change the file:

```sh
chmod 600 ~/.kube/config
```

## Check the connection

List the cluster nodes and their status:

```sh
kubectl get nodes
```
If the connection works, you will see the nodes. Healthy nodes normally show `Ready`.
