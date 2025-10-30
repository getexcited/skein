# Architecture Documentation

## System Overview

The Goose Multi-Agent Factory is a production-ready orchestration system designed to run multiple specialized AI agents in parallel, coordinating their work through Redis queues.

## High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         Client Layer                            │
│  (HTTP API, CLI, Python Client, Web UI)                        │
└────────────────────────────┬────────────────────────────────────┘
                             │
                    HTTP/JSON API
                             │
┌────────────────────────────▼────────────────────────────────────┐
│                    Coordinator Service                          │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐        │
│  │ Task Router  │  │  Health Mon  │  │ Metrics Exp  │        │
│  └──────────────┘  └──────────────┘  └──────────────┘        │
└────────────────────────────┬────────────────────────────────────┘
                             │
                      Redis Protocol
                             │
┌────────────────────────────▼────────────────────────────────────┐
│                      Redis Coordinator                          │
│  ┌───────────────┐ ┌──────────────┐ ┌──────────────┐         │
│  │  Task Queues  │ │ Result Store │ │  Dead Letter │         │
│  │  (Priority)   │ │   (Temp)     │ │    Queue     │         │
│  └───────────────┘ └──────────────┘ └──────────────┘         │
└───────┬──────────────────┬──────────────────┬──────────────────┘
        │                  │                  │
        │                  │                  │
┌───────▼────────┐  ┌──────▼────────┐  ┌─────▼──────────┐
│ Code Reviewer  │  │ Test Generator │  │   Doc Writer   │
│    Agent(s)    │  │   Agent(s)     │  │   Agent(s)     │
│                │  │                │  │                │
│ ┌────────────┐ │  │ ┌────────────┐ │  │ ┌────────────┐ │
│ │  Goose CLI │ │  │ │  Goose CLI │ │  │ │  Goose CLI │ │
│ │  + Claude  │ │  │ │  + Claude  │ │  │ │  + Claude  │ │
│ └────────────┘ │  │ └────────────┘ │  │ └────────────┘ │
└────────┬───────┘  └────────┬───────┘  └────────┬────────┘
         │                   │                   │
         └───────────────────┴───────────────────┘
                             │
                ┌────────────▼────────────┐
                │   Prometheus + Grafana   │
                │   (Monitoring)           │
                └──────────────────────────┘
```

## Core Components

### 1. Coordinator Service

**Technology**: FastAPI (Python)
**Port**: 8080
**Responsibilities**:
- Exposes REST API for task submission
- Routes tasks to appropriate agent queues
- Monitors system health
- Collects and exposes Prometheus metrics
- Manages task lifecycle

**Key Endpoints**:
- `POST /api/v1/tasks` - Submit new task
- `GET /api/v1/tasks/{id}` - Get task status
- `GET /api/v1/agents` - List agent status
- `GET /api/v1/metrics` - Prometheus metrics
- `GET /health` - Health check

**Design Decisions**:
- FastAPI for async performance and automatic API docs
- Connection pooling for Redis (max 50 connections)
- Structured JSON logging for observability
- Retry logic with exponential backoff
- Graceful shutdown handling

### 2. Redis Coordination Layer

**Technology**: Redis 7 (Alpine)
**Port**: 6379
**Responsibilities**:
- Task queue management (FIFO with priority support)
- Temporary result storage
- Task metadata storage
- Agent heartbeat tracking
- Dead letter queue for failed tasks

**Queue Architecture**:

```
code_review_tasks        → Code Reviewer Agents
test_generation_tasks    → Test Generator Agents
documentation_tasks      → Documentation Writer Agents
dead_letter_queue        → Failed tasks for investigation
```

**Data Structures**:

```
# Task in queue (LIST)
RPUSH code_review_tasks '{"task_id": "...", "input": {...}, ...}'

# Task metadata (HASH)
HSET task:{task_id}
  status: "queued|processing|completed|error"
  created_at: "2025-10-29T12:00:00Z"
  started_at: "2025-10-29T12:00:05Z"
  completed_at: "2025-10-29T12:00:15Z"
  agent_type: "code-reviewer"
  retry_count: 0

