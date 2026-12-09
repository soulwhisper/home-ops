---
name: victoria-reports
description: >
  Use for read-only evidence from VictoriaMetrics, VictoriaLogs, and
  VictoriaTraces: metric queries, LogsQL grep, trace lookup, Flux/alert state,
  incident timelines, and one-file HTML reports. Trigger on "victoria",
  "vmsingle", "vmauth", "LogsQL", "query metrics", "grep logs", "trace
  lookup", "observability report", "incident timeline", "html report",
  "指标报告", "日志检索", "链路排查", and "可观测性报告".
---

# Victoria stack evidence and reports

Turn an observability question into bounded, read-only evidence. Answer narrow
queries and label-only extraction in chat. For an explicitly requested
observability or HTML report, deliver one self-contained Chinese dashboard;
raw JSON alone is not a report.

## Hard boundaries

- Read-only. No cluster or Flux mutations, ticket changes, or project-file
  edits outside the requested report artifact.
- Never print secrets, tokens, passwords, authorization headers, connection
  strings, or private keys. Redact matching log lines and disclose redaction.
- Bound every evidence query with an explicit time window and a line/series
  limit supported by the endpoint. PromQL `query`/`query_range` have no limit
  parameter; bound their output with aggregation or `topk`, and bound range
  responses with `step`. Cap displayed output from discovery endpoints that
  accept no limit, and never use discovery alone as evidence. Record why the
  window was chosen. Metrics/logs/traces retention is 30d/90d/14d; older data
  is not retained, so health cannot be assessed for that range.
- Empty is not healthy. Distinguish `no data`, `zero`, `not collected`, and
  `query failed`; check collection health before concluding anything.
- Every finding needs a timestamp, exact query, and observed value or bounded
  excerpt. Never invent a metric, log line, trace, or corroboration.
- Silence, an empty Alertmanager response, and a quiet log stream do not prove
  healing. No traces can mean not sampled or not collected.
- Corroborate high-severity findings with a second signal where possible and
  record failed corroboration. Do not present a metric-only hypothesis as
  confirmed by logs or traces.

## Output contracts

| Request | Deliverable |
| --- | --- |
| Label discovery, a bounded query, or incident evidence | Compact chat table or JSON with exact queries, windows, timestamps, values, and limits. Do not create HTML. |
| Observability report, incident dashboard, or HTML report | Exactly one Simplified Chinese HTML file with `lang="zh-CN"`, written to `temp/<YYYYMMDD-HHMMSS>-<slug>.html`. Leave it uncommitted and report its path. |

A dashboard is a paged visual summary, not an evidence dump. Keep raw queries,
coverage checks, methods, and long findings out of the HTML; summarize the
verdict and limitations in chat.

## Workflow

1. State the question, entities, time window, and evidence needed.
2. Confirm the Kubernetes context, open the required port-forwards, and run
   readiness probes. Report an unavailable backend before using other sources.
3. Discover labels and fields, then narrow the queries. Keep raw output and
   exact commands in the private temporary directory; use bounded, redacted
   excerpts in deliverables.
4. Cross-check important findings and distinguish missing collection from
   successful empty results.
5. For a report request, render one dashboard from the bundled template. For a
   narrow evidence request, stop with the chat evidence and create no report.
6. Verify values against raw results, timestamps against the window, query and
   secret safety, and the requested output format. Open HTML in a browser when
   available.
7. Clean up port-forwards and temporary raw data. Deliver the verdict, evidence
   or report path, and remaining limits.

## References and asset

| Resource | Use |
| --- | --- |
| [Access](references/access.md) | Context, services, port-forwards, readiness, and cleanup. |
| [Labels and coverage](references/labels.md) | Human-facing labels, required domains, aggregation, and display selection. |
| [Query cookbook](references/queries.md) | Bounded Prometheus, LogsQL, and Jaeger requests and interpretation. |
| [Dashboard contract](references/dashboard.md) | Required pages, composition, escaping, SVG, and HTML verification. |
| [HTML template](assets/report.html) | Starting asset for an explicitly requested dashboard. |
