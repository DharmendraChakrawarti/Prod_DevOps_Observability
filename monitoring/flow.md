# DC Music – Monitoring & Logging Stack

This document explains the **actual files in this `monitoring/` directory**: what they install, how metrics and logs travel through the EKS cluster, how dashboards are provisioned, and how alerts reach Slack.

> **Scope:** This guide is based on the configuration files in this directory. It explains the intended configuration and data flow; it does not claim that the cluster is currently running or that every alert has been tested.

## 1. What this folder builds

The folder provisions an observability stack in the Kubernetes namespace `monitoring`:

| Component | Main job | Config file |
|---|---|---|
| kube-prometheus-stack | Installs Prometheus, Grafana, Alertmanager, Node Exporter and kube-state-metrics | `prometheus/values.yaml` |
| Prometheus | Scrapes and stores time-series metrics | `prometheus/values.yaml` |
| Alertmanager | Groups, routes and sends metric alerts to Slack | `prometheus/values.yaml` |
| Grafana | Displays metrics, logs and alert data in dashboards | `prometheus/values.yaml`, `grafana/*.json` |
| Loki | Stores and queries container logs using LogQL | `loki/values.yaml` |
| Promtail | Runs on cluster nodes, reads container logs and pushes them to Loki | `loki/promtail-values.yaml` |
| PrometheusRule | Defines metric-based alert conditions | `prometheus/alerting-rules.yaml` |
| Loki ruler rules | Defines log-based alert conditions | `loki/alerting-rules.yaml` |

The application namespace referenced by the rules and dashboards is `dcmusic`. The observability services are installed in `monitoring`.

## 2. High-level architecture

There are two main telemetry paths:

- **Metrics path:** application / Kubernetes / node metrics → Prometheus → Grafana. Prometheus alert rules are evaluated and firing alerts go to Alertmanager → Slack.
- **Logs path:** container stdout/stderr → node log files → Promtail DaemonSet → Loki → Grafana. Loki's ruler evaluates LogQL rules and sends resulting alerts to Alertmanager → Slack.

```mermaid
flowchart TB
    subgraph EKS["AWS EKS Cluster"]
      subgraph APP["Namespace: dcmusic"]
        FE["Frontend Pod\nNginx"]
        BE["Backend Pod\nSpring Boot"]
        DB[("Amazon RDS MySQL")]
        BE <-->|"JDBC / HikariCP"| DB
      end

      subgraph MON["Namespace: monitoring"]
        NE["Node Exporter"]
        KSM["kube-state-metrics"]
        P["Prometheus"]
        AM["Alertmanager"]
        G["Grafana"]
        PT["Promtail DaemonSet\n(one pod per eligible node)"]
        L["Loki"]
      end
      FE -->|"container stdout/stderr"| PT
      BE -->|"container stdout/stderr"| PT
      PT -->|"HTTP push: /loki/api/v1/push"| L
      NE -->|"scraped metrics"| P
      KSM -->|"scraped Kubernetes state"| P
      FE -.->|"application metrics, if exposed and discovered"| P
      BE -.->|"Actuator / Prometheus metrics, if exposed and discovered"| P
      P -->|"Prometheus datasource"| G
      L -->|"Loki datasource / LogQL"| G
      AM -->|"Alertmanager datasource"| G
      P -->|"PrometheusRule alerts"| AM
      L -->|"Loki ruler / LogQL alerts"| AM
    end
    AM -->|"Slack webhook"| S["Slack channel\n#dcmusic-alerts"]
```

**Important distinction:** Prometheus normally *pulls/scrapes* metrics from targets. Promtail *pushes* log batches to Loki. Grafana queries Prometheus and Loki; it is the visualization layer, not the metrics or log collector.

## 3. End-to-end flow: what happens from where?

### A. Metrics flow

1. The application and Kubernetes components expose metrics endpoints.
2. Prometheus discovers scrape targets through the monitoring stack's Kubernetes monitoring resources and configured selectors.
3. Prometheus periodically scrapes metrics and stores samples in its time-series database.
4. Grafana queries Prometheus using PromQL to draw charts such as request rate, latency, JVM usage, CPU and memory.
5. The `PrometheusRule` resource defines alert expressions. Prometheus evaluates those expressions.
6. When an expression remains true for its configured `for` duration, Prometheus sends the alert to Alertmanager.
7. Alertmanager groups and routes alerts according to severity and sends Slack notifications using the webhook secret.

