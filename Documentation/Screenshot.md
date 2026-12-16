# 📸 Platform, Pipeline & Observability Screenshots — DC Music

Visual gallery of the **DC Music** production DevOps & Observability platform running on **AWS EKS (`c7i-flex.large`)**, **Jenkins CI**, **ArgoCD GitOps**, **Prometheus**, **Alertmanager (Slack)**, **Loki + Promtail**, and **Grafana**.

---

## 📑 Quick Index

1. [DC Music Web Application (Live on AWS EKS)](#1-dc-music-web-application-live-on-aws-eks)
2. [Jenkins CI Application Delivery Pipeline](#2-jenkins-ci-application-delivery-pipeline)
3. [Jenkins Infrastructure Automation Pipeline](#3-jenkins-infrastructure-automation-pipeline)
4. [Jenkins Infrastructure Teardown Pipeline](#4-jenkins-infrastructure-teardown-pipeline)
5. [ArgoCD GitOps Continuous Delivery Dashboard](#5-argocd-gitops-continuous-delivery-dashboard)
6. [Prometheus & Grafana Application Dashboard](#6-prometheus--grafana-application-dashboard)
7. [Observability Additions (Loki Logs & Slack Alerts)](#7-observability-additions-loki-logs--slack-alerts)

---

## 1. DC Music Web Application (Live on AWS EKS)

Full-stack music streaming UI (React 18 + Vite + Nginx Alpine frontend proxying to Spring Boot 3.2 + AWS RDS MySQL 8.0) running behind an AWS Load Balancer.

![DC Music Web Application](../docs/images/dcmusic-app.png)

---

## 2. Jenkins CI Application Delivery Pipeline

Automated 10-stage CI pipeline (`Jenkinsfile`) executing Maven/npm unit tests, application builds, multi-stage Docker builds, Trivy image scans, ECR image push, GitOps tag updates, ArgoCD sync, and rollout verification.

![Jenkins CI Application Pipeline](../docs/images/jenkins-app-pipeline.png)

---

## 3. Jenkins Infrastructure Automation Pipeline

10-stage IaC pipeline (`Jenkinsfile.infra`) provisioning VPC, EKS 1.35 (`c7i-flex.large` AL2023 nodes), RDS MySQL, ECR, S3 remote state locking, Prometheus + Alertmanager + Loki + Promtail + Grafana, and ArgoCD.

![Jenkins Infrastructure Pipeline](../docs/images/jenkins-infra-pipeline.png)

---

## 4. Jenkins Infrastructure Teardown Pipeline

Safe 5-stage teardown pipeline (`Jenkinsfile.infra.delete`) with double confirmation, pre-destroy cleanup (`scripts/pre-destroy-cleanup.sh`) for LoadBalancers/Ingresses/ENIs/Security Groups, and `terraform destroy`.

![Jenkins Infrastructure Teardown Pipeline](../docs/images/jenkins-infra-delete-pipeline.png)

---

## 5. ArgoCD GitOps Continuous Delivery Dashboard

ArgoCD continuously reconciling `helm/dcmusic` from GitHub `main` into the `dcmusic` namespace with automated sync, drift detection, and self-healing.

![ArgoCD GitOps Dashboard](../docs/images/argocd-dashboard.png)

---

## 6. Prometheus & Grafana Application Dashboard

Custom Grafana dashboard (`dcmusic-app-dashboard`) tracking HTTP Request Rate, P50/P95/P99 latencies, 5xx error rate, JVM heap/threads, pod CPU/memory, and live Loki application logs.

![Grafana Observability Dashboard](../docs/images/grafana-dashboard.png)

---

## 7. Observability Additions (Loki Logs & Slack Alerts)

To add screenshots of the newly added **Loki** and **Slack Alertmanager** features, save your captures into `docs/images/` using these filenames and uncomment the image lines below:

| Capture | Save Path | What to Capture |
|---|---|---|
| **Grafana Loki Logs Dashboard** | `docs/images/loki-logs-dashboard.png` | `DC Music Logs Dashboard (Loki)` showing container log volume and live backend/frontend logs |
| **Slack Alert Notifications** | `docs/images/slack-alerts.png` | `#dcmusic-alerts` showing `[FIRING]` and `[RESOLVED]` alerts linking to Grafana |
| **Grafana Alertmanager Groups** | `docs/images/alertmanager-groups.png` | Grafana **Alerting → Alert groups** (`?alertmanager=Alertmanager`) showing active/silenced alerts |
| **Prometheus Targets / Rules** | `docs/images/prometheus-targets.png` | Prometheus UI `/targets` or `/alerts` showing `dcmusic-backend-monitor` and `dcmusic-alerts` |

<!--
![Grafana Loki Logs Dashboard](../docs/images/loki-logs-dashboard.png)
![Slack Alert Notifications](../docs/images/slack-alerts.png)
![Grafana Alertmanager Groups](../docs/images/alertmanager-groups.png)
![Prometheus Targets & Rules](../docs/images/prometheus-targets.png)
-->
