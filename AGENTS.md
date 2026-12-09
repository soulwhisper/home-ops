# AGENTS.md

## Scope

This file applies to the entire repository: a single-cluster Talos and Flux
homelab monorepo. Read `README.md`, the relevant document under `docs/`, and
the matching project skill before acting. Discover versions, topology, hosts,
and recipes from current files; do not rely on memory or copy volatile counts
into new documentation.

Run from the repository root so `.mise.toml` supplies the pinned environment.
Use `just --list` and the relevant module under `.justfiles/` to discover
commands.

## Repository map

| Path | Role |
| --- | --- |
| `kubernetes/apps/` | Active application manifests and Flux child Kustomizations. |
| `kubernetes/components/`, `kubernetes/flux/` | Shared components and cluster-level Flux topology; changes have broad blast radius. |
| `kubernetes/bootstrap/` | Initial Helmfile bootstrap, not the normal permanent-change path. |
| `infrastructure/` | Recorded intended state for Talos and non-cluster infrastructure. Surface disagreement with live state rather than silently choosing one side. |
| `infrastructure/talos/` | Talos source patches and versions. Regenerate derived output; never hand-edit `clusterconfig/`. |
| `infrastructure/forgejo/` | Authoritative static skills and workflows for the tickets repository. After changing `skills/` or `workflows/`, the operator must run `just forgejo sync`. |
| `.archived/` | Inert historical definitions outside Flux reconciliation. Preserve archived manifests and their canonical Flux paths. |
| `docs/`, `mkdocs.yml` | Published user documentation and site configuration. |
| `.omp/` | Supervised incident commands and repository-specific skills. |
| `.github/scripts/` | CI helpers and their Python regression tests. |

`justfile` and `.justfiles/` own task recipes. `just k8s render-ks` only renders;
`just k8s apply-ks`, synchronization recipes, and `just reconcile` mutate live
state.

## Working rules

1. **Evaluation is read-only.** Investigate and report without edits, ticket
   changes, or live mutations.
2. **Separate proposal from implementation.** For a change, first state scope,
   expected effect, risks, verification, and rollback. After explicit approval,
   implement the smallest change on a focused branch and open a PR.
3. Agents propose feature and incident PRs; the human merges them. Renovate
   automerge remains governed by its own checked-in policy.
4. Match nearby names, formatting, and module boundaries. Keep comments about
   current invariants, not dates, incident history, removals, or future
   tombstones.
5. Update active architecture and application documentation with the behavior
   it describes. Do not add a second source for information already owned by a
   recipe, skill reference, or authoritative document.

## GitOps and safety

- Permanent Kubernetes changes belong in Git. Do not use direct
  `kubectl apply/edit` or manual `helm upgrade` on Flux-managed objects; use
  documented local-test recipes only when explicitly authorized.
- Helm values belong in the HelmRelease. Talos changes start from source
  patches, never generated machine configuration.
- Every live mutation follows **diff → confirm → apply → verify**, with rollback
  named before applying. If no clean rollback exists, stop for an explicit
  decision.
- Stop before destructive or service-breaking work. State the target, blast
  radius, worst case, and recovery path, then obtain named-target confirmation
  through the approval interface.
- Judge redundancy against the recorded physical failure domains. Do not assign
  weight to a mitigation that shared physical infrastructure defeats anyway.
- Never print decrypted secrets, tokens, kubeconfig or talosconfig material, or
  Kubernetes Secret payloads. Cluster secrets use 1Password-backed
  ExternalSecrets; NAS-side SOPS files use separate age recipients. Never commit
  resolved Secret manifests or decrypted SOPS files. The reference-only
  `kubernetes/bootstrap/onepassword-connect.yaml` template is allowed, but its
  `op inject` output must remain ephemeral and unprinted. Encrypted diffs may
  contain ciphertext only.

## Instruction routing

| Task | Read first |
| --- | --- |
| Cluster, Talos, storage, networking, secrets, or infrastructure | [homelab-gitops](.omp/skills/homelab-gitops/SKILL.md) |
| Ticket queue, incident fix/closure, lessons, or recall | [homelab-tickets](.omp/skills/homelab-tickets/SKILL.md), then `infrastructure/forgejo/skills/README.md` and `infrastructure/forgejo/skills/acceptance.md` |
| Victoria metrics, logs, traces, or observability reports | [victoria-reports](.omp/skills/victoria-reports/SKILL.md) |
| Supervised incident `run` or `resume` | `.omp/README.md` and the named contract under `.omp/commands/` |

Do not duplicate the incident state machine, lesson-recovery protocol, query
cookbooks, or application-archive checklist in new instructions.

## Documentation and PR formats

- Use direct English technical prose in repository documentation. Preserve the
  Chinese output contracts of incident commands and Victoria dashboards; keep
  identifiers, typed states, queries, label keys, and units verbatim.
- Use UTF-8, LF, two-space indentation, final newlines, relative links, and the
  surrounding document's placeholder and command style.
- Keep public incident PRs terse: what changed, one line why, and
  `homelab-tickets#<N>`. Incident evidence and internal detail stay in Forgejo.
- After pushing, follow checks for the exact head revision. Pending, skipped,
  unreadable, or stale-head checks are not green.
- After a requested post-merge check, bind verification to the recorded merge
  SHA. Run only the authorized reconcile step and use bounded, read-only
  convergence checks; an applied revision without current readiness is not
  success.

## Validation

Use the narrowest checks that cover the changed inputs:

- **Documentation or skill files only:** run `prek run --files <changed-files>`
  and check skill frontmatter, relative links, and code fences. Do not render or
  mutate infrastructure.
- **Kubernetes inputs:** use the relevant render, `flate test all --base main`,
  changed-manifest kubeconform checks, and server-side dry-run where required.
- **CI helper changes:** run `python3 -m unittest discover -s .github/scripts`.
- **Infrastructure inputs:** run only the affected DNSControl, Compose,
  ShellCheck, or rendered Talos validation.
- **Published docs:** run the Zensical build pinned in
  `.github/workflows/docs.yaml` when `docs/` or `mkdocs.yml` changes.

`just lint` is the canonical full-repository lint command. Never use
`apply-ks`, `reconcile`, or `forgejo sync` as documentation validation.