```mermaid
flowchart LR
    A["Application / Kubernetes / Node metrics"] --> B["Prometheus scrape"]
    B --> C["Prometheus TSDB\n7-day retention"]
    C --> D["Grafana\nPromQL dashboards"]
    C --> E["PrometheusRule\nevaluation"]
    E -->|"firing alert"| F["Alertmanager"]
    F --> G["Slack webhook"]
```

### B. Logs flow

1. Frontend and backend containers write logs to stdout/stderr.
2. Kubernetes' container runtime stores container logs on the worker nodes.
3. Promtail runs as a DaemonSet. The configuration uses a CRI pipeline stage to parse containerd/CRI log records.
4. Promtail sends the records to `http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push`.
5. Loki stores log chunks and indexes them for querying.
6. Grafana queries Loki using LogQL. The logs dashboard filters by namespace, container and pod, and can search for error/exception/failure patterns.
7. Loki's ruler evaluates the configured LogQL alert rules every minute and sends firing alerts to Alertmanager.
8. Alertmanager routes those alerts to Slack.

```mermaid
flowchart LR
    A["Frontend / Backend\nstdout + stderr"] --> B["Container runtime\nCRI log files on EKS nodes"]
    B --> C["Promtail DaemonSet\nCRI parsing"]
    C -->|"HTTP push"| D["Loki"]
    D --> E["Grafana\nLogQL dashboards"]
    D --> F["Loki ruler\nLogQL alert rules"]
    F -->|"alert"| G["Alertmanager"]
    G --> H["Slack"]
```

### C. Dashboard provisioning flow

The two dashboard JSON files are not manually imported through the browser by this script. The installer creates Kubernetes ConfigMaps from them and labels those ConfigMaps `grafana_dashboard="1"`. Grafana's dashboard sidecar watches labeled ConfigMaps across namespaces and loads the dashboard files.

```mermaid
flowchart TD
    A["grafana/app-dashboard.json"] --> C["ConfigMap: dcmusic-dashboard"]
    B["grafana/logs-dashboard.json"] --> D["ConfigMap: dcmusic-logs-dashboard"]
    C --> E["Label grafana_dashboard=1"]
    D --> E
    E --> F["Grafana dashboard sidecar"]
    F --> G["Grafana dashboards"]
```

## 4. File-by-file explanation

### `install.sh`

This is the entry point for installing the stack. It uses `set -euo pipefail`, so the script exits on most command failures, unset variables and failed pipeline commands.

| Step | What the script does | Why |
|---|---|---|
| 1 | Adds Prometheus Community and Grafana Helm repositories; updates them | Makes the Helm charts available |
| 2 | Creates namespace `monitoring` using apply | Provides a home for monitoring components |
| 3 | Creates or reuses `alertmanager-slack-secret` | Supplies the Slack webhook without committing it to Git |
| 4 | Installs/upgrades `kube-prometheus-stack` using `prometheus/values.yaml` | Installs Prometheus, Grafana, Alertmanager and exporters |
| 5 | Applies `prometheus/alerting-rules.yaml` | Adds application and monitoring metric alerts |
| 6 | Applies `loki/alerting-rules.yaml` | Creates the ConfigMap containing LogQL rules |
| 7 | Installs/upgrades Loki using `loki/values.yaml` | Starts the log storage/query service and ruler |
| 8 | Installs/upgrades Promtail using `loki/promtail-values.yaml` | Starts log collectors on EKS nodes |
| 9 | Creates two dashboard ConfigMaps and labels them | Lets Grafana's sidecar discover dashboards |
| 10 | Restarts the Grafana deployment | Prompts Grafana to reload provisioned datasources/dashboards |
| 11 | Prints access information and port-forward commands | Helps the operator open Grafana, Prometheus, Alertmanager and Loki |

**Slack secret behavior**

- If `SLACK_WEBHOOK_URL` is set in the shell environment, the script creates/updates the Kubernetes secret from it.
- If the variable is absent but the secret already exists, the script reuses the existing secret.
- If neither exists, the script creates a placeholder secret so the chart has the referenced secret. This placeholder is **not a working Slack webhook**; replace it before expecting notifications.

Example:

