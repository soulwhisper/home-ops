# Mutation workflow

## Preview, approval, and rollback

Every mutation follows **diff → confirm → apply → verify**. Name rollback in one
sentence before applying: for example `kubectl rollout undo`, `helm rollback`,
`talosctl rollback`, or re-applying the prior Git revision. If no clean rollback
exists, such as a CRD data migration, state that explicitly and stop for a
decision.

| Target | Preview |
| --- | --- |
| kubectl manifest | `kubectl diff -f <file>` or `kustomize build … \| kubectl diff -f -` |
| Helm release | `helm diff upgrade <release> <chart> -n <ns> -f values.yaml` |
| Talos machine config | `talosctl patch machineconfig --dry-run --nodes <node> --patch-file <patch.yaml>` |
| NixOS / nix-darwin | Build first, then `nvd diff /run/current-system result` or `nix store diff-closures` |

A typical Kubernetes sequence is:

```bash
<render recipe> | kubectl diff -f -
<apply recipe>
kubectl rollout status deploy/<name> -n <ns>
```

Rules:

- Never push to a host or node outside the requested target; no symmetry
  rebuilds.
- Do not declare success from exit status alone. Check rollout or Talos health,
  exercise the exposed service, and inspect activation logs where applicable.
- Treat timeout, crash, or an ambiguous remote result as unknown. Diagnose it
  rather than repeatedly applying the same command.
- Approval settings may gate mutations; do not suppress or bypass them.

## Heavy-impact operations

Before node reboots, mass pod deletion, force-deletion of stateful workloads,
etcd-affecting actions, or storage-side deletion:

1. State what breaks, the worst case, and the recovery path. Include whether
   physical/AMT access may be required.
2. Ask for confirmation with `ask`; a risk summary followed by "Continue?" is
   the minimum.
3. If a remote operation wedges, immediately report that physical/AMT
   intervention may become necessary. Do not keep retrying silently.

## Deletion floor

Do not delete a namespace, PVC, StatefulSet, or CRD without explicit user
confirmation naming that exact resource.

- Namespace deletion cascades to every contained resource and can remain
  `Terminating` on a finalizer. Inspect finalizers before considering any
  surgical patch.
- PVC deletion can delete the backing volume. Check the StorageClass
  `reclaimPolicy` first.
- StatefulSet deletion removes pods; PVC retention depends on the applicable
  retention and cascade policy. Establish the actual result before proceeding.
