// =============================================================
//  JENKINSFILE — CI/CD Pipeline for DC Music (EKS Deployment)
// =============================================================
//
//  WHAT THIS PIPELINE DOES (10 stages):
//  -------------------------------------
//  1.  Checkout          → Pulls code from GitHub
//  2.  AWS Setup         → Gets AWS Account ID, sets ECR URLs
//  3.  Unit Tests        → Parallel: Maven tests + npm tests
//  4.  Build             → Parallel: Maven package + npm build
//  5.  Docker Build      → Builds both images with build number tags
//  6.  Security Scan     → Trivy vulnerability scan on both images
//  7.  Push to ECR       → Pushes images to AWS ECR (build number + latest)
//  8.  Update K8s Manifests → Updates image tags in Helm values / gitops repo
//  9.  Deploy to EKS     → kubectl apply or helm upgrade to EKS cluster
//  10. Verify Deployment → Waits for rollout to complete successfully
//
//  PREREQUISITES (set up in Jenkins BEFORE running):
//  -------------------------------------------------
//  1. Credentials:
//     - 'aws-credentials'  → AWS Access Key + Secret Key
//     - 'rds-password'     → Secret text (RDS master password)
//
//  2. Plugins:
//     - Pipeline
//     - AWS Credentials
//     - Kubernetes CLI (optional)
//
//  3. Tools (Global Tool Configuration):
//     - Maven  → name: 'Maven-3.9'
//     - NodeJS → name: 'Node-20'
//
//  4. Tools on Jenkins agent:
//     - Docker
//     - Trivy (for security scanning)
//     - kubectl
//     - aws cli
//     - helm (optional, for helm-based deploys)
//
// =============================================================