```bash
export SLACK_WEBHOOK_URL='https://hooks.slack.com/services/REPLACE/WITH/REAL/WEBHOOK'
./monitoring/install.sh
```

Do not paste a real webhook into source control, documentation, screenshots or chat.

### `prometheus/values.yaml`

This is the Helm values file for `kube-prometheus-stack`.

**Grafana**
- Exposes Grafana using a Kubernetes `LoadBalancer` Service.
- Configures the admin username/password as `admin` / `admin`.
- Enables a dashboard sidecar that watches ConfigMaps labeled `grafana_dashboard=1` across namespaces.
- Configures Prometheus as the default datasource.
- Adds Loki at `http://loki.monitoring.svc.cluster.local:3100`.
- Adds Alertmanager at `http://prometheus-kube-prometheus-alertmanager.monitoring.svc.cluster.local:9093`.
- Sets CPU and memory requests/limits.

**Prometheus**
- Keeps metrics for `7d`.
- Uses the selectors in this file to allow ServiceMonitor, PodMonitor and PrometheusRule resources across namespaces to be selected.
- The persistent volume claim example is commented out. The comments describe the current free-tier approach as ephemeral storage; data can be lost if the Prometheus pod is recreated.

**Alertmanager**
- Is enabled.
- Mounts the Kubernetes secret `alertmanager-slack-secret`.
- Reads the webhook from `/etc/alertmanager/secrets/alertmanager-slack-secret/slack-api-url`.
- Sends notifications to Slack channel `#dcmusic-alerts`.
- Groups alerts by alert name, namespace and severity.
- Uses a 30-second group wait, 5-minute group interval and default 4-hour repeat interval.
- Critical alerts repeat every hour; warning alerts every 4 hours.
- Suppresses `Watchdog` and `InfoInhibitor` notifications through the `null` receiver.
- Includes an inhibition rule that suppresses warning alerts in `dcmusic` when `DCMusicBackendDown` is firing.

**Node Exporter and kube-state-metrics**
- Resource requests and limits are set for both components.
- Node Exporter exposes host/node-level metrics.
- kube-state-metrics exposes Kubernetes object/state metrics such as deployments, pods and container restart state.

### `prometheus/alerting-rules.yaml`

This file defines a Kubernetes `PrometheusRule` resource named `dcmusic-alerts` in namespace `monitoring`. Its label `release: prometheus` is intended to match the Helm release selector.

It contains two groups:

**Application and pod alerts (`dcmusic.alerts`)**

| Alert | Condition in the file | Wait time | Severity |
|---|---|---:|---|
| `DCMusicBackendDown` | No available backend replicas OR matching backend scrape target is down | 1 min | Critical |
| `DCMusicFrontendDown` | Frontend deployment has zero available replicas | 2 min | Critical |
| `HighErrorRate` | HTTP 5xx rate is more than 5% of total request rate | 2 min | Critical |
| `HighResponseLatency` | P95 HTTP response latency is above 2 seconds | 5 min | Warning |
| `DBConnectionPoolExhausted` | Active HikariCP connections exceed 85% of max OR pending threads exceed 5 | 2 min | Critical |
| `HighPodCPU` | Pod CPU usage exceeds 80% of its configured CPU limit | 5 min | Warning |
| `HighMemoryUsage` | Pod memory working set exceeds 85% of its configured memory limit | 5 min | Warning |
| `PodCrashLooping` | Container restarts increase by more than 3 in 10 minutes | 0 min | Critical |
| `ContainerOOMKilled` | Last termination reason is `OOMKilled` | 0 min | Critical |
| `PodNotReady` | Pod Ready condition is false | 5 min | Warning |

**Monitoring/logging alerts (`monitoring.logging.alerts`)**

| Alert | Condition in the file | Wait time | Severity |
|---|---|---:|---|
| `LokiDown` | Loki StatefulSet has zero ready replicas | 2 min | Critical |
| `PromtailDown` | Promtail DaemonSet has unavailable pods | 5 min | Warning |

`for` is the duration an alert expression must remain true before the alert becomes firing. A `for: 0m` rule has no extra waiting period.

### `loki/values.yaml`

This configures Loki as a **SingleBinary** deployment rather than a distributed set of read/write/backend services.

Key settings:

