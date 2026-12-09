# Dashboard contract

For an explicitly requested report, write exactly one HTML file in Simplified
Chinese with `lang="zh-CN"`. It is a **paged dashboard**, not a document: large
values, gauge/stat cards, and one to four charts per page with short captions.
It opens offline with no external CSS, JavaScript, fonts, images, or fetches.
Inline SVG is allowed. Support light/dark with `prefers-color-scheme` and print
as clean pages.

## Default pages

1. **可靠性总览** — API server, gateway, Ceph healthy-time, and backup-freshness
   gauges; critical/warning alerts, scrape targets down, failing probes,
   not-ready pods and Flux resources, and etcd leader flips; one trend chart.
2. **存储与备份** — Ceph health and bad PGs, stale Kopiur policies, snapshot and
   repository failures, foreign snapshots, oldest backup age, reconcile p95;
   hours since last successful backup and backup size per `policy`; Kopiur
   resources by `kind`/`phase`; snapshots per repository `name`.
3. **流量与日志** — HTTP response classes, top error-pattern log pods,
   trace-service count/coverage, and the most important protocol or error facts.

Each page has a number/title, KPI cards first, charts that fit, then one short
caption. Do not render an appendix, method/limits, label coverage, findings,
evidence, raw queries, reference tables, or long lists. Those remain internal
checks or concise chat context.

## Composition

- Start from [the bundled template](../assets/report.html). Replace header
  placeholders and `{{PAGES}}` with repeated `<section class="page">` blocks.
  Delete unused pages and instructional HTML comments.
- HTML-escape all dynamic text (`&`, `<`, `>`, `"`). Never inject query output
  as raw HTML.
- Use gauges for percentages, stat cards for single values, inline SVG lines for
  trends, and bars for categories/top-N. Include axes, units, zero baselines,
  `<title>`, and `<desc>`; no decorative charts.
- Body text is at least 15px, chart labels at least 14px in a roughly 650-unit
  SVG, and KPI values at least 1.7rem. Use a 1500px page width, 1680px at
  ≥1800px viewport, so high-resolution screens get larger charts.
- Write to `temp/<YYYYMMDD-HHMMSS>-<slug>.html`, creating `temp/` if needed.
  The directory is gitignored; never commit the generated report.
- If a source failed or was not queried, mark the dashboard `不完整` and use
  `查询失败` or `未采集` cards. Reserve `无数据` for a successful empty result.
  Never present a single-source dashboard as complete.

The report is static evidence, not an app: no scripts, animation, interactive
state, or external dependencies.

## Verification

Before delivery:

1. Match every displayed value to raw results and every timestamp to the chosen
   window.
2. Check that placeholders are gone, dynamic text is escaped, secrets are
   absent, and there are no external references.
3. Parse the HTML and open it in a browser when available. Check light/dark and
   print pages where supported.
4. Confirm that no appendix, coverage, findings, method, or raw-query sections
   leaked into the dashboard.
5. Confirm required-domain coverage or mark the artifact incomplete.
6. Let the access cleanup trap remove port-forwards and private raw data.
   Deliver the report path, verdict, and limitations in chat.
