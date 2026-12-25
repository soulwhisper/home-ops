set lazy
set positional-arguments
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

TALOS_ENDPOINT := `talosctl config info --output json | jq --raw-output '.endpoints[]' | shuf -n 1`

[private]
default:
  @just --list {{module_path()}}

[doc('Download the pinned Talos maintenance ISO for prod or test')]
[script]
image mode:
  IMAGE_VERSION=$(yq -er '.talos_version' "${TALOS_DIR}/version.yaml")
  IMAGE_SCHEMA=$(just talos _schema "$1" iso)
  echo "Image Downloading: talos-{{mode}}-${IMAGE_VERSION}-metal-amd64.iso"
  curl --fail --progress-bar --location "https://factory.talos.dev/image/${IMAGE_SCHEMA}/${IMAGE_VERSION}/metal-amd64.iso" \
    -o "/tmp/talos-{{mode}}-${IMAGE_VERSION}-metal-amd64.iso"
  mv "/tmp/talos-{{mode}}-${IMAGE_VERSION}-metal-amd64.iso" "${OPS_DIR}"

[doc('Resolve the Talos schematic ID for an installer or maintenance ISO')]
[script]
_schema mode artifact="installer":
  mode=$1
  case "$mode" in
    prod|test) ;;
    *) echo "Unknown Talos environment: $mode (expected prod or test)." >&2; exit 1 ;;
  esac
  schematic="${TALOS_DIR}/${mode}/00-schematic.yaml"
  if [[ "$mode" == prod && "$2" == iso ]]; then
    # The maintenance ISO needs a lease before the static BondConfig is applied.
    payload=$(yq '.customization.extraKernelArgs += ["ip=:::::bond0:dhcp"]' "$schematic")
  else
    payload=$(<"$schematic")
  fi
  id=$(curl --fail --silent --show-error --noproxy '*' --data-binary @- https://factory.talos.dev/schematics <<< "$payload" \
    | jq -er '.id | select(test("^[0-9a-f]{64}$"))')
  if [[ "$2" == installer ]]; then
    SCHEMATIC_ID="$id" yq --inplace ".schematic_id.${mode} = strenv(SCHEMATIC_ID)" "${TALOS_DIR}/version.yaml"
  fi
  printf '%s\n' "$id"