- `auth_enabled: false`: Loki's built-in tenant authentication is disabled. Network access should therefore be controlled at the cluster/network layer.
- Filesystem object storage is configured under `/var/loki`.
- The schema uses TSDB, schema `v13`, with a 24-hour index period.
- Retention is `168h` (7 days), matching the configured Prometheus retention period.
- The compactor is enabled to compact data and enforce retention.
- The ruler is configured to evaluate rules every minute and send alerts to the Prometheus stack's Alertmanager service.
- One SingleBinary replica is configured.
- Persistence is disabled and `emptyDir` is used. This avoids requiring an EBS CSI/PVC setup, but **Loki data is ephemeral** and can disappear when the pod is recreated.
- Distributed components, gateway, caches, MinIO, canary and self-monitoring are disabled to keep the deployment simpler and lighter.

**Rule mount relationship:** the installer creates ConfigMap `loki-alert-rules`. The Loki values file mounts that ConfigMap at `/etc/loki/rules/fake`; the ruler's configured rule storage directory is `/etc/loki/rules`. The `fake` directory is the tenant/rule-group directory used by Loki's local rule layout in this configuration.

### `loki/promtail-values.yaml`

Promtail is configured to collect container logs from EKS nodes.

- The `clients` URL points to Loki's Kubernetes Service: `loki.monitoring.svc.cluster.local:3100`.
- The `/loki/api/v1/push` endpoint is Loki's log ingestion API.
- The `cri: {}` pipeline stage parses CRI-formatted container log lines.
- Resource requests and limits are defined.
- A broad `NoSchedule` toleration allows Promtail to run on nodes with `NoSchedule` taints, subject to other scheduling constraints.
- `serviceMonitor.enabled: true` enables Promtail monitoring when the Prometheus Operator discovers the resulting ServiceMonitor with the configured labels/selectors.

Promtail is a DaemonSet-style collector: the intention is to have a collector on each eligible node, not just one central collector.

### `loki/alerting-rules.yaml`

This creates ConfigMap `loki-alert-rules` in namespace `monitoring`. It contains LogQL alert rules evaluated by Loki's ruler.

| Alert | What it searches for | Threshold / wait | Severity |
|---|---|---|---|
| `BackendHighErrorLogs` | Backend log lines containing `ERROR` | Rate > 0.1 lines/sec over 5m; for 2m | Warning |
| `BackendExceptionSpike` | Java exception patterns such as OutOfMemoryError, NullPointerException and SQLException | More than 5 matches in 5m; for 1m | Critical |
| `DatabaseConnectionLogErrors` | JDBC/HikariCP/RDS connection failure messages | More than 2 matches in 5m; for 1m | Critical |
| `FrontendNginx5xxLogs` | Frontend log lines containing an Nginx 5xx status pattern | More than 10 in 5m; for 2m | Warning |

The labels include `source: loki`, which helps identify these as log-derived alerts.

### `grafana/app-dashboard.json`

Dashboard title: **DC Music Application Dashboard**.

It contains panels for:

- HTTP request rate, grouped by method and URI.
- Response time percentiles P50, P95 and P99, plus average response time.
- HTTP 5xx error rate.
- JVM heap used, max and committed memory.
- Live, daemon and peak JVM threads.
- CPU usage per pod.
- Memory working set per pod.
- Error/warning log rate by container.
- Live application pod logs from Loki.

The metric panels use PromQL; the log panels use Loki/LogQL.

### `grafana/logs-dashboard.json`

Dashboard title: **DC Music Logs Dashboard (Loki)**.

It contains:

- Total log lines in the last five minutes.
- Error/exception log count in the last five minutes.
- Log volume by container.
- Filtered live log streams with container, pod and text-search variables.
- A focused panel for errors, exceptions, failures, timeouts and OOM-related messages.

## 5. Understanding the two query languages

### PromQL – metrics

PromQL works with numeric time-series samples.

Examples from the application dashboard:

```promql
# Request rate, grouped by HTTP method and URI
sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m])) by (method, uri)

# CPU consumption per pod
sum(rate(container_cpu_usage_seconds_total{namespace="dcmusic",container!=""}[1m])) by (pod)

# Memory working set per pod
sum(container_memory_working_set_bytes{namespace="dcmusic",container!=""}) by (pod)
```

