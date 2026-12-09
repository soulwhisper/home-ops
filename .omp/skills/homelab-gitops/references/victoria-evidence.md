# Victoria evidence fallback

Use this procedure for label-only extraction or when the dedicated
`victoria-reports` skill is unavailable. Return bounded evidence in chat; do not
create an HTML report or a `temp/` dashboard for this path.

Confirm the context, open only the required forwards, and wait for readiness
before probing. Keep all commands in the same shell so the `EXIT` trap runs only
after evidence collection is complete:

```bash
V=http://127.0.0.1:8428
L=http://127.0.0.1:9428
T=http://127.0.0.1:10428
START=$(date -u -d '1 hour ago' +%s)
END=$(date -u +%s)
TRACE_START=$((START * 1000000))
TRACE_END=$((END * 1000000))
pids=()
cleanup() { kill "${pids[@]}" 2>/dev/null || true; }
trap cleanup EXIT

kubectl -n monitoring-system port-forward svc/vmsingle-victoria-metrics-cluster 8428:8428 &
pids+=($!)
kubectl -n monitoring-system port-forward svc/victoria-logs-server 9428:9428 &
pids+=($!)
kubectl -n monitoring-system port-forward svc/victoria-traces 10428:10428 &
pids+=($!)

wait_ready() {
  for _ in $(seq 1 20); do
    curl -fsS "$1" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

V_READY=false
L_READY=false
T_READY=false
if wait_ready "$V/api/v1/query?query=1"; then
  V_READY=true
else
  printf '%s\n' 'VMSingle: 查询失败' >&2
fi
if wait_ready "$L/select/logsql/query?query=_time:1m&limit=1"; then
  L_READY=true
else
  printf '%s\n' 'VictoriaLogs: 查询失败' >&2
fi
if wait_ready "$T/select/jaeger/api/services"; then
  T_READY=true
else
  printf '%s\n' 'VictoriaTraces: 查询失败' >&2
fi
```

`bounded_query` emits at most the requested number of JSON entries. Any request
or parsing failure records `查询失败`; setting the backend flag false then skips
its later probes:

```bash
bounded_query() {
  local backend=$1 filter=$2
  shift 2
  local response
  if ! response=$(curl -fsS "$@"); then
    printf '%s: 查询失败\n' "$backend" >&2
    return 1
  fi
  # -e treats a missing data/values field (null) as a query failure.
  if ! jq -ce "$filter" <<<"$response"; then
    printf '%s: 查询失败\n' "$backend" >&2
    return 1
  fi
}

if [[ $V_READY == true ]]; then
  # Labels have no series-limit parameter; cap displayed entries locally.
  bounded_query VMSingle '.data[:200]' --get "$V/api/v1/labels" \
    --data-urlencode "start=$START" --data-urlencode "end=$END" || V_READY=false
fi
if [[ $V_READY == true ]]; then
  bounded_query VMSingle '.data[:200]' --get "$V/api/v1/series" \
    --data-urlencode 'match[]=gotk_resource_info' \
    --data-urlencode "start=$START" --data-urlencode "end=$END" \
    --data-urlencode 'limit=200' || V_READY=false
fi

if [[ $L_READY == true ]]; then
  # VictoriaLogs returns field metadata under values, not data. field_names
  # has no limit parameter, so cap its displayed entries locally.
  bounded_query VictoriaLogs '.values[:200]' --get "$L/select/logsql/field_names" \
    --data-urlencode 'query=_time:1h' || L_READY=false
fi
if [[ $L_READY == true ]]; then
  bounded_query VictoriaLogs '.values[:50]' --get "$L/select/logsql/stream_field_values" \
    --data-urlencode 'query=_time:1h' \
    --data-urlencode 'field=kubernetes.pod_namespace' \
    --data-urlencode 'limit=50' || L_READY=false
fi

if [[ $T_READY == true ]]; then
  # Discovery only: cap displayed service names.
  bounded_query VictoriaTraces '.data[:50]' "$T/select/jaeger/api/services" || T_READY=false
fi
if [[ $T_READY == true ]]; then
  # Evidence query: explicit service, time window, and result limit.
  bounded_query VictoriaTraces '.data[:20]' --get "$T/select/jaeger/api/traces" \
    --data-urlencode 'service=<service>' \
    --data-urlencode "start=$TRACE_START" --data-urlencode "end=$TRACE_END" \
    --data-urlencode 'limit=20' || T_READY=false
fi
```

Use the dedicated skill's label vocabulary when it is installed. If it is
absent, report observed labels and values without inventing a vocabulary or
failing the whole task. Return compact JSON or a table with the exact query and
timestamp. State that the dedicated skill was unavailable.

Metric, log, and series queries remain read-only and bounded by time and a
line/series limit. Discovery endpoints without limit parameters are capped for
display and used only for discovery. Empty results are not proof of health. Let
the `EXIT` trap clean up the forwards.
