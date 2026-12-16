# 🎓 Monitoring, Alerting & Loki Deep-Dive — Learning & Interview Guide

> Complete architectural explanation of every monitoring, logging, alerting, and resource-sizing decision in **DC Music (`Prod_DevOps_Observability`)** — written so you can understand every line of config and answer Senior DevOps / SRE interview questions with confidence.
>
> 📄 For quick commands and installation steps, see **[MONITORING_SETUP.md](MONITORING_SETUP.md)**.

---

## 📚 Table of Contents

1. [The Big Picture: Why Metrics + Logs + Alerting Together?](#1-the-big-picture-why-metrics--logs--alerting-together)
2. [End-to-End Data Flows (Step by Step)](#2-end-to-end-data-flows-step-by-step)
3. [Node Sizing (`c7i-flex.large`), Pod Limits & Storage Choices](#3-node-sizing-c7i-flexlarge-pod-limits--storage-choices)
4. [Prometheus & `kube-prometheus-stack` Internals](#4-prometheus--kube-prometheus-stack-internals)
5. [Spring Boot Micrometer & `ServiceMonitor` Explained](#5-spring-boot-micrometer--servicemonitor-explained)
6. [Grafana Loki & Promtail Internals](#6-grafana-loki--promtail-internals)
7. [Alerting Deep-Dive: 12 Prometheus Rules + 4 Loki LogQL Rules](#7-alerting-deep-dive-12-prometheus-rules--4-loki-logql-rules)
8. [Alertmanager Routing, Silencing, Inhibition & Slack Secret](#8-alertmanager-routing-silencing-inhibition--slack-secret)
9. [Grafana Sidecars, Datasource UIDs & Dashboards](#9-grafana-sidecars-datasource-uids--dashboards)
10. [How `monitoring/install.sh` Orchestrates Everything](#10-how-monitoringinstallsh-orchestrates-everything)
11. [Top 15 DevOps Interview Questions & Model Answers](#11-top-15-devops-interview-questions--model-answers)

---

## 1. The Big Picture: Why Metrics + Logs + Alerting Together?

In production Kubernetes systems, no single telemetry signal gives the whole truth:

| Signal | Tool in This Repo | What It Answers | Limitation Alone |
|---|---|---|---|
| **Metrics** | Prometheus + Node Exporter + `kube-state-metrics` + Spring Boot Actuator | **What** is happening and **when**? (e.g., 5xx jumped to 12% at 02:14, JVM heap hit 90%, HikariCP pool saturated) | Cannot tell you the exact stack trace, failing SQL query, or user request URI details. |
| **Logs** | Promtail DaemonSet + Grafana Loki | **Why** did it happen? (e.g., `Communications link failure` to RDS, `NullPointerException`, Nginx `502 Bad Gateway`) | Expensive to aggregate numerically over weeks without a metric layer. |
| **Alerting** | PrometheusRules + Loki Ruler -> Alertmanager -> Slack | **Who** needs to act right now, without waking up on false positives? | Requires deduplication, inhibition, and heartbeat silencing (`Watchdog`) to prevent alert fatigue. |
| **Visualization** | Grafana (with `prometheus`, `loki`, `alertmanager` datasources) | **Single pane of glass** correlating HTTP latency spikes with error log bursts on the same timeline. | — |

**Interview Soundbite:**
> *"In my DC Music platform on EKS, Prometheus gives us low-overhead time-series metrics for the Four Golden Signals and JVM/HikariCP health, Loki + Promtail centralizes containerd logs indexed only by Kubernetes labels, and both Prometheus and Loki's Ruler feed into a unified Alertmanager pipeline that deduplicates, inhibits downstream noise, and routes actionable alerts to Slack without storing webhook secrets in Git."*

---

## 2. End-to-End Data Flows (Step by Step)

### 2.1 Metrics Flow (Pull / Scrape Model)
1. **Spring Boot Backend** exposes `/actuator/prometheus` on port `8080` (`application-aws.properties`).
2. **ServiceMonitor** (`helm/dcmusic/templates/backend-servicemonitor.yaml`) in namespace `dcmusic` matches pods/services labeled `app.kubernetes.io/component: backend`.
3. **Prometheus Operator** watches `ServiceMonitor` CRDs across all namespaces (because `serviceMonitorSelectorNilUsesHelmValues: false`) and generates the scrape config inside Prometheus.
4. **Prometheus Server** pulls metrics every `15s`/`30s` from:
   - DC Music Backend (`/actuator/prometheus`)
   - Node Exporter (host CPU, memory, disk, network)
   - `kube-state-metrics` (Kubernetes API object state: replicas, restarts, OOMKilled, readiness)
   - Promtail (`serviceMonitor.enabled: true`)
5. **Prometheus** evaluates 12 `PrometheusRule` alerts (`monitoring/prometheus/alerting-rules.yaml`) and pushes firing alerts to Alertmanager (`:9093`).

### 2.2 Logs Flow (Push Model)
1. **Backend & Frontend Pods** write structured/plain logs to `stdout`/`stderr`.
2. **containerd (CRI)** on each EKS AL2023 node writes those logs to `/var/log/pods/.../*.log`.
3. **Promtail DaemonSet** runs one pod per EKS node, tails `/var/log/pods`, parses the CRI timestamp/stream header (`pipelineStages: - cri: {}`), attaches Kubernetes metadata labels (`namespace`, `pod`, `container`, `app`), and pushes batches via HTTP POST to `http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push`.
4. **Loki (SingleBinary)** stores compressed log chunks and TSDB (`v13`) index in `/var/loki` for 7 days (`168h`).
5. **Loki Ruler** reads `ConfigMap/loki-alert-rules` mounted at `/etc/loki/rules/fake`, evaluates 4 LogQL rules every `1m`, and sends firing alerts via Alertmanager v2 API to `http://prometheus-kube-prometheus-alertmanager.monitoring.svc.cluster.local:9093`.

---

## 3. Node Sizing (`c7i-flex.large`), Pod Limits & Storage Choices

### 3.1 Why `c7i-flex.large` Instead of `t3.small` or `t3.medium`?
In Terraform (`terraform/terraform.tfvars`, `terraform/variables.tf`, `terraform/modules/eks/`), our EKS Managed Node Group runs **`2× c7i-flex.large`** AL2023 worker nodes (`min: 1`, `desired: 2`, `max: 3`). On newer AWS Free Plan accounts, `t3.medium` is blocked as non-Free-Tier-eligible, whereas `c7i-flex.large` is `free-tier-eligible=true` while providing 4 GiB RAM and 29 pods/node!

| Spec | `t3.small` (Old) | `c7i-flex.large` (Current) | Why It Matters |
|---|---|---|---|
| **vCPU** | 2 | 2 | 4th-gen Intel Xeon Flex compute |
| **Memory** | 2 GiB | **4 GiB** | Doubles cluster RAM from 4 GiB to **8 GiB** — prevents OOMKills when Prometheus, Loki, Grafana, Alertmanager, ArgoCD, and Spring Boot run together |
| **AWS VPC CNI Max Pods / Node** | **11 pods** (`3 ENIs × 4 IPs`) | **29 pods** (`3 ENIs × 10 IPs`) | Formula: `ENIs × (IPs_per_ENI - 1) + 2`. With `kube-system` + `monitoring` DaemonSets (`vpc-cni`, `kube-proxy`, `node-exporter`, `promtail`), `t3.small` nearly hits the IP ceiling before app pods even scale! |
| **AWS Free Plan Eligible** | Yes | **Yes** (`free-tier-eligible=true`) | Unlike `t3.medium`, `c7i-flex.large` launches cleanly under AWS Free Plan restrictions (alternative: `m7i-flex.large` for 8 GiB RAM). |

### 3.2 Cluster Resource Budget (`monitoring` + `dcmusic`)
Every pod has explicit `requests` (for Kubernetes scheduler placement) and `limits` (to prevent noisy-neighbor OOM):

| Component | File | CPU Req / Lim | Mem Req / Lim |
|---|---|---|---|
| **Prometheus** | `monitoring/prometheus/values.yaml` | `250m` / `750m` | `512Mi` / `1Gi` |
| **Grafana** | `monitoring/prometheus/values.yaml` | `150m` / `500m` | `256Mi` / `768Mi` |
| **Alertmanager** | `monitoring/prometheus/values.yaml` | `50m` / `150m` | `96Mi` / `192Mi` |
| **Loki (SingleBinary)** | `monitoring/loki/values.yaml` | `150m` / `500m` | `256Mi` / `512Mi` |
| **Promtail (DaemonSet/node)** | `monitoring/loki/promtail-values.yaml` | `50m` / `200m` | `64Mi` / `192Mi` |
| **Node Exporter (DaemonSet/node)** | `monitoring/prometheus/values.yaml` | `50m` / `100m` | `32Mi` / `64Mi` |
| **kube-state-metrics** | `monitoring/prometheus/values.yaml` | `50m` / `150m` | `32Mi` / `64Mi` |
| **DC Music Backend** | `helm/dcmusic/values-dev.yaml` | `250m` / `750m` | `256Mi` / `768Mi` |
| **DC Music Frontend** | `helm/dcmusic/values-dev.yaml` | `50m` / `200m` | `64Mi` / `128Mi` |

Total scheduled requests across the entire 2-node cluster are ~`1.2 vCPU` and ~`1.7 GiB RAM` out of `4 vCPU` and `8 GiB RAM` — leaving generous headroom for `kube-system`, `argocd`, and HPA scaling.

### 3.3 Why `emptyDir` Storage Instead of PVCs?
In `terraform/modules/eks/main.tf`, only `vpc-cni`, `coredns`, and `kube-proxy` add-ons are installed — the **`aws-ebs-csi-driver` add-on is not provisioned**.
- If `persistence.enabled: true` were set on Prometheus or Loki without EBS CSI, their PVCs would stay stuck in `Pending` forever and pods would fail to schedule.
- Therefore, both Prometheus and Loki (`singleBinary.persistence.enabled: false` + `emptyDir` at `/var/loki`) use ephemeral node storage with 7-day retention (`7d` / `168h`).
- **Production upgrade path (great interview answer!):** Install `aws-ebs-csi-driver` via IRSA for Prometheus TSDB persistence, and configure Loki to ship chunks/index to **Amazon S3** with a `gp3` EBS volume only for WAL/compactor state.

---

## 4. Prometheus & `kube-prometheus-stack` Internals

In `monitoring/prometheus/values.yaml`:
- **Cross-namespace discovery:**
  ```yaml
  serviceMonitorSelectorNilUsesHelmValues: false
  serviceMonitorSelector: {}
  serviceMonitorNamespaceSelector: {}
  ruleSelectorNilUsesHelmValues: false
  ruleSelector: {}
  ruleNamespaceSelector: {}
  ```
  **Why this matters:** By default, `kube-prometheus-stack` ONLY scrapes `ServiceMonitor` and `PrometheusRule` objects that carry the Helm release label `release: prometheus` inside the same namespace. Setting `*NilUsesHelmValues: false` and `{}` allows Prometheus (in `monitoring`) to automatically discover `dcmusic-backend-monitor` (in `dcmusic`) and any custom `PrometheusRule` CRDs.
- **Grafana `additionalDataSources`:**
  Pre-registers **Loki** (`uid: loki`) and **Alertmanager** (`uid: alertmanager`) alongside the default **Prometheus** datasource (`uid: prometheus`).

---

## 5. Spring Boot Micrometer & `ServiceMonitor` Explained

### 5.1 Backend Configuration (`backend/src/main/resources/application-aws.properties`)
```properties
management.endpoints.web.exposure.include=health,info,prometheus,metrics
management.endpoint.health.show-details=always
management.endpoint.prometheus.enabled=true
management.metrics.distribution.percentiles-histogram.http.server.requests=true
management.metrics.distribution.percentiles.http.server.requests=0.5,0.95,0.99
```
- **Why `percentiles-histogram.http.server.requests=true`?**
  Without histogram buckets (`_bucket`), Prometheus cannot compute `histogram_quantile(0.95, ...)` across multiple pods. Client-side percentiles (`0.5, 0.95, 0.99`) cannot be aggregated mathematically across replicas; server-side `_bucket` histograms CAN be summed across all backend pods and then queried with `histogram_quantile()`.
- **Why `or (... * 0)` in our Grafana 5xx Error Rate query?**
  In Prometheus, if zero `5xx` responses have ever occurred since pod startup, the series `http_server_requests_seconds_count{status=~"5.."}` **does not exist yet**. Dividing an empty vector returns `"No data"` in Grafana. Using `(sum(rate(...{status=~"5.."}[1m])) or (sum(rate(...[1m])) * 0))` forces the panel to cleanly render `0%` when healthy.

### 5.2 Helm Conditional ServiceMonitor (`helm/dcmusic/templates/backend-servicemonitor.yaml`)
```yaml
{{- if and .Values.monitoring.enabled .Values.monitoring.serviceMonitor.enabled (.Capabilities.APIVersions.Has "monitoring.coreos.com/v1") }}
```
**Why `.Capabilities.APIVersions.Has "monitoring.coreos.com/v1"`?**
If someone deploys the `dcmusic` Helm chart to a fresh cluster *before* `kube-prometheus-stack` CRDs are installed, Helm won't crash with `no matches for kind "ServiceMonitor"`.

---

## 6. Grafana Loki & Promtail Internals

### 6.1 Why Loki `SingleBinary` Mode (vs Microservices Mode vs ELK)?
1. **Loki vs Elasticsearch (ELK):**
   Elasticsearch builds full-text inverted indexes of every word in every log message, consuming gigabytes of JVM heap. **Loki only indexes metadata labels** (`namespace`, `pod`, `container`, `job`) and stores compressed raw log chunks — reducing RAM by ~5–10× on small EKS clusters.
2. **`SingleBinary` vs Microservices (`read` / `write` / `backend`):**
   We explicitly set `deploymentMode: SingleBinary` with `backend.replicas: 0`, `read.replicas: 0`, `write.replicas: 0`, `gateway.enabled: false`, `chunksCache.enabled: false`, `resultsCache.enabled: false`, `minio.enabled: false`.
   - Why? Microservices mode + Memcached caches spin up 10+ pods meant for multi-TB/day scale. `SingleBinary` runs ingester, querier, compactor, and ruler in **one pod** (`loki-0`), serving on `http://loki.monitoring.svc.cluster.local:3100`.
3. **TSDB `v13` + Compactor Retention:**
   `schemaConfig` uses `store: tsdb`, `schema: v13`, `object_store: filesystem`, and `compactor.retention_enabled: true` with `retention_period: 168h` (7 days) so `/var/loki` emptyDir disk space doesn't grow unbounded.

### 6.2 How Promtail Works (`monitoring/loki/promtail-values.yaml`)
- Deployed as a **DaemonSet** with `tolerations: [{ effect: NoSchedule, operator: Exists }]` so it collects logs on every node, even tainted ones.
- Uses `- cri: {}` pipeline stage because EKS AL2023 uses `containerd` (CRI format), not legacy Docker JSON logs.
- Enables `serviceMonitor.enabled: true` (`release: prometheus`) so Prometheus monitors Promtail's log drop/push metrics too.

### 6.3 How Loki Ruler Fires Alerts
- `loki.rulerConfig` mounts `ConfigMap/loki-alert-rules` into `/etc/loki/rules/fake` (`fake` is Loki's default single-tenant org ID when `auth_enabled: false`).
- Note: We mount `loki-rules` at `/etc/loki/rules/fake` rather than inside `/var/loki` to avoid nested `emptyDir` + `ConfigMap` volume mount collisions in kubelet.
- Every `1m`, Loki Ruler evaluates LogQL queries and sends firing alerts directly to Alertmanager (`http://prometheus-kube-prometheus-alertmanager.monitoring.svc.cluster.local:9093`) using `enable_alertmanager_v2: true`.

---

## 7. Alerting Deep-Dive: 12 Prometheus Rules + 4 Loki LogQL Rules

### 7.1 Prometheus Alerts (`monitoring/prometheus/alerting-rules.yaml`)

| Alert | Severity | Condition & Window | Real-World Failure It Catches |
|---|---|---|---|
| **DCMusicBackendDown** | `critical` | `kube_deployment_status_replicas_available{deployment=~".*backend.*"} == 0` or `up == 0` for `1m` | Complete backend outage or Actuator unreachable; also acts as inhibition source. |
| **DCMusicFrontendDown** | `critical` | Available frontend replicas `== 0` for `2m` | Users cannot load the React SPA. |
| **HighErrorRate** | `critical` | `5xx / total HTTP requests > 5%` for `2m` | Broken release, bad DB migration, or unhandled exceptions returning HTTP 500s. |
| **HighResponseLatency** | `warning` | `P95 > 2s` for `5m` | Slow RDS queries, GC pauses, or thread-pool starvation degrading UX. |
| **DBConnectionPoolExhausted** | `critical` | HikariCP `active / max > 0.85` or `pending > 5` for `2m` | RDS MySQL connection leaks, slow queries, or RDS unreachable. |
| **HighPodCPU** | `warning` | Pod CPU > `80%` of limit for `5m` | CPU throttling approaching HPA scale-up threshold. |
| **HighMemoryUsage** | `warning` | Working-set RAM > `85%` of limit for `5m` | Early warning before `OOMKilled`. |
| **PodCrashLooping** | `critical` | `increase(restarts[10m]) > 3` (`for: 0m`) | Immediate alert on CrashLoopBackOff (bad env var, failing liveness probe, DB error at boot). |
| **ContainerOOMKilled** | `critical` | `last_terminated_reason{reason="OOMKilled"} == 1` | Container exceeded memory limit (`768Mi` backend / `128Mi` frontend). |
| **PodNotReady** | `warning` | `kube_pod_status_ready{condition="true"} == 0` for `5m` | Pod stuck pending or failing readiness probe during rollout. |
| **LokiDown** | `critical` | `kube_statefulset_status_replicas_ready{statefulset="loki"} == 0` for `2m` | Log ingestion & LogQL alerting outage. |
| **PromtailDown** | `warning` | `kube_daemonset_status_number_unavailable{daemonset="promtail"} > 0` for `5m` | One or more nodes stopped shipping logs to Loki. |

### 7.2 Loki LogQL Alerts (`monitoring/loki/alerting-rules.yaml`)

| Alert | Severity | LogQL Query & Threshold | Why Metrics Alone Miss This |
|---|---|---|---|
| **BackendHighErrorLogs** | `warning` | `sum(rate({namespace="dcmusic", container="backend"} \|= "ERROR" [5m])) > 0.1` for `2m` | Catches async background/scheduler errors that never return an HTTP 5xx response. |
| **BackendExceptionSpike** | `critical` | `> 5` occurrences of `OutOfMemoryError\|StackOverflowError\|NullPointerException\|SQLException\|CommunicationsException` in `5m` | Detects severe JVM/SQL exceptions before full pod crash. |
| **DatabaseConnectionLogErrors** | `critical` | `> 2` occurrences of `Communications link failure\|Unable to acquire JDBC Connection\|HikariPool-.*Connection is not available` in `5m` | Pinpoints exact RDS MySQL connectivity failures in logs. |
| **FrontendNginx5xxLogs** | `warning` | `> 10` Nginx `" 50[0-9] "` log entries in `5m` | Catches upstream `502 Bad Gateway` / `504 Gateway Timeout` at the Nginx reverse-proxy layer even if backend Actuator is unreachable. |

---

## 8. Alertmanager Routing, Silencing, Inhibition & Slack Secret

Configured in `monitoring/prometheus/values.yaml`:

1. **Silencing Built-in Heartbeat Spam (`Watchdog` & `InfoInhibitor`):**
   `kube-prometheus-stack` includes a permanent always-firing `Watchdog` alert (used to prove the alerting pipeline is alive when integrating with PagerDuty/DeadManSnitch). Without explicitly routing `alertname =~ "Watchdog|InfoInhibitor"` to the `'null'` receiver, Slack `#dcmusic-alerts` would get spammed every repeat interval!
2. **Severity-Based Repeat Intervals:**
   - `critical` alerts -> `slack-notifications`, `repeat_interval: 1h`
   - `warning` alerts -> `slack-notifications`, `repeat_interval: 4h`
   - `group_by: ['alertname', 'namespace', 'severity']`, `group_wait: 30s`, `group_interval: 5m`, `send_resolved: true` (sends green recovery message when resolved).
3. **Inhibition Rules (`inhibit_rules`):**
   If `DCMusicBackendDown` (`critical`) is firing in `namespace: dcmusic`, Alertmanager automatically suppresses any `severity: warning` alerts in `namespace: dcmusic` (like `HighResponseLatency` or `PodNotReady`) so engineers see **1 root-cause page** instead of 5 noisy alerts.
4. **Zero-Secrets-in-Git Slack Integration (`api_url_file` + Jenkins Credential):**
   - In Jenkins, the webhook URL is stored as a **Secret text** credential with ID `slack-webhook-url` and bound by `Jenkinsfile.infra` (Stage 9) to `SLACK_WEBHOOK_URL` (with a safe fallback if not configured yet).
   - `monitoring/install.sh` creates/updates the Kubernetes Secret `alertmanager-slack-secret` from `$SLACK_WEBHOOK_URL`.
   - `alertmanagerSpec.secrets: [alertmanager-slack-secret]` instructs the Prometheus Operator to mount that Secret into `/etc/alertmanager/secrets/alertmanager-slack-secret/slack-api-url`.
   - `slack_configs` reads `api_url_file` from disk instead of embedding a plaintext `api_url` in `values.yaml`.

---

## 9. Grafana Sidecars, Datasource UIDs & Dashboards

1. **Sidecar ConfigMap Auto-Discovery:**
   Grafana runs a `kiwigrid/k8s-sidecar` container watching all namespaces (`searchNamespace: ALL`) for ConfigMaps labeled `grafana_dashboard: "1"`. When `monitoring/install.sh` applies `dcmusic-dashboard` and `dcmusic-logs-dashboard`, Grafana automatically loads them without manual UI clicks.
2. **Explicit Datasource UIDs:**
   Every dashboard JSON panel references `"uid": "prometheus"` or `"uid": "loki"`. Setting explicit UIDs in `monitoring/prometheus/values.yaml` guarantees dashboards never break with `"Datasource not found"` across cluster rebuilds.
3. **Unified Dashboards:**
   - `app-dashboard.json` (`13 panels`): HTTP Request Rate, P50/P95/P99 + Avg Latency, 5xx Error Rate, JVM Heap, JVM Threads, Pod CPU/Memory, **plus** Error & Warning Log Rate and Live Pod Logs from Loki.
   - `logs-dashboard.json` (`7 panels`): Total Log Lines (5m), Error/Exception Count (5m), Log Volume by Container, Filtered Logs stream (`$container`, `$pod`, `$search`), and Errors/Exceptions/Timeouts stream.

---

## 10. How `monitoring/install.sh` Orchestrates Everything

`monitoring/install.sh` is **idempotent** (safe to re-run locally or from `Jenkinsfile.infra` Stage 9):
1. Adds `prometheus-community` and `grafana` Helm repos.
2. Creates `monitoring` namespace.
3. Creates/updates `alertmanager-slack-secret` from `$SLACK_WEBHOOK_URL` (preserves an existing secret if already set, or creates a valid-URL placeholder so Alertmanager pods never crash on missing volume mounts during initial cluster bootstrap).
4. Installs/upgrades `prometheus` (`kube-prometheus-stack`).
5. Applies `monitoring/prometheus/alerting-rules.yaml` (`PrometheusRule`).
6. Applies `monitoring/loki/alerting-rules.yaml` (`ConfigMap/loki-alert-rules`) **before** starting Loki so the mount exists on boot.
7. Installs/upgrades `loki` (`grafana/loki` SingleBinary) and `promtail` (`grafana/promtail` DaemonSet).
8. Creates/updates `dcmusic-dashboard` and `dcmusic-logs-dashboard` ConfigMaps labeled `grafana_dashboard="1"` and restarts Grafana to sync immediately.

---

## 11. Top 15 DevOps Interview Questions & Model Answers

### Q1. Walk me through your observability architecture on AWS EKS.
**Answer:** We deploy the observability stack in the `monitoring` namespace on `2× c7i-flex.large` AL2023 nodes. **Prometheus** scrapes Micrometer metrics from our Spring Boot backend via a cross-namespace `ServiceMonitor`, host metrics from `node-exporter`, and Kubernetes object state from `kube-state-metrics`. **Promtail** runs as a DaemonSet tailing `containerd` CRI logs and pushes them to **Grafana Loki** (`SingleBinary`, TSDB `v13`). Both **Prometheus** (12 PromQL rules) and **Loki Ruler** (4 LogQL rules) send alerts to **Alertmanager**, which deduplicates, inhibits downstream warnings, and delivers formatted notifications to **Slack** via a Kubernetes Secret (`api_url_file`). **Grafana** sits behind an AWS LoadBalancer with `prometheus`, `loki`, and `alertmanager` datasources and auto-provisioned dashboards.

### Q2. Why did you choose Grafana Loki over the ELK stack (Elasticsearch + Logstash + Kibana)?
**Answer:** Elasticsearch indexes the full text of every log line, which requires heavy JVM heap and high storage cost—overkill on `c7i-flex.large` EKS nodes. Loki only indexes Kubernetes metadata labels (`namespace`, `pod`, `container`) and stores compressed chunks, using a fraction of the RAM while integrating natively with Grafana (same UI, same PromQL-like LogQL syntax, and shared Alertmanager alerting).

### Q3. Why did you run Loki in `SingleBinary` mode instead of microservices mode?
**Answer:** Loki's distributed microservices mode (`read`, `write`, `backend`, gateway, and Memcached `chunksCache`/`resultsCache`) spins up 10+ pods designed for multi-TB/day workloads. For our EKS cluster, `SingleBinary` mode (`deploymentMode: SingleBinary`, `read/write/backend` set to `0`, gateway & caches disabled) consolidates ingestion, querying, compaction, and rule evaluation into one lightweight pod (`150m`/`256Mi` requests) without risking node resource or VPC CNI pod-IP exhaustion.

### Q4. How does Prometheus in the `monitoring` namespace discover your app's `ServiceMonitor` in the `dcmusic` namespace?
**Answer:** By default, `kube-prometheus-stack` restricts Prometheus to its own namespace and Helm release labels. In `monitoring/prometheus/values.yaml`, we configured `serviceMonitorSelectorNilUsesHelmValues: false`, `serviceMonitorSelector: {}`, and `serviceMonitorNamespaceSelector: {}` (and the same for `podMonitor` and `rule` selectors), allowing Prometheus to discover `dcmusic-backend-monitor` across namespaces.

### Q5. How do you manage Alertmanager Slack credentials securely in GitOps?
**Answer:** We never commit webhook URLs to `values.yaml`. Instead, the webhook URL is stored in Jenkins as a `Secret text` credential (`slack-webhook-url`), injected by `Jenkinsfile.infra` Stage 9 as `SLACK_WEBHOOK_URL`, and written by `monitoring/install.sh` into Kubernetes Secret `alertmanager-slack-secret` (falling back to a placeholder if unset). `alertmanagerSpec.secrets: [alertmanager-slack-secret]` mounts it at `/etc/alertmanager/secrets/alertmanager-slack-secret/slack-api-url`, and Alertmanager reads it via `api_url_file`.

### Q6. How do you prevent alert fatigue and false Slack pages?
**Answer:** Three mechanisms in `monitoring/prometheus/values.yaml`:
1. **Heartbeat Silencing:** Route `Watchdog` and `InfoInhibitor` to the `'null'` receiver so `kube-prometheus-stack` doesn't spam Slack.
2. **Managed EKS Control-Plane Overrides:** Disable `kubeControllerManager`, `kubeScheduler`, `kubeEtcd`, and `kubeProxy` scrapers + default rules in `monitoring/prometheus/values.yaml` because AWS EKS manages the control plane outside worker nodes (preventing false `KubeControllerManagerDown` / `KubeSchedulerDown` pages).
3. **Inhibition Rules:** When `DCMusicBackendDown` (`critical`) fires, Alertmanager suppresses downstream `warning` alerts in `dcmusic` (like high latency or pod not ready) so engineers get one root-cause alert.
4. **Grouping & `for` durations:** Alerts require sustained breaches (`for: 1m–5m`) and are grouped by `['alertname', 'namespace', 'severity']` with `group_wait: 30s`.

### Q7. How does Loki generate alerts from logs, and how do they reach Slack?
**Answer:** We enabled `loki.rulerConfig` with `enable_alertmanager_v2: true` pointing to `http://prometheus-kube-prometheus-alertmanager.monitoring.svc.cluster.local:9093`, and mounted `ConfigMap/loki-alert-rules` at `/etc/loki/rules/fake`. Loki Ruler evaluates 4 LogQL rules every minute (`BackendHighErrorLogs`, `BackendExceptionSpike`, `DatabaseConnectionLogErrors`, `FrontendNginx5xxLogs`) and pushes firing alerts to the exact same Alertmanager -> Slack pipeline as Prometheus.

### Q8. Why did you add a `or (... * 0)` fallback in the Grafana 5xx Error Rate query?
**Answer:** Spring Boot Micrometer doesn't emit `http_server_requests_seconds_count{status=~"5.."}` until at least one 5xx response occurs. Without a fallback, Prometheus returns an empty vector and Grafana shows `"No data"`. Adding `or (sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m])) * 0)` evaluates to `0` whenever traffic exists with zero errors.

### Q9. Why are P50/P95/P99 latency metrics computed with `histogram_quantile` instead of client-side averages?
**Answer:** Averages hide tail latency, and pre-computed percentiles cannot be aggregated across multiple backend pods. Enabling `management.metrics.distribution.percentiles-histogram.http.server.requests=true` emits cumulative `_bucket` counters so Prometheus can sum buckets across all replicas and accurately calculate `histogram_quantile(0.95, ...)` cluster-wide.

### Q10. Why did you choose `c7i-flex.large` EKS nodes instead of `t3.small` or `t3.medium`?
**Answer:** On AWS EKS, VPC CNI limits pods per node based on ENIs and secondary IPs (`ENIs × (IPs - 1) + 2`). A `t3.small` has only 2 GiB RAM and a hard cap of **11 pods/node**, which gets tight with `kube-system`, Prometheus, Alertmanager, Loki, Promtail, Grafana, ArgoCD, and app pods. Meanwhile, AWS Free Plan accounts block `t3.medium` as non-Free-Tier-eligible. Switching to **`c7i-flex.large`** (`free-tier-eligible=true`) gives **4 GiB RAM/node** and raises the pod ceiling to **29 pods/node** (`3 ENIs × 10 IPs`).

### Q11. Why do Prometheus and Loki use `emptyDir` here, and what would you change for long-term production?
**Answer:** Our Terraform EKS module intentionally omits `aws-ebs-csi-driver` to stay lean, so dynamic `PersistentVolumeClaim` provisioning would remain `Pending`. Using `emptyDir` with 7-day retention works cleanly out-of-the-box. For long-term stateful production, I would enable the `aws-ebs-csi-driver` EKS add-on (via IRSA) for Prometheus PVCs and configure Loki `object_store: s3` with an encrypted S3 bucket for durable log retention across pod/node replacements.

### Q12. Why did Promtail need `- cri: {}` and a `NoSchedule` toleration?
**Answer:** EKS AL2023 nodes use `containerd`, whose log files follow the Kubernetes CRI format (`timestamp stream flags message`) rather than Docker's JSON wrapper—without `- cri: {}`, log lines include raw CRI prefixes. Adding `operator: Exists` / `effect: NoSchedule` toleration ensures Promtail runs as a true DaemonSet across all nodes regardless of node taints.

### Q13. How do you protect the Helm deployment if `dcmusic` is installed before `kube-prometheus-stack`?
**Answer:** `helm/dcmusic/templates/backend-servicemonitor.yaml` guards the `ServiceMonitor` manifest with `.Capabilities.APIVersions.Has "monitoring.coreos.com/v1"`. If the Prometheus Operator CRDs aren't installed yet, Helm skips rendering the `ServiceMonitor` instead of failing the deployment.

### Q14. How do you monitor the monitoring stack itself ("who watches the watcher")?
**Answer:** In `monitoring/prometheus/alerting-rules.yaml`, we added `LokiDown` (watches `kube_statefulset_status_replicas_ready{statefulset="loki"} == 0`) and `PromtailDown` (watches `kube_daemonset_status_number_unavailable{daemonset="promtail"} > 0`), plus enabled Promtail's `ServiceMonitor` so Prometheus tracks log ingestion health.

### Q15. If an engineer reports the backend is slow or failing, how do you debug it using this stack?
**Answer:**
1. Check **Slack `#dcmusic-alerts`** or **Grafana Alertmanager** datasource to see if `HighResponseLatency`, `DBConnectionPoolExhausted`, or `DatabaseConnectionLogErrors` fired.
2. Open **`DC Music Application Dashboard`** (`app-dashboard.json`) to correlate HTTP latency spikes / 5xx rates with JVM heap, active threads, and pod CPU/RAM.
3. Scroll to the **Application Logs (Loki)** row or switch to **`DC Music Logs Dashboard`** (`logs-dashboard.json`), filter by `container="backend"` and `$search`, and inspect the exact stack trace or RDS MySQL timeout error at the exact timestamp of the metric spike.
