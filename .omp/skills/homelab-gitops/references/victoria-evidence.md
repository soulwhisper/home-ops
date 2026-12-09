# Victoria evidence fallback

Use this procedure for label-only extraction or when the dedicated
`victoria-reports` skill is unavailable. Return bounded evidence in chat; do not
create an HTML report or a `temp/` dashboard for this path.

Confirm the context, open only the required forwards, and wait for readiness
before probing:

```bash
V=http://127.0.0.1:8428
L=http://127.0.0.1:9428
T=http://127.0.0.1:10428
START=$(date -u -d '1 hour ago' +%s)
END=$(date -u +%s)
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
wait_ready "$V/api/v1/query?query=1" || echo 'VMSingle not ready' >&2
wait_ready "$L/select/logsql/query?query=_time:1m&limit=1" || echo 'VictoriaLogs not ready' >&2
wait_ready "$T/select/jaeger/api/services" || echo 'VictoriaTraces not ready' >&2
```

Keep discovery bounded:

```bash
# Metric labels and matching series.
curl -fsS --get "$V/api/v1/labels" \
  --data-urlencode "start=$START" --data-urlencode "end=$END"
curl -fsS --get "$V/api/v1/series" \
  --data-urlencode 'match[]=gotk_resource_info' \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  --data-urlencode 'limit=200'

# Log fields and values.
curl -fsS --get "$L/select/logsql/field_names" \
  --data-urlencode 'query=_time:1h' --data-urlencode 'limit=200'
curl -fsS --get "$L/select/logsql/stream_field_values" \
  --data-urlencode 'query=_time:1h' \
  --data-urlencode 'field=kubernetes.pod_namespace' --data-urlencode 'limit=50'

# Trace services.
curl -fsS "$T/select/jaeger/api/services"
```

Use the dedicated skill's label vocabulary when it is installed. If it is
absent, report observed labels and values without inventing a vocabulary or
failing the whole task. For every backend that never becomes ready, report
`查询失败`. Return compact JSON or a table with the exact query and timestamp.
State that the dedicated skill was unavailable.

Every query remains read-only and bounded by time and a line/series limit. Empty
results are not proof of health. Let the `EXIT` trap clean up the forwards.
