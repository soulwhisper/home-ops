---
name: homelab-tickets
description: >
  Use whenever work involves ai-ops tickets: checking, triaging, fixing,
  verifying, or closing Gitea homelab-tickets issues, writing a lesson under
  learnings/, or recalling incident memory. Trigger on "check tickets", "work
  the ticket queue", "close #N", "write the lesson", "did we see this before",
  "工单", "事件复盘", "关闭工单", and "历史故障".
---

# homelab-tickets

Operate the incident queue through **check → fix → verify → learn → remember**.
The queue is `${TICKETS_REPO:-soulwhisper/homelab-tickets}` on
`${GITEA_URL:-http://nas.homelab.internal:9003}`.

## Authority and boundaries

- Before working a ticket, read `infrastructure/gitea/skills/README.md` and
  `acceptance.md`. They own ticket anatomy, lifecycle, and verification. The
  tickets repository holds a synced copy; this repository is authoritative.
- Tickets and `learnings/` live in the Gitea tickets repository, not in this
  checkout. Use Gitea for required recall and long-term memory. If another
  instruction names a different memory backend, surface the conflict instead
  of silently switching.
- Follow `homelab-gitops` for every cluster read or change. The fix is a Git
  branch and GitHub PR; agents propose and the human merges.
- Never edit consumer incident markers or create manual tickets for alerts.
  The consumer owns intake and deduplication.
- Never print tokens or decrypted values. Honor `GITEA_TOKEN_FILE`, then the
  documented 1Password fallback for authorized writes.
- Holmes comments are hypotheses. Silence, inhibition, and an empty
  Alertmanager response are not healing.

## Lifecycle

1. **Check.** Read open issues and every comment page. Triage HIGH before
   MEDIUM, then oldest; identify real findings, noise, and duplicate root
   causes.
2. **Claim.** With write authorization, comment `taking` and assign yourself
   before starting work. Close duplicates only with a link to the surviving
   ticket; preserve all markers.
3. **Recall.** Search matching Gitea issues, full source-ticket timelines,
   and `learnings/` before choosing a runbook. Read the full lesson for a
   recurrence; a filename listing is only discovery.
4. **Diagnose and fix.** Reproduce the original signal from raw metrics or
   logs. Record the exact query for later verification. Make the conservative
   Git change, open a terse PR, and comment its link on the ticket.
5. **Verify.** After merge and reconciliation, apply the ticket class's
   acceptance criteria to the same scope and every affected instance. Honor
   evaluation, `for:`, notification, and observation delays.
6. **Close.** Only after acceptance and applicable approval, add one closing
   comment containing the PR, before/after evidence with timestamp, and root
   cause; then close the issue.
7. **Learn.** Only the operator may dispatch one keyed lessons workflow for a
   distinct root cause. Follow [lesson recovery](references/lesson-recovery.md).
   For a recurrence, use the existing lesson's source ticket instead of a new
   file. Do not dispatch without a trusted external runner; none is deployed
   on the NAS. Never blindly redispatch an unknown outcome.
8. **Remember.** Verify the keyed lesson or `NO_LESSON` artifact. On later
   incidents, recall the lesson and its full source ticket before diagnosing.

## References

| Task | Reference |
| --- | --- |
| Intake facts, queue/claim/recall API, fix, verification, and closure | [Ticket workflow](references/ticket-workflow.md) |
| Keyed lesson dispatch, deterministic recovery, and remembered artifacts | [Lesson recovery](references/lesson-recovery.md) |

Do not close on Holmes' word, before reconciliation, or without the required
observation window. Do not copy secrets or raw log dumps into tickets, PRs, or
memory, and never delete or synchronize another writer's `learnings/` files.
