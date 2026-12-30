#!/usr/bin/env bash
#
# Install a kubeadm cluster with Flannel and MetalLB, following the guides in
# this repository. Run it on your management machine; it reaches the nodes
# over SSH. See install_with_script.md.
#
# Works with the bash 3.2 that ships with macOS.

set -euo pipefail

SCRIPT_PATH="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
CONFIG_FILE="$(dirname "$SCRIPT_PATH")/cluster.conf"
ASSUME_YES=no
SUDO_PASSWORD=""
SSH_DIR=""

# Defaults. The values in cluster.conf override these.
CLUSTER_NAME="homelab"
SSH_USER="$(id -un)"
CONTROL_PLANE=""
WORKERS=""
TIMEZONE="Europe/Amsterdam"
UPGRADE_PACKAGES="yes"
KUBERNETES_VERSION="1.38"
POD_CIDR="10.244.0.0/16"
FLANNEL_VERSION="0.28.11"
INSTALL_METALLB="yes"
METALLB_VERSION="0.16.2"
METALLB_RANGE=""
INSTALL_FLUX="yes"
FLUX_GITHUB_OWNER="marcelvanleeuwen"
FLUX_GITHUB_REPOSITORY="gitops"
FLUX_BRANCH="main"
FLUX_PATH="clusters/production"

usage() {
  cat <<USAGE
Usage: ./k8s-cluster.sh [--config FILE] [--yes] COMMAND

Commands:
  configure   Ask for your cluster values and save them in cluster.conf
  check       Check the values, SSH and sudo; changes nothing
  all         Run all installation steps below, in order

Separate steps:
  prepare     Prepare all nodes (swap, containerd, Kubernetes packages)
  init        Create the cluster on the control-plane node
  kubeconfig  Copy the cluster access file to this machine
  flannel     Install the Flannel pod network
  join        Add the worker nodes
  metallb     Install and configure MetalLB
  flux        Install Flux CD and connect it to your GitHub repository

Options:
  --config FILE  Use another file instead of cluster.conf
  --yes          Do not ask for confirmation
USAGE
}

step() { printf '\n==> %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Values and validation
# ---------------------------------------------------------------------------

node_name() { printf '%s' "${1%%=*}"; }
node_ip()   { printf '%s' "${1#*=}"; }

matches() { [[ "$1" =~ $2 ]]; }

valid_ip() {
  local octet
  matches "$1" '^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){3}$' || return 1
  for octet in ${1//./ }; do
    [ "$octet" -le 255 ] || return 1
  done
}

ip_to_int() {
  local a b c d
  IFS=. read -r a b c d <<<"$1"
  echo $(( (a << 24) + (b << 16) + (c << 8) + d ))
}

valid_hostname() { matches "$1" '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$'; }

valid_count() { matches "$1" '^[0-9]{1,2}$'; }

valid_node() {
  case "$1" in *=*) ;; *) return 1 ;; esac
  valid_hostname "$(node_name "$1")" && valid_ip "$(node_ip "$1")"
}

valid_yes_no() { [ "$1" = yes ] || [ "$1" = no ]; }