- `rate(counter[1m])` estimates the per-second increase of a counter over the last minute.
- `sum(...) by (pod)` aggregates matching series while retaining a separate result for each pod.
- `histogram_quantile(0.95, ...)` calculates an estimated 95th percentile from histogram buckets.

### LogQL – logs

LogQL selects log streams and then filters their contents.

Examples from the logs dashboard and alert rules:

```logql
# All logs from the dcmusic namespace
{namespace="dcmusic"}

# Error-like logs
{namespace="dcmusic"} |~ "(?i)(error|exception|warn|fatal)"

# Backend logs with database connection failures
{namespace="dcmusic", container="backend"} |~ "Communications link failure|Unable to acquire JDBC Connection"
```

- `{namespace="dcmusic"}` selects streams using labels.
- `|=` filters for a literal substring.
- `|~` filters using a regular expression.
- `count_over_time(...[5m])` counts matching log entries over a five-minute range.

## 6. Installation and access

### Prerequisites

The script expects:

- Access to the target EKS cluster.
- `kubectl` configured with a working kubeconfig/context and permissions to create resources in the cluster.
- Helm v3 installed.
- Permission to create namespaces, secrets, ConfigMaps, Helm-managed resources and monitoring CRDs.
- A real Slack incoming webhook if Slack notifications are required.

Run from the repository root:

```bash
chmod +x monitoring/install.sh
./monitoring/install.sh
```

Or set the Slack webhook before running:

```bash
export SLACK_WEBHOOK_URL='YOUR_REAL_SLACK_WEBHOOK'
./monitoring/install.sh
```

### Check the deployment

```bash
kubectl get pods -n monitoring
kubectl get svc -n monitoring
kubectl get daemonset -n monitoring
kubectl get statefulset -n monitoring
kubectl get prometheusrules -n monitoring
kubectl get configmaps -n monitoring
```

Check Promtail coverage:

```bash
kubectl get pods -n monitoring -l app.kubernetes.io/name=promtail -o wide
kubectl describe daemonset promtail -n monitoring
```

Check logs:

```bash
kubectl logs -n monitoring daemonset/promtail --tail=100
kubectl logs -n monitoring statefulset/loki --tail=100
```

Check Grafana's LoadBalancer hostname:

```bash
kubectl get svc prometheus-grafana -n monitoring
```

If the external hostname is still pending, wait for AWS to provision the load balancer and check again.

### Port-forward access

```bash
# Prometheus
kubectl port-forward svc/prometheus-kube-prometheus-prometheus 9090:9090 -n monitoring

# Alertmanager
kubectl port-forward svc/prometheus-kube-prometheus-alertmanager 9093:9093 -n monitoring

# Loki API
kubectl port-forward svc/loki 3100:3100 -n monitoring
```

Grafana is configured as a `LoadBalancer` Service by this values file. The script prints the URL and the configured admin credentials. **Change the default `admin/admin` credentials before exposing Grafana beyond a trusted test environment.**

## 7. How to trace a problem

| Symptom | First checks |
|---|---|
| No metrics in Grafana | Check Prometheus targets, ServiceMonitor/PodMonitor discovery, namespace labels and application metrics endpoint |
| No application metrics | Check that the app exposes the expected metrics and that a matching scrape target is configured/discovered |
| No logs in Grafana | Check Promtail pods on nodes, Promtail logs, Loki service/endpoints and the push URL |
| Loki receives logs but dashboard is empty | Check dashboard datasource UID, namespace/container/pod filters and LogQL query |
| Alerts do not appear | Check PrometheusRule selection, rule evaluation, expression labels and alert state |
| Alerts fire but Slack is silent | Check Alertmanager pod logs, secret contents/key mount, webhook validity and Slack channel configuration |
| Dashboard JSON does not load | Check ConfigMap contents/labels and Grafana dashboard sidecar logs |

Useful commands:

```bash
# Prometheus scrape targets (open Prometheus UI)
kubectl port-forward svc/prometheus-kube-prometheus-prometheus 9090:9090 -n monitoring

# Inspect alert rules
kubectl get prometheusrules -n monitoring
kubectl describe prometheusrule dcmusic-alerts -n monitoring

# Inspect Slack secret metadata (avoid printing secret values in shared terminals)
kubectl describe secret alertmanager-slack-secret -n monitoring

# Inspect dashboard ConfigMaps
kubectl get configmap dcmusic-dashboard dcmusic-logs-dashboard -n monitoring --show-labels

# Inspect monitoring workloads
kubectl get pods -n monitoring -o wide
```