# Task result (STRING with TTL)
SETEX task:{task_id}:result 3600 '{"status": "success", "result": {...}}'
```

**Persistence**:
- AOF (Append-Only File) enabled
- Snapshots: RDB every 900s with 1 change, 300s with 10 changes, 60s with 10000 changes
- Volume mounted for data persistence

**Design Decisions**:
- BLPOP for blocking queue pulls (efficient, low latency)
- TTL on results (1 hour) to prevent memory bloat
- Task metadata TTL (24 hours) for audit trail
- Dead letter queue with max size (1000 tasks)
- Password authentication required

### 3. Agent Services

**Technology**: Python 3.11 + Goose CLI + Anthropic Claude
**Instances**: Independently scalable per agent type
**Responsibilities**:
- Pull tasks from assigned queue (BLPOP)
- Process tasks using Claude via Goose CLI
- Push results to Redis
- Report metrics to Prometheus
- Handle errors gracefully

**Agent Types**:

#### Code Reviewer
- **Purpose**: Analyze code quality, security, performance
- **Model**: Claude Sonnet 4.5
- **Temperature**: 0.7
- **Max Tokens**: 4096
- **Queue**: `code_review_tasks`
- **Default Replicas**: 2

#### Test Generator
- **Purpose**: Generate comprehensive unit tests
- **Model**: Claude Sonnet 4.5
- **Temperature**: 0.5
- **Max Tokens**: 8192
- **Queue**: `test_generation_tasks`
- **Default Replicas**: 1

#### Documentation Writer
- **Purpose**: Create technical documentation
- **Model**: Claude Sonnet 4.5
- **Temperature**: 0.3
- **Max Tokens**: 4096
- **Queue**: `documentation_tasks`
- **Default Replicas**: 1

**Agent Lifecycle**:

```
1. Initialize → Load config, connect Redis, load prompts
2. Poll Queue → BLPOP with timeout
3. Update Status → Set task to "processing"
4. Process → Call Claude API via Goose
5. Store Result → Push to Redis with TTL
6. Update Metrics → Increment counters, record duration
7. Repeat → Back to step 2
```

**Error Handling**:
- Retry with exponential backoff (3 attempts)
- Failed tasks moved to dead letter queue
- Detailed error logging with context
- Graceful shutdown on SIGTERM/SIGINT

### 4. Monitoring Stack

#### Prometheus

**Port**: 9090
**Scrape Interval**: 15s
**Retention**: 15 days (configurable)

**Metrics Collected**:
- `agent_tasks_processed_total{agent_type, status}`
- `agent_task_duration_seconds{agent_type}`
- `agent_errors_total{agent_type, error_type}`
- `agent_cost_usd_total{agent_type}`
- `agent_tokens_used_total{agent_type, token_type}`
- `redis_queue_length{queue_name}`
- `agent_active_tasks{agent_type}`

#### Grafana

**Port**: 3000
**Dashboards**:
1. **Agent Overview**: Task throughput, success rates, queue lengths
2. **Cost Tracking**: API costs per agent, daily/monthly totals
3. **Performance**: Task duration, error rates, system resources
4. **Queue Health**: Backlog monitoring, throughput analysis

## Data Flow

### Task Submission Flow

```
1. Client → POST /api/v1/tasks
   ├─ Validates task type and input
   ├─ Generates unique task_id (UUID)
   └─ Returns 200 OK with task_id

2. Coordinator → Redis
   ├─ HSET task:{task_id} (status=queued, metadata)
   └─ RPUSH {queue_name} (task data JSON)

3. Agent ← Redis
   └─ BLPOP {queue_name} (blocking until task available)

4. Agent processes task
   ├─ HSET task:{task_id} status=processing
   ├─ Call Claude API
   ├─ Record metrics
   └─ SETEX task:{task_id}:result (result JSON, TTL=3600s)

5. Client → GET /api/v1/tasks/{task_id}
   └─ Returns status and result (if complete)
```

## Scaling Strategy

### Horizontal Scaling

**Agents**: Independent scaling per type
```bash
docker-compose up -d --scale code-reviewer=5
docker-compose up -d --scale test-generator=3
```

**Coordinator**: Can run multiple instances behind load balancer
```yaml
deploy:
  replicas: 3
```

**Redis**: Single instance with persistence (can upgrade to Redis Cluster for HA)

### Vertical Scaling

Adjust resource limits in docker-compose.yml:
```yaml
deploy:
  resources:
    limits:
      cpus: '2.0'
      memory: 4G
```

### Performance Targets

- **Throughput**: 100+ tasks/hour per agent
- **Latency**: < 1s queue operations
- **Concurrency**: 10-20 agents simultaneously
- **Uptime**: 99.5% target
- **Recovery**: < 5 minutes MTTR

## Security Architecture

### Authentication & Authorization

**Current State** (v1.0):
- Internal network only (Docker bridge)
- Redis password authentication
- No external API authentication (add API keys for production)

**Production Recommendations**:
- API key authentication for coordinator
- TLS/SSL for external access
- Secrets stored in environment variables
- No hardcoded credentials

### Network Isolation

```
External Network ────> [ Reverse Proxy / Load Balancer ]
                                │
                                │ HTTPS
                                │
Internal Network (goose-factory-network)
                                │
                    ┌───────────┴───────────┐
                    │                       │
              Coordinator              Prometheus/Grafana
                    │                       │
                    │                       │
                  Redis ←──── Agents ───────┘