validate_config() {
  local node ip size mask net first last number seen=" "

  matches "$CLUSTER_NAME" '^[a-z0-9][a-z0-9-]*$' || die "CLUSTER_NAME: use lowercase letters, digits and hyphens."
  matches "$SSH_USER" '^[a-z_][a-z0-9_-]*$' || die "SSH_USER is not a valid Linux username: $SSH_USER"
  matches "$TIMEZONE" '^[A-Za-z0-9_+/-]+$' || die "TIMEZONE is not valid: $TIMEZONE"
  matches "$KUBERNETES_VERSION" '^1\.[0-9]+$' || die "KUBERNETES_VERSION must look like 1.38."
  matches "$FLANNEL_VERSION" '^[0-9]+\.[0-9]+\.[0-9]+$' || die "FLANNEL_VERSION must look like 0.28.11."
  matches "$METALLB_VERSION" '^[0-9]+\.[0-9]+\.[0-9]+$' || die "METALLB_VERSION must look like 0.16.2."
  valid_yes_no "$UPGRADE_PACKAGES" || die "UPGRADE_PACKAGES must be yes or no."
  valid_yes_no "$INSTALL_METALLB" || die "INSTALL_METALLB must be yes or no."
  valid_yes_no "$INSTALL_FLUX" || die "INSTALL_FLUX must be yes or no."
  if [ "$INSTALL_FLUX" = yes ]; then
    matches "$FLUX_GITHUB_OWNER" '^[A-Za-z0-9-]+$' || die "FLUX_GITHUB_OWNER is not a valid GitHub username."
    matches "$FLUX_GITHUB_REPOSITORY" '^[A-Za-z0-9._-]+$' || die "FLUX_GITHUB_REPOSITORY: use only the repository name."
    matches "$FLUX_BRANCH" '^[A-Za-z0-9._/-]+$' || die "FLUX_BRANCH is not valid: $FLUX_BRANCH"
    matches "$FLUX_PATH" '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$' || die "FLUX_PATH must look like clusters/production."
  fi

  matches "$POD_CIDR" '^[0-9.]+/[0-9]+$' && valid_ip "${POD_CIDR%/*}" || die "POD_CIDR must look like 10.244.0.0/16."
  size="${POD_CIDR#*/}"
  # Flannel gives every node a /24 from this range.
  matches "$size" '^[0-9]{1,2}$' && [ "$((10#$size))" -ge 8 ] && [ "$((10#$size))" -le 22 ] \
    || die "POD_CIDR must have a size between /8 and /22."
  size=$((10#$size))
  mask=$(( (0xFFFFFFFF << (32 - size)) & 0xFFFFFFFF ))
  net=$(ip_to_int "${POD_CIDR%/*}")
  [ $((net & mask)) -eq "$net" ] || die "POD_CIDR must start at the first address of the network."

  first=0; last=0
  if [ "$INSTALL_METALLB" = yes ]; then
    matches "$METALLB_RANGE" '^[0-9.]+-[0-9.]+$' && valid_ip "${METALLB_RANGE%-*}" && valid_ip "${METALLB_RANGE#*-}" \
      || die "METALLB_RANGE must look like 192.168.8.220-192.168.8.229."
    first=$(ip_to_int "${METALLB_RANGE%-*}")
    last=$(ip_to_int "${METALLB_RANGE#*-}")
    [ "$first" -le "$last" ] || die "METALLB_RANGE: the first address is higher than the last."
    [ "$last" -lt "$net" ] || [ "$first" -gt $((net | (~mask & 0xFFFFFFFF))) ] \
      || die "METALLB_RANGE overlaps with POD_CIDR."
  fi

  for node in "$CONTROL_PLANE" $WORKERS; do
    valid_node "$node" || die "Invalid node '$node'. Use hostname=ip-address, for example k8s-cp-1=192.168.8.201."
    ip="$(node_ip "$node")"
    case "$seen" in
      *" $(node_name "$node") "*|*" $ip "*) die "Hostname or IP address used twice: $node" ;;
    esac
    seen="$seen$(node_name "$node") $ip "
    number=$(ip_to_int "$ip")
    [ $((number & mask)) -ne "$net" ] || die "POD_CIDR overlaps with node $node. Choose another pod network."
    if [ "$INSTALL_METALLB" = yes ] && [ "$number" -ge "$first" ] && [ "$number" -le "$last" ]; then
      die "METALLB_RANGE contains the address of node $node."
    fi
  done
}

load_config() {
  [ -f "$CONFIG_FILE" ] || die "$CONFIG_FILE not found. Run './k8s-cluster.sh configure' first."
  # shellcheck disable=SC1090
  . "$CONFIG_FILE"
  validate_config
  KUBECONFIG_FILE="$HOME/.kube/$CLUSTER_NAME.config"
}

# ask VARIABLE "question": offers the current value as the default
ask() {
  local current="${!1}" answer
  read -r -p "$2${current:+ [$current]}: " answer || die "No input."
  printf -v "$1" '%s' "${answer:-$current}"
}

# ask_valid VARIABLE "question" CHECK: repeats the question until CHECK accepts it
ask_valid() {
  local previous="${!1}"
  while true; do
    ask "$1" "$2"
    if "$3" "${!1}"; then return; fi
    echo "  Not valid: '${!1}'. Try again."
    printf -v "$1" '%s' "$previous"
  done
}

# Ask for the name and IP address of every node.
ask_nodes() {
  local name ip count number node
  local current=()

  name="$(node_name "$CONTROL_PLANE")"; name="${name:-k8s-cp-1}"
  ip="$(node_ip "$CONTROL_PLANE")"
  ask_valid name "Control-plane hostname" valid_hostname
  ask_valid ip "Control-plane IP address" valid_ip
  CONTROL_PLANE="$name=$ip"

  # shellcheck disable=SC2206
  current=($WORKERS)
  count=${#current[@]}
  ask_valid count "Number of workers (0 for a single-node cluster)" valid_count
  WORKERS=""
  for ((number = 1; number <= 10#$count; number++)); do
    node="${current[number-1]:-}"
    name="$(node_name "$node")"; name="${name:-k8s-worker-$number}"
    ip="$(node_ip "$node")"
    ask_valid name "Worker $number hostname" valid_hostname
    ask_valid ip "Worker $number IP address" valid_ip
    WORKERS="${WORKERS:+$WORKERS }$name=$ip"
  done
}

configure() {
  local save first last
  # shellcheck disable=SC1090
  if [ -f "$CONFIG_FILE" ]; then . "$CONFIG_FILE"; fi

  echo "Press Enter to keep the value between brackets."
  echo
  ask CLUSTER_NAME "Cluster name"
  ask SSH_USER "SSH user on the nodes (needs sudo)"
  echo "Use the static IP addresses you set when you installed Ubuntu on the nodes."
  ask_nodes
  ask TIMEZONE "Timezone"
  ask UPGRADE_PACKAGES "Update Ubuntu packages on the nodes (yes/no)"
  ask KUBERNETES_VERSION "Kubernetes minor version"
  ask POD_CIDR "Pod network, must not overlap with your LAN"
  ask INSTALL_METALLB "Install MetalLB (yes/no)"
  if [ "$INSTALL_METALLB" = yes ]; then
    echo "MetalLB gives your services an IP address from this range."
    echo "Choose free LAN addresses outside your DHCP range."
    first="${METALLB_RANGE%-*}"
    last="${METALLB_RANGE#*-}"
    ask_valid first "First MetalLB IP address" valid_ip
    ask_valid last "Last MetalLB IP address" valid_ip
    METALLB_RANGE="$first-$last"
  fi
  ask INSTALL_FLUX "Install Flux CD (yes/no)"
  if [ "$INSTALL_FLUX" = yes ]; then
    ask FLUX_GITHUB_OWNER "GitHub username"
    ask FLUX_GITHUB_REPOSITORY "GitHub repository"
    ask FLUX_BRANCH "Branch"
    echo "Flux applies everything in this directory. Use a separate one for each cluster."
    ask FLUX_PATH "Directory for this cluster"
  fi

  validate_config

  echo
  show_plan
  read -r -p "Save to $CONFIG_FILE? [Y/n] " save || die "No input."
  case "$save" in ""|y|Y|yes) ;; *) die "Not saved." ;; esac

  cat > "$CONFIG_FILE" <<CONF
# Values for k8s-cluster.sh. Edit this file or run: ./k8s-cluster.sh configure

CLUSTER_NAME="$CLUSTER_NAME"

# User with sudo rights on every node
SSH_USER="$SSH_USER"

# Nodes as hostname=ip. Separate workers with spaces; leave empty for one node.
CONTROL_PLANE="$CONTROL_PLANE"
WORKERS="$WORKERS"

TIMEZONE="$TIMEZONE"
UPGRADE_PACKAGES="$UPGRADE_PACKAGES"

KUBERNETES_VERSION="$KUBERNETES_VERSION"

# Must not overlap with your LAN
POD_CIDR="$POD_CIDR"
FLANNEL_VERSION="$FLANNEL_VERSION"

# Free LAN addresses outside DHCP
INSTALL_METALLB="$INSTALL_METALLB"
METALLB_VERSION="$METALLB_VERSION"
METALLB_RANGE="$METALLB_RANGE"

# Flux applies everything in FLUX_PATH. Use a separate directory per cluster.
INSTALL_FLUX="$INSTALL_FLUX"
FLUX_GITHUB_OWNER="$FLUX_GITHUB_OWNER"
FLUX_GITHUB_REPOSITORY="$FLUX_GITHUB_REPOSITORY"
FLUX_BRANCH="$FLUX_BRANCH"
FLUX_PATH="$FLUX_PATH"
CONF
  echo "Saved. Next: ./k8s-cluster.sh check"
}

show_plan() {
  cat <<PLAN
Cluster:        $CLUSTER_NAME (Kubernetes $KUBERNETES_VERSION)
SSH user:       $SSH_USER
Control plane:  $CONTROL_PLANE
Workers:        ${WORKERS:-none; workloads will be allowed on the control plane}
Timezone:       $TIMEZONE
Update Ubuntu:  $UPGRADE_PACKAGES
Pod network:    $POD_CIDR (Flannel $FLANNEL_VERSION)
MetalLB:        $([ "$INSTALL_METALLB" = yes ] && echo "$METALLB_RANGE ($METALLB_VERSION)" || echo no)
Flux CD:        $([ "$INSTALL_FLUX" = yes ] && echo "$FLUX_GITHUB_OWNER/$FLUX_GITHUB_REPOSITORY, branch $FLUX_BRANCH, $FLUX_PATH" || echo no)

PLAN
}

# ---------------------------------------------------------------------------
# SSH
# ---------------------------------------------------------------------------

cleanup() {
  local node
  if [ -n "$SSH_DIR" ]; then
    for node in "$CONTROL_PLANE" $WORKERS; do
      ssh -o ControlPath="$SSH_DIR/%C" -O exit "$SSH_USER@$(node_ip "$node")" >/dev/null 2>&1 || true
    done
    rm -rf "$SSH_DIR"
  fi
}

# One shared connection per node, so SSH asks for a password at most once.
remote() {
  local ip="$1"; shift
  ssh -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ControlMaster=auto \
    -o ControlPath="$SSH_DIR/%C" -o ControlPersist=10m "$SSH_USER@$ip" "$@"
}

# The sudo password goes over stdin, so it never shows up in a process list.
remote_sudo() {
  local ip="$1"; shift
  if [ -n "$SUDO_PASSWORD" ]; then
    printf '%s\n' "$SUDO_PASSWORD" | remote "$ip" "sudo -S $*"
  else
    remote "$ip" "sudo -n $*" </dev/null
  fi
}

connect() {
  local node ip
  # A short path: macOS limits the length of socket paths.
  SSH_DIR="$(mktemp -d /tmp/k8s-ssh.XXXXXX)"
  trap cleanup EXIT

  step "Checking SSH and sudo"
  for node in "$CONTROL_PLANE" $WORKERS; do
    ip="$(node_ip "$node")"
    remote "$ip" true </dev/null || die "Cannot connect to $SSH_USER@$ip."
    if ! remote "$ip" 'sudo -k; sudo -n true' </dev/null >/dev/null 2>&1; then
      if [ -z "$SUDO_PASSWORD" ]; then
        read -r -s -p "sudo password for $SSH_USER (the same on all nodes): " SUDO_PASSWORD </dev/tty
        echo
      fi
      remote_sudo "$ip" true >/dev/null 2>&1 || die "sudo failed on $node. Check the password and sudo rights."
    fi
    info "$node: OK"
  done
}

# Copy this script to a node and run one of its internal node-* commands.
run_on_node() {
  local ip="$1" dir status=0; shift
  dir="$(remote "$ip" 'mktemp -d' </dev/null)"
  matches "$dir" '^/[A-Za-z0-9._/-]+$' || die "Could not create a temporary folder on $ip."
  remote "$ip" "cat > $dir/k8s-cluster.sh" < "$SCRIPT_PATH"
  remote_sudo "$ip" "bash $dir/k8s-cluster.sh $*" || status=$?
  remote "$ip" "rm -rf $dir" </dev/null || true
  [ "$status" -eq 0 ] || die "The step failed on $ip. See the output above."
}

# ---------------------------------------------------------------------------
# Steps that run on a node, as root
# ---------------------------------------------------------------------------

node_check() {
  local memory cpus
  memory=$(awk '/^MemTotal/ {print int($2 / 1024)}' /proc/meminfo)
  cpus=$(nproc)
  # shellcheck disable=SC1091
  info "$(. /etc/os-release; echo "$PRETTY_NAME"), $cpus CPU(s), $memory MB RAM"
  command -v apt-get >/dev/null || die "This script needs Ubuntu or another system with apt."
  # A 4 GB machine reports slightly less than 4096 MB.
  # kubeadm refuses to create a cluster with less than 1700 MB.
  if [ "$1" = control-plane ] && [ "$memory" -lt 1700 ]; then
    die "A control-plane node needs at least 1700 MB RAM; 4 GB is recommended."
  fi
  [ "$memory" -ge 3500 ] || warn "Less than 4 GB RAM."
  if [ "$1" = control-plane ] && [ "$cpus" -lt 2 ]; then die "A control-plane node needs at least 2 CPUs."; fi
  if [ -f /etc/kubernetes/kubelet.conf ]; then info "This node is already part of a cluster."; fi
}

configure_containerd() {
  local file=/etc/containerd/config.toml
  mkdir -p /etc/containerd
  if ! containerd config dump | grep 'SystemdCgroup = true' >/dev/null; then
    if [ -f "$file" ]; then cp "$file" "$file.bak.$(date +%Y%m%d%H%M%S)"; fi
    containerd config default > "$file"
    sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' "$file"
  fi
  # Remove only "cri" from the disabled plugins and keep any other entries.
  if [ -f "$file" ]; then
    sed -E -i '/^[[:space:]]*disabled_plugins/ { s/["'\'']cri["'\''][[:space:]]*,?[[:space:]]*//; s/,[[:space:]]*\]/]/; }' "$file"
  fi
  systemctl enable containerd
  systemctl restart containerd

  containerd config dump | grep 'SystemdCgroup = true' >/dev/null || die "SystemdCgroup is not enabled in $file."
  if containerd config dump | grep disabled_plugins | grep -E "[\"']cri[\"']" >/dev/null; then
    die "The CRI plugin is still disabled in $file."
  fi
}

node_prepare() {
  local name="$1" version="$2" timezone="$3" upgrade="$4" repo keyring installed
  export DEBIAN_FRONTEND=noninteractive
  # Wait for automatic updates instead of failing on their lock.
  local apt=(apt-get -o DPkg::Lock::Timeout=300)

  if [ -f /etc/kubernetes/kubelet.conf ]; then
    info "Already part of a cluster; skipping preparation."
    return
  fi

  step "$name: hostname, timezone and updates"
  hostnamectl set-hostname "$name"
  timedatectl set-timezone "$timezone"
  "${apt[@]}" update
  if [ "$upgrade" = yes ]; then "${apt[@]}" upgrade -y; fi

  step "$name: swap, kernel modules and network settings"
  swapoff -a
  sed -i '/^[^#].*[[:space:]]swap[[:space:]]/ s/^/#/' /etc/fstab
  [ -z "$(swapon --show)" ] || die "Swap is still active."
  printf 'overlay\nbr_netfilter\n' > /etc/modules-load.d/containerd.conf
  modprobe overlay
  modprobe br_netfilter
  printf '%s\n' 'net.bridge.bridge-nf-call-iptables = 1' 'net.ipv4.ip_forward = 1' \
    'net.bridge.bridge-nf-call-ip6tables = 1' > /etc/sysctl.d/99-kubernetes-cri.conf
  sysctl --system >/dev/null

  step "$name: containerd"
  "${apt[@]}" install -y containerd ca-certificates curl gpg
  configure_containerd

  step "$name: Kubernetes packages"
  if command -v kubeadm >/dev/null; then
    installed="$(kubeadm version -o short)"
    case "$installed" in
      "v$version".*) info "kubeadm $installed is already installed." ;;
      *) die "kubeadm $installed is already installed, but you asked for $version." ;;
    esac
  fi
  if ! command -v kubeadm >/dev/null || ! command -v kubelet >/dev/null || ! command -v kubectl >/dev/null; then
    repo="https://pkgs.k8s.io/core:/stable:/v$version/deb/"
    keyring=/etc/apt/keyrings/kubernetes-apt-keyring.gpg
    mkdir -p -m 755 /etc/apt/keyrings
    curl -fsSL "${repo}Release.key" | gpg --batch --yes --dearmor -o "$keyring"
    chmod 644 "$keyring"
    echo "deb [signed-by=$keyring] $repo /" > /etc/apt/sources.list.d/kubernetes.list
    "${apt[@]}" update
    "${apt[@]}" install -y kubelet kubeadm kubectl
  fi
  apt-mark hold kubelet kubeadm kubectl
  systemctl enable --now kubelet

  if [ -f /var/run/reboot-required ]; then
    warn "$name needs a reboot to finish its updates. Reboot it when the installation is done."
  fi
}

