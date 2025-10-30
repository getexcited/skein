# Goose Multi-Agent Factory

Production-ready AI agent orchestration system using Docker Compose, Redis coordination, and multiple specialized Goose agents running in parallel.

## Quick Start

Get the system running in 5 minutes:

```bash
# 1. Clone and configure
cp .env.example .env
# Edit .env with your API keys

# 2. Start all services
make start

# 3. Verify system health
make health

# 4. Submit a test task
make submit-task type=code_review file=example.py
```

## What is This?

A **production-ready AI agent orchestration system** that:

- Runs multiple specialized AI agents in parallel
- Uses Redis for task queue coordination
- Provides real-time monitoring via Prometheus & Grafana
- Scales from 1 to 20+ concurrent agents
- Tracks costs and performance metrics
- Deploys locally or to cloud environments

## Architecture Overview

```
┌─────────────┐      ┌─────────────┐      ┌─────────────┐
│   Client    │─────▶│ Coordinator │─────▶│    Redis    │
│   (API)     │      │  (FastAPI)  │      │   (Queue)   │
└─────────────┘      └─────────────┘      └──────┬──────┘
                                                  │
                     ┌────────────────────────────┴─────────┐
                     │                                      │
              ┌──────▼────────┐  ┌──────────────┐  ┌──────▼──────┐
              │ Code Reviewer │  │Test Generator│  │Doc Writer   │
              │    Agent      │  │   Agent      │  │  Agent      │
              └───────────────┘  └──────────────┘  └─────────────┘
                     │                 │                   │
              ┌──────▼─────────────────▼───────────────────▼──────┐
              │           Prometheus + Grafana                     │
              │         (Monitoring & Dashboards)                  │
              └───────────────────────────────────────────────────┘
```

## Features

### Multi-Agent System
- **Code Reviewer**: Analyzes code quality, suggests improvements
- **Test Generator**: Creates comprehensive unit tests
- **Documentation Writer**: Generates and maintains documentation

### Production Ready
- Redis-based task queuing with dead letter queue
- Automatic retry with exponential backoff
- Health checks and graceful shutdown
- Resource limits and monitoring
- Cost tracking per agent

### Observability
- Real-time Grafana dashboards
- Prometheus metrics collection
- Structured JSON logging
- Cost tracking and budget alerts

### Easy to Extend
- Add new agent types in minutes
- Independent scaling per agent
- Configurable LLM providers
- MCP server integration

## System Requirements

- Docker Desktop or Docker Engine 20+
- Docker Compose 2.0+
- 4GB RAM minimum (8GB recommended)
- Anthropic API key (or OpenAI for alternative models)

## Installation

### 1. Environment Setup

```bash
# Copy environment template
cp .env.example .env

# Edit with your API keys
nano .env
```

Required environment variables:
```bash
ANTHROPIC_API_KEY=your_key_here     # Get from: https://console.anthropic.com
REDIS_PASSWORD=secure_random_pass   # Change this!
GRAFANA_ADMIN_PASSWORD=admin        # Change this!
```

### 2. Start Services

```bash
# Start all services in background
make start

# Or manually with docker-compose
docker-compose up -d
```

### 3. Verify Health

```bash
# Check all services are healthy
make health

# Or manually check
curl http://localhost:8080/health
```

### 4. Access Services

- **Coordinator API**: http://localhost:8080
- **Grafana Dashboards**: http://localhost:3000 (admin/admin)
- **Prometheus**: http://localhost:9090
- **Redis**: localhost:6379 (password protected)

## Usage

### Submit Tasks via API

```bash
# Code review task
curl -X POST http://localhost:8080/api/v1/tasks \
  -H "Content-Type: application/json" \
  -d '{
    "type": "code_review",
    "input": {
      "file_path": "src/main.py",
      "content": "def hello():\n    print(\"world\")"
    }
  }'
```

### Using the Makefile

```bash
# Submit different task types
make submit-task type=code_review file=src/main.py
make submit-task type=test_generation file=src/utils.py
make submit-task type=documentation file=README.md

# Scale agents
make scale agent=code-reviewer replicas=3

# View logs
make logs service=coordinator
make logs service=code-reviewer

# Monitor system
make metrics      # View Prometheus metrics
make dashboard    # Open Grafana
```

### Python Client Example

```python
import requests

# Submit task
response = requests.post(
    "http://localhost:8080/api/v1/tasks",
    json={
        "type": "code_review",
        "input": {
            "file_path": "src/main.py",
            "content": open("src/main.py").read()
        },
        "priority": "normal"
    }
)

task_id = response.json()["task_id"]

# Check status
status = requests.get(f"http://localhost:8080/api/v1/tasks/{task_id}")
print(status.json())
```

## Documentation

Comprehensive guides in the [docs/](docs/) directory:

- **[ARCHITECTURE.md](docs/ARCHITECTURE.md)** - System design and architecture
- **[SETUP.md](docs/SETUP.md)** - Detailed installation and deployment
- **[AGENT_GUIDE.md](docs/AGENT_GUIDE.md)** - Creating custom agents
- **[TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)** - Common issues and solutions

