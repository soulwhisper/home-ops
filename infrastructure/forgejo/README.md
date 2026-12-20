# Forgejo ai-ops ticket layer (GitOps-tracked)

This directory owns only the **static content** of `homelab-tickets`.
The Forgejo server and Actions runner must be provisioned separately.

| Dir | Syncs to | Content |
|---|---|---|
| `skills/` | `homelab-tickets/skills/` | Instructions for the lesson-writing agent invoked by Forgejo Actions on the runner, including shared ticket conventions and acceptance criteria |
| `workflows/` | `homelab-tickets/.forgejo/workflows/` | Repo workflows (manual dispatch only — no cron, no auto-fixers) |

**Not tracked here** (by design): the tickets themselves (Forgejo issues) and
`learnings/` (agent-written memories). Back up the Forgejo database and
repository data together. Syncing these files cannot recover either.

Ticket intake is implemented by the webhook-relay's single, serialized consumer
(`kubernetes/apps/monitoring-system/webhook-relay/app/ticket_consumer.py`), not a
direct POST-per-finding sink. It is runtime code, so it stays with its Pod and
CI tests here; the tickets repo only holds static docs and workflows. Durable
incident/event markers provide indexed (search-hint, full-scan fallback)
lookup and replay suppression. Human merge and failure intervention remain required. Closure and lessons dispatch may be manual or evidence-gated through an explicitly merged post-merge plan; no autonomous fixer or complete API audit history is implied.

## Sync

This repo is the source of truth; after editing `skills/` or `workflows/`, run
`just forgejo sync`. It mirrors both dirs into the tickets repo (`skills/`,
`.forgejo/workflows/`) and pushes one commit, authenticating with
`$FORGEJO_TOKEN_FILE` (default `~/forgejo_tickets.key`) or 1Password
`forgejo.pat_tickets`. GitHub CI cannot reach the intranet NAS, so sync is an
operator step. The tickets repo also tracks `learnings/` — written by the
lessons workflow, never by sync; the recipe does not touch it.

The lessons workflow needs two repository Actions secrets in the tickets repo:
`TICKETS_TOKEN` (`pat_tickets`; Forgejo reserves the `FORGEJO_`/`GITEA_`
prefixes) and `LLM_API_KEY` (`agentgateway.llm_agent`). `TICKETS_TOKEN` must
permit issue reads, Actions run/job reads, source-ticket comment writes, and Git pushes. For a keyed
supervised dispatch, ordinary lesson success requires the pushed Git file's
exact `aiops_action` **and** `aiops_run` frontmatter. `NO_LESSON` success
instead requires all four exact lines in the same source-ticket comment:
`<!-- aiops-no-lesson -->`, the exact `aiops-action` marker, exact
`aiops_run: <RUN_ID>`, and `aiops_workflow_run: <WORKFLOW_RUN_ID>`. The
comment's `user.id` must equal the adopted run's `trigger_user.id`, with
`created_at` at or after the run's `created` and, only when `stopped` is
nonzero, at or before `stopped`; marker text without this run-bound author/time
evidence is insufficient.
These artifacts remain valid even when a later
unrelated workflow step fails; record `run.status` as evidence. A run whose
`run.status` is `failure` or `cancelled` and which has no valid artifact
routes to `NEEDS_HUMAN(resume_stage=LEARN_PENDING)`, never indefinite pending.
An adopted nonterminal run without a settled artifact records `next_check_at`
and a bounded `execution_deadline`; expiry likewise routes to that human state
with run ID, current `run.status`, and bounded diagnostics. Before resuming,
recheck status and artifacts: terminal runs or valid artifacts follow normal
completion. Every other return to `LEARN_PENDING`, including runner repair or
an explicitly extended wait, requires fresh `next_check_at` and a new bounded
`execution_deadline`. Human cancellation without a valid artifact uses the
supersession path. The master never cancels automatically. Only explicit human approval authorizes a same-key retry. Multiple exact-input
runs require every earlier attempt to have `run.status` of `failure` or
`cancelled` and be recorded as superseded, with the latest human-authorized
attempt adopted; all other multiple matches are ambiguous and stop recovery.
Never blindly retry. The `NO_LESSON` comment is same-run recovery evidence, not
long-term lesson content.

Deterministic recovery applies only to keyed supervised dispatches. Initial
dispatch is allowed only for a recorded `not_sent` intent or a response that
definitively rejected creation. `accepted` with zero matches remains
`LEARN_PENDING` with `next_check_at` until `dispatch_deadline`, then becomes
`NEEDS_HUMAN(resume_stage=LEARN_PENDING)`. At that deadline, recheck
`actions/runs` and artifacts and adopt anything now present. Any continued wait
requires fresh `next_check_at` and a new bounded `dispatch_deadline`;
independent non-creation evidence follows the `rejected` path above.
Timeout/unknown dispatch plus zero
matches is `UNKNOWN` and immediately follows that human path. Neither case
proves non-creation or permits redispatch; only independent human-verified
non-creation evidence may record `rejected` plus `rejection_evidence` and
resume `LEARN_PENDING`. The approved same-key retry after `run.status` is
`failure` or `cancelled` above is a separate path. Manual unkeyed unknown outcomes are operator-managed by
ticket/time/run identity, jobs/logs, or the date/ticket/slug lesson path as
applicable. Manual `NO_LESSON` is logs-only, has no keyed `DONE` guarantee, and
must not be automatically redispatched. See `skills/lessons.md` for the
artifact contract and the `homelab-tickets` operator skill for dispatch
recovery and recall.

## Service requirements

The webhook relay, KRR, Forgejo MCP and cluster Homepage target
`http://10.10.0.100:9003`. Sync, the lessons workflow and Multica use
`http://nas.homelab.internal:9003`. Both addresses must reach the same
Forgejo instance. Without it, issue delivery, ticket access and lessons
are unavailable even if the Kubernetes workloads are healthy.

The lessons workflow needs a trusted runner with access to the Forgejo API,
the repository and the configured LLM endpoint. Restrict it to
operator-authored workflows.
