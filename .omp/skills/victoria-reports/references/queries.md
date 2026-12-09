# Query cookbook

Run each section in the same shell as [access and readiness](access.md), only
when its corresponding readiness flag is true. Otherwise record `查询失败` and
skip that source. Raw responses stay under `$TMP`; expose only bounded,
redacted excerpts.

## Metrics

Run only when `V_READY=true`:

```bash
V=http://127.0.0.1:8428
START=$(date -u -d '6 hours ago' +%s)
END=$(date -u +%s)
curl -fsS --get "$V/api/v1/query" \
  --data-urlencode 'query=sum(up)' \
  --data-urlencode "time=$END" >"$TMP/metrics-up.json"
curl -fsS --get "$V/api/v1/query_range" \
  --data-urlencode 'query=topk(20, sum by (namespace) (rate(container_cpu_usage_seconds_total[5m])))' \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  --data-urlencode 'step=300' >"$TMP/metrics-cpu.json"
curl -fsS --get "$V/api/v1/labels" \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  >"$TMP/metric-labels.json"
curl -fsS --get "$V/api/v1/label/namespace/values" \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  >"$TMP/metric-namespaces.json"
curl -fsS --get "$V/api/v1/series" \
  --data-urlencode 'match[]=gotk_resource_info' \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  --data-urlencode 'limit=200' >"$TMP/flux-series.json"
```

- Use `query` with `time=$END` for a reproducible current verdict and
  `query_range` for trends. PromQL has no series-limit parameter: aggregate
  totals, use `topk` for ranked results, and choose `step` to keep
  `series_count × range / step` under roughly 1.5k points: 1m for ≤6h, 5m for
  ≤5d, 10m for 7d, and 1h for 30d.
- Bound label and series discovery with the same `start`/`end`; cap series with
  `limit` and cap displayed label lists locally.
- Use rate windows at least four times the 30–60s scrape interval. `[1m]` is
  usually noise.
- Query Flux with `gotk_resource_info{ready!="True"}` grouped by
  `exported_namespace`, `name`, and `customresource_kind`, matching the existing
  Flux alerts and including `Unknown`. Compare revision to the merge SHA; stale
  readiness is not convergence.
- Query alerts with `ALERTS{alertstate="firing"}` grouped by `alertname`,
  `severity`, and `namespace`; retained series provide history.
- For missing series, inspect `up{job=...}` and scrape/rule health.
  `RecordingRulesNoData` or flat ingestion invalidates downstream conclusions.

## Logs

Run only when `L_READY=true`:

```bash
L=http://127.0.0.1:9428
Q='_time:1h kubernetes.pod_namespace:"selfhosted-apps" _msg:~"(?i)error|fail|timeout"'
curl -fsS --get "$L/select/logsql/query" \
  --data-urlencode "query=$Q" --data-urlencode 'limit=200' \
  >"$TMP/logs.jsonl"

curl -fsS --get "$L/select/logsql/field_names" \
  --data-urlencode 'query=_time:1h' --data-urlencode 'limit=200' \
  >"$TMP/log-fields.json"
curl -fsS --get "$L/select/logsql/stream_field_values" \
  --data-urlencode 'query=_time:1h' \
  --data-urlencode 'field=kubernetes.pod_namespace' --data-urlencode 'limit=50' \
  >"$TMP/log-namespaces.json"

curl -fsS --get "$L/select/logsql/query" --data-urlencode \
  'query=_time:1h | stats by (kubernetes.pod_namespace, kubernetes.pod_name) count() as n | sort by (n desc) | limit 20' \
  --data-urlencode 'limit=20' >"$TMP/log-counts.json"
```

- LogsQL filters include `field:value`, `field:~"regex"`, and `_time:<window>`.
  Start broad with time and namespace, then narrow by pod, container, and text.
- `/select/logsql/query` returns JSON Lines. Use local `jq` or a script to count,
  select, and redact before emitting any excerpt; never `cat` the raw files.
  `/select/logsql/stats_query` returns a Prometheus-style vector;
  `/select/logsql/hits` returns timestamped histogram counts.
- `_time` is ingestion time. Include event time from `_msg` when available and
  do not infer a cause from outside the chosen window.
- Redact tokens, cookies, authorization headers, and connection strings from
  bounded excerpts and disclose that redaction occurred.

## Traces

Run only when `T_READY=true`:

```bash
T=http://127.0.0.1:10428/select/jaeger
curl -fsS "$T/api/services" >"$TMP/trace-services.json"
curl -fsS "$T/api/services/<service>/operations" >"$TMP/trace-operations.json"
curl -fsS --get "$T/api/traces" --data-urlencode 'service=<service>' \
  --data-urlencode "start=$(date -u -d '2 hours ago' +%s000000)" \
  --data-urlencode "end=$(date -u +%s000000)" --data-urlencode 'limit=20' \
  >"$TMP/traces.json"

# Service and operation names are discovery output, capped for display.
jq -c '(.data // .)[:50]' "$TMP/trace-services.json"
jq -c '(.data // .)[:50]' "$TMP/trace-operations.json"
```

- Jaeger `start`, `end`, and `duration` use microseconds.
- Service and operation discovery endpoints do not accept time/limit
  parameters. Use them only for discovery and cap displayed names; evidence
  queries through `/api/traces` require `start`, `end`, and `limit` as above.
- Correlate a slow or error trace to logs by `service.name` and a ±1m span
  window; correlate metrics with the same service and a ±2m window.
- No traces means not sampled or collected, not no failures. Tail sampling keeps
  errors, GenAI chat, and `tools/call` spans plus a 10% baseline.
