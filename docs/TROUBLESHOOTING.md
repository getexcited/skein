# Troubleshooting Guide

Comprehensive guide for diagnosing and resolving common issues in the Goose Multi-Agent Factory.

## Table of Contents

- [Quick Diagnostics](#quick-diagnostics)
- [Services Won't Start](#services-wont-start)
- [Agent Issues](#agent-issues)
- [Cost and Rate Limit Issues](#cost-and-rate-limit-issues)
- [Performance Problems](#performance-problems)
- [Queue Issues](#queue-issues)
- [Memory and CPU Issues](#memory-and-cpu-issues)
- [Network Problems](#network-problems)
- [Debugging Techniques](#debugging-techniques)
- [Log Analysis](#log-analysis)
- [FAQ](#faq)

## Quick Diagnostics

### Health Check Commands

Run these commands first to identify issues:

```bash
# 1. Check all container status
docker compose ps

# 2. Check coordinator health
curl http://localhost:8080/health

# 3. Check Redis connectivity
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} PING

# 4. Check queue lengths
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} <<EOF
LLEN code_review_tasks
LLEN test_generation_tasks
LLEN documentation_tasks
LLEN dead_letter_queue
EOF

# 5. Check recent logs (all services)
docker compose logs --tail=50

# 6. Check Prometheus metrics
curl http://localhost:8080/metrics | grep agent_

# 7. Check disk space
docker system df

# 8. Check resource usage
docker stats --no-stream
```

### System Status Dashboard

```bash
#!/bin/bash
# save as check-system.sh

echo "=== GOOSE FACTORY SYSTEM STATUS ==="
echo

echo "Docker Services:"
docker compose ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"
echo

echo "Queue Lengths:"
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} --no-auth-warning <<EOF
ECHO "Code Review:"
LLEN code_review_tasks
ECHO "Test Generation:"
LLEN test_generation_tasks
ECHO "Documentation:"
LLEN documentation_tasks
ECHO "Dead Letter Queue:"
LLEN dead_letter_queue
EOF
echo

echo "Recent Errors:"
docker compose logs --since=10m 2>&1 | grep -i error | tail -5
echo

echo "Resource Usage:"
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}"
```

## Services Won't Start

### Redis Won't Start

**Symptoms:**
- Container exits immediately
- "Connection refused" errors
- Other services can't connect

**Diagnostic:**

```bash
# Check Redis logs
docker compose logs redis

# Check if port is already in use
lsof -i :6379
# or
netstat -an | grep 6379

# Check Redis data directory
docker compose exec redis ls -la /data
```

**Common Causes & Solutions:**

**1. Port Already in Use**

```bash
# Find process using port 6379
lsof -i :6379

# Kill process
kill -9 <PID>

# Or change Redis port in .env
REDIS_PORT=6380

# Restart
docker compose down
docker compose up -d
```

**2. Corrupted Data Files**

```bash
# Stop Redis
docker compose stop redis

# Remove Redis volume (WARNING: deletes all data)
docker volume rm goose-factory_redis-data

# Restart
docker compose up -d redis

# Verify
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} PING
```

**3. Memory Limit Too Low**

```bash
# Check Redis memory usage
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} INFO memory

# Increase limit in .env
REDIS_MAX_MEMORY=4gb

# Restart
docker compose restart redis
```

**4. Permission Issues**

```bash
# Check permissions on volume
docker volume inspect goose-factory_redis-data

# Fix permissions
docker compose exec redis chown -R redis:redis /data

# Restart
docker compose restart redis
```

### Coordinator Won't Start

**Symptoms:**
- Returns 502 Bad Gateway
- Container keeps restarting
- Health endpoint not responding

**Diagnostic:**

```bash
# Check coordinator logs
docker compose logs coordinator --tail=100

# Check if coordinator is running
docker compose ps coordinator

# Check coordinator container
docker compose exec coordinator ps aux
```

**Common Causes & Solutions:**

**1. Missing Environment Variables**

```bash
# Check environment variables are loaded
docker compose exec coordinator env | grep ANTHROPIC

# Verify .env file exists
cat .env | grep ANTHROPIC_API_KEY

# If missing, add to .env:
ANTHROPIC_API_KEY=sk-ant-your-key-here

# Restart
docker compose restart coordinator
```

**2. Can't Connect to Redis**

```bash
# Test Redis from coordinator container
docker compose exec coordinator nc -zv redis 6379

# If fails, check network
docker network inspect goose-factory-network

# Recreate network
docker compose down
docker compose up -d
```

**3. Port Conflict**

```bash
# Check if port 8080 is in use
lsof -i :8080

# Change port in .env
COORDINATOR_PORT=8081

# Restart
docker compose down
docker compose up -d
```

**4. Python Dependencies Missing**

```bash
# Check installed packages
docker compose exec coordinator pip list

# Rebuild coordinator
docker compose build --no-cache coordinator
docker compose up -d coordinator
```

### Agents Won't Start

**Symptoms:**
- Agent container exits immediately
- No tasks being processed
- Agent shows "unhealthy" status

**Diagnostic:**

```bash
# Check agent logs
docker compose logs code-reviewer --tail=100

# Check agent container
docker compose ps code-reviewer

# Test agent manually
docker compose exec code-reviewer python agent.py
```

**Common Causes & Solutions:**

**1. Missing API Key**

```bash
# Check API key is set
docker compose exec code-reviewer env | grep ANTHROPIC

# Test API key manually
curl https://api.anthropic.com/v1/messages \
  -H "x-api-key: ${ANTHROPIC_API_KEY}" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{"model":"claude-sonnet-4.5","max_tokens":1024,"messages":[{"role":"user","content":"Hi"}]}'

# If invalid, update .env
ANTHROPIC_API_KEY=sk-ant-correct-key

# Restart agents
docker compose restart code-reviewer test-generator documentation-writer
```

**2. Can't Load Prompts**

```bash
# Check prompt files exist
docker compose exec code-reviewer ls -la prompts/

# If missing, rebuild
docker compose build code-reviewer
docker compose up -d code-reviewer
```

**3. Queue Name Mismatch**

```bash
# Check queue configuration
docker compose exec code-reviewer env | grep TASK_QUEUE

# Should match config.yaml
docker compose exec code-reviewer cat config.yaml | grep queue_name

# If mismatch, fix in .env or config.yaml
CODE_REVIEWER_QUEUE=code_review_tasks

# Restart
docker compose restart code-reviewer
```

**4. Memory Limit Too Low**

```bash
# Check memory usage
docker stats code-reviewer --no-stream

# If near limit, increase in .env
AGENT_MEMORY_LIMIT=4g

# Restart
docker compose restart code-reviewer
```

### Monitoring Services Won't Start

**Prometheus Issues:**

```bash
# Check Prometheus logs
docker compose logs prometheus

# Verify config file
docker compose exec prometheus cat /etc/prometheus/prometheus.yml

# Test config
docker compose exec prometheus promtool check config /etc/prometheus/prometheus.yml

# Restart
docker compose restart prometheus
```

**Grafana Issues:**

```bash
# Check Grafana logs
docker compose logs grafana

# Check Grafana is running
curl http://localhost:3000/api/health

# Reset admin password if locked out
docker compose exec grafana grafana-cli admin reset-admin-password newpassword

# Restart
docker compose restart grafana
```

## Agent Issues

### Agent Not Processing Tasks

**Symptoms:**
- Tasks stuck in "queued" status
- Queue length increasing
- No agent activity in logs

**Diagnostic:**

```bash
# 1. Check if agent is running
docker compose ps code-reviewer

# 2. Check agent logs
docker compose logs code-reviewer --tail=50

# 3. Check queue
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks

# 4. Check if agent is polling
docker compose logs code-reviewer --follow
# Should see periodic "task_pulled" or polling activity

# 5. Check metrics
curl http://localhost:8080/metrics | grep agent_tasks_processed
```

**Solutions:**

**1. Agent Crashed**

```bash
# Restart agent
docker compose restart code-reviewer

# Check for crash reason
docker compose logs code-reviewer --tail=100 | grep -i error

# If persistent crashes, rebuild
docker compose build code-reviewer
docker compose up -d code-reviewer
```

**2. Agent Stuck on Task**

```bash
# Check task status
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} HGETALL task:{task_id}

# If stuck in "processing" for too long, may need to requeue
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} HSET task:{task_id} status queued

# Find stale tasks (in processing > 10 minutes)
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} KEYS task:* | while read key; do
  docker compose exec redis redis-cli -a ${REDIS_PASSWORD} HGETALL $key
done
```

**3. Agent Polling Interval Too High**

```bash
# Check polling interval
docker compose exec code-reviewer env | grep POLL_INTERVAL

# Reduce interval in .env
AGENT_POLL_INTERVAL_SECONDS=1

# Restart
docker compose restart code-reviewer
```

**4. Wrong Queue**

```bash
# Verify agent is listening to correct queue
docker compose logs code-reviewer | grep queue_name

# Check tasks are going to correct queue
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks

# Fix queue name in .env if needed
CODE_REVIEWER_QUEUE=code_review_tasks
```

### Agent Returns Errors

**Symptoms:**
- Tasks complete with "error" status
- Error messages in results
- High error rate in metrics

**Diagnostic:**

```bash
# Check error logs
docker compose logs code-reviewer | grep -i error

# Check error metrics
curl http://localhost:8080/metrics | grep agent_errors_total

# Get specific error
curl http://localhost:8080/api/v1/tasks/{task_id} | jq .error
```

**Common Errors & Solutions:**

**1. "API key invalid"**

```bash
# Test API key
curl https://api.anthropic.com/v1/messages \
  -H "x-api-key: ${ANTHROPIC_API_KEY}" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{"model":"claude-sonnet-4.5","max_tokens":1024,"messages":[{"role":"user","content":"Hi"}]}'

# Update key in .env
ANTHROPIC_API_KEY=sk-ant-new-key

# Restart agents
docker compose restart code-reviewer test-generator documentation-writer
```

**2. "Rate limit exceeded"**

See [Cost and Rate Limit Issues](#cost-and-rate-limit-issues)

**3. "Model not found"**

```bash
# Check model name
docker compose exec code-reviewer env | grep AGENT_MODEL

# Valid models: claude-sonnet-4.5, claude-opus-4, claude-haiku-4
# Update in .env
CODE_REVIEWER_MODEL=claude-sonnet-4.5

# Restart
docker compose restart code-reviewer
```

**4. "Timeout"**

```bash
# Increase timeout in .env
TASK_TIMEOUT_SECONDS=600  # 10 minutes

# Or increase max_tokens (less output = faster)
CODE_REVIEWER_MAX_TOKENS=2048

# Restart
docker compose restart code-reviewer
```

**5. "JSON parsing error"**

```bash
# Agent response not valid JSON
# Check prompt templates
docker compose exec code-reviewer cat prompts/system.md | grep -A 20 "Output Format"

# Ensure system prompt specifies JSON output
# Rebuild agent if prompts changed
docker compose build code-reviewer
docker compose up -d code-reviewer
```

### Agent Slow Performance

**Symptoms:**
- High task duration
- Long queue times
- Slow response times

**Diagnostic:**

```bash
# Check average task duration
curl http://localhost:8080/metrics | grep agent_task_duration_seconds

# Check queue backlog
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks

# Check agent CPU/memory
docker stats code-reviewer --no-stream
```

**Solutions:**

**1. Scale Agents Horizontally**

```bash
# Add more agent instances
docker compose up -d --scale code-reviewer=5

# Verify scaling
docker compose ps code-reviewer

# Monitor queue decrease
watch -n 1 'docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks'
```

**2. Reduce Model Temperature (Faster)**

```bash
# Lower temperature = faster responses
CODE_REVIEWER_TEMPERATURE=0.3  # Was 0.7

# Restart
docker compose restart code-reviewer
```

**3. Use Faster Model**

```bash
# Switch to Claude Haiku (faster, cheaper)
CODE_REVIEWER_MODEL=claude-haiku-4

# Restart
docker compose restart code-reviewer
```

**4. Optimize Prompts**

```bash
# Reduce prompt size
# Edit prompts to be more concise
nano agents/code-reviewer/prompts/system.md

# Rebuild
docker compose build code-reviewer
docker compose up -d code-reviewer
```

**5. Increase Resources**

```bash
# Increase CPU/memory limits in docker-compose.yml
# Edit docker-compose.yml:
# resources:
#   limits:
#     cpus: '2.0'
#     memory: 4g

# Restart
docker compose down
docker compose up -d
```

## Cost and Rate Limit Issues

### High API Costs

**Symptoms:**
- Unexpected high costs
- Budget alerts triggering
- Cost metrics climbing rapidly

**Diagnostic:**

```bash
# Check cost metrics
curl http://localhost:8080/metrics | grep agent_cost_usd_total

# Check token usage
curl http://localhost:8080/metrics | grep agent_tokens_used_total

# View cost in Grafana
open http://localhost:3000
# Navigate to Cost Tracking dashboard
```

**Solutions:**

**1. Identify Expensive Agents**

```bash
# Get cost by agent type
curl http://localhost:8080/metrics | grep agent_cost_usd_total | sort -n

# Check which agent is most expensive
# Scale down or optimize that agent
docker compose up -d --scale <expensive-agent>=1
```

**2. Switch to Cheaper Model**

```bash
# Use Claude Haiku instead of Sonnet
CODE_REVIEWER_MODEL=claude-haiku-4
TEST_GENERATOR_MODEL=claude-haiku-4

# Pricing comparison (per 1M tokens):
# Haiku: $0.25 input / $1.25 output
# Sonnet: $3.00 input / $15.00 output
# Opus: $15.00 input / $75.00 output

# Restart
docker compose restart code-reviewer test-generator
```

**3. Reduce Max Tokens**

```bash
# Limit output tokens
CODE_REVIEWER_MAX_TOKENS=2048  # Was 4096
TEST_GENERATOR_MAX_TOKENS=4096  # Was 8192

# Restart
docker compose restart code-reviewer test-generator
```

**4. Optimize Prompts**

```bash
# Reduce prompt size (fewer input tokens)
# Edit prompts to remove unnecessary examples/instructions
nano agents/code-reviewer/prompts/system.md

# Remove verbose examples
# Keep only essential instructions

# Rebuild
docker compose build code-reviewer
docker compose up -d code-reviewer
```

**5. Set Budget Limits**

```bash
# Add budget alerts in .env
DAILY_BUDGET_LIMIT_USD=50
MONTHLY_BUDGET_LIMIT_USD=1000
COST_ALERT_THRESHOLD=0.8  # Alert at 80%

# Implement hard limit in coordinator
# (Add budget check before submitting to queue)
```

**6. Rate Limit Task Submissions**

```bash
# Limit requests in .env
RATE_LIMIT_ENABLED=true
RATE_LIMIT_REQUESTS_PER_MINUTE=30  # Was 60

# Restart coordinator
docker compose restart coordinator
```

### Rate Limit Exceeded

**Symptoms:**
- "Rate limit exceeded" errors
- 429 status codes
- Tasks failing with rate limit errors

**Diagnostic:**

```bash
# Check for rate limit errors
docker compose logs | grep -i "rate limit"

# Check request rate
curl http://localhost:8080/metrics | grep agent_tasks_processed_total

# Calculate requests per minute
# (tasks_processed / uptime_minutes)
```

**Solutions:**

**1. Reduce Agent Count**

```bash
# Scale down agents
docker compose up -d --scale code-reviewer=2  # Was 5

# Verify
docker compose ps code-reviewer
```

**2. Add Retry Logic with Backoff**

Already implemented in agent code, but verify:

```python
# In agent.py, check for:
@retry(stop=stop_after_attempt(3), wait=wait_exponential(min=1, max=10))
def call_llm_api(...):
    ...
```

**3. Implement Queue-Based Rate Limiting**

```bash
# Limit queue processing rate
# Add to agent.py:
# time.sleep(1)  # 1 second between tasks

# Or use token bucket algorithm
```

**4. Contact Anthropic for Higher Limits**

- Email: support@anthropic.com
- Request rate limit increase
- Explain use case and expected volume

### Token Limit Exceeded

**Symptoms:**
- "Max tokens exceeded" errors
- Truncated responses
- Tasks failing on large files

**Diagnostic:**

```bash
# Check token usage
curl http://localhost:8080/metrics | grep agent_tokens_used_total

# Check which tasks are failing
docker compose logs code-reviewer | grep "token"
```

**Solutions:**

**1. Increase Max Tokens**

```bash
# Increase output token limit
CODE_REVIEWER_MAX_TOKENS=8192  # Was 4096

# Note: Claude Sonnet 4.5 max is 200K total (input + output)

# Restart
docker compose restart code-reviewer
```

**2. Chunk Large Inputs**

```python
# In agent.py, split large files
def chunk_code(code: str, max_size: int = 10000) -> List[str]:
    lines = code.split("\n")
    chunks = []
    current_chunk = []
    current_size = 0

    for line in lines:
        line_size = len(line)
        if current_size + line_size > max_size:
            chunks.append("\n".join(current_chunk))
            current_chunk = [line]
            current_size = line_size
        else:
            current_chunk.append(line)
            current_size += line_size

    if current_chunk:
        chunks.append("\n".join(current_chunk))

    return chunks
```

**3. Truncate Input**

```bash
# Set max input size
MAX_INPUT_SIZE_BYTES=500000  # 500KB

# Add to .env
# Restart coordinator
docker compose restart coordinator
```

## Performance Problems

### High Latency

**Symptoms:**
- Slow API responses
- Long task completion times
- Queue backlog growing

**Diagnostic:**

```bash
# Measure API latency
time curl -X POST http://localhost:8080/api/v1/tasks \
  -H "Content-Type: application/json" \
  -d '{"type":"code_review","input":{"file_path":"test.py","content":"def hello(): pass"}}'

# Check task duration metrics
curl http://localhost:8080/metrics | grep agent_task_duration_seconds

# Check queue wait time
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} <<EOF
LLEN code_review_tasks
LLEN test_generation_tasks
LLEN documentation_tasks
EOF
```

**Solutions:**

**1. Scale Agents**

```bash
# Add more workers
docker compose up -d --scale code-reviewer=5 --scale test-generator=3

# Monitor improvement
watch -n 1 'curl -s http://localhost:8080/metrics | grep agent_tasks_processed_total'
```

**2. Optimize Redis**

```bash
# Check Redis latency
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} --latency

# If high, check memory
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} INFO memory

# Increase Redis memory
REDIS_MAX_MEMORY=4gb

# Enable Redis persistence tuning
REDIS_SAVE_INTERVAL=3600 1  # Less frequent saves
```

**3. Add Caching**

```python
# In coordinator/app.py, add result caching
from functools import lru_cache
import hashlib

def hash_input(input_data: dict) -> str:
    return hashlib.sha256(
        json.dumps(input_data, sort_keys=True).encode()
    ).hexdigest()

@lru_cache(maxsize=1000)
def get_cached_result(input_hash: str):
    return redis_client.get(f"cache:{input_hash}")
```

**4. Optimize Network**

```bash
# Use Docker host network for lower latency (development only)
# Edit docker-compose.yml:
# network_mode: "host"

# Or optimize Docker network
docker network create --driver bridge --opt com.docker.network.driver.mtu=1500 goose-factory-network
```

### Low Throughput

**Symptoms:**
- Few tasks processed per minute
- Agents idle most of the time
- Queue not decreasing

**Diagnostic:**

```bash
# Check tasks processed
curl http://localhost:8080/metrics | grep agent_tasks_processed_total

# Check active tasks
docker compose ps | grep agent

# Check if agents are polling
docker compose logs code-reviewer --tail=50 | grep -i poll
```

**Solutions:**

**1. Reduce Polling Interval**

```bash
# Faster queue checks
AGENT_POLL_INTERVAL_SECONDS=0.5  # Was 1

# Restart agents
docker compose restart code-reviewer test-generator documentation-writer
```

**2. Batch Processing**

```python
# In agent.py, process multiple tasks
def pull_batch(self, batch_size: int = 5) -> List[Dict]:
    tasks = []
    for _ in range(batch_size):
        task = self.pull_task()
        if task:
            tasks.append(task)
        else:
            break
    return tasks

# Process in parallel
import asyncio

async def process_batch(self, tasks: List[Dict]):
    results = await asyncio.gather(*[
        self.process_task_async(task) for task in tasks
    ])
    return results
```

**3. Optimize Agent Code**

```python
# Remove unnecessary logging
# Cache language detection
@lru_cache(maxsize=100)
def detect_language(self, file_path: str) -> str:
    ...

# Reuse connections
# Use connection pooling
```

## Queue Issues

### Queue Backlog

**Symptoms:**
- Queue length growing continuously
- Tasks taking hours to complete
- System overwhelmed

**Diagnostic:**

```bash
# Check all queue lengths
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} <<EOF
LLEN code_review_tasks
LLEN test_generation_tasks
LLEN documentation_tasks
LLEN dead_letter_queue
EOF

# Check queue growth rate
# Run every minute and compare
watch -n 60 'docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks'

# Check agent throughput
curl http://localhost:8080/metrics | grep agent_tasks_processed_total
```

**Solutions:**

**1. Scale Agents Aggressively**

```bash
# Add many more agents
docker compose up -d --scale code-reviewer=10

# Monitor queue decrease
watch -n 5 'docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN code_review_tasks'

# Scale down once caught up
docker compose up -d --scale code-reviewer=2
```

**2. Pause Task Submission**

```bash
# Temporarily disable task submission
# Add to coordinator/app.py:
MAINTENANCE_MODE = os.getenv("MAINTENANCE_MODE", "false") == "true"

@app.post("/api/v1/tasks")
async def submit_task(task: TaskSubmission):
    if MAINTENANCE_MODE:
        raise HTTPException(503, "System in maintenance mode")
    ...

# Enable maintenance mode
echo "MAINTENANCE_MODE=true" >> .env
docker compose restart coordinator

# Let agents catch up, then re-enable
sed -i '/MAINTENANCE_MODE/d' .env
docker compose restart coordinator
```

**3. Prioritize Important Tasks**

```bash
# Implement priority queues
# In coordinator, use different queues:
# - high_priority_code_review_tasks
# - normal_priority_code_review_tasks
# - low_priority_code_review_tasks

# Agents pull from high priority first
```

**4. Increase Agent Resources**

```bash
# Edit docker-compose.yml
# Increase CPU/memory per agent
# resources:
#   limits:
#     cpus: '2.0'
#     memory: 4g

docker compose down
docker compose up -d
```

### Dead Letter Queue Filling Up

**Symptoms:**
- Tasks moving to DLQ
- High failure rate
- Same errors repeating

**Diagnostic:**

```bash
# Check DLQ length
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LLEN dead_letter_queue

# Inspect failed tasks
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LRANGE dead_letter_queue 0 10

# Check error patterns
docker compose logs | grep -i error | sort | uniq -c | sort -nr
```

**Solutions:**

**1. Analyze Failed Tasks**

```bash
# Get failed task details
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LINDEX dead_letter_queue 0 | jq .

# Check task metadata
task_id=$(docker compose exec redis redis-cli -a ${REDIS_PASSWORD} LINDEX dead_letter_queue 0 | jq -r .task_id)
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} HGETALL task:$task_id
```

**2. Fix Root Cause**

Common causes:
- Invalid input format
- Model errors
- Timeout issues
- API key problems

Fix the issue, then:

```bash
# Requeue failed tasks
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} <<EOF
# Move from DLQ back to queue
LPOP dead_letter_queue
# (manually inspect and push to correct queue)
RPUSH code_review_tasks '{"task_id":"...","input":{...}}'
EOF
```

**3. Clear DLQ**

```bash
# After investigating, clear DLQ
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} DEL dead_letter_queue

# Or archive for later analysis
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} RENAME dead_letter_queue dead_letter_queue_archive_$(date +%Y%m%d)
```

### Queue Memory Issues

**Symptoms:**
- Redis running out of memory
- Tasks being evicted
- Connection errors

**Diagnostic:**

```bash
# Check Redis memory usage
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} INFO memory

# Check memory policy
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} CONFIG GET maxmemory-policy
```

**Solutions:**

**1. Increase Redis Memory**

```bash
# In .env
REDIS_MAX_MEMORY=8gb  # Was 2gb

# Restart
docker compose restart redis
```

**2. Change Eviction Policy**

```bash
# In .env
REDIS_MAX_MEMORY_POLICY=allkeys-lru  # Evict least recently used

# Or prevent eviction
REDIS_MAX_MEMORY_POLICY=noeviction  # Fail on memory limit

# Restart
docker compose restart redis
```

**3. Reduce Result TTL**

```bash
# In .env
TASK_RESULT_TTL=1800  # 30 minutes instead of 1 hour

# Or in agent code, reduce TTL:
self.redis_client.setex(result_key, 1800, json.dumps(result))
```

**4. Implement Result Cleanup**

```bash
# Create cleanup script
cat > cleanup-redis.sh << 'EOF'
#!/bin/bash
# Delete results older than 1 hour
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} --scan --pattern "task:*:result" | while read key; do
  ttl=$(docker compose exec redis redis-cli -a ${REDIS_PASSWORD} TTL "$key")
  if [ "$ttl" -lt 0 ]; then
    docker compose exec redis redis-cli -a ${REDIS_PASSWORD} DEL "$key"
  fi
done
EOF

chmod +x cleanup-redis.sh

# Run periodically
crontab -e
# Add: 0 * * * * /path/to/cleanup-redis.sh
```

## Memory and CPU Issues

### High Memory Usage

**Symptoms:**
- Containers being OOM killed
- System running out of memory
- Swap usage high

**Diagnostic:**

```bash
# Check memory usage per container
docker stats --no-stream

# Check system memory
free -h

# Check container memory limits
docker compose config | grep memory

# Identify memory-heavy containers
docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}" | sort -k3 -nr
```

**Solutions:**

**1. Set Memory Limits**

```bash
# Edit docker-compose.yml
services:
  code-reviewer:
    deploy:
      resources:
        limits:
          memory: 2g
        reservations:
          memory: 1g

# Restart
docker compose down
docker compose up -d
```

**2. Reduce Agent Count**

```bash
# Scale down
docker compose up -d --scale code-reviewer=2  # Was 5

# Monitor memory
docker stats
```

**3. Fix Memory Leaks**

```python
# In agent code, ensure cleanup
class Agent:
    def process_task(self, task_data):
        try:
            result = self.call_llm(...)
            return result
        finally:
            # Clean up large objects
            del result
            import gc
            gc.collect()
```

**4. Use Swap**

```bash
# Add swap space (Linux)
sudo fallocate -l 8G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# Make permanent
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

### High CPU Usage

**Symptoms:**
- CPU at 100%
- Slow performance
- System unresponsive

**Diagnostic:**

```bash
# Check CPU usage per container
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}"

# Check host CPU
top

# Identify CPU-intensive processes
docker top code-reviewer
```

**Solutions:**

**1. Set CPU Limits**

```bash
# Edit docker-compose.yml
services:
  code-reviewer:
    deploy:
      resources:
        limits:
          cpus: '1.0'

# Restart
docker compose down
docker compose up -d
```

**2. Optimize Code**

```python
# Remove tight loops
# Add sleep in polling
def poll_queue(self):
    while self.running:
        task = self.pull_task()
        if not task:
            time.sleep(1)  # Prevent busy waiting
        else:
            self.process_task(task)
```

**3. Distribute Load**

```bash
# Add more machines
# Run agents on separate hosts
# Use Docker Swarm or Kubernetes
```

## Network Problems

### Connection Timeouts

**Symptoms:**
- "Connection timed out" errors
- Tasks failing intermittently
- Slow API responses

**Diagnostic:**

```bash
# Test connectivity
docker compose exec coordinator ping redis
docker compose exec coordinator nc -zv redis 6379

# Check DNS resolution
docker compose exec coordinator nslookup redis

# Test external connectivity (API)
docker compose exec code-reviewer curl -I https://api.anthropic.com
```

**Solutions:**

**1. Check Docker Network**

```bash
# Inspect network
docker network inspect goose-factory-network

# Recreate network
docker compose down
docker network rm goose-factory-network
docker compose up -d
```

**2. Increase Timeouts**

```bash
# In .env
TASK_TIMEOUT_SECONDS=600  # Was 300

# In agent code
self.redis_client = redis.Redis(
    host=config.REDIS_HOST,
    socket_timeout=30,  # Increase timeout
    socket_connect_timeout=30
)
```

**3. Check Firewall**

```bash
# Disable firewall temporarily to test
sudo ufw disable

# If this fixes it, add rules
sudo ufw allow 6379/tcp  # Redis
sudo ufw allow 8080/tcp  # Coordinator
sudo ufw enable
```

### DNS Resolution Issues

**Symptoms:**
- "Could not resolve host" errors
- Services can't find each other
- Random connection failures

**Diagnostic:**

```bash
# Test DNS from containers
docker compose exec coordinator nslookup redis
docker compose exec coordinator nslookup google.com

# Check Docker DNS
docker exec coordinator cat /etc/resolv.conf
```

**Solutions:**

**1. Use IP Addresses**

```bash
# Get Redis IP
docker inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' goose-factory-redis

# Use IP in .env instead of hostname
REDIS_HOST=172.18.0.2  # Use actual IP
```

**2. Configure Docker DNS**

```bash
# Edit /etc/docker/daemon.json
{
  "dns": ["8.8.8.8", "8.8.4.4"]
}

# Restart Docker
sudo systemctl restart docker

# Restart containers
docker compose down
docker compose up -d
```

**3. Use External DNS**

```yaml
# In docker-compose.yml
services:
  coordinator:
    dns:
      - 8.8.8.8
      - 8.8.4.4
```

### SSL/TLS Errors

**Symptoms:**
- "SSL certificate verification failed"
- "Connection reset by peer"
- API calls failing

**Diagnostic:**

```bash
# Test SSL connection
docker compose exec code-reviewer curl -v https://api.anthropic.com

# Check certificates
docker compose exec code-reviewer openssl s_client -connect api.anthropic.com:443
```

**Solutions:**

**1. Update CA Certificates**

```bash
# In Dockerfile, add:
RUN apt-get update && apt-get install -y ca-certificates
RUN update-ca-certificates

# Rebuild
docker compose build code-reviewer
docker compose up -d code-reviewer
```

**2. Disable SSL Verification (Development Only)**

```python
# In agent code (DEVELOPMENT ONLY)
import urllib3
urllib3.disable_warnings()

import httpx
client = httpx.Client(verify=False)
```

**3. Use HTTP Proxy**

```bash
# If behind corporate proxy
# In docker-compose.yml:
services:
  code-reviewer:
    environment:
      - HTTP_PROXY=http://proxy.company.com:8080
      - HTTPS_PROXY=http://proxy.company.com:8080
```

## Debugging Techniques

### Enable Debug Logging

```bash
# In .env
LOG_LEVEL=DEBUG
COORDINATOR_LOG_LEVEL=DEBUG

# Restart services
docker compose restart

# View debug logs
docker compose logs -f coordinator | grep DEBUG
```

### Interactive Debugging

**1. Attach to Running Container**

```bash
# Start bash in container
docker compose exec code-reviewer bash

# Or for running process
docker attach goose-factory-code-reviewer
```

**2. Python Debugger**

```python
# In agent.py, add breakpoint
def process_task(self, task_data):
    import pdb; pdb.set_trace()  # Debugger will pause here
    ...

# Run container interactively
docker compose run --rm code-reviewer python agent.py
```

**3. Remote Debugging**

```python
# Install debugpy
# pip install debugpy

# In agent.py
import debugpy
debugpy.listen(("0.0.0.0", 5678))
print("Waiting for debugger...")
debugpy.wait_for_client()

# In docker-compose.yml
services:
  code-reviewer:
    ports:
      - "5678:5678"

# Connect from VS Code or PyCharm
```

### Network Debugging

```bash
# Capture network traffic
docker compose exec coordinator tcpdump -i any -w /tmp/capture.pcap

# Copy to host
docker compose cp coordinator:/tmp/capture.pcap ./

# Analyze with Wireshark
wireshark capture.pcap
```

### Redis Debugging

```bash
# Monitor Redis commands
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} MONITOR

# Profile slow queries
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} SLOWLOG GET 10

# Check Redis info
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} INFO all
```

### Performance Profiling

**Python Profiling:**

```python
# In agent.py
import cProfile
import pstats

def profile_task_processing():
    profiler = cProfile.Profile()
    profiler.enable()

    # Run task
    self.process_task(task_data)

    profiler.disable()
    stats = pstats.Stats(profiler)
    stats.sort_stats('cumulative')
    stats.print_stats(20)

# Run
python -m cProfile -o profile.stats agent.py

# Analyze
python -c "import pstats; p = pstats.Stats('profile.stats'); p.sort_stats('cumulative'); p.print_stats(20)"
```

**Memory Profiling:**

```python
# Install memory_profiler
# pip install memory_profiler

# In agent.py
from memory_profiler import profile

@profile
def process_task(self, task_data):
    ...

# Run
python -m memory_profiler agent.py
```

## Log Analysis

### Centralized Logging

**Set up log aggregation:**

```bash
# Using Loki + Promtail (optional)
# Add to docker-compose.yml:

services:
  loki:
    image: grafana/loki:latest
    ports:
      - "3100:3100"

  promtail:
    image: grafana/promtail:latest
    volumes:
      - /var/lib/docker/containers:/var/lib/docker/containers:ro
      - ./monitoring/promtail/config.yml:/etc/promtail/config.yml
```

### Log Parsing

**Extract errors:**

```bash
# Get all errors from last hour
docker compose logs --since=1h 2>&1 | grep -i error > errors.log

# Count errors by type
docker compose logs --since=1h 2>&1 | grep -i error | sort | uniq -c | sort -nr

# Find specific error
docker compose logs | grep "rate limit exceeded"
```

**Analyze structured logs:**

```bash
# Extract JSON logs
docker compose logs coordinator --since=1h | grep -o '{.*}' | jq .

# Filter by event type
docker compose logs coordinator --since=1h | grep -o '{.*}' | jq 'select(.event=="task_completed")'

# Calculate average duration
docker compose logs coordinator --since=1h | grep -o '{.*}' | jq -r 'select(.event=="task_completed") | .duration' | awk '{sum+=$1; n++} END {print sum/n}'
```

### Log Monitoring

**Tail multiple services:**

```bash
# All services
docker compose logs -f

# Specific services
docker compose logs -f coordinator code-reviewer redis

# Filter by pattern
docker compose logs -f | grep -i error

# With timestamps
docker compose logs -f --timestamps
```

## FAQ

### Q: Why are my tasks stuck in "queued" status?

**A:** Check if agents are running:

```bash
docker compose ps code-reviewer
docker compose logs code-reviewer
```

If agents crashed, restart them:

```bash
docker compose restart code-reviewer
```

### Q: How do I reset the entire system?

**A:** Complete reset:

```bash
# Stop all services
docker compose down

# Remove all volumes (WARNING: deletes all data)
docker compose down -v

# Remove all images
docker compose down --rmi all

# Start fresh
docker compose up -d --build
```

### Q: Can I use OpenAI instead of Anthropic?

**A:** Yes, modify agent code to use OpenAI:

```python
from openai import OpenAI

client = OpenAI(api_key=os.getenv("OPENAI_API_KEY"))

response = client.chat.completions.create(
    model="gpt-4",
    messages=[
        {"role": "system", "content": system_prompt},
        {"role": "user", "content": task_prompt}
    ]
)
```

### Q: How do I backup my data?

**A:** Backup Redis data:

```bash
# Trigger save
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} SAVE

# Copy RDB file
docker compose cp redis:/data/dump.rdb ./backup-$(date +%Y%m%d).rdb

# Backup configs
tar -czf config-backup-$(date +%Y%m%d).tar.gz .env agents/ coordinator/ docker-compose*.yml
```

### Q: How do I monitor costs in real-time?

**A:** Use Grafana Cost Tracking dashboard:

```bash
open http://localhost:3000
# Navigate to Cost Tracking dashboard
# View real-time costs by agent type
```

Or query Prometheus:

```bash
curl http://localhost:8080/metrics | grep agent_cost_usd_total
```

### Q: Can I run this without Docker?

**A:** Yes, but not recommended. Manual setup:

```bash
# 1. Install Redis
sudo apt-get install redis-server

# 2. Install Python dependencies
cd coordinator && pip install -r requirements.txt
cd ../agents/code-reviewer && pip install -r requirements.txt

# 3. Start Redis
redis-server

# 4. Start Coordinator
cd coordinator && python app.py

# 5. Start Agents
cd agents/code-reviewer && python agent.py
```

### Q: How do I upgrade to a new version?

**A:** Upgrade procedure:

```bash
# 1. Backup data
./backup-redis.sh

# 2. Pull latest code
git pull origin main

# 3. Rebuild images
docker compose build --no-cache

# 4. Restart services
docker compose down
docker compose up -d

# 5. Verify health
curl http://localhost:8080/health
```

### Q: Why is my agent using so much memory?

**A:** Common causes:

1. Large prompts/responses - reduce max_tokens
2. Memory leak - restart agent
3. Too many concurrent tasks - set memory limits

```bash
# Check memory usage
docker stats code-reviewer

# Set limits
# In docker-compose.yml:
# resources:
#   limits:
#     memory: 2g
```

### Q: How do I add authentication to the API?

**A:** Enable API key authentication:

```bash
# In .env
API_KEY_ENABLED=true
API_KEY=$(openssl rand -hex 32)

# Restart coordinator
docker compose restart coordinator

# Use API key in requests
curl -H "X-API-Key: ${API_KEY}" http://localhost:8080/api/v1/tasks
```

### Q: Can I run agents on different machines?

**A:** Yes, use remote Redis:

```bash
# On agent machine:
# In .env
REDIS_HOST=192.168.1.100  # IP of Redis server
REDIS_PORT=6379
REDIS_PASSWORD=your_password

# Start only agents
docker compose up -d code-reviewer test-generator documentation-writer
```

### Q: How do I test without using real API credits?

**A:** Use mock LLM responses:

```bash
# In .env
TEST_MODE=true
TEST_MOCK_LLM_API=true

# Or use local LLM (Ollama)
# Install Ollama: https://ollama.ai
# Update agent code to use Ollama instead of Anthropic
```

---

**Still Having Issues?**

1. Check [SETUP.md](SETUP.md) for deployment guides
2. Review [ARCHITECTURE.md](ARCHITECTURE.md) for system design
3. See [AGENT_GUIDE.md](AGENT_GUIDE.md) for agent development
4. Open a GitHub issue with diagnostic output

**Diagnostic Commands to Include in Bug Reports:**

```bash
# Run these and include output
docker --version
docker compose version
docker compose ps
docker compose logs --tail=100
curl http://localhost:8080/health
docker stats --no-stream
```

**Last Updated**: 2025-10-29
**Version**: 1.0.0
