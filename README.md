# 🎵 DC Music — Production DevOps, GitOps & Observability Platform

[![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.35-blue.svg?logo=kubernetes)](https://kubernetes.io/)
[![AWS EKS](https://img.shields.io/badge/AWS-EKS%20AL2023-orange.svg?logo=amazon-aws)](https://aws.amazon.com/eks/)
[![Terraform](https://img.shields.io/badge/IaC-Terraform-623CE4.svg?logo=terraform)](https://www.terraform.io/)
[![Jenkins](https://img.shields.io/badge/CI-Jenkins-D24939.svg?logo=jenkins)](https://www.jenkins.io/)
[![ArgoCD](https://img.shields.io/badge/GitOps-ArgoCD-EF7B4D.svg?logo=argo)](https://argo-cd.readthedocs.io/)
[![Prometheus](https://img.shields.io/badge/Monitoring-Prometheus-E6522C.svg?logo=prometheus)](https://prometheus.io/)
[![Grafana](https://img.shields.io/badge/Observability-Grafana-F46800.svg?logo=grafana)](https://grafana.com/)
[![Loki](https://img.shields.io/badge/Logs-Grafana%20Loki-F46800.svg?logo=grafana)](https://grafana.com/oss/loki/)
[![Slack Alerts](https://img.shields.io/badge/Alerting-Slack%20%2B%20Alertmanager-4A154B.svg?logo=slack)](https://prometheus.io/docs/alerting/latest/alertmanager/)
[![Spring Boot](https://img.shields.io/badge/Backend-Spring%20Boot%203.2-6DB33F.svg?logo=springboot)](https://spring.io/projects/spring-boot)
[![React](https://img.shields.io/badge/Frontend-React%2018%20%2B%20Vite-61DAFB.svg?logo=react)](https://react.dev/)
[![MySQL](https://img.shields.io/badge/Database-AWS%20RDS%20MySQL%208.0-4479A1.svg?logo=mysql)](https://aws.amazon.com/rds/)

**DC Music** is an enterprise-grade, cloud-native music streaming platform engineered with strict **separation between Continuous Integration (Jenkins) and Continuous Delivery (ArgoCD GitOps)** plus **full-stack Observability (Prometheus, Alertmanager → Slack, Loki + Promtail, and Grafana)** on **Amazon EKS 1.35**.

---

## 📸 Platform, Pipeline & Observability Screenshots

> View the full annotated gallery in **[Documentation/Screenshot.md](Documentation/Screenshot.md)**.

### 1. 🎵 DC Music Web Application (Live on AWS EKS)
Full-stack streaming interface featuring real-time playback, audio uploads, search, and playlist curation running behind an AWS Load Balancer.

![DC Music Web Application](docs/images/dcmusic-app-live.png)

---

### 2. 🛠️ Jenkins CI/CD & IaC Pipelines (`Prod_DevOps_Observability`)
Automated Jenkins pipelines for application delivery (`Jenkinsfile`), infrastructure + monitoring bootstrap (`Jenkinsfile.infra`), and safe teardown (`Jenkinsfile.infra.delete`).

![Jenkins Pipelines Dashboard](docs/images/jenkins-observability-dashboard.png)

![Jenkins Infrastructure Pipeline](docs/images/jenkins-observability-infra-pipeline.png)

![Jenkins CI Application Pipeline](docs/images/jenkins-observability-app-pipeline.png)

![Jenkins Infrastructure Teardown Pipeline](docs/images/jenkins-observability-infra-delete.png)

---

### 3. 🐙 ArgoCD GitOps Continuous Delivery Engine (3× Replicas)
ArgoCD reconciling Helm charts from GitHub `main` into EKS with automated sync, self-healing, 3× `backend` + 3× `frontend` pods, and `ServiceMonitor`.

![ArgoCD GitOps Dashboard](docs/images/argocd-dcmusic-dev-3pods.png)

---

### 4. 📊 Prometheus & Grafana Application Metrics + Live Loki Logs
Custom multi-panel dashboard tracking HTTP Request Rate, P50/P95/P99 latencies, 5xx Error Rate, Pod CPU/Memory, and live `dcmusic` pod logs from Loki.

![Grafana HTTP Metrics](docs/images/grafana-app-http-metrics.png)

![Grafana Pod Resources and Loki Logs](docs/images/grafana-pods-and-loki-logs.png)

---

### 5. 📜 Grafana Loki Centralized Logs Dashboard
Filterable Loki logs dashboard (`Container`, `Pod`, `Search`) with 5-minute log/error counters, container volume, and dedicated `Errors, Exceptions & Timeouts` stream.

![Grafana Loki Logs Overview](docs/images/grafana-loki-logs-overview.png)

![Grafana Loki Errors Stream](docs/images/grafana-loki-errors-stream.png)

---

### 6. 🔔 Alertmanager & Slack Notifications (`#dc-music-alerts`)
Real-time `[FIRING]` and `[RESOLVED]` Slack alerts from Prometheus and Loki Ruler with direct clickable links into Grafana Active Notifications (`?alertmanager=Alertmanager`).

![Slack DC Music Alerts](docs/images/slack-dc-music-alerts.png)

![Grafana Alertmanager Active Notifications](docs/images/grafana-alertmanager-active.png)

---

### 7. ☸️ EKS Cluster Nodes & Observability Pods
EC2 Bastion verification showing EKS v1.35.11 nodes, 6 running `dcmusic` app pods, and `monitoring` pods (`prometheus`, `alertmanager`, `loki`, `promtail`, `grafana`).

![EKS Nodes and Pods](docs/images/eks-nodes-and-pods-cli.png)

---

## 🏗️ Architecture & Technology Stack

```mermaid
flowchart TD
    subgraph Developer [Developer Experience]
        DEV[Developer] -->|git push| GH[GitHub GitOps Repo]
    end

    subgraph CI [Jenkins Continuous Integration]
        GH -->|Webhook| JNK[Jenkins Pipeline]
        JNK --> MAVEN[Maven Build & Unit Tests]
        MAVEN --> SONAR[SonarQube Quality Gate]
        SONAR --> TRIVY_FS[Trivy Filesystem Scan]
        TRIVY_FS --> DOCKER[Docker Multi-Stage Build]
        DOCKER --> TRIVY_IMG[Trivy Image Vulnerability Scan]
        TRIVY_IMG --> ECR[Push to Amazon ECR]
        ECR --> GITOPS_COMMIT[Update Image Tags in GitOps Repo]
    end

    subgraph CD [ArgoCD Continuous Delivery]
        GITOPS_COMMIT -->|Git Commit| GH
        GH -->|Pull Sync| ARGO[ArgoCD Controller]
        ARGO -->|Reconcile Helm Charts| EKS_CLUSTER[Amazon EKS 1.35 Cluster]
    end

    subgraph AWS [AWS Cloud Infrastructure & Observability]
        EKS_CLUSTER --> FE_POD[Frontend: React/Nginx]
        EKS_CLUSTER --> BE_POD[Backend: Spring Boot 3]
        BE_POD --> RDS[(AWS RDS MySQL 8.0)]
        EKS_CLUSTER --> PROM[Prometheus + Alertmanager]
        EKS_CLUSTER --> LOKI[Loki + Promtail Logs]
        PROM --> GRAF[Grafana UI]
        LOKI --> GRAF
        PROM --> AM_SLACK[Slack #dcmusic-alerts]
        LOKI --> AM_SLACK
    end
```

### Stack Breakdown
* **Frontend:** React 18, Vite, Tailwind CSS, Redux Toolkit, Lucide Icons, Nginx Alpine.
* **Backend:** Java 17, Spring Boot 3.2, Spring Security, JWT Auth, Spring Data JPA, Actuator.
* **Database:** AWS RDS MySQL 8.0 (Multi-AZ Ready, Private Subnets, Automated Backups).
* **Infrastructure as Code (IaC):** Terraform with modular VPC, Security Groups, EKS (`c7i-flex.large`), and RDS.
* **Continuous Integration (CI):** Jenkins Declarative Pipeline, SonarQube, Trivy, Docker, Amazon ECR.
* **Continuous Delivery (CD):** GitOps with ArgoCD, Helm 3, Automated Self-Healing, and Drift Management.
* **Observability:** Prometheus, Alertmanager (Slack), Grafana Loki + Promtail, LogQL/PromQL Alerting, Grafana Dashboards, Micrometer, Kubernetes ServiceMonitors.

---

## 📚 Comprehensive Documentation Directory

Every component of this production infrastructure is documented with runbooks and guides:

| Guide | Description |
| :--- | :--- |
| 🎓 **[interview-pov.md](Documentation/interview-pov.md)** | **DevOps Interview Preparation Guide**: Senior/Lead questions, answers, architecture decisions, and real-world STAR war stories. |
| 🐙 **[ARGOCD_SETUP.md](Documentation/ARGOCD_SETUP.md)** | **GitOps Delivery**: ArgoCD installation (Server-Side Apply), Application CRDs, sync policies, and rollbacks. |
| 📊 **[MONITORING_SETUP.md](Documentation/MONITORING_SETUP.md)** | **Observability Setup Guide**: Architecture diagram, installation, Loki logging, Grafana dashboards, and Slack alert routing. |
| 🧠 **[monitoring_explain.md](Documentation/monitoring_explain.md)** | **Monitoring & Loki Interview Deep-Dive**: Detailed explanation of every Prometheus, Alertmanager, Loki, Promtail, and `c7i-flex.large` sizing decision + 15 interview Q&As. |
| ☁️ **[TERRAFORM_SETUP.md](Documentation/TERRAFORM_SETUP.md)** | **Infrastructure as Code**: Multi-AZ VPC, EKS 1.35, AL2023 nodes, and S3 remote state. |
| 🔄 **[PROJECT_FLOW.md](Documentation/PROJECT_FLOW.md)** | **Architecture & Topology**: End-to-end data flow, network layout, and sequence diagrams. |
| 🛠️ **[jenkins_implementation.md](Documentation/jenkins_implementation.md)** | **Continuous Integration**: Jenkins stages, tool configuration, SonarQube, and Trivy scans. |
| 🖥️ **[jumper-for-eks.md](Documentation/jumper-for-eks.md)** | **Bastion Host Guide**: EC2 Bastion host setup for secure private EKS administration. |
| ⚡ **[eks-cluster-management.md](Documentation/eks-cluster-management.md)** | **Cluster Operations**: Node debugging, cluster scaling, and kubectl administration cheat sheet. |
| 🧹 **[cleanup.md](Documentation/cleanup.md)** | **Teardown Runbook**: Pre-destroy cleanup script and VPC hang prevention. |
| 🩺 **[troubleshoot.md](Documentation/troubleshoot.md)** | **Troubleshooting Catalog**: Root-cause analysis and fixes for 25+ real-world production errors. |
| 📖 **[project_implementation.md](Documentation/project_implementation.md)** | **Technical Deep-Dive**: Manifests, Helm configuration, Dockerfiles, and services. |
| 📸 **[Screenshot.md](Documentation/Screenshot.md)** | **Screenshots Gallery**: Visual showcase of the DC Music app, Jenkins pipelines, ArgoCD, and Grafana dashboards. |
| 📝 **[manual_guide.md](Documentation/manual_guide.md)** | **Manual Runbook**: Fallback instructions for manual deployments and CLI commands. |

---

## 🚀 Quickstart: Running Locally (Docker Compose)

For local development without AWS cloud infrastructure:

```bash
# 1. Clone repository
git clone https://github.com/DharmendraChakrawarti/Prod_DevOps_Observability.git
cd Prod_DevOps_Observability

# 2. Start services in background
docker-compose up --build -d

# 3. Access endpoints
# Frontend: http://localhost:5173
# Backend:  http://localhost:8080/api
```

---

## ☁️ Deploying to AWS EKS

### 1. Provision Infrastructure with Terraform
```bash
cd terraform
chmod +x setup-remote-state.sh
./setup-remote-state.sh

terraform init
terraform apply -var="db_password=YourSecurePassword123!"
```

### 2. Install Monitoring & ArgoCD GitOps
```bash
# Update kubeconfig
aws eks update-kubeconfig --name dcmusic-eks --region ap-south-1

# Deploy Prometheus & Grafana stack
bash monitoring/install.sh

# Deploy ArgoCD GitOps engine using Server-Side Apply
bash gitops/argocd/install.sh

# Apply ArgoCD Application CRD
kubectl apply -f gitops/apps/dcmusic-dev.yaml
```

### 3. Automated Application Delivery
Trigger the **Jenkins pipeline** (`Jenkinsfile`). The pipeline will build, test, scan, push immutable tags to Amazon ECR, update Helm manifests, and trigger ArgoCD to reconcile to EKS with zero downtime.

---

## 📄 License
This project is open-source and available under the [MIT License](LICENSE).
