# 📊 Monitoring, Alerting & Centralized Logging Setup — DC Music

> Practical setup & configuration reference for **Prometheus**, **Grafana**, **Alertmanager (Slack)**, **Loki + Promtail**, and Spring Boot Micrometer metrics on AWS EKS (`dcmusic-eks`).
>
> 🎓 **Want to learn every detail for interviews?** Read the deep-dive companion guide: **[monitoring_explain.md](monitoring_explain.md)**.

---

## 📑 Table of Contents

1. [Observability Architecture](#1-observability-architecture)
2. [Stack Components & Prerequisites](#2-stack-components--prerequisites)
3. [Prometheus Helm Stack Configuration](#3-prometheus-helm-stack-configuration)
4. [Automated Installation (`monitoring/install.sh`)](#4-automated-installation)
5. [Spring Boot Backend Metric Scraping (ServiceMonitor)](#5-spring-boot-backend-metric-scraping)
6. [Custom Alerting Rules Explained](#6-custom-alerting-rules-explained)
7. [Grafana Dashboard Provisioning](#7-grafana-dashboard-provisioning)
8. [Accessing UIs & Verification](#8-accessing-uis--verification)
9. [Production Alert Routing (Slack / Email)](#9-production-alert-routing)
10. [Observability Runbook & Troubleshooting](#10-observability-runbook--troubleshooting)

---

## 1. Observability Architecture

The observability stack collects, stores, correlates, visualizes, and alerts on **metrics**, **logs**, and **cluster state** across the `dcmusic` and `monitoring` namespaces on AWS EKS (`2× c7i-flex.large` AL2023 nodes):

```mermaid
flowchart TB
    subgraph AWS_EXTERNAL["External Consumers & Notifications"]
        USER["Engineer Browser<br/>Grafana LoadBalancer :80"]
        SLACK["Slack #dcmusic-alerts<br/>Incoming Webhook"]
        RDS[("AWS RDS MySQL 8.0<br/>db.t3.micro :3306")]
    end

    subgraph EKS["AWS EKS Cluster: dcmusic-eks (2x c7i-flex.large AL2023)"]
        subgraph NS_APP["Namespace: dcmusic"]
            FE["Frontend Pod<br/>React + Nginx Alpine :80"]
            BE["Backend Pod<br/>Spring Boot 3 + Actuator :8080<br/>/actuator/prometheus"]
            SM["ServiceMonitor<br/>dcmusic-backend-monitor (15s/30s)"]
            BE -->|"HikariCP JDBC"| RDS
            SM -.->|"selects backend svc"| BE
        end

        subgraph NODES["Worker Node DaemonSets (Every Node)"]
            NE["Node Exporter<br/>Host CPU, RAM, Disk, Net"]
            PT["Promtail DaemonSet<br/>CRI containerd logs + ServiceMonitor"]
            FE -.->|"stdout/stderr CRI"| PT
            BE -.->|"stdout/stderr CRI"| PT
        end

        subgraph NS_MON["Namespace: monitoring"]
            KSM["kube-state-metrics<br/>Pods, Deployments, Restarts, HPA"]

            subgraph METRICS["Metrics & Alert Evaluation"]
                PROM["Prometheus Server<br/>TSDB 7d retention (emptyDir)<br/>250m/512Mi req · 750m/1Gi lim"]
                PROM_RULES["PrometheusRule: dcmusic-alerts<br/>12 Metric & Health Rules"]
                PROM_RULES -.->|"evaluated by"| PROM
            end

            subgraph LOGGING["Centralized Logging & LogQL Ruler"]
                LOKI["Grafana Loki (SingleBinary)<br/>:3100 · TSDB v13 · 168h retention<br/>150m/256Mi req · 500m/512Mi lim"]
                LOKI_RULES["ConfigMap: loki-alert-rules<br/>4 LogQL Rules (1m eval)"]
                LOKI_RULES -.->|"mounted /etc/loki/rules/fake"| LOKI
            end

            subgraph ALERTING["Alert Routing & Deduplication"]
                AM["Alertmanager :9093<br/>Inhibits warnings if BackendDown<br/>Silences Watchdog/InfoInhibitor"]
                AM_SEC["K8s Secret:<br/>alertmanager-slack-secret"]
                AM_SEC -.->|"api_url_file"| AM
            end

            subgraph VIZ["Visualization (Sidecar Auto-Discovery)"]
                GRAF["Grafana UI :80 (AWS ELB)<br/>150m/256Mi req · 500m/768Mi lim"]
                DASH_APP["dcmusic-app-dashboard<br/>HTTP, JVM, Pods + Live Logs"]
                DASH_LOG["dcmusic-logs-dashboard<br/>Log Volume, Errors, $search"]
                GRAF --- DASH_APP
                GRAF --- DASH_LOG
            end

            PROM -->|"scrapes /actuator/prometheus"| BE
            PROM -->|"scrapes host metrics"| NE
            PROM -->|"scrapes K8s state"| KSM
            PROM -->|"scrapes Promtail metrics"| PT

            PT -->|"POST /loki/api/v1/push"| LOKI

            PROM -->|"firing metric alerts"| AM
            LOKI -->|"Ruler v2 API alerts"| AM

            GRAF -->|"PromQL (uid: prometheus)"| PROM
            GRAF -->|"LogQL (uid: loki)"| LOKI
            GRAF -->|"Alerts UI (uid: alertmanager)"| AM
        end
    end

    USER -->|"HTTP :80"| GRAF
    AM -->|"Webhook POST"| SLACK
```

| Component | Namespace | Source | Access Method | Credentials |
|---|---|---|---|---|
| **Grafana** | `monitoring` | `kube-prometheus-stack` | AWS LoadBalancer (Port 80) | `admin` / `admin` |
| **Prometheus** | `monitoring` | Native Operator TSDB | `kubectl port-forward` (Port 9090) | Internal / No Auth |
| **Alertmanager** | `monitoring` | Native Alertmanager (Slack) | `kubectl port-forward` (Port 9093) or Grafana Datasource | Internal / No Auth |
| **Loki** | `monitoring` | `grafana/loki` (SingleBinary + Ruler) | `kubectl port-forward` (Port 3100) or Grafana Explore | Internal / No Auth |
| **Promtail** | `monitoring` | `grafana/promtail` (DaemonSet) | Scrapes node CRI logs -> pushes to Loki | Internal |

---

## 2. Stack Components & Prerequisites

### 2.1 Cluster Connectivity
Execute these commands from your **EC2 Bastion Host** or **local CLI**:
```bash
aws eks update-kubeconfig --name dcmusic-eks --region ap-south-1
kubectl get nodes -o wide
```

### 2.2 CLI Requirements
- `kubectl` >= v1.28
- `helm` >= v3.12
- `aws-cli` >= v2.15

---

### 3.1 Monitoring Directory Layout
```text
monitoring/
├── install.sh                       # One-shot Helm + K8s secret + rule + dashboard installer
├── prometheus/
│   ├── values.yaml                  # kube-prometheus-stack (Grafana, Prometheus, Alertmanager + Slack)
│   └── alerting-rules.yaml          # PrometheusRule CRD (12 metric & health alerts)
├── loki/
│   ├── values.yaml                  # Grafana Loki SingleBinary + Ruler -> Alertmanager
│   ├── promtail-values.yaml         # Promtail DaemonSet (CRI logs -> Loki + ServiceMonitor)
│   └── alerting-rules.yaml          # ConfigMap (loki-alert-rules: 4 LogQL alert rules)
└── grafana/
    ├── app-dashboard.json           # DC Music Application Dashboard (13 panels: metrics + live logs)
    └── logs-dashboard.json          # DC Music Logs Dashboard (7 panels: Loki volume, errors, search)
```

### 3.2 Prometheus Helm Stack Configuration

The configuration in [values.yaml](../monitoring/prometheus/values.yaml) is tuned for `2× c7i-flex.large` EKS nodes, AWS LoadBalancer exposure, and Loki/Alertmanager integration:

```yaml
grafana:
  adminUser: admin
  adminPassword: admin
  service:
    type: LoadBalancer
  resources:
    requests:
      cpu: 150m
      memory: 256Mi
    limits:
      cpu: 500m
      memory: 768Mi
  additionalDataSources:
    - name: Loki
      type: loki
      uid: loki
      url: http://loki.monitoring.svc.cluster.local:3100
    - name: Alertmanager
      type: alertmanager
      uid: alertmanager
      url: http://prometheus-kube-prometheus-alertmanager.monitoring.svc.cluster.local:9093
  sidecar:
    dashboards:
      enabled: true
      label: grafana_dashboard
      labelValue: "1"
      searchNamespace: ALL
    datasources:
      enabled: true
      defaultDatasourceEnabled: true
      uid: prometheus

prometheus:
  prometheusSpec:
    retention: 7d
    serviceMonitorSelectorNilUsesHelmValues: false
    serviceMonitorSelector: {}
    serviceMonitorNamespaceSelector: {}
```

- **LoadBalancer Service:** Exposes Grafana publicly without requiring an Ingress Controller or Route53 domain.
- **Sidecar Auto-Discovery:** Grafana automatically imports any ConfigMap with the label `grafana_dashboard: "1"`.
- **Global ServiceMonitor Selector:** Allows Prometheus to discover ServiceMonitors in the `dcmusic` namespace.
- **Managed EKS Overrides:** `kubeControllerManager`, `kubeScheduler`, `kubeEtcd`, and `kubeProxy` scrapers/default rules are disabled so EKS doesn't fire false control-plane alerts.

---

## 4. Automated Installation

Run the dedicated setup script (optionally passing your Slack Webhook URL so it is stored as a Kubernetes Secret and never committed to Git):
```bash
chmod +x monitoring/install.sh
SLACK_WEBHOOK_URL="https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK" ./monitoring/install.sh
```

### What `install.sh` Performs:
1. Adds and updates the `prometheus-community` and `grafana` Helm repositories.
2. Creates the `monitoring` namespace.
3. Creates/updates `alertmanager-slack-secret` from `SLACK_WEBHOOK_URL` (or a safe placeholder if unset).
4. Installs `kube-prometheus-stack` with tuned values, Loki & Alertmanager Grafana datasources, and Slack routing.
5. Applies custom Prometheus alerting rules (`monitoring/prometheus/alerting-rules.yaml`).
6. Applies Loki LogQL alerting rules ConfigMap (`monitoring/loki/alerting-rules.yaml`).
7. Installs Grafana Loki (`SingleBinary` + Ruler -> Alertmanager) and Promtail DaemonSet.
8. Imports both the Application Dashboard (`app-dashboard.json`) and Logs Dashboard (`logs-dashboard.json`) ConfigMaps.
9. Restarts the Grafana deployment so datasources and dashboards load immediately.

---

## 5. Spring Boot Backend Metric Scraping

### 5.1 Backend Actuator Properties
In `backend/src/main/resources/application-aws.properties`:
```properties
management.endpoints.web.exposure.include=health,info,prometheus,metrics
management.endpoint.health.show-details=always
management.endpoint.prometheus.enabled=true
management.metrics.export.prometheus.enabled=true
management.metrics.distribution.percentiles-histogram.http.server.requests=true
management.metrics.distribution.percentiles.http.server.requests=0.5,0.95,0.99
```

### 5.2 Kubernetes ServiceMonitor
Managed via [backend-servicemonitor.yaml](../helm/dcmusic/templates/backend-servicemonitor.yaml):
```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: dcmusic-backend-monitor
  namespace: dcmusic
  labels:
    release: prometheus
spec:
  selector:
    matchLabels:
      app.kubernetes.io/component: backend
  endpoints:
    - port: http
      path: /actuator/prometheus
      interval: 15s
      scrapeTimeout: 10s
```

---

## 6. Custom Alerting Rules Explained

### 6.1 Prometheus Metric Rules ([alerting-rules.yaml](../monitoring/prometheus/alerting-rules.yaml))

| Alert Name | Condition (PromQL) | Severity | Description |
|---|---|---|---|
| **DCMusicBackendDown** | Backend available replicas == 0 or `up == 0` for 1m | `critical` | Backend pod is unreachable or failing health checks. |
| **DCMusicFrontendDown** | Frontend available replicas == 0 for 2m | `critical` | Frontend deployment has no healthy replicas. |
| **HighErrorRate** | 5xx responses > 5% for 2m | `critical` | Server error rate exceeds 5%. |
| **HighResponseLatency** | P95 latency > 2s for 5m | `warning` | 95% of API requests take longer than 2 seconds. |
| **DBConnectionPoolExhausted** | HikariCP active > 85% or pending > 5 for 2m | `critical` | RDS MySQL connection pool is near saturation. |
| **HighPodCPU** | Pod CPU usage > 80% of limit for 5m | `warning` | Container is approaching CPU limit. |
| **HighMemoryUsage** | Pod RAM usage > 85% of limit for 5m | `warning` | Container is approaching memory limit. |
| **PodCrashLooping** | Restarts > 3 in 10m | `critical` | Container restarts repeatedly. |
| **ContainerOOMKilled** | `reason="OOMKilled"` == 1 | `critical` | Container was terminated due to OOM. |
| **PodNotReady** | Pod not ready for 5m | `warning` | Pod failed readiness checks. |
| **LokiDown** | Loki ready replicas == 0 for 2m | `critical` | Loki log store is unavailable. |
| **PromtailDown** | Promtail DaemonSet unavailable pods > 0 for 5m | `warning` | Node log collector has missing pods. |

### 6.2 Loki LogQL Alerting Rules (`monitoring/loki/alerting-rules.yaml`)

Evaluated every 1 minute by Loki's Ruler and sent directly to Alertmanager:

| Alert Name | Condition (LogQL) | Severity | Description |
|---|---|---|---|
| **BackendHighErrorLogs** | `sum(rate({namespace="dcmusic", container="backend"} |= "ERROR" [5m])) > 0.1` | `warning` | High rate of `ERROR` log lines in backend. |
| **BackendExceptionSpike** | `> 5` critical Java exceptions (`OutOfMemoryError`, `SQLException`, etc.) in 5m | `critical` | Severe exception spike in backend logs. |
| **DatabaseConnectionLogErrors** | `> 2` RDS/HikariCP connection failures in 5m | `critical` | Database connectivity errors in backend logs. |
| **FrontendNginx5xxLogs** | `> 10` Nginx 5xx access log entries in 5m | `warning` | Frontend Nginx returning 5xx errors. |

---

## 7. Grafana Dashboard Provisioning

1. **DC Music Application Dashboard** (`dcmusic-app-dashboard`) in `monitoring/grafana/app-dashboard.json`:
   - HTTP Request Rate, P50/P95/P99 Latency, 5xx Error Rate
   - JVM Heap Usage & Active Threads
   - Pod CPU & Memory Usage
   - Application Logs (Error/Warning log rate + live `dcmusic` pod logs from Loki)
2. **DC Music Logs Dashboard** (`dcmusic-logs-dashboard`) in `monitoring/grafana/logs-dashboard.json`:
   - Total log volume, 5m error count, log rate by container
   - Filterable live log stream (`$container`, `$pod`, `$search`)
   - Dedicated Errors, Exceptions & Timeouts stream

---

## 8. Accessing UIs & Verification

### 8.1 Access Grafana
```bash
# Retrieve public LoadBalancer URL
kubectl get svc prometheus-grafana -n monitoring -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' ; echo

# Credentials
# Username: admin
# Password: admin
```

### 8.2 Access Prometheus UI
```bash
kubectl port-forward svc/prometheus-kube-prometheus-prometheus 9090:9090 -n monitoring
```
Visit `http://localhost:9090/targets` to verify all scrape targets are `UP`.

### 8.3 Access Alertmanager UI
```bash
kubectl port-forward svc/prometheus-kube-prometheus-alertmanager 9093:9093 -n monitoring
```
Visit `http://localhost:9093` to review active alerts and silences.

### 8.4 Access Loki API
```bash
kubectl port-forward svc/loki 3100:3100 -n monitoring
```
Check readiness at `http://localhost:3100/ready` or query logs directly via Grafana **Explore** (`Loki` datasource).

---

## 9. Production Alert Routing (Jenkins Credential & Slack Secret)

Alertmanager in `monitoring/prometheus/values.yaml` is pre-configured to route `critical` and `warning` alerts (from both Prometheus and Loki Ruler) to `#dcmusic-alerts`, while silencing `Watchdog` and `InfoInhibitor` heartbeats. Slack notification links (`title_link`) point to `{{ .ExternalURL }}/alerting/groups?alertmanager=Alertmanager`, and `monitoring/install.sh` automatically sets `externalUrl` to Grafana's LoadBalancer URL so clicking any Slack alert opens Grafana's Alertmanager view directly.

The Slack Webhook URL is read from the Kubernetes Secret `alertmanager-slack-secret` (`/etc/alertmanager/secrets/alertmanager-slack-secret/slack-api-url`) so no secrets are stored in Git.

### How to Get a Slack Incoming Webhook URL:
1. Create a channel named `#dcmusic-alerts` in your Slack workspace (or use an existing alerts channel).
2. Open [https://api.slack.com/apps](https://api.slack.com/apps) and click **Create New App** → **From scratch**.
3. Give the app a name (e.g., `DC Music Alerts`), select your Slack workspace, and click **Create App**.
4. In the left sidebar, click **Incoming Webhooks** and toggle **Activate Incoming Webhooks** to **On**.
5. Scroll down and click **Add New Webhook to Workspace**.
6. Select the `#dcmusic-alerts` channel and click **Allow**.
7. Copy the generated **Webhook URL** (format: `https://hooks.slack.com/services/T.../B.../...`).
8. *(Optional)* Verify it works from your terminal:
   ```bash
   curl -X POST -H 'Content-type: application/json' \
     --data '{"text":"DC Music Alertmanager test alert!"}' \
     https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK
   ```

### Option A: Store in Jenkins Credentials (Recommended for CI/CD)
In Jenkins (**Manage Jenkins → Credentials → System → Global credentials → Add Credentials**):
- **Kind:** `Secret text`
- **ID:** `slack-webhook-url`
- **Secret:** `https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK`

`Jenkinsfile.infra` (Stage 9) automatically binds `slack-webhook-url` to `SLACK_WEBHOOK_URL` and runs `monitoring/install.sh` (falling back to a placeholder secret if the credential isn't created yet).

### Option B: Set or Rotate Manually via `kubectl` / CLI:
```bash
kubectl create secret generic alertmanager-slack-secret \
  --from-literal=slack-api-url="https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK" \
  -n monitoring \
  --dry-run=client -o yaml | kubectl apply -f -

# Restart Alertmanager statefulset to pick up updated secret immediately
kubectl rollout restart statefulset alertmanager-prometheus-kube-prometheus-alertmanager -n monitoring
```

Or pass it directly when installing:
```bash
SLACK_WEBHOOK_URL="https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK" ./monitoring/install.sh
```

---

## 10. Observability Runbook & Troubleshooting

### Q: Why is Grafana showing "No data" on Error Rate (5xx)?
**Fix:** Prometheus returns an empty vector when there are 0 server errors. The panel query must include zero fallback:
```promql
(sum(rate(http_server_requests_seconds_count{namespace="dcmusic",status=~"5.."}[1m])) or (sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m])) * 0)) / sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m]))
```

### Q: Why does Response Time (P50/P95/P99) show "No data"?
**Fix:** Verify that percentile histograms are enabled in `backend/src/main/resources/application-aws.properties`:
```properties
management.metrics.distribution.percentiles-histogram.http.server.requests=true
```

### Q: How to manually reload the dashboard without re-running Helm?
```bash
kubectl create configmap dcmusic-dashboard \
    --from-file=dcmusic-app.json=monitoring/grafana/app-dashboard.json \
    -n monitoring \
    --dry-run=client -o yaml | kubectl apply -f -

kubectl rollout restart deployment prometheus-grafana -n monitoring
```
