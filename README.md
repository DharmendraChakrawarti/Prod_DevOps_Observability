# 🎵 DC Music — Production DevOps & GitOps Platform

[![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.35-blue.svg?logo=kubernetes)](https://kubernetes.io/)
[![AWS EKS](https://img.shields.io/badge/AWS-EKS%20AL2023-orange.svg?logo=amazon-aws)](https://aws.amazon.com/eks/)
[![Terraform](https://img.shields.io/badge/IaC-Terraform-623CE4.svg?logo=terraform)](https://www.terraform.io/)
[![Jenkins](https://img.shields.io/badge/CI-Jenkins-D24939.svg?logo=jenkins)](https://www.jenkins.io/)
[![ArgoCD](https://img.shields.io/badge/GitOps-ArgoCD-EF7B4D.svg?logo=argo)](https://argo-cd.readthedocs.io/)
[![Prometheus](https://img.shields.io/badge/Monitoring-Prometheus-E6522C.svg?logo=prometheus)](https://prometheus.io/)
[![Grafana](https://img.shields.io/badge/Observability-Grafana-F46800.svg?logo=grafana)](https://grafana.com/)
[![Spring Boot](https://img.shields.io/badge/Backend-Spring%20Boot%203.2-6DB33F.svg?logo=springboot)](https://spring.io/projects/spring-boot)
[![React](https://img.shields.io/badge/Frontend-React%2018%20%2B%20Vite-61DAFB.svg?logo=react)](https://react.dev/)
[![MySQL](https://img.shields.io/badge/Database-AWS%20RDS%20MySQL%208.0-4479A1.svg?logo=mysql)](https://aws.amazon.com/rds/)

**DC Music** is an enterprise-grade, cloud-native music streaming platform engineered with strict **separation between Continuous Integration (Jenkins) and Continuous Delivery (ArgoCD GitOps)** on **Amazon EKS 1.35**.

---

## 📸 Platform & Pipeline Screenshots

### 1. 🎵 DC Music Web Application (Live on AWS EKS)
Full-stack streaming interface featuring real-time playback, audio uploads, search, playlist curation, and role-based admin controls running behind an AWS Application Load Balancer.

![DC Music Web Application](docs/images/dcmusic-app.png)

---

### 2. 🛠️ Jenkins CI Application Delivery Pipeline
End-to-end automated Continuous Integration pipeline executing unit tests, SonarQube quality analysis, Trivy vulnerability scanning, multi-stage Docker builds, ECR image push, and GitOps manifest updates.

![Jenkins CI Application Pipeline](docs/images/jenkins-app-pipeline.png)

---

### 3. 🏗️ Jenkins Infrastructure Automation Pipeline
Automated Infrastructure as Code (IaC) pipeline provisioning multi-AZ VPC, EKS 1.35, AL2023 nodes, RDS MySQL, remote S3 state with native locking, and automated monitoring stack bootstrap.

![Jenkins Infrastructure Pipeline](docs/images/jenkins-infra-pipeline.png)

---

### 4. 🧹 Jenkins Infrastructure Teardown Pipeline (`dcmusic-infra-delete`)
Automated safe teardown pipeline with interactive confirmation, pre-destroy cleanup releasing Kubernetes LoadBalancers/ELBs, force-detaching ENIs, and executing graceful `terraform destroy`.

![Jenkins Infrastructure Teardown Pipeline](docs/images/jenkins-infra-delete-pipeline.png)

---

### 5. 🐙 ArgoCD GitOps Continuous Delivery Engine
ArgoCD continuously reconciles Helm charts from GitHub to the EKS cluster with zero-downtime rolling updates, automated drift detection, and self-healing.

![ArgoCD GitOps Dashboard](docs/images/argocd-dashboard.png)

---

### 6. 📊 Prometheus & Grafana Observability Dashboard
Custom multi-panel monitoring dashboard tracking the 4 Golden Signals (HTTP Request Rate, P50/P95/P99 Latencies, 5xx Error Rates), JVM Heap Memory, and HikariCP connection pools.

![Grafana Observability Dashboard](docs/images/grafana-dashboard.png)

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
