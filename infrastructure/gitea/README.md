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

Commit changes to `skills/` and `workflows/` in this repo, then run
`just gitea sync` from the trusted LAN. GitHub CI cannot reach the NAS.
The recipe mirrors both directories from `HEAD` into `skills/` and
`.gitea/workflows/` in the tickets repo, leaving `learnings/` untouched.
It refuses to sync uncommitted changes in either source directory and
creates `main` only if the remote has no refs.

Sync defaults to `http://nas.homelab.internal:9003`. HTTP sends the token
in cleartext. For TLS, set `GITEA_URL` to the server's HTTPS base URL.
Both protocols use a PAT with repository write access from
`$GITEA_TOKEN_FILE` (default `~/gitea_tickets.key`). If the file is
unreadable or missing, the recipe uses `gitea.pat_tickets` from 1Password.

The lessons workflow needs two repository Actions secrets in the tickets repo:
`TICKETS_TOKEN` and `LLM_API_KEY` (`agentgateway.llm_agent`). The ticket token
must belong to the dispatching user and permit issue reads, Actions run/job
reads, source-ticket comment writes and Git pushes. See the
[lesson artifact contract](skills/lessons.md) and the operator's
[dispatch and recovery procedure](../../.omp/skills/homelab-tickets/references/lesson-recovery.md).

## Service requirements

The NAS web UI and API use `http://nas.homelab.internal:9003`. LAN and
Kubernetes clients resolve the name to `10.10.0.100`. HTTP does not protect
API tokens in transit. Keep it on the trusted LAN. Without the API, ticket
delivery and access fail even if the Kubernetes workloads are healthy.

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
check authenticated issue access and run the sync above.

Connect Multica to the same Gitea URL and register the webhook URL it
provides under `http://nas.homelab.internal:9400`. Inside Gitea and the
Multica backend, `nas.homelab.internal` maps to Docker's `host-gateway`
so both services reach the other's published port across Compose networks.
Gitea's strict egress policy requires the resolved IP and port, not just
the hostname. If Docker's gateway changes, check the mapping in Gitea's
`/etc/hosts` and update `GITEA__security__ALLOWED_HOST_LIST` in the
[Compose file](../synology/gitea/docker-compose.yml) to match the new
gateway on port `9400` (currently `192.168.10.1:9400`).

There is no NAS Actions runner or Docker socket. Do not dispatch lessons
until a trusted external runner can reach the repository, the Gitea API and
the LLM endpoint. Ticket intake and manual issue updates need no runner.