node_init() {
  local ip="$1" pod_cidr="$2" home
  if [ -f /etc/kubernetes/admin.conf ]; then
    info "A cluster already exists on this node; skipping kubeadm init."
  else
    # Hide the join command: it contains a token, and 'join' creates its own.
    kubeadm init --pod-network-cidr="$pod_cidr" --apiserver-advertise-address="$ip" --skip-token-print
  fi

  # Give the SSH user kubectl access on the server too.
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    home="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
    if [ ! -e "$home/.kube/config" ]; then
      install -d -m 700 -o "$SUDO_USER" -g "$(id -g "$SUDO_USER")" "$home/.kube"
      install -m 600 -o "$SUDO_USER" -g "$(id -g "$SUDO_USER")" /etc/kubernetes/admin.conf "$home/.kube/config"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Steps that run on this machine
# ---------------------------------------------------------------------------

# Always use this cluster's own file, never the current kubectl context.
kube() { kubectl --kubeconfig "$KUBECONFIG_FILE" "$@"; }

need_kubectl() {
  command -v kubectl >/dev/null || die "kubectl not found. See install_kubectl_on_management_machine.md."
}

need_flux() {
  command -v flux >/dev/null || die "flux not found. Install it with: brew install fluxcd/tap/flux"
}

need_cluster() {
  need_kubectl
  [ -f "$KUBECONFIG_FILE" ] || die "$KUBECONFIG_FILE not found. Run './k8s-cluster.sh kubeconfig' first."
  kube get nodes >/dev/null || die "Cannot reach the cluster with $KUBECONFIG_FILE."
}

do_check() {
  local node role=control-plane
  for node in "$CONTROL_PLANE" $WORKERS; do
    step "$node"
    run_on_node "$(node_ip "$node")" node-check "$role"
    role=worker
  done
}

do_prepare() {
  local node
  for node in "$CONTROL_PLANE" $WORKERS; do
    step "Preparing $node"
    run_on_node "$(node_ip "$node")" node-prepare "$(node_name "$node")" "$KUBERNETES_VERSION" "$TIMEZONE" "$UPGRADE_PACKAGES"
  done
}

do_init() {
  step "Creating the cluster on $CONTROL_PLANE"
  run_on_node "$(node_ip "$CONTROL_PLANE")" node-init "$(node_ip "$CONTROL_PLANE")" "$POD_CIDR"
}

do_kubeconfig() {
  local content
  step "Copying the cluster access file"
  content="$(remote_sudo "$(node_ip "$CONTROL_PLANE")" cat /etc/kubernetes/admin.conf)" \
    || die "Could not read admin.conf. Run './k8s-cluster.sh init' first."
  mkdir -p "$HOME/.kube"
  if [ -f "$KUBECONFIG_FILE" ] && [ "$content" != "$(cat "$KUBECONFIG_FILE")" ]; then
    cp -p "$KUBECONFIG_FILE" "$KUBECONFIG_FILE.bak.$(date +%Y%m%d%H%M%S)"
  fi
  (umask 077; printf '%s\n' "$content" > "$KUBECONFIG_FILE")
  chmod 600 "$KUBECONFIG_FILE"
  info "Saved as $KUBECONFIG_FILE"
}

do_flannel() {
  local dir="$HOME/kubernetes-manifests/$CLUSTER_NAME" ready
  need_cluster
  step "Installing Flannel $FLANNEL_VERSION"
  # Without a pod network the node is NotReady. Ready means another one is there.
  if ! kube get daemonset kube-flannel-ds -n kube-flannel >/dev/null 2>&1; then
    ready="$(kube get nodes -o jsonpath='{.items[*].status.conditions[?(@.type=="Ready")].status}')"
    case "$ready" in *True*) die "This cluster already has another pod network (CNI). Install only one." ;; esac
  fi
  mkdir -p "$dir"
  curl -fsSL "https://github.com/flannel-io/flannel/releases/download/v$FLANNEL_VERSION/kube-flannel.yml" -o "$dir/kube-flannel.yml.tmp"
  sed "s#10\.244\.0\.0/16#$POD_CIDR#" "$dir/kube-flannel.yml.tmp" > "$dir/kube-flannel.yml"
  rm "$dir/kube-flannel.yml.tmp"
  grep -qF "\"$POD_CIDR\"" "$dir/kube-flannel.yml" || die "Could not set the pod network in the Flannel manifest."
  kube apply -f "$dir/kube-flannel.yml"
  kube rollout status daemonset/kube-flannel-ds -n kube-flannel --timeout=300s
}

