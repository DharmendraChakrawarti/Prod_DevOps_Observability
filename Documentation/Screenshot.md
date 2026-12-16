# 📸 Platform, Pipeline & Observability Screenshots — DC Music

Visual showcase of the **DC Music** production DevOps & Observability platform running on **AWS EKS 1.35 (`c7i-flex.large`)**, **Jenkins CI**, **ArgoCD GitOps**, **Prometheus**, **Alertmanager (Slack)**, **Loki + Promtail**, and **Grafana**.

---

## 📑 Table of Contents

1. [Live Application & EKS Cluster State](#1-live-application--eks-cluster-state)
2. [Prometheus & Grafana Metrics + Live Logs](#2-prometheus--grafana-metrics--live-logs)
3. [Grafana Loki Centralized Logging Dashboard](#3-grafana-loki-centralized-logging-dashboard)
4. [Alertmanager & Slack Real-Time Notifications](#4-alertmanager--slack-real-time-notifications)
5. [ArgoCD GitOps Continuous Delivery](#5-argocd-gitops-continuous-delivery)
6. [Jenkins CI/CD & IaC Pipelines](#6-jenkins-cicd--iac-pipelines)
7. [Baseline Platform Captures](#7-baseline-platform-captures)

---

## 1. Live Application & EKS Cluster State

### 1.1 DC Music Web Application (Live on AWS EKS ELB)
React 18 + Vite + Nginx Alpine frontend served via AWS LoadBalancer, connected to the Spring Boot 3.2 backend and AWS RDS MySQL 8.0.

![DC Music Web Application Live](../docs/images/dcmusic-app-live.png)

### 1.2 EKS Nodes & Running Pods (`dcmusic` + `monitoring`)
EC2 Bastion (`ubuntu@ip-10-0-7-85`) showing 2× EKS v1.35.11 nodes, 3× `backend` + 3× `frontend` pods in `dcmusic`, and `alertmanager`, `loki-0`, `prometheus-grafana`, `prometheus-operator`, `kube-state-metrics`, `prometheus-0`, `node-exporter`, and `promtail` pods all `Running` in `monitoring`.

![EKS Nodes and Pods CLI](../docs/images/eks-nodes-and-pods-cli.png)

---

## 2. Prometheus & Grafana Metrics + Live Logs

### 2.1 HTTP Request Rate, Latency (P50/P95/P99) & 5xx Error Rate
`DC Music Application Dashboard` tracking `/actuator/health` & `/actuator/prometheus` throughput, percentile latencies, and 0% 5xx error rate.

![Grafana HTTP Metrics](../docs/images/grafana-app-http-metrics.png)

### 2.2 Pod CPU/Memory Usage + Embedded Loki Application Logs
Bottom panels of `DC Music Application Dashboard` showing per-pod CPU cores and working-set memory alongside error/warning log rates and live `dcmusic` pod logs from Loki.

![Grafana Pod Resources and Loki Logs](../docs/images/grafana-pods-and-loki-logs.png)

---

## 3. Grafana Loki Centralized Logging Dashboard

### 3.1 Log Overview, Volume & Live Log Stream (`DC Music Logs Dashboard (Loki)`)
Filterable by `Container`, `Pod`, and `Search`, displaying 5-minute log line totals, error counts, log volume by container (`backend` vs `frontend`), and live CRI containerd logs.

![Grafana Loki Logs Overview](../docs/images/grafana-loki-logs-overview.png)

### 3.2 Filtered Application Logs & Errors/Exceptions/Timeouts Stream
Dedicated `Errors, Exceptions & Timeouts` LogQL stream highlighting Spring Security/backend logs and container metadata labels (`pod`, `container`, `node_name`).

![Grafana Loki Errors Stream](../docs/images/grafana-loki-errors-stream.png)

---

## 4. Alertmanager & Slack Real-Time Notifications

### 4.1 Slack `#dc-music-alerts` (`[FIRING]` & `[RESOLVED]`)
Real Slack notifications delivered by Alertmanager (`DC Music Alerts`), including `[FIRING:1] DCMusicBackendDown` and automatic `[RESOLVED] DCMusicBackendDown` recovery messages with clickable Grafana links.

![Slack DC Music Alerts](../docs/images/slack-dc-music-alerts.png)

### 4.2 Grafana Active Notifications (`?alertmanager=Alertmanager`)
Grafana Alerting view showing `DCMusicBackendDown` (`severity: critical`, `namespace: dcmusic`) routed to `slack-notifications`, and `Watchdog` routed to `null` (silenced).

![Grafana Alertmanager Active Notifications](../docs/images/grafana-alertmanager-active.png)

---

## 5. ArgoCD GitOps Continuous Delivery

### 5.1 ArgoCD `dcmusic-dev` Resource Tree (3× Backend + 3× Frontend + ServiceMonitor)
ArgoCD (`v3.6.7`) synced to `main` with auto-sync & self-healing enabled, managing Services, ConfigMaps, Deployments, ReplicaSets, 6 app pods, and `dcmusic-dev-backend-monitor` (`ServiceMonitor`).

![ArgoCD dcmusic-dev 3 Pods](../docs/images/argocd-dcmusic-dev-3pods.png)

---

## 6. Jenkins CI/CD & IaC Pipelines

### 6.1 Jenkins Jobs Dashboard (`Prod_DevOps_Observability`)
Overview of all 3 Jenkins pipelines (`Prod_DevOps_Observability`, `Prod_DevOps_Observability_infra`, `Prod_DevOps_Observability_infra_delete`).

![Jenkins Observability Dashboard](../docs/images/jenkins-observability-dashboard.png)

### 6.2 Jenkins Infrastructure Pipeline (`Jenkinsfile.infra` — 10 Stages)
Stage view showing Checkout, Remote S3 State, Terraform Init/Validate/Plan, Manual Approval, Terraform Apply, Kubeconfig, Monitoring + Loki Stack deploy, and ArgoCD GitOps deploy.

![Jenkins Observability Infra Pipeline](../docs/images/jenkins-observability-infra-pipeline.png)

### 6.3 Jenkins Application CI/CD Pipeline (`Jenkinsfile` — 10 Stages)
Stage view showing parallel Maven/npm tests & builds, Docker builds, Trivy image scan, ECR push, GitOps manifest update, and ArgoCD sync.

![Jenkins Observability App Pipeline](../docs/images/jenkins-observability-app-pipeline.png)

### 6.4 Jenkins Infrastructure Teardown Pipeline (`Jenkinsfile.infra.delete` — 5 Stages)
Safe teardown stage view with double confirmation and automated pre-destroy LoadBalancer/Ingress/ENI/SG cleanup before `terraform destroy`.

![Jenkins Observability Infra Delete Pipeline](../docs/images/jenkins-observability-infra-delete.png)

---

## 7. Baseline Platform Captures

### 7.1 DC Music App (Initial Baseline)
![DC Music Web Application](../docs/images/dcmusic-app.png)

### 7.2 Jenkins App CI/CD Pipeline (Initial Baseline)
![Jenkins CI Application Pipeline](../docs/images/jenkins-app-pipeline.png)

### 7.3 Jenkins Infra Pipeline (Initial Baseline)
![Jenkins Infrastructure Pipeline](../docs/images/jenkins-infra-pipeline.png)

### 7.4 Jenkins Infra Teardown Pipeline (Initial Baseline)
![Jenkins Infrastructure Teardown Pipeline](../docs/images/jenkins-infra-delete-pipeline.png)

### 7.5 ArgoCD Dashboard (Initial Baseline)
![ArgoCD GitOps Dashboard](../docs/images/argocd-dashboard.png)

### 7.6 Grafana Application Dashboard (Initial Baseline)
![Grafana Observability Dashboard](../docs/images/grafana-dashboard.png)
