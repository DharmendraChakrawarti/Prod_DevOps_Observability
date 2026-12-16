#!/usr/bin/env bash
# ==============================================================
#  Monitoring & Logging Stack Installation Script
# ==============================================================
#  Installs on the EKS cluster (monitoring namespace):
#    - kube-prometheus-stack (Prometheus + Grafana + Alertmanager)
#    - Grafana Loki (SingleBinary log store + LogQL Ruler)
#    - Promtail DaemonSet (node/pod log collector)
#    - Custom Prometheus & Loki alerting rules + Grafana dashboards
#
#  Prerequisites:
#    - kubectl configured for the EKS cluster
#    - helm v3 installed
#
#  Optional Environment Variables:
#    - SLACK_WEBHOOK_URL: Slack incoming webhook URL for Alertmanager
#                         (stored in K8s secret alertmanager-slack-secret)
# ==============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "🚀 Installing monitoring & logging stack on EKS cluster..."

# Step 1: Add Helm repositories
echo "📦 Adding prometheus-community and grafana Helm repos..."
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

# Step 2: Create monitoring namespace
echo "📦 Creating monitoring namespace..."
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -

# Step 3: Provision Alertmanager Slack webhook secret (never hardcoded in Git)
echo "🔐 Configuring Alertmanager Slack webhook secret..."
if [ -n "${SLACK_WEBHOOK_URL:-}" ]; then
    kubectl create secret generic alertmanager-slack-secret \
        --from-literal=slack-api-url="${SLACK_WEBHOOK_URL}" \
        -n monitoring \
        --dry-run=client -o yaml | kubectl apply -f -
    echo "✅ Updated alertmanager-slack-secret from SLACK_WEBHOOK_URL."
elif kubectl get secret alertmanager-slack-secret -n monitoring >/dev/null 2>&1; then
    echo "✅ Using existing alertmanager-slack-secret in monitoring namespace."
else
    echo "⚠️  SLACK_WEBHOOK_URL is not set. Creating placeholder secret so Alertmanager starts cleanly."
    echo "   Update later with:"
    echo "   kubectl create secret generic alertmanager-slack-secret --from-literal=slack-api-url='https://hooks.slack.com/services/...' -n monitoring --dry-run=client -o yaml | kubectl apply -f -"
    kubectl create secret generic alertmanager-slack-secret \
        --from-literal=slack-api-url="https://hooks.slack.com/services/T00000000/B00000000/PLACEHOLDER" \
        -n monitoring \
        --dry-run=client -o yaml | kubectl apply -f -
fi

# Step 4: Install kube-prometheus-stack (Prometheus + Grafana + Alertmanager)
echo "📥 Installing kube-prometheus-stack..."
helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
    -n monitoring \
    -f "${SCRIPT_DIR}/prometheus/values.yaml" \
    --wait --timeout 600s

# Step 5: Apply custom Prometheus alerting rules
echo "📋 Applying Prometheus alerting rules..."
kubectl apply -f "${SCRIPT_DIR}/prometheus/alerting-rules.yaml" -n monitoring

# Step 6: Apply Loki LogQL alerting rules ConfigMap (before Loki starts/reloads)
echo "📋 Applying Loki LogQL alerting rules..."
kubectl apply -f "${SCRIPT_DIR}/loki/alerting-rules.yaml" -n monitoring

# Step 7: Install Grafana Loki (SingleBinary + Ruler -> Alertmanager)
echo "📥 Installing Grafana Loki..."
helm upgrade --install loki grafana/loki \
    -n monitoring \
    -f "${SCRIPT_DIR}/loki/values.yaml" \
    --wait --timeout 600s

# Step 8: Install Promtail DaemonSet (ships pod logs to Loki)
echo "📥 Installing Promtail DaemonSet..."
helm upgrade --install promtail grafana/promtail \
    -n monitoring \
    -f "${SCRIPT_DIR}/loki/promtail-values.yaml" \
    --wait --timeout 300s

# Step 9: Import Grafana dashboards (via ConfigMaps)
echo "📊 Importing Grafana dashboards..."
kubectl create configmap dcmusic-dashboard \
    --from-file=dcmusic-app.json="${SCRIPT_DIR}/grafana/app-dashboard.json" \
    -n monitoring \
    --dry-run=client -o yaml | kubectl apply -f -
kubectl label configmap dcmusic-dashboard -n monitoring grafana_dashboard="1" --overwrite

kubectl create configmap dcmusic-logs-dashboard \
    --from-file=dcmusic-logs.json="${SCRIPT_DIR}/grafana/logs-dashboard.json" \
    -n monitoring \
    --dry-run=client -o yaml | kubectl apply -f -
kubectl label configmap dcmusic-logs-dashboard -n monitoring grafana_dashboard="1" --overwrite

# Step 10: Resolve Grafana LoadBalancer URL and wire Slack alert links to Grafana
echo "🔗 Resolving Grafana LoadBalancer URL for Slack alert links..."
GRAFANA_URL=""
for _ in $(seq 1 12); do
    GRAFANA_URL=$(kubectl get svc prometheus-grafana -n monitoring -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
    if [ -z "${GRAFANA_URL}" ]; then
        GRAFANA_URL=$(kubectl get svc prometheus-grafana -n monitoring -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
    fi
    if [ -n "${GRAFANA_URL}" ]; then
        break
    fi
    sleep 5
done

if [ -n "${GRAFANA_URL}" ]; then
    echo "🔗 Updating Alertmanager externalUrl to http://${GRAFANA_URL}..."
    helm upgrade prometheus prometheus-community/kube-prometheus-stack \
        -n monitoring \
        -f "${SCRIPT_DIR}/prometheus/values.yaml" \
        --set-string "alertmanager.alertmanagerSpec.externalUrl=http://${GRAFANA_URL}" \
        --wait --timeout 300s
else
    GRAFANA_URL="pending"
fi

# Step 11: Ensure Grafana reloads datasources & dashboards immediately
echo "🔄 Reloading Grafana deployment to sync datasources and dashboards..."
kubectl rollout restart deployment prometheus-grafana -n monitoring 2>/dev/null || true

# Step 12: Show access info

echo ""
echo "✅ ============================================"
echo "✅  Monitoring & Logging Stack Installed!"
echo "✅ ============================================"
echo ""
echo "📊 Grafana (Metrics + Loki Logs + Alertmanager):"
echo "   URL:      http://${GRAFANA_URL}"
echo "   Username: admin"
echo "   Password: admin"
echo "   (If URL is 'pending', run: kubectl get svc prometheus-grafana -n monitoring)"
echo ""
echo "📈 Prometheus:"
echo "   kubectl port-forward svc/prometheus-kube-prometheus-prometheus 9090:9090 -n monitoring"
echo ""
echo "🔔 Alertmanager:"
echo "   kubectl port-forward svc/prometheus-kube-prometheus-alertmanager 9093:9093 -n monitoring"
echo ""
echo "📜 Loki (Log API):"
echo "   kubectl port-forward svc/loki 3100:3100 -n monitoring"
echo ""
echo "✅ ============================================"