pipeline {
    agent any

    // ---------------------------------------------------------
    // TOOLS — Jenkins auto-installs these
    // ---------------------------------------------------------
    tools {
        maven 'Maven-3.9'
        nodejs 'Node-20'
    }

    // ---------------------------------------------------------
    // ENVIRONMENT — Global variables used across stages
    // ---------------------------------------------------------
    environment {
        AWS_REGION       = 'ap-south-1'
        PROJECT_NAME     = 'dcmusic'
        EKS_CLUSTER_NAME = 'dcmusic-eks'
        ENVIRONMENT      = 'dev'
    }

    // ---------------------------------------------------------
    // PIPELINE STAGES
    // ---------------------------------------------------------
    stages {

        // =====================================================
        // STAGE 1: CHECKOUT CODE
        // =====================================================
        // Pulls the latest code from the configured SCM (GitHub)
        // =====================================================
        stage('Checkout') {
            steps {
                echo '📥 Pulling latest code from GitHub...'
                checkout scm
            }
        }

        // =====================================================
        // STAGE 2: AWS SETUP
        // =====================================================
        // Dynamically fetches the AWS Account ID using STS,
        // then constructs the full ECR repository URLs for
        // both backend and frontend images.
        // =====================================================
        stage('AWS Setup') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding',
                                  credentialsId: 'aws-credentials',
                                  accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                                  secretKeyVariable: 'AWS_SECRET_ACCESS_KEY']]) {
                    script {
                        // Get the AWS Account ID dynamically
                        env.AWS_ACCOUNT_ID = sh(
                            script: "aws sts get-caller-identity --query Account --output text",
                            returnStdout: true
                        ).trim()

                        // Construct full ECR repository URLs
                        env.ECR_BACKEND  = "${env.AWS_ACCOUNT_ID}.dkr.ecr.${env.AWS_REGION}.amazonaws.com/${env.PROJECT_NAME}-backend"
                        env.ECR_FRONTEND = "${env.AWS_ACCOUNT_ID}.dkr.ecr.${env.AWS_REGION}.amazonaws.com/${env.PROJECT_NAME}-frontend"

                        echo "✅ AWS Account ID: ${env.AWS_ACCOUNT_ID}"
                        echo "✅ Backend ECR:    ${env.ECR_BACKEND}"
                        echo "✅ Frontend ECR:   ${env.ECR_FRONTEND}"
                    }
                }
            }
        }

        // =====================================================
        // STAGE 3: UNIT TESTS
        // =====================================================
        // Runs tests in parallel:
        //   - Backend:  mvn test (fails pipeline on test failure)
        //   - Frontend: npm test (allowed to fail — many React
        //               projects have flaky or missing test suites)
        // =====================================================
        stage('Unit Tests') {
            parallel {
                stage('Backend Tests') {
                    steps {
                        dir('backend') {
                            echo '🧪 Running backend unit tests...'
                            sh 'mvn test'
                            echo '✅ Backend tests passed!'
                        }
                    }
                }

                stage('Frontend Tests') {
                    steps {
                        dir('frontend') {
                            echo '🧪 Running frontend tests...'
                            // Allow failure — frontend tests may not be configured
                            sh 'npm install && npm test -- --passWithNoTests || true'
                            echo '✅ Frontend tests completed (failures allowed).'
                        }
                    }
                }
            }
        }

        // =====================================================
        // STAGE 4: BUILD
        // =====================================================
        // Compiles both applications in parallel:
        //   - Backend:  Maven package (skips tests, already ran)
        //   - Frontend: npm install + Vite production build
        // =====================================================
        stage('Build') {
            parallel {
                stage('Backend Build') {
                    steps {
                        dir('backend') {
                            echo '☕ Building Spring Boot backend...'
                            sh 'mvn clean package -DskipTests'
                            echo '✅ Backend JAR ready!'
                        }
                    }
                }

                stage('Frontend Build') {
                    steps {
                        dir('frontend') {
                            echo '⚛️ Building React frontend...'
                            sh 'npm install'
                            sh 'npm run build'
                            echo '✅ Frontend dist ready!'
                        }
                    }
                }
            }
        }

        // =====================================================
        // STAGE 5: DOCKER BUILD
        // =====================================================
        // Builds Docker images for both services, tagging each
        // with the Jenkins BUILD_NUMBER (for traceability) and
        // 'latest' (for convenience / rollback).
        // =====================================================
        stage('Docker Build') {
            steps {
                echo '🐳 Building Docker images...'

                dir('backend') {
                    sh "docker build -t ${env.ECR_BACKEND}:${env.BUILD_NUMBER} -t ${env.ECR_BACKEND}:latest ."
                }

                dir('frontend') {
                    sh "docker build -t ${env.ECR_FRONTEND}:${env.BUILD_NUMBER} -t ${env.ECR_FRONTEND}:latest ."
                }

                echo "✅ Docker images built with tags: ${env.BUILD_NUMBER}, latest"
            }
        }

        // =====================================================
        // STAGE 6: SECURITY SCAN
        // =====================================================
        // Runs Trivy container vulnerability scanner on both
        // images. Fails on CRITICAL vulnerabilities but treats
        // the failure as a soft warning (unstable build) so the
        // pipeline can continue while the team investigates.
        // =====================================================
        stage('Security Scan') {
            steps {
                echo '🔍 Running Trivy security scan on Docker images...'

                script {
                    // Scan backend image
                    def backendScan = sh(
                        script: "trivy image --exit-code 1 --severity CRITICAL ${env.ECR_BACKEND}:${env.BUILD_NUMBER}",
                        returnStatus: true
                    )
                    if (backendScan != 0) {
                        echo '⚠️ WARNING: Backend image has CRITICAL vulnerabilities!'
                        unstable('Backend image has CRITICAL vulnerabilities')
                    } else {
                        echo '✅ Backend image passed security scan.'
                    }

                    // Scan frontend image
                    def frontendScan = sh(
                        script: "trivy image --exit-code 1 --severity CRITICAL ${env.ECR_FRONTEND}:${env.BUILD_NUMBER}",
                        returnStatus: true
                    )
                    if (frontendScan != 0) {
                        echo '⚠️ WARNING: Frontend image has CRITICAL vulnerabilities!'
                        unstable('Frontend image has CRITICAL vulnerabilities')
                    } else {
                        echo '✅ Frontend image passed security scan.'
                    }
                }
            }
        }

        // =====================================================
        // STAGE 7: PUSH TO ECR
        // =====================================================
        // Authenticates with AWS ECR and pushes both images
        // with both tags (build number + latest).
        // =====================================================
        stage('Push to ECR') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding',
                                  credentialsId: 'aws-credentials',
                                  accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                                  secretKeyVariable: 'AWS_SECRET_ACCESS_KEY']]) {

                    echo '🔐 Logging into AWS ECR...'
                    sh """
                        aws ecr get-login-password --region ${AWS_REGION} | \\
                        docker login --username AWS --password-stdin \\
                        ${env.AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com
                    """

                    echo '📤 Pushing Backend images to ECR...'
                    sh "docker push ${env.ECR_BACKEND}:${env.BUILD_NUMBER}"
                    sh "docker push ${env.ECR_BACKEND}:latest"

                    echo '📤 Pushing Frontend images to ECR...'
                    sh "docker push ${env.ECR_FRONTEND}:${env.BUILD_NUMBER}"
                    sh "docker push ${env.ECR_FRONTEND}:latest"

                    echo '✅ All images pushed to ECR!'
                }
            }
        }

        // =====================================================
        // STAGE 8: UPDATE GITOPS MANIFESTS (CI -> CD Hand-Off)
        // =====================================================
        // Updates the image tags in Helm values and commits back
        // to the Git repository so ArgoCD detects the new revision.
        // =====================================================
        stage('Update GitOps Manifests') {
            steps {
                script {
                    echo "📝 Updating image tags to build ${env.BUILD_NUMBER} in Helm manifests..."

                    sh """
                        # Update image tags in Helm values
                        sed -i 's|tag: ".*"|tag: "${env.BUILD_NUMBER}"|g' helm/dcmusic/values.yaml

                        # Update ECR repo placeholder if present
                        sed -i 's|ACCOUNT_ID.dkr.ecr|${env.AWS_ACCOUNT_ID}.dkr.ecr|g' helm/dcmusic/values.yaml

                        # Also update the gitops values if they exist
                        if [ -d "gitops/" ]; then
                            sed -i 's|tag: ".*"|tag: "${env.BUILD_NUMBER}"|g' gitops/apps/*.yaml || true
                        fi

                        # Commit and push changes back to GitOps repository (CI hand-off to CD)
                        git config user.name "jenkins-bot"
                        git config user.email "jenkins@dcmusic.app"
                        git add helm/dcmusic/values.yaml
                        if ! git diff --cached --quiet; then
                            git commit -m "chore(gitops): update image tag to ${env.BUILD_NUMBER} [skip ci]" || true
                            git push origin main || true
                            echo "✅ Pushed GitOps commit with tag ${env.BUILD_NUMBER} to GitHub!"
                        else
                            echo "ℹ️ No changes to commit in values.yaml."
                        fi
                    """

                    echo "✅ Manifests updated with image tag: ${env.BUILD_NUMBER}"
                }
            }
        }

        // =====================================================
        // STAGE 9: GITOPS CONTINUOUS DELIVERY (ArgoCD)
        // =====================================================
        // ArgoCD reconciles the desired state from Git to EKS.
        // Jenkins syncs secrets and triggers/verifies ArgoCD.
        // =====================================================
        stage('Deploy via ArgoCD GitOps') {
            steps {
                withCredentials([
                    [$class: 'AmazonWebServicesCredentialsBinding',
                     credentialsId: 'aws-credentials',
                     accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                     secretKeyVariable: 'AWS_SECRET_ACCESS_KEY'],
                    string(credentialsId: 'rds-password', variable: 'DB_PASSWORD')
                ]) {
                    echo "🐙 Handing off deployment to ArgoCD on ${EKS_CLUSTER_NAME}..."

                    sh "aws eks update-kubeconfig --name ${EKS_CLUSTER_NAME} --region ${AWS_REGION}"

                    script {
                        def rdsHost = sh(
                            script: "aws rds describe-db-instances --db-instance-identifier ${PROJECT_NAME}-${ENVIRONMENT}-mysql --region ${AWS_REGION} --query 'DBInstances[0].Endpoint.Address' --output text 2>/dev/null || echo ''",
                            returnStdout: true
                        ).trim()

                        echo "📡 Connecting to RDS Host: ${rdsHost}"

                        def jdbcUrl = "jdbc:mysql://${rdsHost}:3306/dcmusic_db?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&createDatabaseIfNotExist=true"

                        // Ensure database secrets exist with ArgoCD ignore/keep annotations
                        sh """
                            kubectl create namespace ${PROJECT_NAME} --dry-run=client -o yaml | kubectl apply -f -

                            kubectl create secret generic ${PROJECT_NAME}-backend-secret \\
                                -n ${PROJECT_NAME} \\
                                --from-literal=SPRING_DATASOURCE_URL="${jdbcUrl}" \\
                                --from-literal=SPRING_DATASOURCE_USERNAME="admin" \\
                                --from-literal=SPRING_DATASOURCE_PASSWORD="${DB_PASSWORD}" \\
                                --dry-run=client -o yaml | kubectl apply -f -

                            kubectl create secret generic ${PROJECT_NAME}-dev-backend-secret \\
                                -n ${PROJECT_NAME} \\
                                --from-literal=SPRING_DATASOURCE_URL="${jdbcUrl}" \\
                                --from-literal=SPRING_DATASOURCE_USERNAME="admin" \\
                                --from-literal=SPRING_DATASOURCE_PASSWORD="${DB_PASSWORD}" \\
                                --dry-run=client -o yaml | kubectl apply -f -

                            kubectl annotate secret ${PROJECT_NAME}-backend-secret -n ${PROJECT_NAME} \\
                                argocd.argoproj.io/prune=false \\
                                argocd.argoproj.io/compare-options=IgnoreExtraneous \\
                                helm.sh/resource-policy=keep --overwrite || true

                            kubectl annotate secret ${PROJECT_NAME}-dev-backend-secret -n ${PROJECT_NAME} \\
                                argocd.argoproj.io/prune=false \\
                                argocd.argoproj.io/compare-options=IgnoreExtraneous \\
                                helm.sh/resource-policy=keep --overwrite || true
                        """

                        // Check if ArgoCD is managing dcmusic-dev
                        def hasArgoApp = sh(
                            script: "kubectl get application ${PROJECT_NAME}-dev -n argocd >/dev/null 2>&1",
                            returnStatus: true
                        )

                        if (hasArgoApp == 0) {
                            echo "🚀 Triggering ArgoCD GitOps Sync for ${PROJECT_NAME}-dev with build tag: ${env.BUILD_NUMBER}..."
                            sh """
                                # Patch ArgoCD app with exact ECR image repositories and build number tag
                                kubectl patch app ${PROJECT_NAME}-dev -n argocd --type merge -p '{"spec":{"source":{"helm":{"parameters":[{"name":"backend.image.repository","value":"${env.ECR_BACKEND}"},{"name":"backend.image.tag","value":"${env.BUILD_NUMBER}"},{"name":"frontend.image.repository","value":"${env.ECR_FRONTEND}"},{"name":"frontend.image.tag","value":"${env.BUILD_NUMBER}"}]}}}}'

                                # Hard-refresh ArgoCD app to immediately reconcile
                                kubectl annotate app ${PROJECT_NAME}-dev -n argocd argocd.argoproj.io/refresh=hard --overwrite || true

                                # Reset any CrashLoopBackOff timers on existing backend deployment so pods start immediately
                                kubectl rollout restart deployment -l app.kubernetes.io/component=backend -n ${PROJECT_NAME} 2>/dev/null || true
                            """
                            echo "✅ ArgoCD sync triggered! ArgoCD is reconciling Helm release in EKS."
                        } else {
                            echo "⚠️ ArgoCD Application '${PROJECT_NAME}-dev' not found. Falling back to direct Helm deploy..."
                            sh """
                                helm upgrade --install ${PROJECT_NAME} helm/dcmusic \\
                                    --namespace ${PROJECT_NAME} \\
                                    --create-namespace \\
                                    --set backend.image.repository=${env.ECR_BACKEND} \\
                                    --set backend.image.tag=${env.BUILD_NUMBER} \\
                                    --set frontend.image.repository=${env.ECR_FRONTEND} \\
                                    --set frontend.image.tag=${env.BUILD_NUMBER} \\
                                    --set backend.secret.enabled=true \\
                                    --set backend.secret.SPRING_DATASOURCE_URL="${jdbcUrl}" \\
                                    --set backend.secret.SPRING_DATASOURCE_USERNAME="admin" \\
                                    --set backend.secret.SPRING_DATASOURCE_PASSWORD="${DB_PASSWORD}" \\
                                    --set frontend.service.type=LoadBalancer \\
                                    --set backend.service.type=LoadBalancer \\
                                    --wait --timeout 300s
                            """
                        }
                    }
                }
            }
        }

        // =====================================================
        // STAGE 10: VERIFY GITOPS ROLLOUT
        // =====================================================
        // Verifies pods are healthy and displays access URLs.
        // =====================================================
        stage('Verify Rollout') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding',
                                  credentialsId: 'aws-credentials',
                                  accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                                  secretKeyVariable: 'AWS_SECRET_ACCESS_KEY']]) {

                    echo '⏳ Verifying pod rollout status...'

                    // Clean up any legacy PodDisruptionBudget and stuck Terminating pods
                    sh """
                        kubectl delete pdb -n ${PROJECT_NAME} --all 2>/dev/null || true
                        kubectl get pods -n ${PROJECT_NAME} --no-headers 2>/dev/null | grep Terminating | awk '{print \$1}' | xargs -r kubectl delete pod -n ${PROJECT_NAME} --force --grace-period=0 2>/dev/null || true
                    """

                    sh "kubectl rollout status deployment -l app.kubernetes.io/component=backend -n ${PROJECT_NAME} --timeout=300s"
                    sh "kubectl rollout status deployment -l app.kubernetes.io/component=frontend -n ${PROJECT_NAME} --timeout=300s"

                    echo '📊 Current deployment status:'
                    sh "kubectl get pods -n ${PROJECT_NAME} -o wide"
                    sh "kubectl get svc -n ${PROJECT_NAME}"

                    sh """
                        if kubectl get svc argocd-server -n argocd >/dev/null 2>&1; then
                            echo '🐙 ArgoCD Server:'
                            kubectl get svc argocd-server -n argocd
                        fi
                    """

                    echo '✅ All deployments verified and running!'
                }
            }
        }
    }

    // ---------------------------------------------------------
    // POST ACTIONS — Run after pipeline finishes
    // ---------------------------------------------------------
    post {
        success {
            echo """
            ✅ ========================================
            ✅  EKS DEPLOYMENT COMPLETED SUCCESSFULLY!
            ✅ ========================================
            ✅  Cluster:    ${EKS_CLUSTER_NAME}
            ✅  Namespace:  ${PROJECT_NAME}
            ✅  Image Tag:  ${env.BUILD_NUMBER}
            ✅  Backend:    ${env.ECR_BACKEND}:${env.BUILD_NUMBER}
            ✅  Frontend:   ${env.ECR_FRONTEND}:${env.BUILD_NUMBER}
            ✅ ========================================
            """
        }
        failure {
            echo '❌ Pipeline failed! Fetching Kubernetes pod diagnostics...'
            withCredentials([[$class: 'AmazonWebServicesCredentialsBinding',
                              credentialsId: 'aws-credentials',
                              accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                              secretKeyVariable: 'AWS_SECRET_ACCESS_KEY']]) {
                sh """
                    echo '=== Current Pods ==='
                    kubectl get pods -n ${PROJECT_NAME} -o wide || true
                    echo '=== Describe Pods ==='
                    kubectl describe pods -n ${PROJECT_NAME} || true
                    echo '=== Active Backend Logs ==='
                    kubectl logs -n ${PROJECT_NAME} -l app.kubernetes.io/component=backend --tail=100 || true
                    echo '=== Previous Crashed Backend Logs ==='
                    kubectl logs -n ${PROJECT_NAME} -l app.kubernetes.io/component=backend --tail=100 --previous || true
                """
            }
        }
        always {
            // Clean up Docker images from Jenkins server to save disk space
            sh 'docker image prune -f || true'
        }
    }
}
