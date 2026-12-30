# Kubectl Cheat Sheet

These are Kubernetes commands I use in my homelab. I keep this list so I can look them up when needed.

- List the available contexts.
```sh
kubectl config get-contexts
```
- Switch to another context.
```sh
kubectl config use-context {cluster}
```
- Set the default namespace.
```sh
kubectl config set-context $(kubectl config current-context) --namespace={namespace}
```
- Create a single pod.
```sh
kubectl run nginx --image={image}
```
 - Creates a kubernetes resource from a yaml file
 ```sh
 kubectl create -f {filename.yaml}
 ```
- Apply a YAML file. Create the resource if it does not exist.
```sh
kubectl apply -f {definition.yaml}
```
- Delete and recreate a resource with force replace.
```sh
kubectl replace --force -f {definition.yaml}
```
- Show the YAML for a pod without creating it.
```sh
kubectl run nginx --image={image} --dry-run=client -o yaml
```
- Save the pod YAML to a file without creating the pod.
```sh
kubectl run redis --image={image} --dry-run=client -o yaml > {filename}.yaml
```
- Create deployment
```sh
kubectl create deployment {name} --image={image}
```
- Creates a deployment, 4 replicas, just outputs it, formats the output as yaml
```sh
kubectl create deployment {name} --image={image} --replicas=4 --dry-run=client -o yaml
```
 - Creates a deployment, 4 replicas, just outputs it, formats the output as YAML, saves the yaml
 ```sh
 kubectl create deployment {name} --image={image} --replicas=4 --dry-run=client -o yaml > {filename}.yaml
 ```
 - Delete pod, replicaset, service, deployment
 ```sh
 kubectl delete pod {name}
 kubectl delete replicaset {name}
 kubectl delete service {name}
 kubectl delete deployment {name}
 ```
- Show pod, deployment, service, replicaset
```sh
 kubectl get pods,deployments,services,replicasets
```
- Get all pods from all namespaces
```sh
kubectl get pods --all-namespaces
```
- Continuously monitor changes
```sh
kubectl get pods --watch
```
- Display more detailed information
```sh
kubectl get pods -o wide
```
- List all the main Kubernetes resources
```sh
kubectl get all
```
- Create object
```sh
kubectl create -f {filename.yaml}
```
- Change the replica count in the cluster. This does not update your local YAML file.
```sh
kubectl scale --replicas={amount} -f {filename.yaml}
```
- Open a ReplicaSet in your editor. This changes the cluster resource, not your local YAML file.
```sh
kubectl edit replicaset {name}
```
- Run pod and declares port
```sh
kubectl run {podname} --image={image} --port=8080
```
- Displays a list of events
```sh
kubectl get events
```
- Forward a local port to a pod. Keep the command running while you use it.
```sh
kubectl port-forward pod/{pod} {port}
```
- Forward a local port to a Service. Keep the command running while you use it.
```sh
kubectl port-forward service/{service-name} [local-port]:[remote-port]
```
- Open a shell inside a pod.
```sh
kubectl exec -it {pod} -- bash
kubectl exec -it {pod-name} -c {container-name} -- bash
```
