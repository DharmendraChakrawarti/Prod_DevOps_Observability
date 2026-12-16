# 📑 Project Documentation Index — DC Music

Welcome to the centralized documentation index for the **DC Music Production DevOps & Observability** project on AWS EKS with Prometheus, Alertmanager (Slack), Loki + Promtail, Grafana, Jenkins CI, and ArgoCD GitOps.

---

## 📚 Core Documentation Library

| Document | Description |
|---|---|
| [interview-pov.md](interview-pov.md) | **DevOps Interview Guide**: Senior/Lead interview questions, answers, architectural decisions, STAR scenario war stories, and system design evolution. |
| [monitoring_explain.md](monitoring_explain.md) | **Monitoring & Loki Interview Deep-Dive**: Detailed explanation of every Prometheus, Alertmanager (Slack), Loki, Promtail, Grafana, and `c7i-flex.large` sizing decision + 15 interview Q&As. |
| [MONITORING_SETUP.md](MONITORING_SETUP.md) | **Observability Setup Guide**: Architecture diagram, installation (`monitoring/install.sh`), Slack secret setup, dashboards, and alert rule reference. |
| [ARGOCD_SETUP.md](ARGOCD_SETUP.md) | **GitOps Continuous Delivery (CD)**: ArgoCD architecture, separation of CI and CD, automated vs manual sync gates, self-healing, CLI cheatsheet, and rollbacks. |
| [TERRAFORM_SETUP.md](TERRAFORM_SETUP.md) | **Infrastructure as Code**: AWS EKS 1.35 (`c7i-flex.large`), AL2023 nodes, RDS MySQL, VPC, S3 remote state with native locking. |
| [PROJECT_FLOW.md](PROJECT_FLOW.md) | **Architecture & Topology**: End-to-end data flow, network layout, sequence diagrams, and technology stack. |
| [jenkins_implementation.md](jenkins_implementation.md) | **Continuous Integration (CI)**: Jenkins pipeline stages, tool configuration, Maven/Node builds, SonarQube, Trivy, and GitOps hand-off. |
| [jumper-for-eks.md](jumper-for-eks.md) | **Bastion Host Guide**: Setup and configuration of the EC2 Jumper/Bastion host for EKS administration. |
| [eks-cluster-management.md](eks-cluster-management.md) | **Day-2 EKS Operations**: Node debugging, cluster scaling, log inspection, and kubectl administration cheat sheet. |
| [cleanup.md](cleanup.md) | **Teardown Runbook**: Pre-destroy cleanup script, VPC hang prevention, and emergency unstick instructions. |
| [troubleshoot.md](troubleshoot.md) | **Troubleshooting Catalog**: Root-cause analysis and resolutions for 24+ real-world DevOps errors encountered and solved. |
| [project_implementation.md](project_implementation.md) | **Technical Deep-Dive**: Implementation details for Docker, Helm, Kubernetes manifests, and application services. |
| [Screenshot.md](Screenshot.md) | **Platform & Pipeline Screenshots**: Visual gallery of DC Music app, Jenkins CI/CD, ArgoCD GitOps, and Grafana dashboards. |
| [manual_guide.md](manual_guide.md) | **Manual Runbook**: Fallback instructions for manual deployments and CLI commands. |