## Monitoring

### Grafana Dashboards

Access at http://localhost:3000 (default: admin/admin)

**Available Dashboards:**
1. **Agent Overview** - All agent metrics and performance
2. **Cost Tracking** - LLM API usage and costs
3. **Queue Health** - Redis queue backlogs and latency
4. **System Resources** - CPU, memory, network usage

### Key Metrics

- `agent_tasks_total` - Total tasks processed
- `agent_task_duration_seconds` - Processing time per task
- `agent_errors_total` - Failed tasks by agent type
- `agent_api_cost_dollars` - Real-time cost tracking
- `redis_queue_length` - Queue backlog size

## Scaling

### Scale Individual Agents

```bash
# Scale code reviewer to 3 instances
docker-compose up -d --scale code-reviewer=3

# Or using make
make scale agent=code-reviewer replicas=3
```

### Auto-Scaling Configuration

Edit `docker-compose.yml` to set resource limits:

```yaml
services:
  code-reviewer:
    deploy:
      replicas: 2
      resources:
        limits:
          cpus: '1.0'
          memory: 2G
```

## Cost Management

Track and optimize LLM API costs:

```bash
# View current costs
make costs

# Set budget alert (requires Prometheus Alertmanager)
# Edit monitoring/prometheus/alerts.yml
```

Typical costs (Claude Sonnet 4.5):
- Code Review: $0.01 - $0.05 per task
- Test Generation: $0.02 - $0.08 per task
- Documentation: $0.01 - $0.03 per task

## Troubleshooting

### Services Won't Start

```bash
# Check service logs
docker-compose logs coordinator
docker-compose logs redis

# Verify environment variables
cat .env

# Reset and restart
make clean
make start
```

### Agent Not Processing Tasks

```bash
# Check agent health
curl http://localhost:8080/api/v1/agents

# View agent logs
make logs service=code-reviewer

# Check Redis queue
docker-compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks
```

### High Costs

```bash
# View cost dashboard in Grafana
make dashboard

# Reduce agent replicas
make scale agent=code-reviewer replicas=1

# Adjust model settings in agent configs
```

See [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) for more solutions.

## Development

### Running Tests

```bash
# Run all tests
make test

# Run specific test suite
pytest tests/test_coordinator.py -v
```

### Adding New Agent Types

```bash
# Use the agent template
cp -r agents/code-reviewer agents/my-new-agent

# Edit configuration
nano agents/my-new-agent/config.yaml

# Update docker-compose.yml
# Add service definition for my-new-agent

# Restart services
make restart
```

See [AGENT_GUIDE.md](docs/AGENT_GUIDE.md) for detailed instructions.

## Deployment

### Local Development

```bash
docker-compose -f docker-compose.yml -f docker-compose.dev.yml up
```

### Production

```bash
docker-compose -f docker-compose.yml -f docker-compose.prod.yml up -d
```

### Cloud Deployment

Guides for deploying to:
- AWS (ECS + ElastiCache)
- GCP (Cloud Run + Memorystore)
- Azure (Container Instances + Redis Cache)

See [SETUP.md](docs/SETUP.md) for cloud deployment guides.

## Architecture Decisions

### Why Redis?
- Fast, reliable queue system
- Built-in persistence and replication
- Simple pub/sub for agent coordination
- Widely supported and battle-tested

### Why Docker Compose?
- Simple orchestration for small-medium teams
- Easy to understand and debug
- Runs locally and in cloud
- Can migrate to Kubernetes later if needed

### Why Goose?
- Built for AI agent workflows
- MCP server integration
- Strong tool use capabilities
- Backed by Block (formerly Square)

## Contributing

This is a template project - fork and customize for your needs!

### Project Structure

```
goose-agent-factory/
├── agents/              # Agent implementations
│   ├── code-reviewer/
│   ├── test-generator/
│   └── documentation-writer/
├── coordinator/         # Central orchestration service
├── monitoring/          # Prometheus & Grafana configs
├── docs/               # Comprehensive documentation
├── examples/           # Usage examples
└── tests/              # Test suite
```

## License

MIT License - See [LICENSE](LICENSE) file

## Resources

- **Goose Documentation**: https://github.com/block/goose
- **MCP Servers**: https://github.com/modelcontextprotocol/servers
- **Anthropic API**: https://docs.anthropic.com
- **Docker Compose**: https://docs.docker.com/compose/

## Support

- **Issues**: Open a GitHub issue
- **Discussions**: Use GitHub Discussions
- **Documentation**: Check [docs/](docs/) directory

## Acknowledgments

Built with:
- [Goose](https://github.com/block/goose) by Block
- [FastAPI](https://fastapi.tiangolo.com/)
- [Redis](https://redis.io/)
- [Prometheus](https://prometheus.io/)
- [Grafana](https://grafana.com/)
- [Anthropic Claude](https://www.anthropic.com/)

---

**Status**: Production Ready ✓

**Last Updated**: 2025-10-29

**Version**: 1.0.0
