# Gitea ai-ops ticket layer (GitOps-tracked)

This directory owns only the **static content** of `homelab-tickets`.
The [NAS Gitea stack](../synology/gitea/docker-compose.yml) runs the server only.

| Dir | Syncs to | Content |
|---|---|---|
| `skills/` | `homelab-tickets/skills/` | Instructions for the lesson-writing agent invoked by Gitea Actions on the runner, including shared ticket conventions and acceptance criteria |
| `workflows/` | `homelab-tickets/.gitea/workflows/` | Repo workflows (manual dispatch only — no cron, no auto-fixers) |

**Not tracked here** (by design): the tickets themselves (Gitea issues) and
`learnings/` (agent-written memories). Back up the Gitea database and
repository data together. Syncing these files cannot recover either.

Ticket intake is implemented by the webhook-relay's single, serialized consumer
(`kubernetes/apps/monitoring-system/webhook-relay/app/ticket_consumer.py`), not a
direct POST-per-finding sink. It is runtime code, so it stays with its Pod and
CI tests here; the tickets repo only holds static docs and workflows. Durable
incident/event markers provide indexed (search-hint, full-scan fallback)
lookup and replay suppression. Human merge and failure intervention remain required. Closure and lessons dispatch may be manual or evidence-gated through an explicitly merged post-merge plan; no autonomous fixer or complete API audit history is implied.

## Sync

This repo is the source of truth; after editing `skills/` or `workflows/`, run
`just gitea sync`. It mirrors both dirs into the tickets repo (`skills/`,
`.gitea/workflows/`) and pushes one commit over SSH to
`ssh://git@nas.homelab.internal:9004`. Verify the host key and register a
write-capable SSH key for the tickets repository first. GitHub CI cannot
reach the intranet NAS, so sync is an operator step. The recipe leaves
`learnings/` untouched.

For a TLS-enabled instance, set `GITEA_URL` to its HTTPS base URL. Only
HTTPS uses `$GITEA_TOKEN_FILE` (default `~/gitea_tickets.key`) or 1Password
`gitea.pat_tickets` for Git. Sync refuses plaintext HTTP; unset `GITEA_URL`
to use NAS SSH if your shell sets an HTTP URL for the REST API.

The lessons workflow needs two repository Actions secrets in the tickets repo:
`TICKETS_TOKEN` and `LLM_API_KEY` (`agentgateway.llm_agent`). The ticket token
must belong to the dispatching user and permit issue reads, Actions run/job
reads, source-ticket comment writes and Git pushes. For a keyed
supervised dispatch, ordinary lesson success requires the pushed Git file's
exact `aiops_action` **and** `aiops_run` frontmatter. `NO_LESSON` success
instead requires all four exact lines in the same source-ticket comment:
`<!-- aiops-no-lesson -->`, the exact `aiops-action` marker, exact
`aiops_run: <RUN_ID>`, and `aiops_workflow_run: <WORKFLOW_RUN_ID>`. The
comment's `user.id` must equal the adopted run's `trigger_actor.id`, with
`created_at` at or after the run's `created_at` and, only when `completed_at` is
nonzero, at or before `completed_at`; marker text without this run-bound author/time
evidence is insufficient.
These artifacts remain valid even when a later
unrelated workflow step fails; record `run.status` as evidence. A run whose
`run.conclusion` is `failure` or `cancelled` and which has no valid artifact
routes to `NEEDS_HUMAN(resume_stage=LEARN_PENDING)`, never indefinite pending.
An adopted nonterminal run without a settled artifact records `next_check_at`
and a bounded `execution_deadline`; expiry likewise routes to that human state
with run ID, current `run.status`, and bounded diagnostics. Before resuming,
recheck status and artifacts: terminal runs or valid artifacts follow normal
completion. Every other return to `LEARN_PENDING`, including runner repair or
an explicitly extended wait, requires fresh `next_check_at` and a new bounded
`execution_deadline`. Human cancellation without a valid artifact uses the
supersession path. The master never cancels automatically. Only explicit human approval authorizes a same-key retry. Multiple keyed
runs require every earlier attempt to have `run.conclusion` of `failure` or
`cancelled` and be recorded as superseded, with the latest human-authorized
attempt adopted; all other multiple matches are ambiguous and stop recovery.
Never blindly retry. The `NO_LESSON` comment is same-run recovery evidence, not
long-term lesson content.

For keyed dispatches, record `workflow_run_id` from `return_run_details=true`.
Match the dispatch event, `lessons.yml@refs/heads/main` path and exact
`lesson <N> <RUN_ID> <ACTION_KEY>` title during recovery. Gitea returns a
terminal `status` of `completed` and puts the result in `conclusion`.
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
resume `LEARN_PENDING`. The approved same-key retry after `run.conclusion` is
`failure` or `cancelled` above is a separate path. Manual unkeyed unknown outcomes are operator-managed by
ticket/time/run identity, jobs/logs, or the date/ticket/slug lesson path as
applicable. Manual `NO_LESSON` is logs-only, has no keyed `DONE` guarantee, and
must not be automatically redispatched. See `skills/lessons.md` for the
artifact contract and the `homelab-tickets` operator skill for dispatch
recovery and recall.

## Service requirements

The NAS web UI and API use `http://nas.homelab.internal:9003`
(`10.10.0.100`). The relay, KRR, Gitea MCP, Homepage, Multica and the
lessons workflow use this LAN endpoint. HTTP does not protect API tokens
in transit. Keep it on the trusted LAN. Without the API, ticket delivery
and access fail even if the Kubernetes workloads are healthy.

Before Doco-CD starts Gitea, create `data` and `config` under
`/volume3/docker/gitea` writable by the rootless image user (`1000:1000`).
The SQLite database and repositories live in `data`; keep it together with
`config` and the encrypted server key. Do not mount a different forge's data
here. A fresh instance has neither historical issues nor Git contents.

The installer and self-registration are locked. Bootstrap the administrator
with `gitea admin user create` inside the server container, then create or
restore `soulwhisper/homelab-tickets` and its `main` branch. Give a dedicated
account access only to that repository. Populate `gitea.pat_tickets` in
1Password with its new PAT (issue and repository write, user read), then
check authenticated issue access and run the sync above. Reconnect Multica
and configure its webhook for `nas.homelab.internal:9400`. The egress policy
allows only `10.10.0.100:9400`; keep it aligned with the NAS DNS record.

There is no NAS Actions runner or Docker socket. Do not dispatch lessons
until a trusted external runner can reach the repository, the Gitea API and
the LLM endpoint. Ticket intake and manual issue updates need no runner.
