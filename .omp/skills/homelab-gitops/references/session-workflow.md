# Session workflow

## Evaluation means evaluation

For an evaluate, check, compare, or diagnose request, investigate and deliver a
report without edits, even for obvious fixes. Lead with decision-relevant gaps.
For each finding, give context, evidence, the simplest useful fix, its benefit,
and its main risk. Use live state when it informs the decision and flag
uncertainty where it changes the conclusion. Put version and coverage tables
last.

## Feature work is two-phase

1. Investigate and propose scope, expected effect, risk, verification, and
   rollback without editing.
2. After explicit approval, implement on a focused branch and open a PR. A
   single request that explicitly authorizes analysis followed by
   implementation already supplies that approval for the stated scope.

Keep PR evidence tied to the current head. Diagnose in-scope CI failures and
track any replacement revision; pending, unreadable, or stale-head checks are
not green.

## Post-merge convergence

When the user requests post-merge verification:

1. Read the PR's recorded merge SHA and confirm it is the merge of the approved
   head on the intended base. Do not infer a merge from a closed PR or branch
   state.
2. Run `just reconcile` only when that standing operator step is authorized.
   It is exactly:

   ```bash
   flux --namespace gitops-system reconcile kustomization gitops-system --with-source
   ```

   This pulls the Git revision and applies only the top-level Kustomization.
   Do not force-reconcile individual child Kustomizations or HelmReleases;
   their intervals and `dependsOn` order own subsequent reconciliation.
3. Bind the gate to the merge SHA. Every affected child Kustomization must have
   applied that Git revision and be `Ready=True`; record its condition reason.
   Every affected HelmRelease must be `Ready=True` with
   `status.observedGeneration` caught up to `metadata.generation`.
4. Verify the original failure or user-facing signal. An applied revision alone
   is not health, and stale readiness without the merged generation is not
   convergence.

Use a bounded read-only check. At the bound, record the target SHA, applied
revisions, and `next_check_at`, then return `PENDING_RECONCILE`; never poll
indefinitely. Report failure only for a completed error or an expired bound,
with the exact resource, condition reason, and concrete fix. Do not relabel an
intermediate state as success.