do_join() {
  local node name join
  need_cluster
  if [ -z "$WORKERS" ]; then
    step "No workers: allowing workloads on the control-plane node"
    name="$(node_name "$CONTROL_PLANE")"
    if kube get node "$name" -o jsonpath='{.spec.taints[*].key}' | grep -q 'node-role.kubernetes.io/control-plane'; then
      kube taint node "$name" node-role.kubernetes.io/control-plane:NoSchedule-
    fi
  fi
  for node in $WORKERS; do
    name="$(node_name "$node")"
    step "Adding worker $node"
    if kube get node "$name" >/dev/null 2>&1; then
      info "Already in the cluster."
      continue
    fi
    join="$(remote_sudo "$(node_ip "$CONTROL_PLANE")" kubeadm token create --print-join-command | grep '^kubeadm join')" \
      || die "Could not create a join command."
    matches "$join" '^kubeadm join [A-Za-z0-9.:/ -]+$' || die "Unexpected join command from kubeadm."
    remote_sudo "$(node_ip "$node")" "$join" || die "$node could not join the cluster."
  done
  step "Waiting until all nodes are Ready"
  kube wait --for=condition=Ready nodes --all --timeout=300s
  kube get nodes -o wide
}

do_metallb() {
  local dir="$HOME/kubernetes-manifests/$CLUSTER_NAME" attempt
  [ "$INSTALL_METALLB" = yes ] || die "INSTALL_METALLB is 'no' in $CONFIG_FILE."
  need_cluster
  step "Installing MetalLB $METALLB_VERSION"
  kube apply -f "https://raw.githubusercontent.com/metallb/metallb/v$METALLB_VERSION/config/manifests/metallb-native.yaml"
  kube rollout status deployment/controller -n metallb-system --timeout=300s
  kube rollout status daemonset/speaker -n metallb-system --timeout=300s

  mkdir -p "$dir"
  cat > "$dir/metallb-config.yaml" <<YAML
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: lan-pool
  namespace: metallb-system
spec:
  addresses:
    - "$METALLB_RANGE"
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: lan-advertisement
  namespace: metallb-system
spec:
  ipAddressPools:
    - lan-pool
YAML
  # The webhook can refuse connections shortly after the controller is ready.
  for attempt in 1 2 3 4 5 6; do
    if kube apply -f "$dir/metallb-config.yaml"; then return; fi
    info "Attempt $attempt failed; trying again in 10 seconds."
    sleep 10
  done
  die "Could not apply $dir/metallb-config.yaml."
}

