# Labels and required coverage

## Human-facing vocabulary

The archived Grafana boards `basement-health.json` and `kopiur-slo.json` are the
reference for workload, alert, HTTP/probe, storage, and Kopiur rows. Flux, log,
and trace rows were checked against `gotk_resource_info`, VictoriaLogs fields,
and Jaeger process tags. Use these labels in headings and grouping rather than
dumping raw label maps.

| Signal | Labels identifying the human entity |
| --- | --- |
| Workload | `namespace`, `pod`, `container`, `node`, `service`, `job`, `instance` |
| Flux | `gotk_resource_info`: `exported_namespace`, `name`, `customresource_kind`, `ready`, `revision` |
| Alerts | `alertname`, `severity`, `alertstate`, `namespace` |
| HTTP / probes | `code`, `envoy_response_code_class`, `probe_success`, `up` |
| Storage | `persistentvolumeclaim`, `storageclass`, `pool`, `device`, `mountpoint` |
| Kopiur | `policy`, `name`, `kind`, `phase`; histograms carry `le` |
| Logs | `_time`, `_msg`, `_stream`, `kubernetes.pod_namespace`, `kubernetes.pod_name`, `kubernetes.container_name`, `kubernetes.pod_node_name`, `kubernetes.pod_labels.app.kubernetes.io/name`, `level` |
| Traces | `service.name`, `operationName`, `duration`, `status.code`, `span.kind` |

Aggregation rules:

- Group by the human entity, not scrape target: `namespace`/`pod`/`service`
  before `instance`, and `policy`/`name` before `pod`.
- `_stream` is serialized labels; extract named fields instead of printing it.
- `_msg` is high-cardinality. Aggregate first, then quote at most five redacted
  lines per finding.
- State the unit and window for every number, such as `5m rate`, `30d budget`,
  `bytes`, or `µs`.

## Required label coverage

Use this matrix as an internal pre-delivery check, not a dashboard table. A
cluster-diagnosis dashboard covers nodes, pods, Flux, alerts, metrics, logs,
traces, storage, and backups, or is explicitly marked incomplete. Other reports
may deliberately cover diverse selected domains; never present a single-source
dashboard as complete.

For each domain, check the labels used, population query, display, and an
explicit `无数据`, `未采集`, or `查询失败` state.

| Domain | Labels to cover | Preferred display |
| --- | --- | --- |
| 工作负载 | `namespace`, `pod`, `container`, `node`, `service`, `job`, `instance`, `condition` | Stat cards; top-N horizontal bars for counts |
| 告警 | `alertname`, `severity`, `alertstate`, `namespace` | Severity composition bar and stat cards |
| HTTP/探针 | `code`, `envoy_response_code_class`, `probe_success`, `up` | Gauge/stat cards and response-class bar |
| 存储 | `persistentvolumeclaim`, `storageclass`, `pool`, `device`, `mountpoint` | Stat cards and top-usage bars |
| Kopiur | `policy`, `name`, `kind`, `phase` | Bargauge and bars |
| Flux | `exported_namespace`, `name`, `customresource_kind`, `ready`, `revision` | Stat cards; bars only for non-zero comparisons |
| 日志 | `_time`, `_msg`, `kubernetes.pod_namespace`, `kubernetes.pod_name`, `kubernetes.container_name`, `kubernetes.pod_node_name`, `kubernetes.pod_labels.app.kubernetes.io/name`, `level` | Top-N horizontal bars and stat cards |
| 链路 | `service.name`, `operationName`, `duration`, `status.code`, `span.kind` | Stat cards; latency/error bars when spans are queried |
| 直方图 | `le` | Bars with units when a histogram quantile is used; otherwise `未采集` |

Choose display by data shape:

- Percentage or ratio → gauge/donut KPI.
- Current count or single fact → large stat card with value and unit.
- Time series → inline SVG line chart with time axis and units.
- Categories or top-N → sorted horizontal bars with values.
- Histogram/quantile → bars with the unit; include `le` only for histogram
  queries.
- Successful empty result → grey `无数据` card, never an empty chart.
- Inline SVG → `<title>`, `<desc>`, axis labels, and a zero baseline; no scripts
  or external chart libraries.
