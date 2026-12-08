# DCMusic Production DevOps & GitOps — Comprehensive Interview Preparation Guide

> **Target Roles:** Senior DevOps Engineer, Cloud Engineer, Site Reliability Engineer (SRE), Platform Engineer  
> **Core Stack:** AWS (EKS 1.35, RDS MySQL, VPC, IAM, ECR), Terraform, Jenkins (CI), ArgoCD (GitOps CD), Kubernetes, Helm 3, Prometheus, Grafana, Alertmanager, Docker, Spring Boot 3, React/Vite.

---

## Table of Contents
1. [The 60-Second Elevator Pitch](#1-the-60-second-elevator-pitch)
2. [End-to-End Architecture Walkthrough](#2-end-to-end-architecture-walkthrough)
3. [Architecture & Design Decisions](#3-architecture--design-decisions)
4. [Terraform & Infrastructure as Code (IaC)](#4-terraform--infrastructure-as-code-iac)
5. [Jenkins CI Pipeline Deep Dive](#5-jenkins-ci-pipeline-deep-dive)
6. [ArgoCD & GitOps Continuous Delivery](#6-argocd--gitops-continuous-delivery)
7. [Kubernetes & EKS Production Operations](#7-kubernetes--eks-production-operations)
8. [AWS Networking, RDS & Security](#8-aws-networking-rds--security)
9. [Full-Stack Observability (Prometheus & Grafana)](#9-full-stack-observability-prometheus--grafana)
10. [Real-World Production War Stories (STAR Scenarios)](#10-real-world-production-war-stories-star-scenarios)
11. [System Design & Production Evolution (What would you improve?)](#11-system-design--production-evolution)

---

## 1. The 60-Second Elevator Pitch

### Q: "Tell me about your most recent project and your role in it."

**Strong Answer:**
> "In my recent project, I designed, built, and automated a production-grade, enterprise-ready cloud-native delivery platform on AWS for a full-stack streaming music application called **DCMusic** (Spring Boot 3, React, and MySQL).
> 
> The core objective was to eliminate manual deployment overhead, establish strict **separation of concerns between CI and CD**, and ensure high availability and observability.
> 
> * **Infrastructure as Code:** Provisioned the complete multi-AZ VPC, Amazon EKS 1.35 cluster with AL2023 nodes, and AWS RDS MySQL using modular, version-controlled **Terraform** backed by remote S3 state and DynamoDB state locking.
> * **Continuous Integration (CI):** Implemented an automated **Jenkins declarative pipeline** that executed Maven builds, SonarQube static analysis, Trivy vulnerability scanning for filesystems and Docker images, and pushed immutable container artifacts to AWS ECR.
> * **Continuous Delivery (CD):** Transitioned from legacy push-based deployments to modern **GitOps with ArgoCD**. ArgoCD continuously monitors our GitOps repository, synchronizing Helm charts into EKS with self-healing, automated prune policies, and zero-downtime rolling updates.
> * **Observability:** Deployed the full **kube-prometheus-stack** featuring Prometheus, Alertmanager, and Grafana with custom dashboards monitoring golden signals (latency, traffic, errors, saturation) and Spring Boot actuator metrics.
> 
> Through this implementation, we achieved zero-downtime releases, 100% auditability through Git commits, and sub-second detection of cluster anomalies."

---

## 2. End-to-End Architecture Walkthrough

### Q: "Can you sketch or explain the architectural workflow of your pipeline from code commit to production runtime?"

```mermaid
flowchart TD
    subgraph Developer [Developer Workflow]
        DEV[Developer] -->|git push| GH_SRC[GitHub Source Repo]
    end

    subgraph CI [Jenkins Continuous Integration]
        GH_SRC -->|Webhook Trigger| JNK[Jenkins Server]
        JNK --> S1[Maven Build & Unit Tests]
        S1 --> S2[SonarQube Code Quality Gate]
        S2 --> S3[Trivy FS Security Scan]
        S3 --> S4[Docker Multi-Stage Build]
        S4 --> S5[Trivy Image Scan]
        S5 --> S6[Push Images to AWS ECR]
        S6 --> S7[Update Helm Image Tags in GitOps Repo]
    end

    subgraph GitOps [ArgoCD Continuous Delivery]
        S7 -->|Git Push [skip ci]| GH_GITOPS[GitHub GitOps Repo]
        GH_GITOPS -->|Polling / Webhook| ARGO[ArgoCD Controller]
        JNK -->|Hard Refresh / Patch CRD| ARGO
        ARGO -->|Reconcile Helm Charts| EKS
    end

    subgraph Runtime [AWS Cloud Infrastructure]
        subgraph VPC [Custom Multi-AZ VPC: 10.0.0.0/16]
            subgraph Public_Subnets [Public Subnets]
                ALB[AWS Load Balancer]
                NAT[NAT Gateway]
            end
            subgraph Private_Subnets [Private Subnets]
                EKS[Amazon EKS 1.35 Cluster]
                BE_POD[Backend Pod: Spring Boot]
                FE_POD[Frontend Pod: React/Nginx]
                PROM[Prometheus & Grafana]
            end
            subgraph Database_Subnets [Database Subnets]
                RDS[(AWS RDS MySQL 8.0)]
            end
        end
    end

    ALB --> FE_POD
    FE_POD --> BE_POD
    BE_POD --> RDS
    PROM -->|Scrapes Metrics| BE_POD
```

---

## 3. Architecture & Design Decisions

### Q1: Why did you separate CI and CD instead of letting Jenkins deploy directly to Kubernetes with `kubectl apply` or `helm upgrade`?

**Answer:**
1. **Security & Least Privilege:** In a push-based deployment (Jenkins deploying to EKS), Jenkins must hold cluster-admin `kubeconfig` credentials. If the Jenkins master or an agent is compromised, the entire production cluster is exposed. In GitOps (ArgoCD), credentials never leave the cluster; ArgoCD runs inside EKS using Kubernetes RBAC and native Service Accounts.
2. **Cluster Drift & Self-Healing:** If someone manually runs `kubectl edit` or deletes a pod in the cluster, Jenkins will never know until the next build. ArgoCD constantly reconciles the live state against the Git target state and automatically fixes unauthorized manual changes (`selfHeal: true`).
3. **Single Source of Truth:** Git is the single source of truth for all environment configurations. To understand what is running in production, one only needs to inspect the Git commit hash, rather than querying Kubernetes etcd.
4. **Auditability & Effortless Rollbacks:** Rollbacks become standard Git operations (`git revert`). Every deployment has an author, commit message, and peer review history.

---

### Q2: How does Push-based deployment differ from Pull-based deployment?

| Feature | Push-Based (e.g., Jenkins / GitLab CI) | Pull-Based GitOps (e.g., ArgoCD / Flux) |
| :--- | :--- | :--- |
| **Trigger** | CI runner executes scripts when pipeline finishes | In-cluster agent detects state differences |
| **Credential Storage** | External CI server stores Kubernetes cluster admin credentials | Cluster agent runs internally; zero external credentials |
| **Drift Detection** | None — ignores manual in-cluster changes | Continuous — detects and reconciles drift automatically |
| **Rollback Method** | Re-run old pipeline jobs or execute rollback scripts | `git revert` or 1-click ArgoCD rollback |
| **Network Boundary** | Inbound firewall port opened for CI server to cluster API | No inbound ports required; agent pulls outbound over HTTPS |

---

## 4. Terraform & Infrastructure as Code (IaC)

### Q1: How did you organize your Terraform codebase for modularity and environment isolation?

**Answer:**
We designed a clean modular architecture:
- `modules/vpc`: Creates VPC (10.0.0.0/16), 2 public subnets, 2 private subnets, 2 database subnets, Internet Gateway, NAT Gateway, and routing tables.
- `modules/security`: Manages decoupled Security Groups for EKS cluster, worker nodes, and RDS MySQL with tight ingress rules (RDS port 3306 only accessible from EKS worker node security group and VPC CIDR).
- `modules/eks`: Manages the Amazon EKS cluster control plane (version 1.35) and managed node groups using Amazon Linux 2023 (`AL2023_x86_64_STANDARD`).
- `modules/rds`: Provisions AWS RDS MySQL with private subnet group, automated backups, and encryption at rest.

Environment isolation was achieved by separating `terraform.tfvars` for `dev` and `prod`, feeding into a parameterized root configuration.

---

### Q2: How did you handle Terraform state file management and team concurrency?

**Answer:**
- **Remote Backend:** We stored `terraform.tfstate` in an Amazon S3 bucket with **Server-Side Encryption (AES-256)** and **Bucket Versioning** enabled to prevent accidental state loss.
- **State Locking:** We configured an AWS **DynamoDB table** with `LockID` as the partition key. Whenever an engineer or Jenkins pipeline runs `terraform plan` or `terraform apply`, Terraform acquires an exclusive lock, preventing race conditions and corrupted states.
- **Sensitive Variables:** Passwords (such as `db_password`) were never hardcoded in git. They were passed via Jenkins credential bindings using environment variables (`TF_VAR_db_password`).

---

## 5. Jenkins CI Pipeline Deep Dive

### Q1: Walk through the key stages of your Jenkinsfile. What security and quality checks did you implement?

**Answer:**
Our Jenkinsfile had 10 distinct declarative stages:
1. **Checkout & Initialize:** Clones the repository and verifies required toolchains (JDK 17, Maven 3, Docker, Helm 3, AWS CLI).
2. **Build Backend (Maven):** Runs `mvn clean package -DskipTests` to compile the Java 17 Spring Boot JAR.
3. **Backend Unit Testing:** Executes unit tests (`mvn test`) and generates surefire reports.
4. **SonarQube Quality Gate:** Performs static analysis, checking for code smells, bugs, security hotspots, and enforcing a minimum quality gate before proceeding.
5. **Trivy Filesystem Scan:** Scans the source code repository for leaked secrets, misconfigurations, and vulnerable library dependencies.
6. **Docker Multi-Stage Build:** Builds optimized images for backend and frontend.
7. **Trivy Image Security Scan:** Scans built Docker images for critical CVEs.
8. **Push to Amazon ECR:** Authenticates via `aws ecr get-login-password` and pushes images tagged with both the immutable Jenkins build number (`${env.BUILD_NUMBER}`) and git commit hash.
9. **Update GitOps Manifests (CI/CD Hand-off):** Updates image tags in `helm/dcmusic/values.yaml`, commits to GitHub with `[skip ci]`, and triggers an ArgoCD hard refresh.
10. **Verify Rollout:** Validates that Kubernetes deployment rollouts complete cleanly within the timeout window (`kubectl rollout status`).

---

### Q2: How did you optimize Docker images for production?

**Answer:**
1. **Multi-Stage Builds:**
   - **Backend:** Build stage used `maven:3.9-eclipse-temurin-17-alpine` to compile and package. The final runtime stage used `eclipse-temurin:17-jre-alpine` containing only the JRE, stripping compilers, source files, and build tools.
   - **Frontend:** Build stage used `node:20-alpine` to build Vite static assets (`npm run build`). The final runtime stage copied only the `dist/` directory into a lightweight `nginx:alpine` image.
2. **Non-Root Execution:** Configured dedicated user `appuser` (UID 1001) in the Dockerfile so containers do not run with root privileges.
3. **Image Size Reduction:** Slashed backend image from ~850MB to ~180MB; frontend from ~600MB to ~25MB.
4. **Caching Layers:** Ordered Dockerfile instructions so dependencies (`pom.xml` / `package.json`) are cached prior to copying application source code.

---

## 6. ArgoCD & GitOps Continuous Delivery

### Q1: How does ArgoCD install and manage applications? What CRDs are involved?

**Answer:**
ArgoCD relies on two primary Custom Resource Definitions (CRDs):
1. **`Application` CRD:** Defines the link between a Git source repository (repo URL, branch, path to Helm chart) and a target Kubernetes destination (cluster endpoint and namespace). It defines the sync policy (`automated`, `prune`, `selfHeal`) and value overrides.
2. **`ApplicationSet` CRD:** Used for multi-environment or multi-cluster fleet management, templating applications across multiple dev, stage, and prod environments dynamically.

---

### Q2: What are `prune` and `selfHeal` in ArgoCD?

**Answer:**
- **`prune: true`:** When a resource (e.g., a ConfigMap or Deployment) is deleted from Git, ArgoCD automatically deletes that corresponding resource from the Kubernetes cluster.
- **`selfHeal: true`:** If someone alters the cluster configuration manually (e.g., changes replica count via `kubectl scale` or edits environment variables), ArgoCD detects the configuration drift and immediately overwrites the live state with the canonical Git state.

---

### Q3: How do you handle sensitive secrets in a GitOps workflow where Git is public or shared?

**Answer:**
In GitOps, plaintext secrets must **never** be committed to Git. We implemented a defense-in-depth approach:
1. **Helm Secret Exclusion:** Configured Helm chart templates with `{{- if .Values.backend.secret.enabled }}` and set `enabled: false` by default in Git.
2. **ArgoCD `ignoreDifferences`:** In the ArgoCD `Application` manifest, configured:
   ```yaml
   ignoreDifferences:
     - group: ""
       kind: Secret
       name: dcmusic-dev-backend-secret
       jsonPointers:
         - /data
         - /stringData
   ```
   This prevents ArgoCD from self-healing or wiping out the in-cluster secret.
3. **Out-of-Band Provisioning:** Injected the real database credentials dynamically from Jenkins using encrypted credential stores and AWS RDS dynamic endpoint lookup.
4. **Enterprise Alternative:** In large enterprises, we use **External Secrets Operator (ESO)** with **AWS Secrets Manager** or **HashiCorp Vault**, where Git contains only the `ExternalSecret` manifest referencing the Vault/AWS key, and the ESO controller generates the native Kubernetes Secret in-cluster.

---

## 7. Kubernetes & EKS Production Operations

### Q1: Explain how you achieved zero-downtime rolling updates in Kubernetes.

**Answer:**
In [backend-deployment.yaml](file:///home/dc/Desktop/Prod_DevOps/helm/dcmusic/templates/backend-deployment.yaml), we configured the `RollingUpdate` strategy:
```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1
    maxUnavailable: 0
```
- **`maxSurge: 1`:** Kubernetes spins up one new pod with the new container image before terminating any old pods.
- **`maxUnavailable: 0`:** Kubernetes guarantees that 100% of the desired replicas remain available throughout the release.
- **Readiness Probes:** The Service router does not send customer traffic to the new pod until its `/actuator/health` endpoint returns HTTP 200. Only after the new pod is `Ready` does Kubernetes send `SIGTERM` to the old pod.

---

### Q2: What is the difference between Liveness, Readiness, and Startup Probes? Why are they critical for Spring Boot?

**Answer:**
- **Startup Probe:** Checks if the application has completed initial bootstrapping. Disables liveness and readiness checks until it succeeds.
- **Readiness Probe:** Determines whether the container is ready to accept user traffic. If it fails, Kubernetes removes the pod IP from the Service endpoints without killing the container.
- **Liveness Probe:** Determines if the container is healthy. If it fails (exceeds `failureThreshold`), kubelet kills the container and restarts it according to its `restartPolicy`.

**Why critical for Spring Boot:**
Spring Boot applications running on JVM take 30–60 seconds to scan repositories, initialize HikariCP connection pools, and run flyway/schema migrations. If `initialDelaySeconds` on the liveness probe is set too low (e.g., 15s), kubelet will kill the JVM while it is still starting, causing a perpetual `CrashLoopBackOff`. We tuned `initialDelaySeconds: 120` for liveness and `45` for readiness.

---

### Q3: What is a Pod Disruption Budget (PDB), and what pitfall occurs if configured improperly on a single-replica deployment?

**Answer:**
- A **Pod Disruption Budget (PDB)** limits the number of pods of a replicated application that can be simultaneously down during voluntary disruptions (e.g., node drains, cluster upgrades, auto-scaling down).
- **The Pitfall:** If an application has `replicaCount: 1` and a PDB specifies `minAvailable: 1`, voluntary evictions become completely deadlocked! When Kubernetes or an admin attempts to drain the node or roll the deployment, the eviction API is denied because removing the only pod would drop availability below 1.
- **The Solution:** For single-replica development environments, PDB must be disabled (`enabled: false`). For production environments with 3+ replicas, configure `minAvailable: 2` or `maxUnavailable: 1`.

---

## 8. AWS Networking, RDS & Security

### Q1: How do EKS pods communicate with AWS RDS securely? Walk through the network path.

**Answer:**
1. **Private Subnets:** Both EKS worker nodes and RDS instances reside in private subnets across 2 Availability Zones (`ap-south-1a`, `ap-south-1b`) with no direct internet access.
2. **Security Group Chaining:** 
   The RDS Security Group permits inbound traffic on port 3306 **only** from the `eks-nodes-sg` security group ID and the VPC CIDR (`10.0.0.0/16`):
   ```hcl
   ingress {
     description     = "MySQL from EKS nodes"
     from_port       = 3306
     to_port         = 3306
     protocol        = "tcp"
     security_groups = [aws_security_group.eks_nodes.id]
   }
   ```
3. **AWS VPC CNI Plugin:** Every EKS pod receives an internal VPC IP address directly from the subnet. Pods route to RDS over the AWS internal software-defined network without NAT traversal.

---

### Q2: What JDBC connection flags are mandatory when connecting Spring Boot to AWS RDS MySQL 8?

**Answer:**
The JDBC URL we configured:
```text
jdbc:mysql://<rds-host>:3306/dcmusic_db?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&createDatabaseIfNotExist=true
```
- **`allowPublicKeyRetrieval=true`:** Required for MySQL 8 default `caching_sha2_password` authentication plugin when connecting over internal VPC.
- **`useSSL=false`:** Prevents certificate verification failures on internal VPC endpoints when custom CA certificates are not mounted.
- **`createDatabaseIfNotExist=true`:** Ensures the application can initialize the schema automatically if absent.
- **`serverTimezone=UTC`:** Eliminates JVM and MySQL database timezone drift issues.

---

## 9. Full-Stack Observability (Prometheus & Grafana)

### Q1: How did you implement metrics collection for the microservices in Kubernetes?

**Answer:**
We deployed the **kube-prometheus-stack** via Helm, which provisions the Prometheus Operator:
1. **Spring Boot Actuator + Micrometer:** Exposed Prometheus-formatted metrics at `/actuator/prometheus` (JVM memory, garbage collection, HTTP request latency, active HikariCP database connections).
2. **Kubernetes `ServiceMonitor` CRD:** Instead of manual scrape configs, we deployed a `ServiceMonitor` resource that selects the backend Service on port 8080:
   ```yaml
   apiVersion: monitoring.coreos.com/v1
   kind: ServiceMonitor
   metadata:
     name: dcmusic-backend-monitor
     namespace: monitoring
   spec:
     selector:
       matchLabels:
         app.kubernetes.io/component: backend
     endpoints:
       - port: http
         path: /actuator/prometheus
         interval: 15s
   ```
3. **Grafana Dashboards:** Built custom panels tracking:
   - HTTP 2xx/4xx/5xx Request Rates (`http_server_requests_seconds_count`)
   - 95th & 99th Percentile Latency
   - JVM Heap Utilization (`jvm_memory_used_bytes`)
   - HikariCP Active vs Idle Database Connections
   - Container CPU and Memory vs Limits

---

## 10. Real-World Production War Stories (STAR Scenarios)

### War Story 1: The ArgoCD Secret Self-Healing Collision

* **Situation:** During the implementation of the Jenkins-to-ArgoCD deployment pipeline, Jenkins successfully created the Kubernetes Secret containing the live RDS MySQL endpoint. However, immediately after ArgoCD triggered a sync, the backend pod restarted and crashed with `Exit Code: 1`.
* **Task:** Identify why the backend pod was crashing during startup and fix the synchronization mechanism without exposing database credentials in Git.
* **Action:** 
  1. Inspected pod logs using `kubectl logs --previous` and discovered HikariCP was throwing `UnknownHostException: REPLACE_RDS_ENDPOINT`.
  2. Discovered that the Helm chart template included `backend-secret.yaml` populated with dummy values from `values.yaml`.
  3. Realized that ArgoCD's `selfHeal: true` policy observed the difference between the live cluster secret and the Git placeholder, automatically overwriting the real RDS credentials with the dummy placeholder on every sync.
  4. Wrapped the Helm secret template with `{{- if .Values.backend.secret.enabled }}` (disabled by default in Git), added `ignoreDifferences` for `Secret` in the ArgoCD `Application` manifest, and annotated the secret with `argocd.argoproj.io/compare-options=IgnoreExtraneous`.
* **Result:** ArgoCD stopped overwriting the cluster secret, the pod resolved the RDS endpoint on the first attempt, and deployments transitioned to 100% green without manual intervention.

---

### War Story 2: ArgoCD CRD 256KB Annotation Limit

* **Situation:** When installing ArgoCD on the EKS 1.35 cluster using `kubectl apply -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml`, the pipeline failed with:
  `applicationsets.argoproj.io is invalid: metadata.annotations: Too long: may not be more than 262144 bytes`.
* **Task:** Bypass the Kubernetes client-side annotation size limit and ensure automated unattended installation of ArgoCD in the CI pipeline.
* **Action:** Analyzed the failure and identified that standard `kubectl apply` uses client-side apply, which serializes the entire CRD schema into the `kubectl.kubernetes.io/last-applied-configuration` annotation. Because the `applicationsets` CRD exceeded 280KB, it surpassed the 256KB etcd annotation limit. Migrated the installation script to use **Server-Side Apply**:
  ```bash
  kubectl apply -n argocd --server-side --force-conflicts -f ...
  ```
* **Result:** The CRD was successfully applied at the API server level without storing redundant schema data in annotations, creating a robust, reproducible installation step in `Jenkinsfile.infra`.

---

### War Story 3: AWS VPC CNI IP Exhaustion on `t3.small` Worker Nodes

* **Situation:** After deploying the monitoring stack and ArgoCD, scaling the frontend service to 2 replicas resulted in one frontend pod permanently stuck in `Pending` status.
* **Task:** Diagnose why the pod was not being scheduled and resolve cluster resource limits.
* **Action:** Ran `kubectl describe pod` and checked scheduler events. Discovered `0/2 nodes are available: 2 Too many pods`. Understood that on AWS EKS, the VPC CNI assigns native VPC IP addresses to pods using Elastic Network Interfaces (ENIs). A `t3.small` instance supports up to 3 ENIs with 4 IP addresses each, resulting in a strict ceiling of **11 pods per node** ($3 \times (4 - 1) + 2 = 11$). With 8 system/monitoring pods already on the node, the 2nd frontend pod could not acquire an IP.
* **Result:** Right-sized development replicas to 1 replica per component for dev clusters, and documented node group scaling (or enabling CNI **Prefix Delegation**) for production workloads.

---

## 11. System Design & Production Evolution

### Q: "If you had a higher budget and were tasked with taking this architecture to enterprise scale (10,000 requests/sec), what would you change?"

**Answer:**
1. **Dynamic Autoscaling with Karpenter:**
   Replace the standard Kubernetes Cluster Autoscaler with **Karpenter**. Karpenter bypasses AWS Auto Scaling Groups, provisioning right-sized EC2 instances directly via AWS fleet APIs in under 45 seconds based on unscheduled pod requirements.
2. **AWS Load Balancer Controller & Ingress:**
   Replace individual Service `LoadBalancer` (Classic/NLB) instances with a single unified **AWS Application Load Balancer (ALB)** managed by the AWS Load Balancer Controller. Use path-based routing (`/api/*` $\rightarrow$ backend, `/*` $\rightarrow$ frontend) and attach AWS ACM for automated TLS termination and HTTP-to-HTTPS redirection.
3. **External Secrets Operator (ESO):**
   Decommission Jenkins-based secret injection and deploy **External Secrets Operator** integrated with **AWS Secrets Manager** with automatic KMS key rotation.
4. **Database Resilience:**
   Upgrade AWS RDS MySQL from single-AZ to **Multi-AZ Aurora MySQL Cluster** with an active writer and read replicas, auto-scaling read connections behind an Aurora Read Endpoint.
5. **Security & Zero Trust:**
   - Implement **AWS IAM Roles for Service Accounts (IRSA)** or EKS Pod Identities, eliminating node-level AWS IAM policies.
   - Enforce **NetworkPolicies** using Calico or Amazon VPC CNI Network Policy Engine to block pod-to-pod lateral movement.
6. **Disaster Recovery (DR):**
   Use Velero for scheduled cluster backups to cross-region S3, paired with multi-region Terraform deployments for Active-Passive or Active-Active failover.

---

## Summary Checklist for Interview Candidates
- [x] Memorized the 60-second pitch.
- [x] Can explain the difference between Push vs Pull GitOps.
- [x] Know why Server-Side Apply is needed for ArgoCD CRDs.
- [x] Understand how Liveness/Readiness probes prevent premature container restarts.
- [x] Can draw the network path from Internet $\rightarrow$ ALB $\rightarrow$ Pod $\rightarrow$ RDS MySQL.
- [x] Mastered the 3 STAR war stories with root cause and quantifiable outcomes.
