# Cluster operations

## Discover before acting

Run from the repository root so `.mise.toml` supplies the environment.

```bash
# Toolchain, Kubernetes/Talos config, Flux namespace, and Rook namespaces.
cat .mise.toml

# Target Talos/Kubernetes versions and schematic IDs.
cat infrastructure/talos/version.yaml

# Available operational recipes.
just --list

# Installed kubectl plugins.
kubectl plugin list
```

Honor `KUBECONFIG`, `TALOSCONFIG`, `FLUX_SYSTEM_NAMESPACE`, and `ROOK_*_NAMESPACE`
from `.mise.toml`. Match `talosctl` to the cluster major.minor using the pin in
`.mise.toml` and `version.yaml`. If a recipe invokes a kubectl plugin, confirm
it with `kubectl plugin list`; manage plugins through `krew`.

## Always-first live checks

```bash
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods -A | grep -vE 'Running|Completed'
kubectl -n "$FLUX_SYSTEM_NAMESPACE" get kustomizations
```

Stop if the context is unexpected or Flux is mid-reconcile. Do not interpret an
unexpected result through further mutating commands.

## GitOps layout

- `kubernetes/apps/<namespace>/<app>/` holds HelmReleases and OCIRepositories;
  larger applications split into operator/cluster/drivers or similar groups.
- `kubernetes/components/` holds shared Kustomize Components.
- `kubernetes/bootstrap/` holds initial bootstrap state.
- Namespace `kustomization.yaml` files are Kustomize indexes; application
  `ks.yaml` files define Flux child Kustomizations.

Direct edits to Flux-managed objects are temporary drift. For an explicitly
authorized local test, use `just k8s render-ks` followed by the matching
`apply-ks` recipe, which uses Flux's field manager. Permanent changes go through
Git and the documented sync workflow. Helm values stay in the HelmRelease.

## Storage discovery

Discover names and replication instead of assuming them:

```bash
kubectl get sc
kubectl -n <storage-ns> get cephcluster,cephblockpool,cephfilesystem
kubectl get csidrivers
```

- Find Rook namespaces in `.mise.toml` or `kubernetes/apps/`.
- CSI driver prefixes are embedded in immutable PV, StorageClass, and
  VolumeSnapshotClass fields. Never rename a driver.
- A size-1 or scratch pool is for rewarmable data only; verify replication
  before storing durable data.
- Check whether the Ceph toolbox is enabled. Otherwise use the `rook-ceph`
  kubectl plugin with the `ROOK_*_NAMESPACE` environment.
- Look for existing SnapshotPolicies and snapshot recipes before inventing a
  backup mechanism.

## Workload triage

```bash
kubectl get <kind> -n <ns>
kubectl describe <kind>/<name> -n <ns>
kubectl logs -n <ns> <pod> [-c <container>] [-f] [--previous]
kubectl get events -n <ns> --sort-by=.lastTimestamp | tail -20
```

Use `describe pod` for events, `logs --previous` for the crash before a restart,
then current logs. Check `restartCount` and `lastState` before blaming resource
limits: OOMKilled and application exits need different fixes.

## Secrets

Cluster secrets come from 1Password through ExternalSecret resources; External
Secrets Operator materializes the Kubernetes Secrets. Flux does not decrypt
SOPS files in this repository. NAS-side `infrastructure/synology/**/*.sops.env`
and `*.sops.conf` files use separate age recipients and the owning NAS workflow.

1. Never echo, log, paste, or `cat` a decrypted secret. Treat
   `kubectl get secret -o yaml` output and raw 1Password values as sensitive.
2. For cluster changes, inspect the application's `externalsecret.yaml` and its
   1Password item/key mapping. Change values through the authorized 1Password
   workflow. Git stores references; never commit resolved values or Secret
   manifests. `kubernetes/bootstrap/onepassword-connect.yaml` is the
   reference-only bootstrap exception; its `op inject` output must remain
   ephemeral and unprinted.
3. Edit NAS-side SOPS files with `sops <file>` only. Never leave a decrypted
   copy; a SOPS diff may contain re-encrypted ciphertext only. Stop and treat
   any plaintext as a leak.
4. For cluster rotation, rotate at 1Password first. Read the ExternalSecret's
   `metadata.name` for synchronization and its `spec.target.name` for the
   generated Secret; if `spec.target.name` is omitted, the target defaults to
   `metadata.name`. Record both metadata values without reading Secret data:

   ```bash
   kubectl get secret <secret-name> -n <ns> -o jsonpath='{.metadata.resourceVersion}{"\n"}'
   kubectl get externalsecret <externalsecret-name> -n <ns> -o jsonpath='{.status.refreshTime}{"\n"}'
   ```

   After approval and `just k8s sync-es <ns> <externalsecret-name>`, require a
   Ready ExternalSecret, an advanced `refreshTime`, and a changed Secret
   `resourceVersion`; otherwise stop. Then restart consumers and verify through
   the service's authentication path that the new credential is accepted and
   the old one is rejected, without printing either value.
5. For NAS rotation, rotate at the source first and use the owning deployment
   workflow. Verify the rendered file changed without exposing its contents,
   restart consumers, and check new-credential acceptance and old-credential
   rejection through the service.

## Read-only credential access

In-repo `clusterconfig/` and user kubeconfig/talosconfig material contain CA and
client credentials. Treat them as sensitive and honor tool approval boundaries;
do not work around read restrictions. Use the repository restore recipe when
regeneration is required.
