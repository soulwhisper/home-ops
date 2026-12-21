# Lesson dispatch and recovery

## Dispatch

For a distinct root cause, dispatch the tickets repository's `lessons.yml`
workflow. It writes `learnings/YYYY-MM-DD-ticket<N>-<slug>.md` according to the
authoritative `skills/lessons.md`. A supervised run supplies all three inputs;
`action_key` is the full occurrence key:

```bash
gt_api -X POST "$F/actions/workflows/lessons.yml/dispatches?return_run_details=true" \
  -d '{"ref":"main","inputs":{"ticket":"<N>","run_id":"<RUN_ID>","action_key":"<RUN_ID>:lesson:<MERGE_SHA>"}}'
```

A manual dispatch with both `run_id` and `action_key` omitted is unkeyed.
Supplying only one is invalid. A keyed run ID matches
`[0-7][0-9A-HJKMNP-TV-Z]{25}`; the action key is
`<RUN_ID>:lesson:<40 lowercase hex merge SHA>`.

Dispatch is operator-only and unavailable through Gitea MCP. The NAS has no
runner. Do not dispatch without a trusted external runner online; record
`NEEDS_HUMAN(resume_stage=LEARN_PENDING)` instead. Use the same user for
keyed dispatches and the repository's `TICKETS_TOKEN`. Record the returned
`workflow_run_id` with the accepted intent. For a recurrence use the original
lesson's source ticket instead of a new dispatch.

## Dispatch state

Persist `dispatch_state` and `supersedes` in the lesson-only master action
record. Allowed states are `not_sent`, `dispatching`, `unknown`, `accepted`,
`rejected`, and `done`.

1. Start at `not_sent`; append `dispatching` immediately before the API call.
2. Set `accepted` only when creation is accepted. Set `rejected` only when the
   response definitively establishes that no run was created.
3. A timeout or crash after `dispatching` without `accepted` becomes `unknown`.
4. A verified result artifact sets both `state=done` and `dispatch_state=done`.
5. Only `not_sent` or `rejected` starts an initial dispatch. `dispatching` and
   `unknown` never authorize one.

After `accepted`, record `next_check_at` and a bounded `dispatch_deadline`.
Zero matches before that deadline means `LEARN_PENDING`; after it, route to
`NEEDS_HUMAN(resume_stage=LEARN_PENDING)`. Recheck runs and artifacts at the
deadline and adopt anything now present. Any continued wait needs fresh
`next_check_at` and `dispatch_deadline` values.

For `unknown` with zero matches, independent human-verified evidence of
non-creation may record `rejected` plus `rejection_evidence` and resume
`LEARN_PENDING`. Zero matches alone never qualifies.

## Deterministic recovery for keyed dispatches

After a timeout, restart, or unknown result, recover the original run before
considering another dispatch:

1. Paginate `GET $F/actions/runs?limit=50&page=<P>` until a short page. Read
   `workflow_runs`. Require `event=workflow_dispatch`,
   `path=lessons.yml@refs/heads/main`, and `head_branch=main`.
2. Match `display_title` exactly to `lesson <N> <RUN_ID> <ACTION_KEY>` from
   the workflow's `run-name`. Gitea does not return raw dispatch inputs. Match
   the recorded `workflow_run_id` when known, not a job ID or `run_number`.
   Record `id`, `status` and `conclusion`. Only `status=completed` is terminal;
   use `conclusion` for the outcome. A conflicting ID or title stops recovery.
3. Adopt a single match. Multiple keyed runs are valid only when every
   earlier run has a `failure` or `cancelled` conclusion and is recorded as
   superseded; adopt the latest human-authorized attempt. Any other multiple
   match is ambiguous and stops recovery.
4. Verify the result artifact. Ordinary success requires a Git lesson file
   whose frontmatter contains the exact `aiops_action` and `aiops_run`.
   `NO_LESSON` success requires one source-ticket comment containing all of:
   - `<!-- aiops-no-lesson -->`;
   - `<!-- aiops-action:<RUN_ID>:lesson:<MERGE_SHA> -->`;
   - `aiops_run: <RUN_ID>`;
   - `aiops_workflow_run: <WORKFLOW_RUN_ID>`.

   The comment's `user.id` must equal the adopted run's `trigger_actor.id`. Its
   `created_at` must be at or after the run's `created_at` and, when `completed_at` is
   nonzero, at or before `completed_at`. Marker text without this same-run
   author/time evidence is not proof. A valid artifact remains authoritative
   over a later unrelated workflow failure.
5. Inspect `GET $F/actions/runs/<WORKFLOW_RUN_ID>/jobs`. Only when needed to
   explain an inconclusive run or missing artifact, inspect
   `GET $F/actions/runs/<WORKFLOW_RUN_ID>/logs`. A green job does not replace the Git or
   keyed-comment artifact.
6. A terminal `failure` or `cancelled` run without a valid artifact becomes
   `NEEDS_HUMAN(resume_stage=LEARN_PENDING)`. A nonterminal run without a
   settled artifact records `next_check_at` and a bounded `execution_deadline`.
   Expiry becomes `NEEDS_HUMAN` with the run ID, status, and bounded diagnostics.
   Recheck status and artifacts before every resume; every continued wait needs
   fresh bounds. The master never cancels a run automatically.
7. A human may approve a same-key retry only after terminal `failure` or
   `cancelled` and confirmed absence of a valid artifact. Record the earlier
   status and superseded state, then create a new `not_sent` action whose
   `supersedes` identifies that attempt. Dispatch the identical
   ticket/run_id/action_key and recover the new run ID. Never blindly retry.

Zero matches after `dispatching` or `unknown` retains `dispatch_state=unknown`
and routes to `NEEDS_HUMAN(resume_stage=LEARN_PENDING)`. Missing or
conflicting run identities and ambiguous multiple matches also stop recovery. No
zero-match result authorizes another dispatch.

## Manual unkeyed unknown outcomes

Keyed deterministic recovery and its completion guarantee do not apply to
manual unkeyed dispatches. Identify the run by ticket, dispatch time, and
available run identity; inspect jobs/logs or the expected lesson file as
applicable. Manual `NO_LESSON` writes no keyed source-ticket comment and remains
logs-only. Never automatically redispatch an unknown manual outcome.

## Verify remembered artifacts

For a keyed lesson, verify exact `aiops_action` and `aiops_run` frontmatter.
For a manual unkeyed lesson, verify the expected file and its agreement with
source-ticket evidence; keyed frontmatter is not required. Verify a recurrence
comment on the existing lesson's source ticket when applicable.

A keyed `NO_LESSON` comment closes recovery only for its own run; it is not
retained lesson content. On later diagnosis, read matching lesson files and
full source-ticket timelines. Retain only facts and verification queries, never
secrets or raw log dumps.
