---
name: homelab-gitops
description: >
  Use whenever work involves the Kubernetes cluster, Talos nodes, kubectl,
  Flux, Kustomize, Helm, SOPS secrets, pods, deployments, services, ingresses,
  CRDs, or recorded infrastructure under infrastructure/. Trigger on "deploy
  this", "check the cluster", "scale up", "what's wrong with the pod", "add an
  env var/secret", "archive an app", "helm release", "集群", "节点", "密钥",
  "归档应用", or any K8s resource, kubeconfig context, node, or Flux resource.
---

# Homelab GitOps (home-ops)

Single-cluster Talos homelab with a solo operator. Treat live impact, secret
handling, and recovery as part of every task.

## Operating rules

- `infrastructure/` records intended non-cluster state. Read it before giving
  infrastructure advice; surface disagreement with live state instead of
  silently choosing a side.
- Check `infrastructure/switch/README.md` and `infrastructure/talos/` before
  weighing redundancy. Do not prioritize mitigation for a failure domain that
  shared physical or network infrastructure collapses anyway.
- Evaluation is read-only. Change work starts with an investigation and a
  proposal covering scope, effect, risk, verification, and rollback; implement
  only after approval.
- Discover current facts from `.mise.toml`,
  `infrastructure/talos/version.yaml`, `just --list`, and relevant source
  files. Do not assume versions, namespaces, plugins, or recipes.
- Everything under `kubernetes/` is Flux-reconciled. Permanent changes belong
  in Git; direct `kubectl apply/edit` and manual `helm upgrade` create drift.
- Every mutation follows **diff → confirm → apply → verify**, with rollback
  named before applying. Rendering is read-only; apply and reconcile are not.
- Stop before destructive, heavy-impact, or service-breaking work. Explain the
  target, worst case, and recovery path, including possible physical/AMT
  access, then obtain confirmation through `ask`.
- Never delete a namespace, PVC, StatefulSet, or CRD without explicit
  confirmation naming that resource.
- Never print decrypted secrets, Secret payloads, tokens, kubeconfig material,
  or talosconfig material. Cluster secrets use 1Password-backed ExternalSecrets;
  NAS-side SOPS files use separate age recipients. Encrypted diffs may show
  ciphertext only.
- Comments describe current invariants. Do not add dates, incident history,
  tombstones, or "delete once upstream fixes" notes; remove obsolete comments
  and configuration cleanly.

## Standard workflow

1. Read the reference for the task and inspect the current source of truth.
2. For live investigation, confirm the Kubernetes context and inspect nodes,
   non-ready pods, and Flux state before drawing conclusions.
3. Reproduce findings from raw evidence. Distinguish intended state, live
   state, drift, and unknown state.
4. Make authorized Git changes on a focused branch. Keep generated files and
   documentation in their owning workflows.
5. Run the narrowest relevant checks, then open a PR. Agents propose; the human
   merges feature and incident PRs.
6. After merge, verify the recorded merge revision and original signal with a
   bounded read-only gate. Report pending, failed, and unknown states exactly.

## References

| Task | Reference |
| --- | --- |
| Discovery, GitOps layout, storage, workload triage, and secrets | [Cluster operations](references/cluster-operations.md) |
| Diff/apply/rollback and destructive-operation safety | [Mutation workflow](references/mutation-workflow.md) |
| Talos source changes, patching, and node operations | [Talos operations](references/talos-operations.md) |
| Archive an application without deleting its history | [Application archiving](references/archiving.md) |
| Label-only Victoria evidence without an HTML artifact | [Victoria evidence fallback](references/victoria-evidence.md) |
| Evaluation, implementation, PR checks, and post-merge convergence | [Session workflow](references/session-workflow.md) |

For Victoria work, prefer the repository's dedicated `victoria-reports` skill
when available. The fallback above preserves bounded chat evidence; it does
not replace the dashboard contract for an explicitly requested report.
