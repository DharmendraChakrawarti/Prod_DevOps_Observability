# =============================================================
#  VPC MODULE — Network Foundation for EKS
# =============================================================
#  Creates:
#    - VPC
#    - 2 Public Subnets  (for ALB / Load Balancers)
#    - 2 Private Subnets (for EKS nodes + RDS)
#    - Internet Gateway   (public subnets → internet)
#    - NAT Gateway (single, cost-optimized) for private subnet outbound
#    - Route Tables (public + private)
#    - EKS-required subnet tags for auto-discovery
# =============================================================

# --- VPC ---
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true # Required for EKS and RDS DNS resolution
  enable_dns_hostnames = true # Required for EKS and public DNS names

  tags = {
    Name = "${var.project_name}-${var.environment}-vpc"
  }
}

# --- Internet Gateway (allows public subnets to reach the internet) ---
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-${var.environment}-igw"
  }
}

# --- Elastic IP for NAT Gateway ---
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-${var.environment}-nat-eip"
  }

  depends_on = [aws_internet_gateway.main]
}

# --- NAT Gateway (single, in first public subnet to save cost) ---
# NOTE: NAT Gateway costs ~$0.045/hr (~$32/mo). Use only when private
#       subnets need outbound internet (EKS nodes pulling images, etc.)
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id # Single NAT in first public subnet

  tags = {
    Name = "${var.project_name}-${var.environment}-nat"
  }

  depends_on = [aws_internet_gateway.main]
}

# --- Public Subnets (ALB / Load Balancers go here) ---
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name                                        = "${var.project_name}-${var.environment}-public-${count.index + 1}"
    "kubernetes.io/role/elb"                     = "1"
    "kubernetes.io/cluster/${var.cluster_name}"  = "shared"
  }

  timeouts {
    delete = "4m"
  }
}

# --- Private Subnets (EKS nodes + RDS go here) ---
resource "aws_subnet" "private" {
  count = length(var.private_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = {
    Name                                            = "${var.project_name}-${var.environment}-private-${count.index + 1}"
    "kubernetes.io/role/internal-elb"                = "1"
    "kubernetes.io/cluster/${var.cluster_name}"      = "shared"
  }

  timeouts {
    delete = "4m"
  }
}

# --- Public Route Table (routes traffic to Internet Gateway) ---
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-public-rt"
  }
}

# --- Associate public subnets with the public route table ---
resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# --- Private Route Table (routes outbound traffic to NAT Gateway) ---
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-private-rt"
  }
}

# --- Associate private subnets with the private route table ---
resource "aws_route_table_association" "private" {
  count = length(aws_subnet.private)

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