## 8. Operational notes and limitations visible in this configuration

These are important when describing the design as production-ready:

1. **Default Grafana credentials:** `admin/admin` are explicitly configured. Rotate them and use a secure secret-management approach before production exposure.
2. **Grafana LoadBalancer exposure:** the Service is configured as `LoadBalancer`, with no DNS/TLS configuration shown in this folder. Restrict access and add TLS/authentication controls before public use.
3. **Loki authentication:** `auth_enabled: false`; protect the service with network policies and appropriate cluster access controls.
4. **Ephemeral storage:** Loki uses `emptyDir`, and Prometheus PVC configuration is commented out. Both stores can lose data after pod recreation. Use durable storage and tested backup/retention policies for production.
5. **Single replica Loki:** the configured SingleBinary Loki deployment has one replica and is not a highly available distributed logging architecture.
6. **Slack placeholder:** a placeholder webhook lets installation proceed but cannot deliver real notifications.
7. **Metric scrape dependency:** dashboards and alerts refer to application metrics such as `http_server_requests_seconds_*`, `jvm_*` and `hikaricp_*`. Those series must actually be exposed by the application and scraped by Prometheus. The monitoring folder alone does not prove that this discovery path is configured correctly.
8. **Alert query assumptions:** several alerts depend on Kubernetes metric names/labels and application metric labels matching the expressions. Verify them in Prometheus before relying on them operationally.
9. **Retention:** both Prometheus and Loki are configured for seven days. Adjust this based on incident investigation, compliance, storage and cost requirements.
10. **Resource sizing:** comments and resource settings are tuned for EKS `c7i-flex.large` nodes (2 vCPU, 4 GiB RAM). Validate actual cluster capacity and pod scheduling; the requests/limits are not a guarantee that the cluster has enough resources.

## 9. Interview explanation

A concise way to explain this implementation:

> "I implemented a monitoring and centralized logging stack on AWS EKS using kube-prometheus-stack and Grafana Loki. Prometheus scrapes application and Kubernetes metrics, while Promtail runs as a DaemonSet and collects container logs from the worker nodes, then pushes them to Loki. Grafana uses Prometheus and Loki as data sources to display application metrics and logs in separate dashboards. I created PrometheusRule alerts for application health, HTTP errors, latency, JVM/database pool, CPU, memory and pod health. I also created LogQL rules for backend exceptions, database connection failures and frontend Nginx 5xx logs. Prometheus and Loki send firing alerts to Alertmanager, which groups and routes notifications to Slack through a Kubernetes Secret."

### Common follow-up questions

**Why both Prometheus and Loki?**  
Prometheus is for numeric time-series metrics; Loki is for log events. Metrics help show *what* is happening (for example, CPU or error rate), while logs help investigate *why* it is happening.

**Why Promtail as a DaemonSet?**  
A DaemonSet schedules a collector on each eligible node, allowing it to read logs produced by containers on that node.

**Does Grafana collect metrics?**  
No. Prometheus scrapes and stores metrics. Loki receives and stores logs. Grafana queries these systems and visualizes the results.

**What is Alertmanager's role?**  
It receives alerts, groups and routes them, applies inhibition/routing rules and sends notifications to configured receivers such as Slack.

**What is the difference between PromQL and LogQL?**  
PromQL queries numeric metric time series. LogQL selects and filters log streams and can calculate values such as log counts and rates.

**What happens if Loki restarts?**  
With this configuration, Loki stores data under an `emptyDir` volume. Data in that volume is not durable across pod replacement, so logs may be lost.

## 10. Quick reference

| Need | Component / command |
|---|---|
| Application metrics | Prometheus + PromQL |
| Kubernetes object metrics | kube-state-metrics |
| Node metrics | Node Exporter |
| Container log collection | Promtail |
| Log storage and search | Loki + LogQL |
| Dashboards | Grafana |
| Metric alert evaluation | PrometheusRule |
| Log alert evaluation | Loki ruler |
| Alert routing/notifications | Alertmanager → Slack |
| Installation | `./monitoring/install.sh` |

---
**End of monitoring folder guide.** For the full project lifecycle, also read the repository's broader project and deployment documentation; this file intentionally focuses on the `monitoring/` directory.