do_flux() {
  [ "$INSTALL_FLUX" = yes ] || die "INSTALL_FLUX is 'no' in $CONFIG_FILE."
  need_flux
  need_cluster
  step "Installing Flux"
  # After bootstrap, Flux manages itself from Git. Do not change that here.
  if kube get gitrepositories.source.toolkit.fluxcd.io flux-system -n flux-system >/dev/null 2>&1; then
    info "Flux is already connected to a Git repository; skipping."
    return
  fi
  flux check --pre --kubeconfig "$KUBECONFIG_FILE"
  if [ -z "${GITHUB_TOKEN:-}" ]; then
    info "Flux asks for your GitHub token. See install_flux.md for the permissions it needs."
  fi
  # Flux reads the token itself and uses it once, to register an SSH deploy key.
  flux bootstrap github --kubeconfig "$KUBECONFIG_FILE" \
    --owner="$FLUX_GITHUB_OWNER" --repository="$FLUX_GITHUB_REPOSITORY" \
    --branch="$FLUX_BRANCH" --path="$FLUX_PATH" --personal --token-auth=false
  flux check --kubeconfig "$KUBECONFIG_FILE"
  flux get kustomizations --kubeconfig "$KUBECONFIG_FILE"
}

confirm() {
  local answer
  [ "$ASSUME_YES" = no ] || return 0
  read -r -p "$1 [y/N] " answer || die "No input."
  case "$answer" in y|Y|yes) ;; *) die "Stopped; nothing was changed." ;; esac
}

