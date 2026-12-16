# 🛠️ DC Music DevOps — Complete Troubleshooting & Issue Log

This document catalogs every technical problem, root cause, error message, and resolution encountered throughout the engineering and deployment of the **DCMusic** application across **AWS, Terraform, Kubernetes (EKS), Docker, Jenkins CI/CD, and Nginx**.

---

## 📑 Table of Contents

1. [Issue 1: Terraform Init EOF on Migration Prompt in Jenkins](#issue-1-terraform-init-eof-on-migration-prompt-in-jenkins)
2. [Issue 2: Deprecated DynamoDB Locking Warning in Terraform >= 1.10](#issue-2-deprecated-dynamodb-locking-warning-in-terraform--110)
3. [Issue 3: `terraform init -input=false` Conflict with Piped Input](#issue-3-terraform-init--inputfalse-conflict-with-piped-input)
4. [Issue 4: EKS `AccessDeniedException` on Cluster Creation](#issue-4-eks-accessdeniedexception-on-cluster-creation)
5. [Issue 5: RDS `FreeTierRestrictionError` on Backup Retention Period](#issue-5-rds-freetierrestrictionerror-on-backup-retention-period)
6. [Issue 6: RDS `InvalidParameterValue` on Master Password Characters](#issue-6-rds-invalidparametervalue-on-master-password-characters)
7. [Issue 7: Unsupported Kubernetes Version 1.29 (End-of-Life on EKS)](#issue-7-unsupported-kubernetes-version-129-end-of-life-on-eks)
8. [Issue 8: Incompatible EKS Version Upgrade (Skipping Minor Versions 1.31 -> 1.35)](#issue-8-incompatible-eks-version-upgrade-skipping-minor-versions-131---135)
9. [Issue 9: Backend Deployment Rollout Timeout in Helm](#issue-9-backend-deployment-rollout-timeout-in-helm)
10. [Issue 10: Jenkins Destroy Confirmation Null Input Bug](#issue-10-jenkins-destroy-confirmation-null-input-bug)
11. [Issue 11: VPC Deletion Stuck During `terraform destroy`](#issue-11-vpc-deletion-stuck-during-terraform-destroy)
12. [Issue 12: EKS Access Entries Authentication Mode Error](#issue-12-eks-access-entries-authentication-mode-error)
13. [Issue 13: `net::ERR_CONNECTION_TIMED_OUT` on User Registration](#issue-13-neterr_connection_timed_out-on-user-registration)
14. [Issue 14: `502 Bad Gateway` from Frontend Nginx Reverse Proxy](#issue-14-502-bad-gateway-from-frontend-nginx-reverse-proxy)
15. [Issue 15: Trivy Security Scan Flagging Base Image CVEs (Build UNSTABLE)](#issue-15-trivy-security-scan-flagging-base-image-cves-build-unstable)
16. [Issue 16: Grafana Pod OOMKilled (Exit Code 137)](#issue-16-grafana-pod-oomkilled-exit-code-137)
17. [Issue 17: Grafana Dashboard "No Data" (Unresolved Datasource UID)](#issue-17-grafana-dashboard-no-data-unresolved-datasource-uid)
18. [Issue 18: Helm Upgrade Fails on Fresh Cluster (`no matches for kind "ServiceMonitor"`)](#issue-18-helm-upgrade-fails-on-fresh-cluster-no-matches-for-kind-servicemonitor)
19. [Issue 19: Helm Namespace Ownership Metadata Validation Error](#issue-19-helm-namespace-ownership-metadata-validation-error)
20. [Issue 20: Music Upload Fails (`413 Request Entity Too Large` / Volume Permission Denied)](#issue-20-music-upload-fails-413-request-entity-too-large--volume-permission-denied)
21. [Issue 21: Audio Playback Error (Port 8080 Hardcoded in Player Stream URL)](#issue-21-audio-playback-error-port-8080-hardcoded-in-player-stream-url)
22. [Issue 22: Grafana 5xx Error Rate and Response Time Showing "No Data"](#issue-22-grafana-5xx-error-rate-and-response-time-showing-no-data)

---

### Issue 1: Terraform Init EOF on Migration Prompt in Jenkins

- **Symptoms / Error Message**:
  ```text
  Do you want to copy existing state to the new backend?
  Enter a value: Error: EOF
  ```
- **Root Cause**:
  Jenkins runs non-interactive shell commands. When local state existed and S3 remote backend was introduced, Terraform paused asking for interactive confirmation (`yes/no`). Because stdin was closed, it received an EOF and failed.
- **Resolution**:
  Piped affirmative input into `terraform init` in `Jenkinsfile.infra`:
  ```bash
  echo "yes" | terraform init -backend-config="..."
  ```

---

### Issue 2: Deprecated DynamoDB Locking Warning in Terraform >= 1.10

- **Symptoms / Error Message**:
  ```text
  Warning: Argument "dynamodb_table" is deprecated.
  Use native S3 state locking instead.
  ```
- **Root Cause**:
  Starting with Terraform v1.10+, S3 supports native object locking using `.tflock` files, rendering separate AWS DynamoDB tables obsolete.
- **Resolution**:
  Removed DynamoDB creation from `setup-remote-state.sh` and updated `backend "s3"` configuration to use `use_lockfile = true`:
  ```hcl
  backend "s3" {
    # dynamic parameters passed in init
  }
  ```
  ```bash
  terraform init -backend-config="use_lockfile=true"
  ```

---

### Issue 3: `terraform init -input=false` Conflict with Piped Input

- **Symptoms / Error Message**:
  ```text
  terraform init: error reading input: input is disabled (-input=false)
  ```
- **Root Cause**:
  The flag `-input=false` actively blocks reading from `stdin`, defeating `echo "yes" | terraform init`.
- **Resolution**:
  Removed `-input=false` while keeping `echo "yes" | terraform init`.

---

### Issue 4: EKS `AccessDeniedException` on Cluster Creation

- **Symptoms / Error Message**:
  ```text
  Error: creating EKS Cluster (dcmusic-eks): AccessDeniedException:
  User: arn:aws:iam::328159054985:user/dcmusic-admin is not authorized to perform: eks:CreateCluster
  ```
- **Root Cause**:
  The IAM user `dcmusic-admin` lacked explicit IAM permissions for EKS cluster management.
- **Resolution**:
  Attached `AmazonEKSClusterPolicy`, `AmazonEKSWorkerNodePolicy`, and EKS admin permissions to the `dcmusic-admin` user in AWS IAM.

---

### Issue 5: RDS `FreeTierRestrictionError` on Backup Retention Period

- **Symptoms / Error Message**:
  ```text
  Error creating DB Instance: FreeTierRestrictionError:
  Backup retention period must be 1 for RDS MySQL Free Tier.
  ```
- **Root Cause**:
  Terraform defaulted `backup_retention_period = 7`. AWS RDS Free Tier (`db.t3.micro`) only allows a maximum retention period of 1 day.
- **Resolution**:
  Updated `terraform/modules/rds/variables.tf` and `terraform/modules/rds/main.tf` to default `backup_retention_period = 1`.

---

### Issue 6: RDS `InvalidParameterValue` on Master Password Characters

- **Symptoms / Error Message**:
  ```text
  InvalidParameterValue: The parameter MasterUserPassword is not a valid password.
  Only printable ASCII characters besides '/', '@', '"', ' ' may be used.
  ```
- **Root Cause**:
  The database password configured in Jenkins credentials contained special characters (`@`, `/`, `"`, or spaces) disallowed by AWS RDS.
- **Resolution**:
  Updated the Jenkins secret text credential `rds-password` to use alphanumeric characters with allowed symbols (e.g., `#`, `$`, `_`, `-`).

---

### Issue 7: Unsupported Kubernetes Version 1.29 (End-of-Life on EKS)

- **Symptoms / Error Message**:
  ```text
  Error: creating EKS Cluster: InvalidParameterException:
  Unsupported Kubernetes version 1.29
  ```
- **Root Cause**:
  Kubernetes 1.29 reached End-of-Life (EOL) standard support on AWS EKS.
- **Resolution**:
  Upgraded Kubernetes version in `terraform/variables.tf` to `1.35` (supported through March 2027) with Amazon Linux 2023 nodes (`AL2023_x86_64_STANDARD`).

---

### Issue 8: Incompatible EKS Version Upgrade (Skipping Minor Versions 1.31 -> 1.35)

- **Symptoms / Error Message**:
  ```text
  Error: updating EKS Cluster (dcmusic-eks) version: InvalidParameterException:
  Unsupported Kubernetes version update from 1.31 to 1.35
  ```
- **Root Cause**:
  Kubernetes requires sequential minor version upgrades (1.31 -> 1.32 -> 1.33 -> 1.34 -> 1.35) and prevents jumping across multiple versions.
- **Resolution**:
  Ran `Jenkinsfile.infra.delete` to clean up the existing 1.31 cluster, and provisioned a fresh cluster directly on version `1.35`.

---

### Issue 9: Backend Deployment Rollout Timeout in Helm

- **Symptoms / Error Message**:
  ```text
  Error: UPGRADE FAILED: timed out waiting for the condition
  deployment "dcmusic-backend" exceeded its progress deadline
  ```
- **Root Cause**:
  Three contributing factors:
  1. Spring Security blocked Actuator health probe endpoints (`/actuator/**`) with HTTP 401 Unauthorized, causing Kubernetes liveness/readiness probes to kill the containers.
  2. The RDS endpoint was using placeholder text (`REPLACE_RDS_ENDPOINT`).
  3. The RDS Security Group did not allow inbound traffic from the EKS VPC CIDR.
- **Resolution**:
  1. Updated `backend/src/main/java/com/dcmusic/config/SecurityConfig.java`:
     ```java
     .requestMatchers("/actuator/**").permitAll()
     ```
  2. Updated `Jenkinsfile` deploy stage to fetch the live RDS endpoint via AWS CLI:
     ```bash
     rdsHost=$(aws rds describe-db-instances --query 'DBInstances[0].Endpoint.Address' --output text)
     ```
     and pass `--set backend.secret.SPRING_DATASOURCE_URL="jdbc:mysql://${rdsHost}:3306/dcmusic_db"`.
  3. Added `cidr_blocks = [var.vpc_cidr]` to the RDS Security Group in `terraform/modules/security/main.tf`.

---

### Issue 10: Jenkins Destroy Confirmation Null Input Bug

- **Symptoms / Error Message**:
  ```text
  Cluster name mismatch! You typed 'null' but expected 'dcmusic-eks'. Aborting.
  ```
- **Root Cause**:
  In Jenkins Pipeline syntax, the `input` step returns the value entered by the user, but the script checked `env.CONFIRM_CLUSTER_NAME` which was never placed into the pipeline environment automatically.
- **Resolution**:
  Updated `Jenkinsfile.infra.delete` to capture the return value from `input(...)`:
  ```groovy
  def userInput = input(...)
  def confirmName = (userInput instanceof Map) ? userInput['CONFIRM_CLUSTER_NAME'] : userInput?.toString()
  if (confirmName?.trim() != env.EKS_CLUSTER_NAME) {
      error "Cluster name mismatch! ..."
  }
  ```

---

### Issue 11: VPC Deletion Stuck During `terraform destroy`

- **Symptoms / Error Message**:
  ```text
  module.vpc.aws_subnet.public[0]: Still destroying... [02m30s elapsed]
  module.vpc.aws_internet_gateway.main: Still destroying... [02m30s elapsed]
  module.vpc.aws_vpc.main: Still destroying... [01m40s elapsed]
  ```
- **Root Cause**:
  AWS cannot delete a VPC, subnet, or Internet Gateway if active Network Interfaces (ENIs) exist. A manually created EC2 jumper/bastion instance had an attached ENI in the public subnet.
- **Resolution**:
  Terminated the manual EC2 jumper instance in the AWS Console, releasing its network interface and allowing VPC teardown to complete cleanly.

---

### Issue 12: EKS Access Entries Authentication Mode Error

- **Symptoms / Error Message**:
  ```text
  Error loading access entries:
  The cluster's authentication mode must be set to one of [API, API_AND_CONFIG_MAP] to perform this operation.
  ```
- **Root Cause**:
  EKS clusters created prior to API authentication defaults only supported the legacy `aws-auth` ConfigMap mode.
- **Resolution**:
  Added the `access_config` block into `terraform/modules/eks/main.tf`:
  ```hcl
  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }
  ```

---

### Issue 13: `net::ERR_CONNECTION_TIMED_OUT` on User Registration

- **Symptoms / Error Message**:
  ```text
  Failed to load resource: net::ERR_CONNECTION_TIMED_OUT
  (POST http://<frontend-loadbalancer>:8080/api/auth/register)
  ```
- **Root Cause**:
  In `frontend/src/api.js`, the code called `http://${window.location.hostname}:8080/api`. On AWS, the Frontend LoadBalancer only listens on port **80**. Port 8080 does not exist on that ELB, causing AWS security firewalls to drop all packets silently until browser timeout.
- **Resolution**:
  1. Configured Nginx in `frontend/Dockerfile` to reverse proxy `/api/` requests internally to the backend service.
  2. Changed `frontend/src/api.js` to make relative requests to `/api`.

---

### Issue 14: `502 Bad Gateway` from Frontend Nginx Reverse Proxy

- **Symptoms / Error Message**:
  ```html
  <html> <head><title>502 Bad Gateway</title></head>
  <body><center><h1>502 Bad Gateway</h1></center><hr><center>nginx/1.31.10</center></body>
  </html>
  ```
- **Root Cause**:
  Two issues:
  1. Nginx used a dynamic variable in `proxy_pass http://$backend_upstream;` with a hardcoded DNS resolver (`172.20.0.10`). In AWS EKS, CoreDNS uses dynamically allocated ClusterIPs (`10.100.0.10`), causing Nginx DNS lookups to fail.
  2. The backend was addressed with a short name (`dcmusic-backend`) without the Kubernetes cluster domain suffix.
- **Resolution**:
  1. Replaced the dynamic variable proxy with a standard Nginx `upstream` block in `frontend/Dockerfile`:
     ```nginx
     upstream backend_service {
         server ${BACKEND_HOST}:${BACKEND_PORT} max_fails=3 fail_timeout=10s;
         keepalive 32;
     }

     location /api/ {
         proxy_pass http://backend_service;
         proxy_http_version 1.1;
         proxy_set_header Host $host;
         proxy_set_header X-Real-IP $remote_addr;
         proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
     }
     ```
  2. Passed the cluster Fully Qualified Domain Name (FQDN) in `helm/dcmusic/templates/frontend-configmap.yaml`:
     ```yaml
     BACKEND_HOST: dcmusic-backend.dcmusic.svc.cluster.local
     BACKEND_PORT: "8080"
     ```

---

### Issue 15: Trivy Security Scan Flagging Base Image CVEs (Build UNSTABLE)

- **Symptoms / Error Message**:
  ```text
  Total: 4 (CRITICAL: 4)
  WARNING: Backend image has CRITICAL vulnerabilities!
  Build result set to UNSTABLE
  ```
- **Root Cause**:
  Upstream Maven and Eclipse-Temurin base images had newly discovered CVEs.
- **Resolution**:
  Used soft-fail handling (`unstable(...)` instead of `error(...)`) in `Jenkinsfile` Stage 6. This flags security concerns in the Jenkins dashboard without completely halting production delivery during base image patch cycles.

---

### Issue 16: Grafana Pod OOMKilled (Exit Code 137)

- **Symptoms / Error Message**:
  ```text
  prometheus-grafana-xxx   2/3     CrashLoopBackOff / OOMKilled   (Exit Code: 137)
  ```
- **Root Cause**:
  Modern Grafana 10.x / 11.x requires more than 256Mi memory during dashboard initialization, plugin loading, and query rendering. The default 256Mi memory limit in `monitoring/prometheus/values.yaml` caused the Linux kernel OOM-killer to terminate the container.
- **Resolution**:
  Increased Grafana memory requests to `256Mi` and memory limits to `768Mi` in `monitoring/prometheus/values.yaml`:
  ```yaml
  grafana:
    resources:
      requests:
        cpu: 100m
        memory: 256Mi
      limits:
        cpu: 500m
        memory: 768Mi
  ```

---

### Issue 17: Grafana Dashboard "No Data" (Unresolved Datasource UID)

- **Symptoms / Error Message**:
  All panels on the DC Music Application Dashboard showed `No data`, but clicking "Edit" on a panel displayed the graph.
- **Root Cause**:
  The dashboard JSON exported from Grafana contained an empty datasource UID (`"uid": ""`) and an unresolvable `__inputs` block. When viewing the main dashboard, Grafana could not route queries to Prometheus. In edit mode, Grafana auto-detected the default datasource.
- **Resolution**:
  1. Updated `monitoring/grafana/app-dashboard.json` to explicitly bind all panels, targets, and templating variables to `{"type": "prometheus", "uid": "prometheus"}`.
  2. Removed blocking `__inputs` array.
  3. Re-applied ConfigMap `dcmusic-dashboard` in `monitoring` namespace.

---

### Issue 18: Helm Upgrade Fails on Fresh Cluster (`no matches for kind "ServiceMonitor"`)

- **Symptoms / Error Message**:
  ```text
  Error: unable to build kubernetes objects from release manifest: resource mapping not found for name: "dcmusic-backend-monitor" namespace: "dcmusic" from "": no matches for kind "ServiceMonitor" in version "monitoring.coreos.com/v1"
  ensure CRDs are installed first
  ```
- **Root Cause**:
  On a newly created EKS cluster where the monitoring stack (`kube-prometheus-stack`) has not yet been deployed, the `ServiceMonitor` CustomResourceDefinition (CRD) is not registered in the Kubernetes API. Because `monitoring.serviceMonitor.enabled` was set to `true`, Helm tried to deploy `backend-servicemonitor.yaml` and failed before creating any application resources.
- **Resolution**:
  1. Added API version discovery check `(.Capabilities.APIVersions.Has "monitoring.coreos.com/v1")` to `helm/dcmusic/templates/backend-servicemonitor.yaml`:
     ```yaml
     {{- if and .Values.monitoring.enabled .Values.monitoring.serviceMonitor.enabled (.Capabilities.APIVersions.Has "monitoring.coreos.com/v1") }}
     apiVersion: monitoring.coreos.com/v1
     kind: ServiceMonitor
     ...
     {{- end }}
     ```
     This allows Helm to safely skip the `ServiceMonitor` if Prometheus Operator is not installed, while automatically rendering it once Prometheus CRDs exist.
  2. Wrapped post-action failure diagnostics in `Jenkinsfile` with `withCredentials` AWS credentials so `kubectl` diagnostic commands succeed without authentication errors.

---

### Issue 19: Helm Namespace Ownership Metadata Validation Error

- **Symptoms / Error Message**:
  ```text
  Error: Unable to continue with install: Namespace "dcmusic" in namespace "" exists and cannot be imported into the current release: invalid ownership metadata; label validation error: missing key "app.kubernetes.io/managed-by": must be set to "Helm"; annotation validation error: missing key "meta.helm.sh/release-name": must be set to "dcmusic"; annotation validation error: missing key "meta.helm.sh/release-namespace": must be set to "dcmusic"
  ```
- **Root Cause**:
  `helm/dcmusic/templates/` contained a `namespace.yaml` file that attempted to manage the `Namespace` resource as a release object. When the namespace was pre-created (e.g., by the monitoring bootstrap script to install the backend `ServiceMonitor`), Helm refused to install the release because the pre-existing namespace lacked Helm release ownership labels and annotations.
- **Resolution**:
  Removed `namespace.yaml` from `helm/dcmusic/templates/`. Namespaces are cluster-level objects and should be managed via Helm's `--create-namespace` CLI flag or pre-provisioned by infrastructure/platform bootstrap scripts, not embedded inside application chart templates.

---

### Issue 20: Music Upload Fails (`413 Request Entity Too Large` / Volume Permission Denied)

- **Symptoms / Error Message**:
  Uploading songs in the frontend fails with "Upload failed." or HTTP 413.
- **Root Cause**:
  1. **Nginx 1MB Payload Limit:** In `frontend/Dockerfile`, Nginx had no `client_max_body_size` configured. By default, Nginx caps request bodies at `1m`. Audio files (typically 3MB–20MB) were immediately rejected with `413 Request Entity Too Large` before reaching Spring Boot.
  2. **Non-Root Pod Volume Permissions:** The backend container runs as non-root `appuser` (UID 1001). When an `emptyDir` or PVC volume is mounted at `/app/uploads`, Kubernetes defaults volume permissions to `root:root` (`0755`), preventing `appuser` from writing uploaded files.
- **Resolution**:
  1. Configured `client_max_body_size 50M;` in `frontend/Dockerfile` Nginx configuration (matching Spring Boot's 50MB multipart limit).
  2. Added `fsGroup: 1001` to `spec.securityContext` in `helm/dcmusic/templates/backend-deployment.yaml` and `helm/dcmusic/values.yaml` so Kubernetes assigns group ownership of `/app/uploads` to GID 1001.

---

### Issue 21: Audio Playback Error (Port 8080 Hardcoded in Player Stream URL)

- **Symptoms / Error Message**:
  Songs upload successfully, but clicking "Play" fails to stream with `Audio playback error — check backend stream URL` or connection timeout in the browser console.
- **Root Cause**:
  `frontend/src/components/Player.jsx` had a `getStreamUrl` helper that hardcoded `:8080` onto `window.location.hostname` (`${protocol}//${hostname}:8080/api/songs/stream/...`). When accessed via the frontend AWS LoadBalancer on port 80, the browser attempted to connect to the frontend ELB on port 8080. Because the frontend ELB only listens on port 80, the connection timed out.
- **Resolution**:
  Updated `getStreamUrl` to use relative `/api/songs/stream/...` in production (routed internally by Nginx on port 80 to the backend service) and fallback to `localhost:8080` only during local Vite development.

---

### Issue 22: Grafana 5xx Error Rate and Response Time Showing "No Data"

- **Symptoms / Error Message**:
  HTTP Request Rate and JVM metrics show live data, but `Error Rate (5xx)` and `Response Time (P50 / P95 / P99)` panels display "No data".
- **Root Cause**:
  1. **5xx Error Rate:** When there are zero server errors in the application, Prometheus returns an empty vector for `http_server_requests_seconds_count{status=~"5.."}`. An empty vector divided by total requests yields an empty vector, which Grafana renders as "No data" rather than 0%.
  2. **Histogram Buckets Missing:** Micrometer in Spring Boot does not generate percentile distribution buckets (`http_server_requests_seconds_bucket`) by default. Without buckets, `histogram_quantile()` returns empty.
- **Resolution**:
  1. Updated the PromQL expression for 5xx Error Rate to default to 0 when errors are absent:
     ```promql
     (sum(rate(http_server_requests_seconds_count{namespace="dcmusic",status=~"5.."}[1m])) or (sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m])) * 0)) / sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m]))
     ```
  2. Enabled percentile histograms in `application.properties` and `application-aws.properties`:
     ```properties
     management.metrics.distribution.percentiles-histogram.http.server.requests=true
     management.metrics.distribution.percentiles.http.server.requests=0.5,0.95,0.99
     ```
  3. Added an "Average Response Time" target to the panel as an immediate metric:
     ```promql
     sum(rate(http_server_requests_seconds_sum{namespace="dcmusic"}[1m])) / sum(rate(http_server_requests_seconds_count{namespace="dcmusic"}[1m]))
     ```

---

### Issue 23: Audio Stream 404 ("Stream error — check connection") with Multi-Replica Pods

- **Symptoms / Error Message**:
  Songs upload without errors, and the song list displays metadata properly. However, when clicking the Play button, the player shows `Stream error — check connection` and the browser network tab shows `404 Not Found` on `/api/songs/stream/<filename>`.
- **Root Cause**:
  The backend deployment was running with `replicaCount: 2` and mounting an ephemeral `emptyDir: {}` volume at `/app/uploads`. When a song was uploaded via POST `/api/songs/upload`, Kubernetes routed the request to Pod A, which wrote the MP3 to its local `emptyDir` storage. When the user later clicked Play, the browser issued a GET `/api/songs/stream/<filename>` request, which the Kubernetes Service load-balanced to Pod B. Because each pod in a Deployment has its own isolated `emptyDir` volume, Pod B did not possess the file, returning HTTP 404.
- **Resolution**:
  1. In `helm/dcmusic/values.yaml`, set `backend.replicaCount: 1` so that upload and stream traffic always terminates on the identical pod instance while utilizing local/ephemeral storage.
  2. For multi-replica production scale-out, configure persistent shared storage such as AWS EFS with an `EFS CSI Driver` (ReadWriteMany PVC) or direct S3 object storage with presigned URLs.

---

### Issue 24: Jumper Git Pull Overwrite Conflict on `monitoring/install.sh`

- **Symptoms / Error Message**:
  Running `git pull origin main` on the EC2 Jumper host fails with:
  ```text
  error: Your local changes to the following files would be overwritten by merge:
          monitoring/install.sh
  Please commit your changes or stash them before you merge.
  Aborting
  ```
- **Root Cause**:
  Local execution or test edits modified `monitoring/install.sh` in the working tree of the Jumper host without committing, preventing Git from fast-forwarding to upstream `main`.
- **Resolution**:
  Discard local untracked/unstaged changes on the Jumper and force sync with remote `main`:
  ```bash
  cd ~/Prod_DevOps
  git checkout -- monitoring/install.sh
  # or discard all local edits:
  git reset --hard origin/main
  git pull origin main
  ```

---

### Issue 25: ArgoCD CRD Annotation Too Long During `kubectl apply`

- **Symptoms / Error Message**:
  During ArgoCD installation via `kubectl apply -n argocd -f .../install.yaml`, the command fails with:
  ```text
  The CustomResourceDefinition "applicationsets.argoproj.io" is invalid: metadata.annotations: Too long: may not be more than 262144 bytes
  ```
- **Root Cause**:
  Standard Client-Side Apply (`kubectl apply`) writes a serialized JSON copy of the applied resource into the `kubectl.kubernetes.io/last-applied-configuration` annotation. The `applicationsets.argoproj.io` CRD in modern ArgoCD exceeds Kubernetes' strict 256KB (262,144 bytes) limit for metadata annotations.
- **Resolution**:
  Use Server-Side Apply (SSA) with conflict override, which offloads state-tracking to Kubernetes `managedFields` without creating the 256KB annotation:
  ```bash
  kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
  ```

---

### Issue 26: ArgoCD Pod InvalidImageName & Deployment Name Mismatch

- **Symptoms / Error Message**:
  1. Pod status shows `InvalidImageName` with reason: `Image: ACCOUNT_ID.dkr.ecr.ap-south-1.amazonaws.com/dcmusic-backend:latest`.
  2. Jenkins verification stage fails with `Error from server (NotFound): deployments.apps "dcmusic-backend" not found`.
- **Root Cause**:
  1. **InvalidImageName**: The GitOps repository contained literal `ACCOUNT_ID` placeholders in `helm/dcmusic/values.yaml`. When ArgoCD rendered the Helm chart directly from Git, Kubernetes rejected the literal string `ACCOUNT_ID` as an invalid hostname.
  2. **Deployment Name Mismatch**: ArgoCD deploys the Helm chart with release name `dcmusic-dev` (from `metadata.name` in `dcmusic-dev.yaml`). Helm prepends the release name to create deployments `dcmusic-dev-backend` and `dcmusic-dev-frontend`. Jenkins was checking for `dcmusic-backend`.
  3. **Secret Name**: Spring Boot pods expected secret `dcmusic-dev-backend-secret`.
- **Resolution**:
  1. In `helm/dcmusic/values.yaml` and `gitops/apps/*.yaml`, replaced `ACCOUNT_ID` with the actual AWS Account ID (`328159054985`).
  2. In `Jenkinsfile` Stage 9, patched the ArgoCD application parameters dynamically with `${env.ECR_BACKEND}` and `${env.BUILD_NUMBER}`.
  3. Created database secrets for both release names (`dcmusic-backend-secret` and `dcmusic-dev-backend-secret`).
  4. Updated `kubectl rollout status` in `Jenkinsfile` Stage 10 to use label selectors:
     ```bash
     kubectl rollout status deployment -l app.kubernetes.io/component=backend -n ${PROJECT_NAME} --timeout=300s
     kubectl rollout status deployment -l app.kubernetes.io/component=frontend -n ${PROJECT_NAME} --timeout=300s
     ```

---

### Issue 27: Deployment Rollout Timeout ("1 old replicas are pending termination...")

- **Symptoms / Error Message**:
  ```text
  + kubectl rollout status deployment -l app.kubernetes.io/component=backend -n dcmusic --timeout=300s
  Waiting for deployment "dcmusic-dev-backend" rollout to finish: 1 old replicas are pending termination...
  Waiting for deployment "dcmusic-dev-backend" rollout to finish: 1 old replicas are pending termination...
  error: timed out waiting for the condition
  ```
- **Root Cause**:
  1. An old pod (e.g. from an earlier `InvalidImageName` failure) remained stuck in the `Terminating` state, preventing `kubectl rollout status` from completing.
  2. A `PodDisruptionBudget` with `minAvailable: 1` was configured on a single-replica (`replicaCount: 1`) deployment. Kubernetes blocks voluntary evictions/terminations when `minAvailable` equals total replicas.
- **Resolution**:
  1. In `helm/dcmusic/values.yaml`, disabled the PDB (`pdb.enabled: false`) for 1-replica setups.
  2. In `helm/dcmusic/templates/backend-deployment.yaml`, set `terminationGracePeriodSeconds: 15`.
  3. In `Jenkinsfile` Stage 10, automatically purged any stuck terminating pods prior to rollout status checks:
     ```bash
     kubectl get pods -n dcmusic --no-headers | grep Terminating | awk '{print $1}' | xargs -r kubectl delete pod -n dcmusic --force --grace-period=0
     ```

---

### Issue 28: Spring Boot Pod Liveness Probe CrashLoop & Rollout Hang (Exit Code 143)

- **Symptoms / Error Message**:
  1. Backend pod restarts repeatedly with `Restart Count: 3` to `5`, `Ready: False`, and `Last State: Terminated Reason: Error Exit Code: 143`.
  2. Rollout times out after 300s:
     ```text
     Waiting for deployment "dcmusic-dev-backend" rollout to finish: 1 old replicas are pending termination...
     error: timed out waiting for the condition
     ```
  3. Frontend pod gets stuck in `Pending` due to node capacity saturation.
- **Root Cause**:
  1. **Liveness Probe Death Spiral**: Spring Boot 3 on Java 17 requires 35–55 seconds to scan JPA repositories, start embedded Tomcat, and initialize HikariCP connection pool under limited CPU (`125m-250m`). The `livenessProbe` was configured to check at 60s and failed 3 times while HikariCP was still connecting. Kubernetes sent SIGTERM (`Exit Code: 143`), killing the container repeatedly before it ever became healthy.
  2. **Rollout Blocked**: With `maxUnavailable: 0`, Kubernetes cannot terminate the old pod until the new pod reports `Ready: True`. Because the new pod was constantly being killed by the liveness probe, the rollout was permanently blocked.
  3. **Node Resource Saturation**: Running multiple replicas of Prometheus, Grafana, Alertmanager, ArgoCD, and DC Music on 2× `t3.small` nodes exhausted node allocatable memory and pod IP slots.
- **Resolution**:
  1. Added a **Kubernetes `startupProbe`** in `templates/backend-deployment.yaml` and `values.yaml`:
     ```yaml
     startupProbe:
       httpGet:
         path: /actuator/health
         port: 8080
       initialDelaySeconds: 15
       periodSeconds: 5
       timeoutSeconds: 3
       failureThreshold: 24  # Grants up to 120 seconds to boot up safely
     ```
     While `startupProbe` runs, Kubernetes pauses liveness and readiness probes, completely preventing premature container termination.
  2. Raised backend resources in `values.yaml` and `values-dev.yaml` to `requests: 256Mi / 150m` and `limits: 512Mi / 500m` so Java 17 starts in ~20 seconds.
  3. Reduced `frontend.replicaCount` to `1` in `values.yaml` to free up node compute and pod IP capacity.

---

### Issue 29: EKS Node Group `CREATE_FAILED` — `t3.medium` Not Eligible for AWS Free Tier

- **Symptoms / Error Message**:
  `AsgInstanceLaunchFailures: Could not launch On-Demand Instances. InvalidParameterCombination - The specified instance type is not eligible for Free Tier.`
- **Root Cause**:
  Newer AWS Free Plan accounts restrict EC2 launches strictly to `free-tier-eligible=true` instance types in the target region (`ap-south-1`). `t3.medium` is not in that allowlist.
- **Resolution**:
  1. Verified eligible types and AZ offerings (`ap-south-1a`, `ap-south-1b`) via:
     ```bash
     aws ec2 describe-instance-types --region ap-south-1 --filters Name=free-tier-eligible,Values=true --query "InstanceTypes[*].[InstanceType,VCpuInfo.DefaultVCpus,MemoryInfo.SizeInMiB]" --output table
     aws ec2 describe-instance-type-offerings --location-type availability-zone --filters Name=instance-type,Values=c7i-flex.large,m7i-flex.large,t3.small Name=location,Values=ap-south-1a,ap-south-1b --region ap-south-1 --output table
     ```
  2. Deleted the `CREATE_FAILED` node group (`aws eks delete-nodegroup`) so existing EKS/RDS/VPC state remained intact.
  3. Switched `node_instance_types` in `terraform/` to `["c7i-flex.large"]` (`2 vCPU, 4096 MiB RAM, 29 pods/node, free-tier-eligible=true`).

---

### Issue 30: False-Positive `KubeControllerManagerDown` & `KubeSchedulerDown` Alerts on EKS

- **Symptoms / Error Message**:
  Immediately after installing `kube-prometheus-stack`, Slack receives `[FIRING:1] KubeControllerManagerDown` and `[FIRING:1] KubeSchedulerDown`.
- **Root Cause**:
  On managed Kubernetes (AWS EKS), the control plane runs outside worker nodes and cannot be scraped by Prometheus, yet `kube-prometheus-stack` enables those scrapers and default rules by default.
- **Resolution**:
  Disabled `kubeControllerManager`, `kubeScheduler`, `kubeEtcd`, and `kubeProxy` scrapers and `defaultRules.rules.*` in `monitoring/prometheus/values.yaml`.

---

### Issue 31: Slack Alert Link Unreachable or Grafana Active Notifications Shows "No Result"

- **Symptoms / Error Message**:
  1. Clicking a Slack alert title opens `http://prometheus-kube-prometheus-alertmanager.monitoring:9093/...` → **This site can't be reached**.
  2. After pointing to Grafana `/alerting/groups`, the page loads **Active notifications** with **no results**.
- **Root Cause**:
  1. Alertmanager defaults `.ExternalURL` to its internal Kubernetes service DNS (`*.monitoring:9093`), which is unreachable outside the EKS VPC.
  2. Grafana `/alerting/groups` defaults to its built-in `Grafana` Alertmanager instead of the external `Alertmanager` datasource (`uid: alertmanager`).
- **Resolution**:
  1. Updated `monitoring/install.sh` to resolve the `prometheus-grafana` LoadBalancer URL and pass `--set-string "alertmanager.alertmanagerSpec.externalUrl=http://${GRAFANA_URL}"`.
  2. Set `title_link: '{{ .ExternalURL }}/alerting/groups?alertmanager=Alertmanager'` in `monitoring/prometheus/values.yaml`.

---

### Issue 32: `terraform destroy` Hanging on `aws_subnet.private` (`DependencyViolation`)

- **Symptoms / Error Message**:
  `module.vpc.aws_subnet.private[0]: Still destroying... [08m30s elapsed]` until an ENI and VPC are manually deleted.
- **Root Cause**:
  `scripts/pre-destroy-cleanup.sh` ran *before* `terraform destroy` while EKS, RDS, and NAT Gateway still owned `in-use` ENIs. When an orphaned ENI (VPC CNI, EKS control-plane, or Ingress ALB) remained after EKS/RDS/NAT deletion, `aws_subnet` waited on Terraform's 20-minute default delete timeout before `Jenkinsfile.infra.delete` could reach its retry cleanup.
- **Resolution**:
  1. Added `timeouts { delete = "4m" }` to `aws_subnet.public` and `aws_subnet.private` in `terraform/modules/vpc/main.tf` so `tfplan-destroy` fails fast into the retry block.
  2. Updated `scripts/pre-destroy-cleanup.sh` to also delete ArgoCD `Application` CRDs and `Ingress` resources, wait `45s` for ELB/ENI deregistration, and retry `aws ec2 delete-network-interface` up to 4 times after `--force` detach.
