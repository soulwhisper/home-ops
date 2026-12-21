set lazy
set positional-arguments
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[private]
default:
  @just --list {{module_path()}}

[doc('Browse a PVC')]
[script]
browse-pvc ns pvc:
  kubectl browse-pvc -n {{ns}} -i alpine:latest {{pvc}}

[doc('Open a shell on a node')]
[script]
node-shell node:
  # The announcement precedes creation; only trust the name if debug succeeds.
  result=$(kubectl debug "node/$1" -n default -it --attach=false --quiet=false --container=debugger --image='alpine:latest' --profile sysadmin)
  pod=$(awk '/^Creating debugging pod / { print $4 }' <<< "$result")
  if [[ "$pod" != "node-debugger-$1-"????? ]]; then
    printf 'Could not identify the newly created debug pod:\n%s\n' "$result" >&2
    exit 1
  fi
  trap 'kubectl delete pod -n default "$pod" --ignore-not-found --wait=false' EXIT
  # Attaching to a pod directly does not wait for its container to start.
  kubectl wait -n default "pod/$pod" --timeout=5m \
    --for='jsonpath={.status.containerStatuses[?(@.name=="debugger")].state.running.startedAt}' >/dev/null
  kubectl attach -n default -it "$pod" -c debugger

[doc('Prune pods in Failed or Succeeded state')]
[script]
prune-pods:
  for phase in Failed Succeeded; do
    kubectl delete pods -A --field-selector status.phase="$phase" --ignore-not-found=true
  done

[doc('Prune revision history')]
[script]
prune-rs:
  kubectl get rs --no-headers -A | while read -r ns name desired _; do
    if [ "$desired" = "0" ]; then
      kubectl delete rs -n "$ns" "$name"
    fi
  done

# no-cd: keep the invocation cwd (repo root by convention) — module recipes
# otherwise anchor to .justfiles/, which breaks flate's repo-root --path
# discovery. The whole render-ks -> apply/delete chain carries it so nested
# calls inherit the root cwd.
[doc('Render local Flux Kustomization'), no-cd]
[script]
render-ks ns ks:
  flate build ks --namespace "{{ ns }}" "{{ ks }}"

[doc('Apply local Flux Kustomization'), no-cd]
[script]
apply-ks ns ks:
  just k8s render-ks "{{ ns }}" "{{ ks }}" \
  | kubectl apply --force-conflicts --server-side --field-manager=kustomize-controller -f -

[doc('Delete local Flux Kustomization'), no-cd]
[script]
delete-ks ns ks:
  just k8s render-ks "{{ ns }}" "{{ ks }}" \
  | kubectl delete -f -

[doc('Sync single Flux HelmRelease')]
[script]
sync-hr ns name:
  kubectl -n {{ns}} annotate --field-manager flux-client-side-apply --overwrite hr {{name}} reconcile.fluxcd.io/requestedAt="$(date +%s)" reconcile.fluxcd.io/forceAt="$(date +%s)"

[doc('Sync single Flux Kustomizations')]
[script]
sync-ks ns name:
  kubectl -n {{ns}} annotate --field-manager flux-client-side-apply --overwrite ks {{name}} reconcile.fluxcd.io/requestedAt="$(date +%s)"

[doc('Sync single ExternalSecret')]
[script]
sync-es ns name:
  kubectl -n {{ns}} annotate --field-manager flux-client-side-apply --overwrite es {{name}} force-sync="$(date +%s)"

[doc('Sync all Flux HelmReleases')]
[script]
sync-all-hr:
  kubectl get hr --no-headers -A | while read -r ns name _; do
    just k8s sync-hr "$ns" "$name"
  done

[doc('Sync all Flux Kustomizations')]
[script]
sync-all-ks:
  kubectl get ks --no-headers -A | while read -r ns name _; do
    just k8s sync-ks "$ns" "$name"
  done

[doc('Sync all ExternalSecrets')]
[script]
sync-all-es:
  kubectl get es --no-headers -A | while read -r ns name _; do
    just k8s sync-es "$ns" "$name"
  done

[doc('Snapshot app via kopiur SnapshotPolicy')]
[script]
snapshot ns name:
  printf '{"apiVersion":"kopiur.home-operations.com/v1alpha1","kind":"Snapshot","metadata":{"name":"%s-manual-%s","namespace":"%s"},"spec":{"policyRef":{"name":"%s","namespace":"%s"}}}' \
    "{{name}}" "$(date +%s)" "{{ns}}" "{{name}}" "{{ns}}" | kubectl apply -f -

[doc('Snapshot all kopiur SnapshotPolicies')]
[script]
snapshot-all:
  kubectl get snapshotpolicies.kopiur.home-operations.com --no-headers -A | while read -r ns name _; do
    just k8s snapshot "$ns" "$name"
  done

[doc('List all buckets in Rook-Ceph RGW')]
[script]
bucket-list:
  kubectl rook_ceph --namespace=storage-system --operator-namespace=storage-system \
    radosgw-admin --rgw-realm=ceph-objectstore --rgw-zone=ceph-objectstore \
    bucket list

[doc('Check bucket stats in Rook-Ceph RGW')]
[script]
bucket-stats name:
  kubectl rook_ceph --namespace=storage-system --operator-namespace=storage-system \
    radosgw-admin --rgw-realm=ceph-objectstore --rgw-zone=ceph-objectstore \
    bucket stats --bucket "{{ name }}"