```

### Data Security

- **API Keys**: Stored as environment variables
- **Redis Password**: Required for all connections
- **Task Data**: TTL ensures automatic cleanup
- **Logs**: Structured JSON, can be filtered for sensitive data
- **Metrics**: Aggregated, no PII

## Observability

### Logging

**Format**: Structured JSON (via structlog)

**Example Log Entry**:
```json
{
  "timestamp": "2025-10-29T12:00:00.123456Z",
  "level": "info",
  "event": "task_completed",
  "task_id": "abc-123",
  "agent_type": "code-reviewer",
  "duration": 12.5,
  "cost_usd": 0.0234
}
```

**Log Levels**:
- `ERROR`: Failures, exceptions
- `WARNING`: Degraded performance, retries
- `INFO`: Normal operations, task lifecycle
- `DEBUG`: Detailed troubleshooting (dev only)

### Metrics

**Prometheus Metrics Pattern**:
- Counter: Cumulative values (tasks_total, errors_total)
- Histogram: Distributions (task_duration_seconds)
- Gauge: Current values (queue_length, active_tasks)

### Tracing

**Future Enhancement**: Distributed tracing with OpenTelemetry
- Track requests across coordinator → Redis → agent
- Identify bottlenecks in task processing
- Correlate logs with traces

## Failure Modes & Recovery

### Agent Crashes

**Scenario**: Agent container crashes mid-task
**Impact**: Task remains in "processing" state
**Recovery**: Implement task timeout + retry mechanism

**Current Mitigation**:
- Task timeout configured (default 300s)
- Manual intervention to requeue stale tasks

**Future Enhancement**:
- Heartbeat mechanism
- Auto-requeue stale tasks after timeout

### Redis Failure

**Scenario**: Redis container stops
**Impact**: Complete system halt
**Recovery**: Redis AOF allows data recovery on restart

**Mitigation**:
- Persistent volumes for data
- Health checks with restart policy
- Regular backups (future)

### Coordinator Downtime

**Scenario**: Coordinator unavailable
**Impact**: Cannot submit new tasks, agents continue processing
**Recovery**: Stateless service, restart immediately

**Mitigation**:
- Multiple coordinator replicas (production)
- Load balancer health checks
- Fast startup time (< 10s)

### Queue Backlog

**Scenario**: Tasks submitted faster than agents can process
**Impact**: Increasing queue length, higher latency
**Recovery**: Scale agents horizontally

**Detection**:
- Prometheus alert: `redis_queue_length > 100 for 10m`
- Grafana dashboard shows queue trends

**Response**:
```bash
make scale agent=code-reviewer replicas=10
```

## Design Decisions

### Why Redis over RabbitMQ/Kafka?

**Chosen**: Redis
**Rationale**:
- Simpler deployment and operations
- Built-in data structures (HASH, LIST, STRING)
- Fast (< 1ms operations)
- Sufficient for small-medium scale (10-20 agents)
- Persistence with AOF/RDB
- Battle-tested and widely understood

**Trade-offs**:
- Less sophisticated routing than RabbitMQ
- Not designed for massive scale like Kafka
- Single-threaded (but extremely fast)

**When to migrate**: > 50 agents or complex routing needs

### Why FastAPI over Flask/Django?

**Chosen**: FastAPI
**Rationale**:
- Async/await support for better concurrency
- Automatic API documentation (OpenAPI)
- Built-in data validation (Pydantic)
- High performance (comparable to Node.js)
- Type hints throughout

### Why Claude Sonnet 4.5?

**Chosen**: Claude Sonnet 4.5
**Rationale**:
- Excellent code understanding and generation
- Longer context window (200K tokens)
- Strong reasoning capabilities
- Competitive pricing ($3/$15 per 1M tokens)
- Good balance of cost and performance

**Alternative Models** (configurable):
- Claude Opus: Higher quality, higher cost
- Claude Haiku: Faster, lower cost
- GPT-4: Alternative provider

### Task Result Storage

**Chosen**: Redis with 1-hour TTL
**Rationale**:
- Clients expected to poll shortly after submission
- Prevents Redis memory bloat
- Simple implementation

**For Production**: Consider moving to persistent DB (PostgreSQL) for audit trail

## Future Enhancements

### Phase 2 (v2.0)

- [ ] Auto-scaling based on queue length
- [ ] Task prioritization (high/normal/low queues)
- [ ] Batch task submission
- [ ] Webhooks for task completion
- [ ] Task cancellation
- [ ] Agent health monitoring with heartbeats
- [ ] Persistent result storage (PostgreSQL)

### Phase 3 (v3.0)

- [ ] Web UI for task management
- [ ] Multi-tenancy support
- [ ] Rate limiting per client
- [ ] Advanced scheduling (cron-like)
- [ ] Agent specialization (fine-tuned models)
- [ ] Distributed tracing (OpenTelemetry)
- [ ] Redis Cluster for high availability

## References

- **Goose CLI**: https://github.com/block/goose
- **FastAPI**: https://fastapi.tiangolo.com/
- **Redis**: https://redis.io/docs/
- **Prometheus**: https://prometheus.io/docs/
- **Grafana**: https://grafana.com/docs/
- **Anthropic Claude**: https://docs.anthropic.com/

---

**Last Updated**: 2025-10-29
**Version**: 1.0.0
**Authors**: Claude Code