do_all() {
  do_check
  do_prepare
  do_init
  do_kubeconfig
  do_flannel
  do_join
  if [ "$INSTALL_METALLB" = yes ]; then do_metallb; fi
  if [ "$INSTALL_FLUX" = yes ]; then do_flux; fi
  step "Done. Use the cluster with:"
  info "export KUBECONFIG=$KUBECONFIG_FILE"
  info "kubectl get nodes"
}

main() {
  local command=""

  # Internal commands: this script calls itself on the nodes with these.
  case "${1:-}" in
    node-check|node-prepare|node-init)
      command="$1"; shift
      [ "$(id -u)" -eq 0 ] || die "$command must run as root on a node."
      exec </dev/null
      "${command//-/_}" "$@"
      return ;;
  esac

  while [ $# -gt 0 ]; do
    case "$1" in
      --config) [ $# -ge 2 ] || die "--config needs a file."; CONFIG_FILE="$2"; shift ;;
      --yes) ASSUME_YES=yes ;;
      -h|--help) usage; return ;;
      -*) die "Unknown option: $1" ;;
      *) [ -z "$command" ] || die "Give only one command."; command="$1" ;;
    esac
    shift
  done
  # Without a slash, bash would look for the file in PATH.
  case "$CONFIG_FILE" in */*) ;; *) CONFIG_FILE="./$CONFIG_FILE" ;; esac

  case "$command" in
    "") usage ;;
    configure) configure ;;
    check) load_config; show_plan; connect; do_check ;;
    all)
      load_config; need_kubectl
      if [ "$INSTALL_FLUX" = yes ]; then need_flux; fi
      show_plan
      confirm "Install this cluster on the nodes above?"
      connect; do_all ;;
    prepare|init|join)
      load_config; show_plan
      confirm "Run '$command' on this cluster?"
      connect; "do_$command" ;;
    kubeconfig) load_config; connect; do_kubeconfig ;;
    flannel|metallb|flux)
      load_config; show_plan
      confirm "Run '$command' on this cluster?"
      "do_$command" ;;
    *) usage >&2; die "Unknown command: $command" ;;
  esac
}

main "$@"
