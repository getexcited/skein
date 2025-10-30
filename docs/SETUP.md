# Setup and Deployment Guide

Complete guide for installing, configuring, and deploying the Goose Multi-Agent Factory in development, production, and cloud environments.

## Table of Contents

- [Prerequisites](#prerequisites)
- [System Requirements](#system-requirements)
- [Local Development Setup](#local-development-setup)
- [Production Deployment](#production-deployment)
- [Cloud Deployment](#cloud-deployment)
- [Environment Configuration](#environment-configuration)
- [Security Best Practices](#security-best-practices)
- [Backup and Recovery](#backup-and-recovery)
- [Troubleshooting Setup Issues](#troubleshooting-setup-issues)

## Prerequisites

### Required Software

**Docker & Docker Compose**

```bash
# macOS (using Homebrew)
brew install --cask docker

# Ubuntu/Debian
sudo apt-get update
sudo apt-get install docker.io docker-compose-plugin

# Verify installation
docker --version          # Should be 20.10 or higher
docker compose version    # Should be 2.0 or higher
```

**Git**

```bash
# macOS
brew install git

# Ubuntu/Debian
sudo apt-get install git

# Verify
git --version
```

### API Keys

**Anthropic API Key** (Required)

1. Visit https://console.anthropic.com
2. Sign up or log in
3. Navigate to API Keys section
4. Create a new API key
5. Copy the key (starts with `sk-ant-`)

**OpenAI API Key** (Optional)

Only needed if using GPT models instead of Claude:

1. Visit https://platform.openai.com
2. Navigate to API Keys
3. Create new secret key
4. Copy the key (starts with `sk-`)

### Accounts for Cloud Deployment

- **AWS**: AWS account with IAM permissions for ECS, ElastiCache, ECR
- **GCP**: Google Cloud project with Cloud Run and Memorystore enabled
- **Azure**: Azure subscription with Container Instances and Redis Cache access

## System Requirements

### Minimum Requirements

| Component | Requirement |
|-----------|------------|
| CPU | 2 cores |
| RAM | 4 GB |
| Disk | 10 GB free space |
| OS | macOS 11+, Ubuntu 20.04+, Windows 10+ (WSL2) |
| Network | Stable internet connection |

### Recommended Requirements

| Component | Requirement |
|-----------|------------|
| CPU | 4+ cores |
| RAM | 8+ GB |
| Disk | 50 GB SSD |
| OS | macOS 12+, Ubuntu 22.04+ |
| Network | 100+ Mbps |

### Scaling Requirements

For production deployments with multiple agents:

| Scale | Agents | CPU | RAM | Disk |
|-------|--------|-----|-----|------|
| Small | 1-5 | 4 cores | 8 GB | 50 GB |
| Medium | 5-15 | 8 cores | 16 GB | 100 GB |
| Large | 15-30 | 16 cores | 32 GB | 200 GB |

## Local Development Setup

### Quick Start (5 Minutes)

```bash
# 1. Clone repository
git clone https://github.com/your-org/goose-agent-factory.git
cd goose-agent-factory

# 2. Copy environment template
cp .env.example .env

# 3. Edit .env with your API keys
nano .env
# Add your ANTHROPIC_API_KEY
# Change default passwords

# 4. Start all services
docker compose up -d

# 5. Verify health
curl http://localhost:8080/health

# 6. Access Grafana
open http://localhost:3000  # Login: admin / (from .env)
```

### Detailed Setup Steps

#### 1. Clone and Navigate

```bash
git clone https://github.com/your-org/goose-agent-factory.git
cd goose-agent-factory
```

#### 2. Environment Configuration

```bash
# Copy template
cp .env.example .env

# Edit configuration
nano .env  # or vim, code, etc.
```

**Critical environment variables:**

```bash
# Required
ANTHROPIC_API_KEY=sk-ant-your-key-here

# Security (MUST CHANGE)
REDIS_PASSWORD=your_secure_redis_password_min_16_chars
GRAFANA_ADMIN_PASSWORD=your_secure_grafana_password

# Optional but recommended
COORDINATOR_LOG_LEVEL=INFO
ENVIRONMENT=development
```

See [Environment Configuration](#environment-configuration) for full reference.

#### 3. Start Services

```bash
# Development mode (with auto-reload)
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d

# Or standard mode
docker compose up -d

# View logs during startup
docker compose logs -f
```

#### 4. Verify Installation

```bash
# Check all containers are running
docker compose ps

# Should show:
# - redis (healthy)
# - coordinator (healthy)
# - code-reviewer (running)
# - test-generator (running)
# - documentation-writer (running)
# - prometheus (running)
# - grafana (running)

# Test coordinator health
curl http://localhost:8080/health
# Should return: {"status":"healthy","version":"1.0.0","redis":"connected"}

# Test Redis connection
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} PING
# Should return: PONG
```

#### 5. Submit Test Task

```bash
# Using curl
curl -X POST http://localhost:8080/api/v1/tasks \
  -H "Content-Type: application/json" \
  -d '{
    "type": "code_review",
    "input": {
      "file_path": "test.py",
      "content": "def hello():\n    print(\"world\")"
    }
  }'

# Save task_id from response
# Then check status:
curl http://localhost:8080/api/v1/tasks/{task_id}
```

#### 6. Access Monitoring

```bash
# Open Grafana dashboards
open http://localhost:3000

# Login with credentials from .env
# Default: admin / (GRAFANA_ADMIN_PASSWORD)

# Navigate to:
# - Agent Overview dashboard
# - Cost Tracking dashboard
# - Queue Health dashboard
```

### Development Workflow

#### Live Code Reloading

```bash
# Start with development override
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d

# Code changes in coordinator/ or agents/ will auto-reload
# No need to rebuild containers during development
```

#### View Logs

```bash
# All services
docker compose logs -f

# Specific service
docker compose logs -f coordinator
docker compose logs -f code-reviewer

# Last 100 lines
docker compose logs --tail=100 coordinator
```

#### Restart Services

```bash
# Restart all
docker compose restart

# Restart specific service
docker compose restart coordinator
docker compose restart code-reviewer

# Rebuild and restart (after dependency changes)
docker compose up -d --build
```

#### Scale Agents

```bash
# Scale code reviewer to 3 instances
docker compose up -d --scale code-reviewer=3

# Scale multiple agents
docker compose up -d \
  --scale code-reviewer=3 \
  --scale test-generator=2 \
  --scale documentation-writer=2

# Verify scaling
docker compose ps
```

#### Clean Reset

```bash
# Stop and remove containers
docker compose down

# Remove volumes (deletes all data)
docker compose down -v

# Remove images (forces rebuild)
docker compose down --rmi all

# Full clean + restart
docker compose down -v
docker compose up -d --build
```

## Production Deployment

### Production Checklist

Before deploying to production:

- [ ] Change all default passwords in .env
- [ ] Set ENVIRONMENT=production
- [ ] Configure resource limits
- [ ] Set up SSL/TLS certificates
- [ ] Enable API authentication
- [ ] Configure backup schedule
- [ ] Set up monitoring alerts
- [ ] Test disaster recovery procedure
- [ ] Document deployment process
- [ ] Set up log aggregation

### Production Configuration

Create production environment file:

```bash
cp .env.example .env.production
nano .env.production
```

**Critical production settings:**

```bash
# Environment
ENVIRONMENT=production
COORDINATOR_LOG_LEVEL=WARNING

# Security
REDIS_PASSWORD=<generate_strong_password_32_chars>
GRAFANA_ADMIN_PASSWORD=<generate_strong_password>
API_KEY_ENABLED=true
API_KEY=<generate_strong_api_key>

# Resource limits
COORDINATOR_MEMORY_LIMIT=2g
COORDINATOR_CPU_LIMIT=2.0
AGENT_MEMORY_LIMIT=4g
AGENT_CPU_LIMIT=2.0

# Monitoring
PROMETHEUS_RETENTION=30d
PROMETHEUS_ALERTMANAGER_ENABLED=true

# Backup
BACKUP_ENABLED=true
BACKUP_SCHEDULE=0 2 * * *
BACKUP_RETENTION_DAYS=30

# SSL (if using reverse proxy)
PROD_SSL_ENABLED=true
PROD_SSL_CERT_PATH=/certs/fullchain.pem
PROD_SSL_KEY_PATH=/certs/privkey.pem
```

### Production Deployment Steps

#### 1. Prepare Server

```bash
# Update system
sudo apt-get update && sudo apt-get upgrade -y

# Install Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh

# Install Docker Compose
sudo apt-get install docker-compose-plugin

# Create application directory
sudo mkdir -p /opt/goose-factory
sudo chown $USER:$USER /opt/goose-factory
cd /opt/goose-factory
```

#### 2. Deploy Application

```bash
# Clone repository
git clone https://github.com/your-org/goose-agent-factory.git .

# Copy production environment
cp .env.example .env
nano .env  # Configure for production

# Start with production compose
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d

# Verify deployment
docker compose ps
docker compose logs --tail=50
```

#### 3. Configure Reverse Proxy (Nginx)

```nginx
# /etc/nginx/sites-available/goose-factory
server {
    listen 80;
    server_name api.yourcompany.com;

    # Redirect to HTTPS
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name api.yourcompany.com;

    ssl_certificate /etc/letsencrypt/live/api.yourcompany.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/api.yourcompany.com/privkey.pem;

    # SSL configuration
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    # Rate limiting
    limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
    limit_req zone=api burst=20 nodelay;

    # Coordinator API
    location /api/ {
        proxy_pass http://localhost:8080/api/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # Timeouts
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 300s;
    }

    # Health check
    location /health {
        proxy_pass http://localhost:8080/health;
        access_log off;
    }
}

# Grafana
server {
    listen 443 ssl http2;
    server_name grafana.yourcompany.com;

    ssl_certificate /etc/letsencrypt/live/grafana.yourcompany.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/grafana.yourcompany.com/privkey.pem;

    location / {
        proxy_pass http://localhost:3000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

Enable and restart Nginx:

```bash
sudo ln -s /etc/nginx/sites-available/goose-factory /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

#### 4. Set Up SSL with Let's Encrypt

```bash
# Install certbot
sudo apt-get install certbot python3-certbot-nginx

# Obtain certificates
sudo certbot --nginx -d api.yourcompany.com
sudo certbot --nginx -d grafana.yourcompany.com

# Auto-renewal is configured automatically
# Verify renewal
sudo certbot renew --dry-run
```

#### 5. Configure Systemd Service (Optional)

For auto-start on boot:

```ini
# /etc/systemd/system/goose-factory.service
[Unit]
Description=Goose Multi-Agent Factory
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/goose-factory
ExecStart=/usr/bin/docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d
ExecStop=/usr/bin/docker compose -f docker-compose.yml -f docker-compose.prod.yml down
User=root

[Install]
WantedBy=multi-user.target
```

Enable service:

```bash
sudo systemctl daemon-reload
sudo systemctl enable goose-factory.service
sudo systemctl start goose-factory.service
sudo systemctl status goose-factory.service
```

### High Availability Setup

For mission-critical deployments:

#### Load Balanced Coordinators

```yaml
# docker-compose.ha.yml
services:
  coordinator:
    deploy:
      replicas: 3
      resources:
        limits:
          cpus: '2.0'
          memory: 2G
      restart_policy:
        condition: on-failure
        delay: 5s
        max_attempts: 3
```

#### Redis Sentinel (High Availability)

```yaml
# docker-compose.ha.yml
services:
  redis-master:
    image: redis:7-alpine
    command: redis-server --requirepass ${REDIS_PASSWORD}

  redis-sentinel-1:
    image: redis:7-alpine
    command: redis-sentinel /etc/redis/sentinel.conf

  redis-sentinel-2:
    image: redis:7-alpine
    command: redis-sentinel /etc/redis/sentinel.conf

  redis-sentinel-3:
    image: redis:7-alpine
    command: redis-sentinel /etc/redis/sentinel.conf
```

## Cloud Deployment

### AWS Deployment (ECS + ElastiCache)

#### Architecture

```
┌─────────────┐
│   Route 53  │ (DNS)
└──────┬──────┘
       │
┌──────▼──────┐
│     ALB     │ (Load Balancer)
└──────┬──────┘
       │
┌──────▼──────────────┐
│  ECS Cluster        │
│  ┌───────────────┐  │
│  │ Coordinator   │  │ (Fargate Task)
│  │ (3 replicas)  │  │
│  └───────────────┘  │
│  ┌───────────────┐  │
│  │ Agents        │  │ (Fargate Tasks)
│  │ (Auto-scaled) │  │
│  └───────────────┘  │
└─────────┬───────────┘
          │
┌─────────▼───────────┐
│  ElastiCache Redis  │
└─────────────────────┘
```

#### Prerequisites

```bash
# Install AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

# Configure credentials
aws configure
```

#### Step-by-Step Deployment

**1. Create ECR Repository**

```bash
# Create repository for coordinator
aws ecr create-repository --repository-name goose-factory/coordinator

# Create repositories for agents
aws ecr create-repository --repository-name goose-factory/code-reviewer
aws ecr create-repository --repository-name goose-factory/test-generator
aws ecr create-repository --repository-name goose-factory/doc-writer

# Get repository URI
aws ecr describe-repositories --query 'repositories[*].[repositoryName,repositoryUri]' --output table
```

**2. Build and Push Images**

```bash
# Login to ECR
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin <account-id>.dkr.ecr.us-east-1.amazonaws.com

# Build and tag images
docker compose build

# Tag for ECR
docker tag goose-factory-coordinator:latest \
  <account-id>.dkr.ecr.us-east-1.amazonaws.com/goose-factory/coordinator:latest

docker tag goose-factory-code-reviewer:latest \
  <account-id>.dkr.ecr.us-east-1.amazonaws.com/goose-factory/code-reviewer:latest

# Push images
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/goose-factory/coordinator:latest
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/goose-factory/code-reviewer:latest
```

**3. Create ElastiCache Redis Cluster**

```bash
# Create subnet group
aws elasticache create-cache-subnet-group \
  --cache-subnet-group-name goose-factory-redis \
  --cache-subnet-group-description "Redis for Goose Factory" \
  --subnet-ids subnet-xxx subnet-yyy

# Create Redis cluster
aws elasticache create-cache-cluster \
  --cache-cluster-id goose-factory-redis \
  --engine redis \
  --cache-node-type cache.t3.medium \
  --num-cache-nodes 1 \
  --engine-version 7.0 \
  --auth-token "YourSecureRedisPassword" \
  --transit-encryption-enabled \
  --at-rest-encryption-enabled \
  --cache-subnet-group-name goose-factory-redis

# Get endpoint
aws elasticache describe-cache-clusters \
  --cache-cluster-id goose-factory-redis \
  --show-cache-node-info \
  --query 'CacheClusters[0].CacheNodes[0].Endpoint'
```

**4. Create ECS Cluster**

```bash
# Create cluster
aws ecs create-cluster --cluster-name goose-factory

# Create task execution role
aws iam create-role \
  --role-name ecsTaskExecutionRole \
  --assume-role-policy-document file://ecs-trust-policy.json

aws iam attach-role-policy \
  --role-name ecsTaskExecutionRole \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
```

**5. Create Task Definitions**

```json
// coordinator-task-definition.json
{
  "family": "goose-factory-coordinator",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "1024",
  "memory": "2048",
  "executionRoleArn": "arn:aws:iam::<account-id>:role/ecsTaskExecutionRole",
  "containerDefinitions": [
    {
      "name": "coordinator",
      "image": "<account-id>.dkr.ecr.us-east-1.amazonaws.com/goose-factory/coordinator:latest",
      "portMappings": [
        {
          "containerPort": 8080,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {"name": "REDIS_HOST", "value": "<elasticache-endpoint>"},
        {"name": "REDIS_PORT", "value": "6379"},
        {"name": "ENVIRONMENT", "value": "production"}
      ],
      "secrets": [
        {
          "name": "ANTHROPIC_API_KEY",
          "valueFrom": "arn:aws:secretsmanager:us-east-1:<account-id>:secret:anthropic-api-key"
        },
        {
          "name": "REDIS_PASSWORD",
          "valueFrom": "arn:aws:secretsmanager:us-east-1:<account-id>:secret:redis-password"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/goose-factory",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "coordinator"
        }
      }
    }
  ]
}
```

Register task definition:

```bash
aws ecs register-task-definition --cli-input-json file://coordinator-task-definition.json
```

**6. Create Services**

```bash
# Create coordinator service
aws ecs create-service \
  --cluster goose-factory \
  --service-name coordinator \
  --task-definition goose-factory-coordinator \
  --desired-count 2 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxx,subnet-yyy],securityGroups=[sg-xxx],assignPublicIp=ENABLED}"

# Create agent services (similar process for each agent type)
aws ecs create-service \
  --cluster goose-factory \
  --service-name code-reviewer \
  --task-definition goose-factory-code-reviewer \
  --desired-count 2 \
  --launch-type FARGATE
```

**7. Configure Auto-Scaling**

```bash
# Register scalable target
aws application-autoscaling register-scalable-target \
  --service-namespace ecs \
  --resource-id service/goose-factory/code-reviewer \
  --scalable-dimension ecs:service:DesiredCount \
  --min-capacity 1 \
  --max-capacity 10

# Create scaling policy based on queue length
aws application-autoscaling put-scaling-policy \
  --service-namespace ecs \
  --resource-id service/goose-factory/code-reviewer \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name queue-based-scaling \
  --policy-type TargetTrackingScaling \
  --target-tracking-scaling-policy-configuration file://scaling-policy.json
```

### GCP Deployment (Cloud Run + Memorystore)

#### Prerequisites

```bash
# Install gcloud CLI
curl https://sdk.cloud.google.com | bash
exec -l $SHELL

# Initialize
gcloud init

# Set project
gcloud config set project YOUR_PROJECT_ID
```

#### Deployment Steps

**1. Create Memorystore Redis Instance**

```bash
# Create Redis instance
gcloud redis instances create goose-factory-redis \
  --size=1 \
  --region=us-central1 \
  --redis-version=redis_7_0 \
  --tier=basic

# Get connection info
gcloud redis instances describe goose-factory-redis \
  --region=us-central1 \
  --format="value(host,port)"
```

**2. Build and Push to Container Registry**

```bash
# Configure Docker for GCP
gcloud auth configure-docker

# Build images
docker compose build

# Tag for GCR
docker tag goose-factory-coordinator:latest \
  gcr.io/YOUR_PROJECT_ID/goose-factory-coordinator:latest

# Push
docker push gcr.io/YOUR_PROJECT_ID/goose-factory-coordinator:latest
```

**3. Deploy to Cloud Run**

```bash
# Deploy coordinator
gcloud run deploy coordinator \
  --image gcr.io/YOUR_PROJECT_ID/goose-factory-coordinator:latest \
  --platform managed \
  --region us-central1 \
  --memory 2Gi \
  --cpu 2 \
  --min-instances 1 \
  --max-instances 10 \
  --set-env-vars REDIS_HOST=<memorystore-ip>,REDIS_PORT=6379 \
  --set-secrets ANTHROPIC_API_KEY=anthropic-api-key:latest,REDIS_PASSWORD=redis-password:latest \
  --allow-unauthenticated

# Deploy agents
gcloud run deploy code-reviewer \
  --image gcr.io/YOUR_PROJECT_ID/goose-factory-code-reviewer:latest \
  --platform managed \
  --region us-central1 \
  --memory 4Gi \
  --cpu 2 \
  --min-instances 1 \
  --max-instances 20 \
  --set-env-vars REDIS_HOST=<memorystore-ip>,REDIS_PORT=6379 \
  --set-secrets ANTHROPIC_API_KEY=anthropic-api-key:latest,REDIS_PASSWORD=redis-password:latest \
  --no-allow-unauthenticated
```

**4. Configure VPC Connector** (for Cloud Run to access Memorystore)

```bash
# Create VPC connector
gcloud compute networks vpc-access connectors create goose-factory-connector \
  --region us-central1 \
  --network default \
  --range 10.8.0.0/28

# Update Cloud Run services to use connector
gcloud run services update coordinator \
  --vpc-connector goose-factory-connector \
  --region us-central1
```

### Azure Deployment (Container Instances + Redis Cache)

#### Prerequisites

```bash
# Install Azure CLI
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Login
az login
```

#### Deployment Steps

**1. Create Resource Group**

```bash
az group create \
  --name goose-factory-rg \
  --location eastus
```

**2. Create Azure Redis Cache**

```bash
# Create Redis cache
az redis create \
  --name goose-factory-redis \
  --resource-group goose-factory-rg \
  --location eastus \
  --sku Basic \
  --vm-size c1 \
  --enable-non-ssl-port false

# Get connection info
az redis show \
  --name goose-factory-redis \
  --resource-group goose-factory-rg \
  --query [hostName,sslPort] \
  --output tsv

# Get access keys
az redis list-keys \
  --name goose-factory-redis \
  --resource-group goose-factory-rg
```

**3. Create Container Registry**

```bash
# Create ACR
az acr create \
  --name goosefactoryregistry \
  --resource-group goose-factory-rg \
  --sku Basic

# Login to ACR
az acr login --name goosefactoryregistry
```

**4. Push Images**

```bash
# Build and tag
docker compose build

# Tag for ACR
docker tag goose-factory-coordinator:latest \
  goosefactoryregistry.azurecr.io/coordinator:latest

# Push
docker push goosefactoryregistry.azurecr.io/coordinator:latest
```

**5. Deploy Container Instances**

```bash
# Create container instance for coordinator
az container create \
  --name coordinator \
  --resource-group goose-factory-rg \
  --image goosefactoryregistry.azurecr.io/coordinator:latest \
  --registry-username $(az acr credential show --name goosefactoryregistry --query username -o tsv) \
  --registry-password $(az acr credential show --name goosefactoryregistry --query passwords[0].value -o tsv) \
  --dns-name-label goose-factory-api \
  --ports 8080 \
  --cpu 2 \
  --memory 2 \
  --environment-variables \
    REDIS_HOST=goose-factory-redis.redis.cache.windows.net \
    REDIS_PORT=6380 \
    ENVIRONMENT=production \
  --secure-environment-variables \
    ANTHROPIC_API_KEY=<your-key> \
    REDIS_PASSWORD=<redis-key>
```

## Environment Configuration

### Complete .env Reference

```bash
# ===========================================
# CORE CONFIGURATION
# ===========================================

# LLM Provider
ANTHROPIC_API_KEY=sk-ant-xxx              # Required
OPENAI_API_KEY=sk-xxx                     # Optional

# Redis
REDIS_HOST=redis                          # Hostname
REDIS_PORT=6379                           # Port
REDIS_PASSWORD=secure_password_here       # CHANGE THIS!
REDIS_MAX_MEMORY=2gb                      # Memory limit
REDIS_MAX_MEMORY_POLICY=allkeys-lru       # Eviction policy

# Coordinator
COORDINATOR_PORT=8080
COORDINATOR_HOST=0.0.0.0
COORDINATOR_LOG_LEVEL=INFO                # DEBUG|INFO|WARNING|ERROR
COORDINATOR_WORKERS=4

# Task Management
TASK_TIMEOUT_SECONDS=300                  # 5 minutes
TASK_MAX_RETRIES=3
TASK_RETRY_BACKOFF_SECONDS=5
DLQ_ENABLED=true
DLQ_MAX_TASKS=1000

# ===========================================
# AGENT CONFIGURATION
# ===========================================

# Code Reviewer
CODE_REVIEWER_REPLICAS=2
CODE_REVIEWER_MODEL=claude-sonnet-4.5
CODE_REVIEWER_TEMPERATURE=0.7
CODE_REVIEWER_MAX_TOKENS=4096
CODE_REVIEWER_QUEUE=code_review_tasks

# Test Generator
TEST_GENERATOR_REPLICAS=1
TEST_GENERATOR_MODEL=claude-sonnet-4.5
TEST_GENERATOR_TEMPERATURE=0.5
TEST_GENERATOR_MAX_TOKENS=8192
TEST_GENERATOR_QUEUE=test_generation_tasks

# Documentation Writer
DOC_WRITER_REPLICAS=1
DOC_WRITER_MODEL=claude-sonnet-4.5
DOC_WRITER_TEMPERATURE=0.3
DOC_WRITER_MAX_TOKENS=4096
DOC_WRITER_QUEUE=documentation_tasks

# Agent Health
AGENT_POLL_INTERVAL_SECONDS=1
AGENT_HEALTH_CHECK_INTERVAL=30
AGENT_GRACEFUL_SHUTDOWN_TIMEOUT=60

# ===========================================
# MONITORING
# ===========================================

# Prometheus
PROMETHEUS_PORT=9090
PROMETHEUS_RETENTION=15d                  # 15d | 30d | 90d
PROMETHEUS_SCRAPE_INTERVAL=15s
PROMETHEUS_ALERTMANAGER_ENABLED=false
ALERT_EMAIL=alerts@example.com

# Grafana
GRAFANA_PORT=3000
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=admin              # CHANGE THIS!
GF_SECURITY_ADMIN_PASSWORD=${GRAFANA_ADMIN_PASSWORD}
GF_USERS_ALLOW_SIGN_UP=false
GF_AUTH_ANONYMOUS_ENABLED=false

# ===========================================
# COST TRACKING
# ===========================================

COST_TRACKING_ENABLED=true
COST_PER_1M_INPUT_TOKENS=3.00             # Claude Sonnet 4.5
COST_PER_1M_OUTPUT_TOKENS=15.00
DAILY_BUDGET_LIMIT_USD=100
MONTHLY_BUDGET_LIMIT_USD=2000
COST_ALERT_THRESHOLD=0.8                  # Alert at 80%

# ===========================================
# SECURITY
# ===========================================

# API Authentication
API_KEY_ENABLED=false                     # Set true for production
API_KEY=your_secret_api_key_here

# Rate Limiting
RATE_LIMIT_ENABLED=true
RATE_LIMIT_REQUESTS_PER_MINUTE=60

# Input Validation
MAX_INPUT_SIZE_BYTES=1048576              # 1MB
ALLOWED_FILE_EXTENSIONS=.py,.js,.ts,.go,.java,.md,.txt

# ===========================================
# LOGGING
# ===========================================

LOG_LEVEL=INFO                            # DEBUG|INFO|WARNING|ERROR
LOG_FORMAT=json                           # json|text
LOG_FILE_ENABLED=false
LOG_FILE_PATH=/var/log/goose-factory/app.log
LOG_FILE_MAX_BYTES=10485760              # 10MB
LOG_FILE_BACKUP_COUNT=5

# ===========================================
# RESOURCE LIMITS
# ===========================================

# Coordinator
COORDINATOR_MEMORY_LIMIT=1g
COORDINATOR_CPU_LIMIT=1.0

# Agents
AGENT_MEMORY_LIMIT=2g
AGENT_CPU_LIMIT=1.0

# Redis
REDIS_MEMORY_LIMIT=2g
REDIS_CPU_LIMIT=0.5

# ===========================================
# ENVIRONMENT
# ===========================================

ENVIRONMENT=development                   # development|production

# Development
DEV_AUTO_RELOAD=true
DEV_DEBUG_MODE=true

# Production
PROD_SSL_ENABLED=false
PROD_SSL_CERT_PATH=/certs/fullchain.pem
PROD_SSL_KEY_PATH=/certs/privkey.pem

# ===========================================
# BACKUP AND RECOVERY
# ===========================================

BACKUP_ENABLED=false
BACKUP_SCHEDULE=0 2 * * *                # Daily at 2 AM (cron format)
BACKUP_RETENTION_DAYS=7
BACKUP_S3_BUCKET=goose-factory-backups
BACKUP_S3_REGION=us-east-1

# ===========================================
# OPTIONAL FEATURES
# ===========================================

# MCP Servers
MCP_FILESYSTEM_ENABLED=true
MCP_FILESYSTEM_PATH=/workspace
MCP_GITHUB_ENABLED=false
GITHUB_TOKEN=ghp_xxx
MCP_WEB_SEARCH_ENABLED=false
BRAVE_API_KEY=xxx

# Feature Flags
FEATURE_PRIORITY_QUEUE=true
FEATURE_BATCH_PROCESSING=false
FEATURE_AGENT_AUTO_SCALING=false
FEATURE_DISTRIBUTED_TRACING=false

# Notifications
NOTIFICATIONS_ENABLED=false
SLACK_WEBHOOK_URL=https://hooks.slack.com/xxx
SLACK_CHANNEL=#agent-alerts
SMTP_HOST=smtp.gmail.com
SMTP_PORT=587
SMTP_USER=your_email@gmail.com
SMTP_PASSWORD=your_app_password
NOTIFICATION_EMAIL=alerts@example.com
```

### Environment-Specific Configurations

**Development (.env.development)**

```bash
ENVIRONMENT=development
COORDINATOR_LOG_LEVEL=DEBUG
DEV_AUTO_RELOAD=true
DEV_DEBUG_MODE=true
REDIS_PASSWORD=dev_password
GRAFANA_ADMIN_PASSWORD=admin
```

**Production (.env.production)**

```bash
ENVIRONMENT=production
COORDINATOR_LOG_LEVEL=WARNING
API_KEY_ENABLED=true
API_KEY=<generate-secure-key>
REDIS_PASSWORD=<strong-password-32-chars>
GRAFANA_ADMIN_PASSWORD=<strong-password>
PROD_SSL_ENABLED=true
BACKUP_ENABLED=true
PROMETHEUS_ALERTMANAGER_ENABLED=true
NOTIFICATIONS_ENABLED=true
```

**Testing (.env.test)**

```bash
ENVIRONMENT=test
TEST_MODE=true
TEST_MOCK_LLM_API=true
TEST_REDIS_DB=15
COORDINATOR_LOG_LEVEL=DEBUG
```

## Security Best Practices

### API Key Management

**Never commit .env files to git:**

```bash
# Ensure .env is in .gitignore
echo ".env" >> .gitignore
echo ".env.*" >> .gitignore
echo "!.env.example" >> .gitignore
```

**Use secrets management in production:**

```bash
# AWS Secrets Manager
aws secretsmanager create-secret \
  --name goose-factory/anthropic-api-key \
  --secret-string "sk-ant-xxx"

# GCP Secret Manager
echo -n "sk-ant-xxx" | gcloud secrets create anthropic-api-key --data-file=-

# Azure Key Vault
az keyvault secret set \
  --vault-name goose-factory-vault \
  --name anthropic-api-key \
  --value "sk-ant-xxx"
```

### Network Security

**Firewall Configuration:**

```bash
# Allow only necessary ports
sudo ufw allow 80/tcp      # HTTP
sudo ufw allow 443/tcp     # HTTPS
sudo ufw allow 22/tcp      # SSH (restrict by IP if possible)
sudo ufw enable

# Deny direct access to internal services
# Redis (6379), Prometheus (9090), Grafana (3000) should be internal only
```

**Docker Network Isolation:**

```yaml
# docker-compose.yml
networks:
  internal:
    internal: true
  external:
    driver: bridge

services:
  coordinator:
    networks:
      - external
      - internal

  redis:
    networks:
      - internal  # Not accessible from outside

  agents:
    networks:
      - internal
```

### Authentication

**Enable API Key Authentication:**

```bash
# In .env
API_KEY_ENABLED=true
API_KEY=$(openssl rand -hex 32)
```

**Use API key in requests:**

```bash
curl -X POST http://localhost:8080/api/v1/tasks \
  -H "X-API-Key: your-api-key-here" \
  -H "Content-Type: application/json" \
  -d '{...}'
```

### Rate Limiting

**Configure rate limits:**

```bash
# In .env
RATE_LIMIT_ENABLED=true
RATE_LIMIT_REQUESTS_PER_MINUTE=60
```

**Per-IP rate limiting with Nginx:**

```nginx
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;

location /api/ {
    limit_req zone=api burst=20 nodelay;
    proxy_pass http://localhost:8080/api/;
}
```

### Input Validation

**File size limits:**

```bash
MAX_INPUT_SIZE_BYTES=1048576  # 1MB
```

**Allowed file extensions:**

```bash
ALLOWED_FILE_EXTENSIONS=.py,.js,.ts,.go,.java,.md,.txt
```

### SSL/TLS

**Use SSL certificates:**

```bash
# Let's Encrypt (free)
sudo certbot --nginx -d api.yourcompany.com

# Or use your own certificates
PROD_SSL_ENABLED=true
PROD_SSL_CERT_PATH=/certs/fullchain.pem
PROD_SSL_KEY_PATH=/certs/privkey.pem
```

### Password Security

**Generate strong passwords:**

```bash
# Generate 32-character password
openssl rand -base64 32

# Or using pwgen
pwgen -s 32 1
```

**Minimum password requirements:**
- Redis: 16+ characters
- Grafana: 12+ characters
- API Keys: 32+ characters

## Backup and Recovery

### Automated Backups

**Configure backup schedule:**

```bash
# In .env
BACKUP_ENABLED=true
BACKUP_SCHEDULE=0 2 * * *        # Daily at 2 AM
BACKUP_RETENTION_DAYS=30
BACKUP_S3_BUCKET=goose-factory-backups
```

### Manual Backup

**Backup Redis data:**

```bash
# Trigger Redis save
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} SAVE

# Copy RDB file
docker compose cp redis:/data/dump.rdb ./backups/redis-$(date +%Y%m%d).rdb
```

**Backup configuration:**

```bash
# Create backup directory
mkdir -p backups/config-$(date +%Y%m%d)

# Backup all configs
cp .env backups/config-$(date +%Y%m%d)/
cp -r agents/ backups/config-$(date +%Y%m%d)/
cp -r coordinator/ backups/config-$(date +%Y%m%d)/
cp docker-compose*.yml backups/config-$(date +%Y%m%d)/

# Create tarball
tar -czf backups/goose-factory-backup-$(date +%Y%m%d).tar.gz backups/config-$(date +%Y%m%d)
```

**Upload to S3:**

```bash
# Install AWS CLI
pip install awscli

# Upload backup
aws s3 cp backups/goose-factory-backup-$(date +%Y%m%d).tar.gz \
  s3://goose-factory-backups/$(date +%Y%m%d)/
```

### Restore Procedure

**Restore from backup:**

```bash
# 1. Stop services
docker compose down

# 2. Download backup
aws s3 cp s3://goose-factory-backups/20251029/redis-20251029.rdb ./

# 3. Restore Redis data
docker compose up -d redis
docker compose cp redis-20251029.rdb redis:/data/dump.rdb
docker compose restart redis

# 4. Restore configuration
tar -xzf goose-factory-backup-20251029.tar.gz
cp backups/config-20251029/.env ./
cp -r backups/config-20251029/agents ./

# 5. Restart all services
docker compose up -d
```

### Disaster Recovery Plan

**Recovery Time Objective (RTO):** < 1 hour
**Recovery Point Objective (RPO):** < 24 hours

**Steps:**

1. **Assess Damage**
   ```bash
   docker compose ps
   docker compose logs --tail=100
   ```

2. **Restore from Backup** (see above)

3. **Verify System Health**
   ```bash
   curl http://localhost:8080/health
   docker compose ps
   ```

4. **Test with Sample Task**
   ```bash
   curl -X POST http://localhost:8080/api/v1/tasks \
     -H "Content-Type: application/json" \
     -d '{...}'
   ```

5. **Monitor for Issues**
   ```bash
   docker compose logs -f
   # Check Grafana dashboards
   ```

## Troubleshooting Setup Issues

### Docker Issues

**Problem: Docker daemon not running**

```bash
# macOS
open -a Docker

# Linux
sudo systemctl start docker
sudo systemctl enable docker
```

**Problem: Permission denied**

```bash
# Add user to docker group (Linux)
sudo usermod -aG docker $USER
newgrp docker

# Or use sudo
sudo docker compose up -d
```

**Problem: Port already in use**

```bash
# Find process using port 8080
lsof -i :8080

# Kill process
kill -9 <PID>

# Or change port in .env
COORDINATOR_PORT=8081
```

### Redis Connection Issues

**Problem: Redis authentication failed**

```bash
# Check password in .env matches docker-compose.yml
cat .env | grep REDIS_PASSWORD

# Test connection
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} PING
```

**Problem: Redis memory issues**

```bash
# Check memory usage
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} INFO memory

# Increase memory limit in .env
REDIS_MAX_MEMORY=4gb

# Restart
docker compose restart redis
```

### API Issues

**Problem: 502 Bad Gateway**

```bash
# Check coordinator status
docker compose ps coordinator
docker compose logs coordinator

# Restart coordinator
docker compose restart coordinator
```

**Problem: Slow responses**

```bash
# Scale coordinator
docker compose up -d --scale coordinator=3

# Check queue backlog
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks

# Scale agents if needed
docker compose up -d --scale code-reviewer=5
```

### Build Issues

**Problem: Build fails with dependency errors**

```bash
# Clear Docker cache
docker builder prune -a

# Rebuild without cache
docker compose build --no-cache

# Update base images
docker compose pull
```

**Problem: Out of disk space**

```bash
# Check disk usage
docker system df

# Clean up
docker system prune -a
docker volume prune
```

### Environment Issues

**Problem: Environment variables not loaded**

```bash
# Check .env file exists
ls -la .env

# Verify syntax (no quotes around values usually)
cat .env

# Reload environment
docker compose down
docker compose up -d
```

**Problem: API key not working**

```bash
# Verify key format
echo $ANTHROPIC_API_KEY  # Should start with sk-ant-

# Test key directly
curl https://api.anthropic.com/v1/messages \
  -H "x-api-key: $ANTHROPIC_API_KEY" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{"model":"claude-sonnet-4.5","max_tokens":1024,"messages":[{"role":"user","content":"Hi"}]}'
```

### Monitoring Issues

**Problem: Grafana not loading dashboards**

```bash
# Check Grafana logs
docker compose logs grafana

# Verify datasource connection
curl http://localhost:3000/api/datasources

# Restart Grafana
docker compose restart grafana
```

**Problem: Prometheus not scraping**

```bash
# Check Prometheus targets
open http://localhost:9090/targets

# Verify metrics endpoint
curl http://localhost:8080/metrics
curl http://coordinator:8080/metrics  # From inside Docker network

# Check Prometheus config
docker compose exec prometheus cat /etc/prometheus/prometheus.yml
```

### Getting Help

**Collect diagnostics:**

```bash
# System info
docker --version
docker compose version
uname -a

# Service status
docker compose ps

# Recent logs
docker compose logs --tail=100 > debug.log

# Environment (redact sensitive values)
cat .env | sed 's/\(.*PASSWORD=\).*/\1***/' | sed 's/\(.*KEY=\).*/\1***/'
```

**Common log locations:**

- Coordinator: `docker compose logs coordinator`
- Agents: `docker compose logs code-reviewer`
- Redis: `docker compose logs redis`
- Prometheus: `docker compose logs prometheus`
- Grafana: `docker compose logs grafana`

**Health check commands:**

```bash
# All services
curl http://localhost:8080/health

# Redis
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} PING

# Prometheus
curl http://localhost:9090/-/healthy

# Grafana
curl http://localhost:3000/api/health
```

---

**Next Steps:**
- Read [AGENT_GUIDE.md](AGENT_GUIDE.md) to create custom agents
- Review [ARCHITECTURE.md](ARCHITECTURE.md) for system design details
- See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for common issues

**Last Updated**: 2025-10-29
**Version**: 1.0.0
