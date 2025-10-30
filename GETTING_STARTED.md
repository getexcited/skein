# Getting Started with Goose Multi-Agent Factory

**Welcome!** This guide will help you get the Goose Multi-Agent Factory running in less than 10 minutes.

## Prerequisites

Before starting, make sure you have:

- ✅ Docker Desktop or Docker Engine (20+)
- ✅ Docker Compose (2.0+)
- ✅ An Anthropic API key ([Get one here](https://console.anthropic.com))
- ✅ 4GB+ RAM available
- ✅ Terminal access

### Check Your Setup

```bash
# Check Docker
docker --version
# Should show: Docker version 20.x.x or higher

# Check Docker Compose
docker-compose --version
# Should show: Docker Compose version 2.x.x or higher

# Check Docker is running
docker ps
# Should list running containers (or be empty if none running)
```

If any of these fail, install Docker Desktop from https://docker.com

## Step 1: Configure Environment (2 minutes)

```bash
# 1. Run the setup command
make setup

# 2. Edit .env with your API key
nano .env
# or
vim .env
# or open in your favorite editor

# 3. Add your Anthropic API key
ANTHROPIC_API_KEY=sk-ant-your-key-here

# 4. Change default passwords (IMPORTANT!)
REDIS_PASSWORD=choose-a-strong-password
GRAFANA_ADMIN_PASSWORD=choose-a-strong-password

# 5. Save and close the file
```

**Getting an Anthropic API Key**:
1. Go to https://console.anthropic.com
2. Sign up or log in
3. Navigate to API Keys
4. Create a new key
5. Copy and paste into .env

## Step 2: Start Services (3 minutes)

```bash
# Start all services
make start

# This will:
# - Pull Docker images (first time only, ~2-3 minutes)
# - Start Redis, Coordinator, 3 Agent types, Prometheus, Grafana
# - Run health checks
```

You should see output like:
```
Starting Goose Multi-Agent Factory...
Creating network "goose-factory-network" ...
Creating volume "redis-data" ...
Creating goose-factory-redis ...
Creating goose-factory-coordinator ...
Creating goose-factory-prometheus ...
Creating goose-factory-grafana ...
...
✓ All services healthy
```

## Step 3: Verify Everything Works (1 minute)

```bash
# Check system health
make health

# You should see:
# - All services "healthy"
# - Queue lengths at 0
# - Coordinator responding
```

**Expected Output**:
```json
{
  "status": "healthy",
  "redis_connected": true,
  "queues": [
    {"name": "code_review_tasks", "length": 0},
    {"name": "test_generation_tasks", "length": 0},
    {"name": "documentation_tasks", "length": 0}
  ]
}
```

## Step 4: Submit Your First Task (2 minutes)

Let's review the coordinator code itself:

```bash
# Submit a code review task
make submit-code-review file=coordinator/app.py
```

**What happens**:
1. File content is read
2. Task is submitted to coordinator API
3. Coordinator adds to Redis queue
4. Code reviewer agent picks up task
5. Claude analyzes the code
6. Results are returned

**Expected Output**:
```
✓ Task submitted successfully!
Task ID: abc-123-def-456

Waiting for result...
........
✓ Task completed!

Result:
{
  "overall_score": 8.5,
  "summary": "Well-structured FastAPI application with good error handling...",
  "issues": [...],
  "recommendations": [...]
}
```

## Step 5: Explore Dashboards (2 minutes)

### Grafana Dashboard
```bash
make dashboard
```
- Opens http://localhost:3000
- Login: `admin` / `admin` (or your configured password)
- View: Agent performance, costs, queue health

### Prometheus Metrics
```bash
make metrics
```
- Opens http://localhost:9090
- Query metrics directly
- View all collected data

### API Documentation
```bash
make api-docs
```
- Opens http://localhost:8080/docs
- Interactive API documentation
- Try out endpoints directly

## What's Next?

### Try Different Task Types

**Generate Unit Tests**:
```bash
make submit-test-gen file=coordinator/app.py
```

**Create Documentation**:
```bash
make submit-docs file=coordinator/app.py
```

**Batch Process Multiple Files**:
```bash
./examples/example-batch-processing.sh
```

### Scale Agents

```bash
# Scale code reviewer to 5 instances
make scale agent=code-reviewer replicas=5

# Check status
make status
```

### Monitor Costs

```bash
# View API costs
make costs
```

### View Logs

```bash
# All services
make logs

# Specific service
make logs service=coordinator
make logs service=code-reviewer
```

## Common Commands Reference

```bash
# System Management
make start              # Start all services
make stop               # Stop all services
make restart            # Restart all services
make health             # Check system health
make status             # Detailed status

# Task Submission
make submit-code-review file=<path>
make submit-test-gen file=<path>
make submit-docs file=<path>

# Scaling
make scale agent=<name> replicas=<number>

# Monitoring
make dashboard          # Open Grafana
make metrics           # Open Prometheus
make costs             # View API costs
make logs              # View logs

# Utilities
make help              # Show all commands
make clean             # Clean up
make backup            # Backup Redis data
```

## Troubleshooting

### Services Won't Start

```bash
# Check Docker is running
docker ps

# Check logs
make logs service=redis

# Reset everything
make stop
make clean
make start
```

### Port Conflicts

If ports 8080, 6379, 9090, or 3000 are in use:

```bash
# Edit docker-compose.yml
# Change port mappings:
# "8081:8080" instead of "8080:8080"
```

### API Key Issues

```bash
# Verify .env file
cat .env | grep ANTHROPIC_API_KEY

# Should show your key (not empty)
```

### Redis Connection Failed

```bash
# Check Redis is running
docker-compose ps redis

# Check password in .env
cat .env | grep REDIS_PASSWORD

# Restart Redis
make restart-service service=redis
```

## Architecture Quick Reference

```
Client → Coordinator → Redis → Agents → Claude
                  ↓
             Prometheus → Grafana
```

1. **You**: Submit task via API or CLI
2. **Coordinator**: Routes to appropriate queue
3. **Redis**: Stores tasks and results
4. **Agents**: Process tasks using Claude
5. **Monitoring**: Track everything in real-time

## Learning Path

### Day 1: Basic Usage
- ✅ Get system running
- ✅ Submit tasks
- ✅ View results
- ✅ Check dashboards

### Day 2: Understanding
- Read [ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Explore API documentation
- Review example scripts
- Check agent configurations

### Day 3: Customization
- Create a custom agent ([AGENT_GUIDE.md](docs/AGENT_GUIDE.md))
- Adjust agent configurations
- Tune for your use case
- Set up alerts

### Week 1: Production
- Deploy to cloud ([SETUP.md](docs/SETUP.md))
- Set up backups
- Configure monitoring
- Optimize costs

## Get Help

If you run into issues:

1. **Check Documentation**:
   - [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) - Common issues
   - [SETUP.md](docs/SETUP.md) - Detailed setup
   - [ARCHITECTURE.md](docs/ARCHITECTURE.md) - How it works

2. **Check Logs**:
   ```bash
   make logs service=<service-name>
   ```

3. **Verify Configuration**:
   ```bash
   cat .env
   make status
   ```

4. **Reset and Retry**:
   ```bash
   make stop
   make clean
   make setup
   make start
   ```

## Success Checklist

You're ready when you can:
- ✅ Start services with `make start`
- ✅ See healthy status with `make health`
- ✅ Submit a code review task
- ✅ View results
- ✅ Access Grafana dashboard
- ✅ See metrics in Prometheus
- ✅ Scale agents up/down

## Quick Win: Review This Project

The best way to learn? Use it on itself!

```bash
# Review the coordinator
make submit-code-review file=coordinator/app.py

# Generate tests for an agent
make submit-test-gen file=agents/code-reviewer/agent.py

# Document the Makefile
make submit-docs file=Makefile
```

## Next Steps

**For Development**:
- Read [AGENT_GUIDE.md](docs/AGENT_GUIDE.md)
- Create your first custom agent
- Experiment with prompts
- Integrate with your workflow

**For Production**:
- Read [SETUP.md](docs/SETUP.md)
- Deploy to cloud
- Set up monitoring alerts
- Configure backups

**For Understanding**:
- Read [ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Explore the codebase
- Check out Redis data structures
- Review Prometheus metrics

## Tips for Success

1. **Start Small**: Try one task at a time
2. **Monitor Costs**: Check `make costs` regularly
3. **Use Development Mode**: `make start-dev` for faster iteration
4. **Read the Logs**: They contain valuable debugging info
5. **Scale Gradually**: Start with 1-2 agents per type

## Resources

- **Documentation**: All in [docs/](docs/) folder
- **Examples**: Scripts in [examples/](examples/) folder
- **API Docs**: http://localhost:8080/docs
- **Grafana**: http://localhost:3000
- **Prometheus**: http://localhost:9090

---

**You're all set!** 🎉

If something isn't working, check [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) or review the logs with `make logs`.

Happy agent orchestrating!
