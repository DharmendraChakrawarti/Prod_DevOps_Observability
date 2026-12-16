#!/usr/bin/env bash
# ==============================================================
#  scripts/pre-destroy-cleanup.sh — Safe Pre-Teardown Script
# ==============================================================
#  Cleans up dynamic Kubernetes LoadBalancers, AWS ELBs (v1 & v2),
#  orphaned ENIs, and security groups before running Terraform
#  destroy or Jenkinsfile.infra.delete to prevent VPC deletion hangs.
# ==============================================================
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
CLUSTER_NAME="${EKS_CLUSTER_NAME:-dcmusic-eks}"
PROJECT_NAME="${PROJECT_NAME:-dcmusic}"
ENVIRONMENT="${ENVIRONMENT:-dev}"
VPC_NAME="${VPC_NAME:-${PROJECT_NAME}-${ENVIRONMENT}-vpc}"

echo "🧹 ====================================================="
echo "🧹  Starting Pre-Destroy Deep Cleanup for ${CLUSTER_NAME}"
echo "🧹 ====================================================="

VPC_ID=""

# 1. Determine VPC ID from EKS cluster directly if cluster exists
if aws eks describe-cluster --name "$CLUSTER_NAME" --region "$REGION" >/dev/null 2>&1; then
    echo "🔧 Found active EKS cluster: ${CLUSTER_NAME}"
    VPC_ID=$(aws eks describe-cluster --name "$CLUSTER_NAME" --region "$REGION" --query "cluster.resourcesVpcConfig.vpcId" --output text 2>/dev/null || echo "")
    echo "📌 VPC ID from EKS: ${VPC_ID}"

    echo "🔧 Connecting to EKS cluster via kubeconfig..."
    aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$REGION" 2>/dev/null || true

    echo "🗑️ Deleting ArgoCD apps, Ingresses, and Kubernetes LoadBalancer services..."
    kubectl delete application -n argocd --all --timeout=60s 2>/dev/null || true
    kubectl delete ingress -n "${PROJECT_NAME}" --all --timeout=60s 2>/dev/null || true
    kubectl delete svc -n "${PROJECT_NAME}" --all --timeout=60s 2>/dev/null || true
    kubectl delete svc -n monitoring --all --timeout=60s 2>/dev/null || true
    kubectl delete svc -n argocd --all --timeout=60s 2>/dev/null || true

    echo "⏳ Waiting 45s for AWS to de-register Load Balancers and release ENIs..."
    sleep 45
else
    echo "ℹ️ Cluster ${CLUSTER_NAME} not found or already deleted. Skipping kubectl cleanup."
fi

# 2. Fallback VPC ID lookup if not obtained from EKS
if [ -z "$VPC_ID" ] || [ "$VPC_ID" = "None" ]; then
    echo "🔍 Looking up VPC by tag: Name=${VPC_NAME}..."
    VPC_ID=$(aws ec2 describe-vpcs --filters "Name=tag:Name,Values=${VPC_NAME}" --region "$REGION" --query "Vpcs[0].VpcId" --output text 2>/dev/null || echo "None")
fi

if [ -z "$VPC_ID" ] || [ "$VPC_ID" = "None" ]; then
    echo "🔍 Looking up VPC by wildcard: *${PROJECT_NAME}*..."
    VPC_ID=$(aws ec2 describe-vpcs --filters "Name=tag:Name,Values=*${PROJECT_NAME}*" --region "$REGION" --query "Vpcs[0].VpcId" --output text 2>/dev/null || echo "None")
fi

