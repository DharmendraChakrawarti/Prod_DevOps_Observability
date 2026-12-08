# 🐙 ArgoCD GitOps Continuous Delivery Implementation Guide — DC Music

> Production GitOps guide detailing the **separation of Continuous Integration (CI)** from **Continuous Delivery (CD)** using **ArgoCD** on AWS EKS (`dcmusic-eks`).

---

## 📑 Table of Contents

1. [GitOps Principles & Architecture](#1-gitops-principles--architecture)
2. [Separation of CI and CD Explained](#2-separation-of-ci-and-cd-explained)
3. [ArgoCD Automated Installation (`gitops/argocd/install.sh`)](#3-argocd-automated-installation)
4. [ArgoCD UI Access & Admin Credentials](#4-argocd-ui-access--admin-credentials)
5. [Application CRDs: Dev & Production](#5-application-crds-dev--production)
6. [CI Hand-Off to GitOps (Jenkins to ArgoCD Flow)](#6-ci-hand-off-to-gitops)
7. [ArgoCD CLI Installation & Cheat Sheet](#7-argocd-cli-installation--cheat-sheet)
8. [Automated Self-Healing & Drift Detection](#8-automated-self-healing--drift-detection)
9. [1-Click Rollback Workflows](#9-1-click-rollback-workflows)
10. [Troubleshooting & Sync Diagnostics](#10-troubleshooting--sync-diagnostics)

---

## 1. GitOps Principles & Architecture

GitOps is an operational framework where **Git is the single source of truth** for declarative infrastructure and application states:

```
                                      Continuous Integration (CI)
  ┌─────────────────────────────────────────────────────────────────────────────────────────┐
  │                                                                                         │
  │   Developer Push ──> GitHub Repo ──> Jenkins Pipeline                                   │
  │                                           │                                             │
  │                                           ├─ Maven Tests                                │
  │                                           ├─ SonarQube Quality Gate                     │
  │                                           ├─ Build Docker Images                        │
  │                                           ├─ Trivy Security Scan                        │
  │                                           ├─ Push Images to AWS ECR                     │
  │                                           │                                             │
  │                                           ▼                                             │
  │                     Updates Helm values image tag: "tag: 21"                            │
  │                     Git Commit & Git Push back to GitHub                                │
  └───────────────────────────────────────────┬─────────────────────────────────────────────┘
                                              │
                                              ▼
                                   GitHub Repository
             https://github.com/DharmendraChakrawarti/Prod_DevOps_Observability.git
                                              │
  ┌───────────────────────────────────────────┴─────────────────────────────────────────────┐
  │                                                                                         │
  │                               Continuous Delivery (CD)                                  │
  │                                                                                         │
  │                   ArgoCD Controller (Polling / Webhook Trigger)                         │
  │                                           │                                             │
  │                                           ▼                                             │
  │                           Compares Desired vs Live State                                │
  │                                           │                                             │
  │                          ┌────────────────┴────────────────┐                            │
  │                          ▼                                 ▼                            │
  │                  dcmusic-dev Application          dcmusic-prod Application              │
  │                  (Auto-Sync + Self-Healing)        (Manual Sync Gate)                   │
  │                          │                                 │                            │
  │                          ▼                                 ▼                            │
  │                    EKS Namespace:                    EKS Namespace:                     │
  │                       dcmusic                         dcmusic-prod                      │
  │                                                                                         │
  └─────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Separation of CI and CD Explained

Traditional pipelines mix CI and CD by having Jenkins connect directly to Kubernetes using `kubectl` or `helm upgrade`. This creates security and maintenance risks:

| Dimension | Traditional CI/CD (Mixed) | GitOps CI/CD (Separated) |
|---|---|---|
| **Cluster Access** | Jenkins requires full admin credentials to EKS. | Jenkins needs **zero** Kubernetes credentials. Only pushes to Git & ECR. |
| **Source of Truth** | Cluster state drifts from Git over time. | Git is **always** the single source of truth. |
| **Deployment Trigger** | Jenkins pipeline push. | ArgoCD syncs whenever Git changes. |
| **Drift Detection** | None (manual cluster changes go unnoticed). | **Automatic**: ArgoCD flags OutOfSync and self-heals immediately. |
| **Rollback** | Re-run an old Jenkins build pipeline. | **Instant**: `git revert` or 1-click in ArgoCD UI. |

### The Boundary:
- **CI Pipeline (`Jenkinsfile`)**:
  - Compiles Java backend and React frontend.
  - Runs unit tests and SonarQube code inspection.
  - Builds Docker images and runs Trivy vulnerability scanning.
  - Pushes images to AWS ECR (`dcmusic-backend:tag`, `dcmusic-frontend:tag`).
  - Updates `helm/dcmusic/values.yaml` with the new image tag and pushes the commit back to GitHub.
- **CD Engine (ArgoCD)**:
  - Detects the new commit on GitHub.
  - Compares the Helm chart state with running pods in EKS.
  - Syncs the application to the cluster without human intervention in dev, or via approval in prod.

---

## 3. ArgoCD Automated Installation

ArgoCD is installed using the dedicated script at [gitops/argocd/install.sh](file:///home/dc/Desktop/Prod_DevOps/gitops/argocd/install.sh):

```bash
chmod +x gitops/argocd/install.sh
./gitops/argocd/install.sh
```

### What `install.sh` Performs:
1. Creates the `argocd` namespace:
   ```bash
   kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
   ```
2. Installs the official stable ArgoCD release with Server-Side Apply:
   ```bash
   kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
   ```
3. Waits for `deployment/argocd-server` to become ready:
   ```bash
   kubectl wait --for=condition=available deployment/argocd-server -n argocd --timeout=300s
   ```
4. Patches `argocd-server` to type `LoadBalancer`:
   ```bash
   kubectl patch svc argocd-server -n argocd -p '{"spec": {"type": "LoadBalancer"}}'
   ```

---

## 4. ArgoCD UI Access & Admin Credentials

### 4.1 Retrieve Public LoadBalancer URL
```bash
kubectl get svc argocd-server -n argocd -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' ; echo
```

### 4.2 Retrieve Initial Admin Password
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d ; echo
```

### 4.3 Log In to ArgoCD Web Console
1. Open your browser: `https://<ARGOCD-LOADBALANCER-HOSTNAME>`
2. Accept the self-signed TLS certificate warning.
3. **Username:** `admin`
4. **Password:** `<retrieved-initial-admin-password>`

---

## 5. Application CRDs: Dev & Production

The application definitions in [gitops/apps/](file:///home/dc/Desktop/Prod_DevOps/gitops/apps/) connect ArgoCD to your GitHub repository and Helm chart:

### 5.1 Deploy Application CRDs
```bash
# 1. Deploy DEV Environment (Auto-Sync + Self-Heal)
kubectl apply -f gitops/apps/dcmusic-dev.yaml

# 2. Deploy PROD Environment (Manual Approval Gate)
kubectl apply -f gitops/apps/dcmusic-prod.yaml
```

### 5.2 Manifest Breakdown: `gitops/apps/dcmusic-dev.yaml`
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: dcmusic-dev
  namespace: argocd
  labels:
    app.kubernetes.io/name: dcmusic
    app.kubernetes.io/env: dev
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    repoURL: https://github.com/DharmendraChakrawarti/Prod_DevOps_Observability.git
    targetRevision: main
    path: helm/dcmusic
    helm:
      valueFiles:
        - values.yaml
        - values-dev.yaml
  destination:
    server: https://kubernetes.default.svc
    namespace: dcmusic
  syncPolicy:
    automated:
      prune: true       # Automatically deletes K8s resources removed from Git
      selfHeal: true    # Automatically overrides manual cluster changes back to Git state
    syncOptions:
      - CreateNamespace=true
    retry:
      limit: 3
      backoff:
        duration: 5s
        factor: 2
        maxDuration: 3m
```

### 5.3 Manifest Breakdown: `gitops/apps/dcmusic-prod.yaml`
In production, `syncPolicy.automated` is **omitted**. This enforces a human approval gate:
- Changes in Git are detected and flagged as `OutOfSync`.
- A DevOps engineer reviews the diff in the ArgoCD UI and clicks **Sync**.

---

## 6. CI Hand-Off to GitOps

When CI completes in Jenkins:
1. Jenkins updates image tags in `helm/dcmusic/values.yaml`:
   ```bash
   sed -i "s|tag: \".*\"|tag: \"${BUILD_NUMBER}\"|g" helm/dcmusic/values.yaml
   ```
2. Jenkins commits and pushes the updated manifest to GitHub:
   ```bash
   git config user.name "jenkins-bot"
   git config user.email "jenkins@dcmusic.app"
   git add helm/dcmusic/values.yaml
   git commit -m "chore(gitops): update image tag to ${BUILD_NUMBER} [skip ci]"
   git push origin main
   ```
3. ArgoCD detects the commit and deploys the new revision automatically.

---

## 7. ArgoCD CLI Installation & Cheat Sheet

### 7.1 Install ArgoCD CLI on Linux
```bash
curl -sSL -o argocd-linux-amd64 https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
sudo install -m 555 argocd-linux-amd64 /usr/local/bin/argocd
rm argocd-linux-amd64
```

### 7.2 CLI Login
```bash
ARGOCD_SERVER=$(kubectl get svc argocd-server -n argocd -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
ARGOCD_PW=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)

argocd login $ARGOCD_SERVER --username admin --password $ARGOCD_PW --insecure
```

### 7.3 Essential CLI Commands
```bash
# List applications and their sync/health status
argocd app list

# View detailed application health and resources
argocd app get dcmusic-dev

# Trigger manual synchronization
argocd app sync dcmusic-dev

# View application deployment history
argocd app history dcmusic-dev

# Rollback to a previous deployment revision
argocd app rollback dcmusic-dev <REVISION_ID>

# View live sync diff
argocd app diff dcmusic-dev
```

---

## 8. Automated Self-Healing & Drift Detection

With `selfHeal: true`, ArgoCD prevents configuration drift:

### Demonstration:
1. A developer manually edits a deployment in Kubernetes:
   ```bash
   kubectl scale deployment dcmusic-backend -n dcmusic --replicas=5
   ```
2. Within 5–15 seconds, ArgoCD detects that live state (5 replicas) does not match Git state (`replicaCount: 1`).
3. ArgoCD automatically scales the deployment back down to 1 replica.
4. The event is recorded in the ArgoCD audit log.

---

## 9. 1-Click Rollback Workflows

If a bad build is deployed:

### Method A: Git Revert (Recommended GitOps Pattern)
```bash
git revert HEAD --no-edit
git push origin main
```
ArgoCD detects the revert commit and immediately redeploys the previous healthy version.

### Method B: ArgoCD UI Rollback
1. Open the application in the ArgoCD UI (`dcmusic-dev`).
2. Click **History and Rollback**.
3. Select the prior healthy revision and click **Rollback**.

---

## 10. Troubleshooting & Sync Diagnostics

### Q: Why is the Application stuck in `ComparisonError`?
**Fix:** Verify repository connectivity:
```bash
kubectl get application dcmusic-dev -n argocd -o yaml | grep -A 5 "conditions:"
```
If the repository is private, register credentials:
```bash
argocd repo add https://github.com/DharmendraChakrawarti/Prod_DevOps_Observability.git \
    --username <GITHUB_USERNAME> \
    --password <GITHUB_TOKEN>
```

### Q: How to force an immediate hard refresh?
```bash
argocd app get dcmusic-dev --hard-refresh
```
Or via `kubectl`:
```bash
kubectl annotate app dcmusic-dev -n argocd argocd.argoproj.io/refresh=hard --overwrite
```
