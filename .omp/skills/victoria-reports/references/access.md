# Access and readiness

Run from the repository root so `.mise.toml` supplies the cluster environment.
This skill is self-contained for read-only evidence work.

```bash
kubectl config current-context
kubectl get nodes -o wide
kubectl -n monitoring-system get svc,httproute,pods
```

Port-forward the three backends in one shell. Capture each PID and clean up the
forwards and private raw-data directory on exit:

```bash
TMP=$(mktemp -d)
pids=()
cleanup() { kill "${pids[@]}" 2>/dev/null || true; rm -rf "$TMP"; }
trap cleanup EXIT

kubectl -n monitoring-system port-forward svc/vmsingle-victoria-metrics-cluster 8428:8428 &
pids+=($!)
kubectl -n monitoring-system port-forward svc/victoria-logs-server 9428:9428 &
pids+=($!)
kubectl -n monitoring-system port-forward svc/victoria-traces 10428:10428 &
pids+=($!)
# Optional: vmalert 8080, vmalertmanager 9093.

curl -fsS --retry 5 --retry-delay 1 --retry-connrefused \
  'http://127.0.0.1:8428/api/v1/query?query=1' >/dev/null
curl -fsS --retry 5 --retry-delay 1 --retry-connrefused \
  'http://127.0.0.1:9428/select/logsql/query?query=_time:1m&limit=1' >/dev/null
curl -fsS --retry 5 --retry-delay 1 --retry-connrefused \
  'http://127.0.0.1:10428/select/jaeger/api/services' >/dev/null
```

Retries cover forward startup latency; they do not establish backend health.

| Backend | Service in `monitoring-system` | Query surface | UI |
| --- | --- | --- | --- |
| Metrics | `vmsingle-victoria-metrics-cluster:8428` | Prometheus API `/api/v1/*` | VM UI through gateway |
| Metrics proxy | `vmauth-victoria-metrics-cluster:8427` | `/api/v1/query.*`, `/api/v1/label/.*`, `/select/logsql/*` | — |
| Logs | `victoria-logs-server:9428` | LogsQL `/select/logsql/*` | Logs UI through gateway |
| Traces | `victoria-traces:10428` | Jaeger API `/select/jaeger/*` | Traces UI through gateway |
| Alerts | `vmalert-victoria-metrics-cluster:8080` | Rules/alerts API | — |
| Alertmanager | `vmalertmanager-victoria-metrics-cluster:9093` | `/api/v2/*` | Alert UI through gateway |

Port-forwarding bypasses gateway authentication. Do not expose or share the
forwarded ports, and do not scrape public UIs for automation.
