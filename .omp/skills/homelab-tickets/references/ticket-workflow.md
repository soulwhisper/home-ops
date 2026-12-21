# Ticket workflow

## Intake facts

Alertmanager sends findings through Robusta and the `webhook-relay`
`robusta-tickets` route to the serialized ticket consumer. MEDIUM/HIGH findings
enter the queue; warning alerts arrive as HIGH through `custom_severity_map`.

- Only Alertmanager-sourced `PROMETHEUS` findings are ticketed. Robusta builtin
  OOM/CrashLoop/ImagePull/Evicted findings do not enter ticket intake. The
  current relay has no Robusta-to-Feishu route; Alertmanager delivery is a
  separate path.
- One issue represents one alert and affected workload. Its first body line is
  `<!-- aiops-incident:<sha256(source, alertname, scope)> -->`; scope strips
  Deployment pod hashes so rollouts and rule-group storms share a ticket.
  Never edit or remove the marker.
- Comments record fire, resolve, and re-fire transitions. Re-notifications with
  unchanged occurrence identity—incident identity, fingerprint, resolved state,
  `starts_at`, and `ends_at`—are suppressed regardless of the 12-hour default
  or two-hour critical repeat interval. A new failure can reopen a closed
  issue; resolution never closes one.
- Holmes may add a `**Holmes investigation**` comment on create and at most once
  per six hours on reopen. Treat it as a hypothesis, and allow for its absence
  after timeout.
- Add only the `flap` label for repeated transitions; do not invent a taxonomy.

## Source of truth and memory

`infrastructure/gitea/skills/README.md` and `acceptance.md` are the local law.
`just gitea sync` copies that tree to the tickets repository after an
authorized change; tickets and `learnings/` themselves remain external data.

Use Gitea issues, comments, and `learnings/` as required incident memory. The
operator contract prohibits substituting Hindsight/ops-bank. The synced
`lessons.md` currently describes an optional Hindsight recall index, which
conflicts with that contract; surface the discrepancy and never treat an index
as the source of truth or a replacement for reading Gitea.

## Check the queue

Public reads need no token:

```bash
F="${GITEA_URL:-http://nas.homelab.internal:9003}/api/v1/repos/${TICKETS_REPO:-soulwhisper/homelab-tickets}"
for p in $(seq 1 100); do
  page=$(curl -fsS "$F/issues?state=open&type=issues&limit=50&page=$p")
  echo "$page" | jq -r '.[] | [.number, .updated_at[:16], .comments, .title] | @tsv'
  [ "$(echo "$page" | jq length)" -lt 50 ] && break
done

curl -fsS "$F/issues/<N>" | jq -r .body
for p in $(seq 1 100); do
  page=$(curl -fsS "$F/issues/<N>/comments?limit=50&page=$p")
  echo "$page" | jq -r '.[] | .created_at[:16] + "\n" + .body + "\n---"'
  [ "$(echo "$page" | jq length)" -lt 50 ] && break
done
```

Triage HIGH before MEDIUM, then oldest. Classify each as real, noise, or a
duplicate root cause. A burst with one underlying cause normally has one
surviving ticket; work the earliest and link the others.

## Claim and authenticate

Writes require `pat_tickets`; never print it. Use `GITEA_TOKEN_FILE` when set;
otherwise the default key file is `~/gitea_tickets.key`. If the selected file
is unreadable, use the 1Password fallback:

```bash
API="${GITEA_URL:-http://nas.homelab.internal:9003}/api/v1"
F="$API/repos/${TICKETS_REPO:-soulwhisper/homelab-tickets}"
TOKEN_FILE="${GITEA_TOKEN_FILE:-$HOME/gitea_tickets.key}"
if [[ -r "$TOKEN_FILE" ]]; then
  export GITEA_TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"
else
  export GITEA_TOKEN="$(op item get gitea --fields pat_tickets --reveal)"
fi
gt_api() {
  printf 'Authorization: token %s\n' "$GITEA_TOKEN" |
    curl -fsS -H @- -H 'Content-Type: application/json' "$@"
}
gt_api -X POST "$F/issues/<N>/comments" -d '{"body":"taking"}'
assignee=$(gt_api "$API/user" | jq -er .login)
assignees=$(gt_api "$F/issues/<N>" |
  jq -c --arg me "$assignee" '[.assignees[]?.login] + [$me] | unique')
gt_api -X PATCH "$F/issues/<N>" --data \
  "$(jq -nc --argjson assignees "$assignees" '{assignees:$assignees}')"
```

For a duplicate, comment `duplicate of #<survivor>` and close the loser with
`gt_api -X PATCH "$F/issues/<N>" -d '{"state":"closed"}'`. Do not touch markers.

## Recall before diagnosis

```bash
response=$(curl -sS -w '\n%{http_code}' "$F/contents/learnings") || exit $?
status="${response##*$'\n'}"
case "$status" in
  200) printf '%s\n' "${response%$'\n'*}" | jq -r '.[].name' ;;
  404) ;;  # No retained lessons yet.
  *) printf 'Gitea returned HTTP %s\n' "$status" >&2; exit 1 ;;
esac
```

Search matching issues and comments by alert, namespace/workload, symptom, and
root-cause class. For a recurrence, read the lesson and every page of its source
ticket before choosing a runbook. Report recurrence evidence; the orchestrator
decides whether to add a keyed recurrence comment.

## Diagnose, fix, and hand off

- Reproduce the signal from raw metrics or logs, not ticket prose. Record the
  query and scope for verification.
- Put the fix on a `home-ops` branch and open a GitHub PR. Public PR text is
  what changed, one line why, and `homelab-tickets#<N>`; internal incident
  detail stays in Gitea.
- Comment the PR link as soon as it exists. The human merges.
- Do not directly edit Flux-managed objects. A live one-off action requires
  explicit approval and a ticket record; an approved merged plan may authorize
  only its exact enumerated operations.

## Verify and close

Apply `infrastructure/gitea/skills/acceptance.md` for the finding class. For
an alert ticket, the minimum is:

1. The raw rule expression is normal for the same alert, namespace, workload,
   and every affected instance.
2. The consumer timeline contains the matching `**Event:** resolved` comment,
   or an evidenced explanation of why the alert cannot resolve yet.
3. Alert and Kyverno classes receive a 24-hour recheck before being called
   durable.

Suppression, inhibition, and empty Alertmanager results are not resolution.
After acceptance and applicable approval, add one comment and close:

```text
Fixed by soulwhisper/home-ops#<PR>.
Verification: <query> → <before> → <after> (<timestamp>).
Root cause: <one line>.
```

For a distinct root cause, continue with [lesson recovery](lesson-recovery.md).
A repeat root cause gets a recurrence record on the existing lesson's source
ticket, not another lesson.