[doc('Generate talos configuration')]
[script]
generate mode:
  case "{{mode}}" in
    prod) CLUSTER_NAME="main"; CLUSTER_ENDPOINT="https://k8s.homelab.internal:6443" ;;
    test) CLUSTER_NAME="test"; CLUSTER_ENDPOINT="https://172.19.82.101:6443" ;;
    *) echo "❌ Unknown mode: {{mode}} (expected: prod|test)"; exit 1 ;;
  esac
  TALOS_VERSION=$(yq -r '.talos_version' "${TALOS_DIR}/version.yaml")
  K8S_VERSION=$(yq -r '.k8s_version' "${TALOS_DIR}/version.yaml")
  SCHEMATIC_ID=$(just talos _schema "$1")
  op inject -i "${TALOS_DIR}/secret.yaml" | talosctl gen config \
    "${CLUSTER_NAME}" "${CLUSTER_ENDPOINT}" \
    --with-docs=false --with-examples=false --force \
    --with-secrets /dev/stdin \
    --talos-version "${TALOS_VERSION}" \
    --kubernetes-version "${K8S_VERSION}" \
    --output "${TALOS_DIR}/clusterconfig"
  for FILE in $(ls ${TALOS_DIR}/{{mode}}/nodes/*.yaml); do
    NODE=$(basename "$FILE" .yaml)
    # apply every numbered patch (10-, 15-, 20-, 30-, ...) in lexical order
    PATCH_ARGS=()
    for PATCH in "${TALOS_DIR}/{{mode}}"/[1-9][0-9]-*.yaml; do
      PATCH_ARGS+=(--patch "@${PATCH}")
    done
    talosctl machineconfig patch "${TALOS_DIR}/clusterconfig/controlplane.yaml" \
      --output "${TALOS_DIR}/clusterconfig/main-$NODE.yaml" \
      "${PATCH_ARGS[@]}" \
      --patch "@${FILE}"
    # inject installer image pinned by version.yaml (talos_version + live schematic id)
    yq --inplace '(select(.kind == "UnattendedInstallConfig")).installer.image = "factory.talos.dev/metal-installer/'"${SCHEMATIC_ID}"':'"${TALOS_VERSION}"'"' \
      "${TALOS_DIR}/clusterconfig/main-$NODE.yaml"
    # tuppr overrides come from Node annotations, not the install image. Pin
    # them to the schematic this config was generated for: a node's runtime
    # schematic can lag the install image (e.g. a deliberately dropped sysext),
    # and tuppr's safety net otherwise refuses the upgrade.
    SCHEMATIC_ID="${SCHEMATIC_ID}" yq --inplace '
      (select(.kind == "KubeNodeConfig") | .annotations."tuppr.home-operations.com/factory-url") = "factory.talos.dev/metal-installer" |
      (select(.kind == "KubeNodeConfig") | .annotations."tuppr.home-operations.com/schematic") = strenv(SCHEMATIC_ID)
    ' "${TALOS_DIR}/clusterconfig/main-$NODE.yaml"
  done
  # gen config leaves endpoints/nodes empty; recipes rely on TALOS_ENDPOINT from talosconfig.
  # Use node IPs: apid certs carry IP SANs, while k8s.homelab.internal is only
  # the kube-apiserver DNS endpoint (its cert SAN comes from gen config).
  NODES=()
  for FILE in $(ls ${TALOS_DIR}/{{mode}}/nodes/*.yaml); do
    IP=$(yq -r 'select(.kind == "BondConfig" or .kind == "LinkConfig") | .addresses[0].address' "$FILE" | cut -d/ -f1)
    NODES+=("${IP}")
  done
  if [ ${#NODES[@]} -gt 0 ]; then
    talosctl --talosconfig "${TALOSCONFIG}" config endpoint "${NODES[@]}"
    talosctl --talosconfig "${TALOSCONFIG}" config node "${NODES[@]}"
  fi
  mkdir -p ~/.talos && cp "${TALOSCONFIG}" ~/.talos/config

# Local clusterconfig/, ~/.talos/config and ~/.kube/config are derived artifacts;
# the only backup is the `talos` item in the DevOps vault (all CA material).
# Requires `op` signed in and a reachable control-plane node for the kubeconfig.
[doc('Restore talosconfig and kubeconfig from 1Password secrets')]
[script]
restore:
  just talos generate prod
  just talos kubeconfig

[doc('Apply talos configuration to node')]
[script]
apply node *args:
  echo "Applying talos configuration to {{node}}"
  talosctl apply-config --nodes {{node}} --file ${TALOS_DIR}/clusterconfig/main-{{node}}.yaml {{args}}

# Initial ISO/PXE maintenance supplies only temporary DHCP connectivity. Apply
# generated prod/test config explicitly to those leases; its installer and
# static BondConfig take over after installation. Never use the bootstrap
# schematic for installed nodes or run DHCP independently on the LACP slaves.
[doc('Apply generated environment config to temporary DHCP addresses')]
[script]
_bootstrap_talos mode *targets:
  MODE=$1
  shift
  case "$MODE" in
    prod|test) ;;
    *) echo "❌ Unknown mode: $MODE (expected: prod|test)"; exit 1 ;;
  esac
  if [ "$#" -eq 0 ]; then
    echo "❌ Provide every node as <hostname>=<temporary-ip>."
    echo "Usage: just bootstrap $MODE exarch-01=10.10.0.160 exarch-02=10.10.0.161 exarch-03=10.10.0.162"
    exit 1
  fi

  EXPECTED_SCHEMATIC=$(yq -r ".schematic_id.${MODE}" "${TALOS_DIR}/version.yaml")
  EXPECTED_VERSION=$(yq -r '.talos_version' "${TALOS_DIR}/version.yaml")
  EXPECTED_IMAGE="factory.talos.dev/metal-installer/${EXPECTED_SCHEMATIC}:${EXPECTED_VERSION}"
  declare -A TARGETS=()
  declare -A TARGET_OWNERS=()
  for SPEC in "$@"; do
    NODE=${SPEC%%=*}
    TARGET=${SPEC#*=}
    if [[ "$SPEC" != *=* || -z "$NODE" || -z "$TARGET" || "$TARGET" == *=* ]]; then
      echo "❌ Invalid target '$SPEC' (expected: <hostname>=<temporary-ip>)."
      exit 1
    fi
    if [[ ! "$NODE" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
      echo "❌ Invalid hostname '$NODE'."
      exit 1
    fi
    FILE="${TALOS_DIR}/clusterconfig/main-${NODE}.yaml"
    if [ ! -f "$FILE" ]; then
      echo "❌ Missing generated config for $NODE. Run 'just talos generate $MODE' first."
      exit 1
    fi
    if [[ -v "TARGETS[$NODE]" ]]; then
      echo "❌ Duplicate target for $NODE."
      exit 1
    fi
    if [[ -v "TARGET_OWNERS[$TARGET]" ]]; then
      echo "❌ Temporary address $TARGET is assigned to both ${TARGET_OWNERS[$TARGET]} and $NODE."
      exit 1
    fi
    TARGETS["$NODE"]="$TARGET"
    TARGET_OWNERS["$TARGET"]="$NODE"
  done

  shopt -s nullglob
  CONFIG_FILES=("${TALOS_DIR}"/clusterconfig/main-*.yaml)
  shopt -u nullglob
  if [ "${#CONFIG_FILES[@]}" -eq 0 ]; then
    echo "❌ No generated node configs. Run 'just talos generate $MODE' first."
    exit 1
  fi

  # Validate every node before applying anything: explicit mapping, matching
  # environment installer, and static networking to replace the temporary lease.
  declare -A STATIC_IPS=()
  for FILE in "${CONFIG_FILES[@]}"; do
    NODE=$(basename "$FILE" .yaml)
    NODE=${NODE#main-}
    if [[ ! -v "TARGETS[$NODE]" ]]; then
      echo "❌ Missing temporary address for $NODE."
      exit 1
    fi
    INSTALLER_IMAGE=$(yq -r 'select(.kind == "UnattendedInstallConfig") | .installer.image // ""' "$FILE")
    if [[ "$INSTALLER_IMAGE" != "$EXPECTED_IMAGE" ]]; then
      echo "❌ $NODE installer does not match $MODE; run 'just talos generate $MODE'."
      echo "   Expected: $EXPECTED_IMAGE"
      echo "   Found:    ${INSTALLER_IMAGE:-none}"
      exit 1
    fi
    STATIC_ADDRESS=$(yq -r 'select(.kind == "BondConfig") | .addresses[0].address // ""' "$FILE")
    DHCP_CONFIG=$(yq -r 'select(.kind == "DHCPv4Config") | .kind' "$FILE")
    if [[ -z "$STATIC_ADDRESS" || -n "$DHCP_CONFIG" ]]; then
      echo "❌ $NODE must have a static BondConfig address and no DHCPv4Config."
      exit 1
    fi
    STATIC_IPS["$NODE"]="${STATIC_ADDRESS%%/*}"
  done

  for SPEC in "$@"; do
    NODE=${SPEC%%=*}
    TARGET=${TARGETS[$NODE]}
    FILE="${TALOS_DIR}/clusterconfig/main-${NODE}.yaml"
    echo "🚀 Bootstrapping $NODE via $TARGET; installed address: ${STATIC_IPS[$NODE]}"
    count=0
    while true; do
      if OUT=$(talosctl apply-config --nodes "$TARGET" --file "$FILE" --insecure 2>&1); then
        echo "✅ $NODE accepted $MODE configuration."
        break
      fi
      if [[ "$OUT" == *"certificate required"* ]]; then
        echo "ℹ️ $NODE is already configured, skipping."
        break
      fi
      count=$((count + 1))
      if [ "$count" -ge 12 ]; then
        echo "❌ Failed to apply config to $NODE after 12 attempts:"
        echo "$OUT"
        exit 1
      fi
      echo "⏳ Waiting for $NODE at $TARGET (attempt $count/12)..."
      sleep 5
    done
  done

[doc('Bootstrap K8S')]
[script]
_bootstrap_k8s:
  nodes=$(talosctl config info --output json | jq -er '.endpoints | select(length > 0) | join(",")')
  node=${nodes%%,*}
  for attempt in {1..12}; do
    # Talos lists only running services. Absence is meaningful only after
    # every control plane answered, including peers that may already run etcd.
    if ! peer=$(timeout 10s talosctl -n "$nodes" get services -o json | jq -ers --arg nodes "$nodes" '
      select((map(.node) | unique) == ($nodes | split(",") | sort)) |
      first(.[] | select(.metadata.id == "etcd") | .node) // ""
    '); then
      echo "Incomplete control-plane service list; not sending bootstrap." >&2
    elif [[ -n "$peer" ]]; then
      node=$peer
      echo "etcd is running on $node; skipping bootstrap."
      break
    elif output=$(timeout 30s talosctl -n "$node" bootstrap 2>&1); then
      break
    else
      rc=$?
      case "$output" in
        *"code = AlreadyExists "*) break ;;
        *"code = FailedPrecondition "*|*"bootstrap is not allowed during unattended install"*)
          echo "$output" >&2 ;;
        *)
          echo "etcd bootstrap on $node failed (exit $rc): $output" >&2
          exit "$rc" ;;
      esac
    fi
    if (( attempt == 12 )); then
      echo "Could not bootstrap etcd after $attempt attempts." >&2
      exit 1
    fi
    sleep 5
  done

  echo "Waiting for healthy etcd on $node..."
  deadline=$((SECONDS + 300))
  while (( SECONDS < deadline )); do
    if timeout 5s talosctl -n "$node" get service etcd -o json |
      jq -e '.spec | .running == true and .healthy == true and .unknown == false' >/dev/null; then
      echo "etcd is healthy on $node."
      exit 0
    fi
    sleep 5
  done
  echo "Timed out waiting for healthy etcd on $node." >&2
  exit 1

[doc('Wait for apiservers to answer /readyz and nodes to register')]
[script]
_k8s_ready +targets:
  deadline=$((SECONDS + 300))
  nodes=()
  for target in "$@"; do
    node=${target%%=*}
    nodes+=("node/$node")
    address=$(yq -er 'select(.kind == "BondConfig") | .addresses[0].address' "${TALOS_DIR}/clusterconfig/main-${node}.yaml")
    ip=${address%%/*}
    until (( SECONDS >= deadline )) || [[ $(curl --silent --noproxy '*' --connect-timeout 2 --max-time 5 --insecure --output /dev/null --write-out '%{http_code}' "https://${ip}:6443/readyz") == 200 ]]; do
      echo "⏳ Waiting for kube-apiserver on $node ($ip)..."
      sleep 5
    done
    if (( SECONDS >= deadline )); then
      echo "❌ Timed out waiting for kube-apiserver on $node ($ip)." >&2
      exit 1
    fi
  done
  echo "✅ All apiservers ready."
  # Registration is enough before the CNI is installed.
  kubectl --request-timeout=5s wait --for=create --timeout="$((deadline - SECONDS))s" "${nodes[@]}"
  echo "✅ All nodes registered."

[doc('Fetch kubeconfig')]
[script]
kubeconfig:
  function retry {
    local retries=$1
    shift
    local count=0
    until "$@"; do
        exit_code=$?
        count=$((count + 1))
        if [ $count -ge $retries ]; then
            echo "❌ Command failed after $retries attempts: $*"
            return $exit_code
        fi
        echo "⚠️  Connection failed. Retrying in 5s... ($count/$retries)"
        sleep 5
    done
    return 0
  }
  retry 20 timeout 5 bash -c "</dev/tcp/{{ TALOS_ENDPOINT }}/6443" 2>/dev/null
  talosctl kubeconfig --nodes {{ TALOS_ENDPOINT }} --force "${KUBECONFIG}"
  mkdir -p ~/.kube && cp "${KUBECONFIG}" ~/.kube/config

[doc('Reboot node')]
[script]
reboot node:
  printf "Reboot node {{node}}? (y/N) "
  read -r confirm
  case "$confirm" in
    y|Y)
      talosctl -n {{node}} reboot -m powercycle
      ;;
    *)
      echo "Cancelled."
      exit 0
      ;;
  esac

[doc('Reset node or cluster')]
[script]
reset node:
  printf "Reset {{node}}? (y/N) "
  read -r confirm
  case "$confirm" in
    y|Y)
      if [ "{{node}}" = "cluster" ]; then
        talosctl reset \
          --system-labels-to-wipe STATE \
          --system-labels-to-wipe EPHEMERAL \
          --system-labels-to-wipe u-local-hostpath \
          --graceful=false --wait=false --reboot
      else
        talosctl -n {{node}} reset --graceful=false --reboot
      fi
      ;;
    *)
      echo "Cancelled."
      exit 0
      ;;
  esac