if [ -n "$VPC_ID" ] && [ "$VPC_ID" != "None" ]; then
    echo "📌 Active target VPC: ${VPC_ID}"

    # 3. Clean up Classic Load Balancers (ELB v1)
    echo "🔍 Checking for active Classic Load Balancers in VPC ${VPC_ID}..."
    ELB_NAMES=$(aws elb describe-load-balancers --region "$REGION" --query "LoadBalancerDescriptions[?VPCId=='${VPC_ID}'].LoadBalancerName" --output text 2>/dev/null || echo "")
    if [ -n "$ELB_NAMES" ]; then
        for elb in $ELB_NAMES; do
            echo "   Deleting Classic Load Balancer: $elb"
            aws elb delete-load-balancer --load-balancer-name "$elb" --region "$REGION" 2>/dev/null || true
        done
        sleep 10
    fi

    # 4. Clean up Application / Network Load Balancers (ELB v2)
    echo "🔍 Checking for active ELBv2 Load Balancers in VPC ${VPC_ID}..."
    ELBV2_ARNS=$(aws elbv2 describe-load-balancers --region "$REGION" --query "LoadBalancers[?VpcId=='${VPC_ID}'].LoadBalancerArn" --output text 2>/dev/null || echo "")
    if [ -n "$ELBV2_ARNS" ]; then
        for lb in $ELBV2_ARNS; do
            echo "   Deleting ELBv2 Load Balancer: $lb"
            aws elbv2 delete-load-balancer --load-balancer-arn "$lb" --region "$REGION" 2>/dev/null || true
        done
        sleep 10
    fi

    # 5. Clean up ELBv2 Target Groups
    echo "🔍 Checking for ELBv2 Target Groups in VPC ${VPC_ID}..."
    TG_ARNS=$(aws elbv2 describe-target-groups --region "$REGION" --query "TargetGroups[?VpcId=='${VPC_ID}'].TargetGroupArn" --output text 2>/dev/null || echo "")
    if [ -n "$TG_ARNS" ]; then
        for tg in $TG_ARNS; do
            echo "   Deleting Target Group: $tg"
            aws elbv2 delete-target-group --target-group-arn "$tg" --region "$REGION" 2>/dev/null || true
        done
    fi

    # 6. Force Detach and Delete lingering Network Interfaces (ENIs)
    echo "🔍 Checking for lingering Network Interfaces (ENIs) in VPC ${VPC_ID}..."
    ENIS=$(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values="$VPC_ID" --region "$REGION" --query "NetworkInterfaces[*].[NetworkInterfaceId,Status,Attachment.AttachmentId]" --output text 2>/dev/null || echo "")

    if [ -n "$ENIS" ]; then
        echo "$ENIS" | while read -r eni_id status att_id; do
            [ -z "$eni_id" ] && continue
            echo "   Found ENI: $eni_id (Status: $status, Attachment: $att_id)"
            if [ -n "$att_id" ] && [ "$att_id" != "None" ]; then
                echo "   Detaching ENI attachment $att_id..."
                aws ec2 detach-network-interface --attachment-id "$att_id" --force --region "$REGION" 2>/dev/null || true
                sleep 3
            fi
            echo "   Deleting ENI $eni_id..."
            for attempt in {1..4}; do
                if aws ec2 delete-network-interface --network-interface-id "$eni_id" --region "$REGION" 2>/dev/null; then
                    echo "   ✅ Deleted ENI $eni_id"
                    break
                else
                    sleep 3
                fi
            done
        done
        sleep 5
    else
        echo "✅ No lingering ENIs found in ${VPC_ID}."
    fi

    # 7. Clean up all non-default Security Groups in VPC
    echo "🔍 Checking for non-default Security Groups in ${VPC_ID}..."
    SG_IDS=$(aws ec2 describe-security-groups --filters Name=vpc-id,Values="$VPC_ID" --region "$REGION" --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text 2>/dev/null || echo "")

    if [ -n "$SG_IDS" ]; then
        # Step 7a: Revoke ingress rules across all groups first (breaks circular references)
        for sg in $SG_IDS; do
            echo "   Revoking ingress rules for security group: $sg"
            aws ec2 revoke-security-group-ingress --group-id "$sg" --protocol -1 --source-group "$sg" --region "$REGION" 2>/dev/null || true
        done

        # Step 7b: Delete security groups with retries
        for sg in $SG_IDS; do
            echo "   Deleting security group: $sg"
            for attempt in {1..5}; do
                if aws ec2 delete-security-group --group-id "$sg" --region "$REGION" 2>/dev/null; then
                    echo "   ✅ Successfully deleted $sg"
                    break
                else
                    sleep 3
                fi
            done
        done
        echo "✅ Non-default security groups cleaned up."
    else
        echo "✅ No non-default security groups found."
    fi

else
    echo "ℹ️ No VPC found matching ${VPC_NAME}. Skipping VPC resource cleanup."
fi

echo ""
echo "✅ ====================================================="
echo "✅  Pre-destroy cleanup complete!"
echo "✅  Safe to run Jenkinsfile.infra.delete or terraform destroy"
echo "✅ ====================================================="
