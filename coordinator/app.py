"""
Goose Multi-Agent Factory - Coordinator Service

Central orchestration service for managing AI agent tasks via Redis queues.
"""

import os
import json
import time
import uuid
from typing import Dict, List, Optional, Any
from datetime import datetime, timedelta
from contextlib import asynccontextmanager

import redis
import structlog
from fastapi import FastAPI, HTTPException, BackgroundTasks, Depends
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from prometheus_client import Counter, Histogram, Gauge, generate_latest, CONTENT_TYPE_LATEST
from fastapi.responses import Response
from tenacity import retry, stop_after_attempt, wait_exponential

# Configure structured logging
structlog.configure(
    processors=[
        structlog.processors.TimeStamper(fmt="iso"),
        structlog.processors.add_log_level,
        structlog.processors.JSONRenderer()
    ]
)
logger = structlog.get_logger()

# ===========================================
# Configuration
# ===========================================
class Settings:
    """Application settings from environment variables"""
    REDIS_HOST = os.getenv("REDIS_HOST", "redis")
    REDIS_PORT = int(os.getenv("REDIS_PORT", 6379))
    REDIS_PASSWORD = os.getenv("REDIS_PASSWORD", "")

    TASK_TIMEOUT_SECONDS = int(os.getenv("TASK_TIMEOUT_SECONDS", 300))
    TASK_MAX_RETRIES = int(os.getenv("TASK_MAX_RETRIES", 3))
    TASK_RETRY_BACKOFF = int(os.getenv("TASK_RETRY_BACKOFF_SECONDS", 5))

    COST_TRACKING_ENABLED = os.getenv("COST_TRACKING_ENABLED", "true").lower() == "true"
    COST_PER_1M_INPUT_TOKENS = float(os.getenv("COST_PER_1M_INPUT_TOKENS", 3.0))
    COST_PER_1M_OUTPUT_TOKENS = float(os.getenv("COST_PER_1M_OUTPUT_TOKENS", 15.0))

    DLQ_ENABLED = os.getenv("DLQ_ENABLED", "true").lower() == "true"
    DLQ_MAX_TASKS = int(os.getenv("DLQ_MAX_TASKS", 1000))

settings = Settings()

# ===========================================
# Prometheus Metrics
# ===========================================
task_counter = Counter(
    'agent_tasks_total',
    'Total number of tasks processed',
    ['agent_type', 'status']
)

task_duration = Histogram(
    'agent_task_duration_seconds',
    'Task processing duration in seconds',
    ['agent_type']
)

task_errors = Counter(
    'agent_errors_total',
    'Total number of failed tasks',
    ['agent_type', 'error_type']
)

api_cost = Counter(
    'agent_api_cost_dollars',
    'LLM API costs in USD',
    ['agent_type']
)

queue_length = Gauge(
    'redis_queue_length',
    'Current queue length',
    ['queue_name']
)

active_tasks = Gauge(
    'agent_active_tasks',
    'Currently active tasks',
    ['agent_type']
)

# ===========================================
# Redis Connection
# ===========================================
class RedisClient:
    """Redis client wrapper with connection pooling"""

    def __init__(self):
        self.pool = redis.ConnectionPool(
            host=settings.REDIS_HOST,
            port=settings.REDIS_PORT,
            password=settings.REDIS_PASSWORD,
            decode_responses=True,
            max_connections=50
        )
        self.client = redis.Redis(connection_pool=self.pool)

    @retry(stop=stop_after_attempt(3), wait=wait_exponential(min=1, max=10))
    def push_task(self, queue_name: str, task_data: dict) -> str:
        """Push task to Redis queue"""
        task_id = task_data["task_id"]

        # Store task metadata
        self.client.hset(f"task:{task_id}", mapping={
            "status": "queued",
            "created_at": datetime.utcnow().isoformat(),
            "agent_type": task_data["agent_type"],
            "priority": task_data.get("priority", "normal"),
            "retry_count": 0
        })

        # Push to queue
        self.client.rpush(queue_name, json.dumps(task_data))

        # Set expiration for task metadata (24 hours)
        self.client.expire(f"task:{task_id}", 86400)

        logger.info("task_queued", task_id=task_id, queue=queue_name)
        return task_id

    def get_task_status(self, task_id: str) -> Optional[Dict]:
        """Get task status and result"""
        task_data = self.client.hgetall(f"task:{task_id}")
        if not task_data:
            return None

        # Try to get result
        result = self.client.get(f"task:{task_id}:result")
        if result:
            task_data["result"] = json.loads(result)

        return task_data

    def get_queue_length(self, queue_name: str) -> int:
        """Get current queue length"""
        return self.client.llen(queue_name)

    def get_all_queues(self) -> List[Dict]:
        """Get status of all known queues"""
        queues = [
            "code_review_tasks",
            "test_generation_tasks",
            "documentation_tasks"
        ]

        result = []
        for queue in queues:
            length = self.get_queue_length(queue)
            result.append({
                "name": queue,
                "length": length,
                "agent_type": queue.replace("_tasks", "").replace("_", "-")
            })

            # Update Prometheus metric
            queue_length.labels(queue_name=queue).set(length)

        return result

    def push_to_dlq(self, task_data: dict, error: str):
        """Push failed task to dead letter queue"""
        if not settings.DLQ_ENABLED:
            return

        dlq_entry = {
            "task_id": task_data["task_id"],
            "task_data": task_data,
            "error": error,
            "failed_at": datetime.utcnow().isoformat()
        }

        self.client.rpush("dead_letter_queue", json.dumps(dlq_entry))

        # Trim DLQ to max size
        current_size = self.client.llen("dead_letter_queue")
        if current_size > settings.DLQ_MAX_TASKS:
            self.client.ltrim("dead_letter_queue", -settings.DLQ_MAX_TASKS, -1)

        logger.warning("task_moved_to_dlq", task_id=task_data["task_id"], error=error)

# Global Redis client
redis_client: Optional[RedisClient] = None

def get_redis() -> RedisClient:
    """Dependency injection for Redis client"""
    if redis_client is None:
        raise HTTPException(status_code=500, detail="Redis not initialized")
    return redis_client

# ===========================================
# Pydantic Models
# ===========================================
class TaskInput(BaseModel):
    """Task input model"""
    type: str = Field(..., description="Task type: code_review, test_generation, or documentation")
    input: Dict[str, Any] = Field(..., description="Task-specific input data")
    priority: str = Field("normal", description="Task priority: high, normal, or low")
    metadata: Optional[Dict[str, Any]] = Field(None, description="Optional metadata")

class TaskResponse(BaseModel):
    """Task response model"""
    task_id: str
    status: str
    queue: str
    created_at: str
    message: str

class TaskStatus(BaseModel):
    """Task status model"""
    task_id: str
    status: str
    agent_type: str
    created_at: str
    completed_at: Optional[str] = None
    result: Optional[Dict] = None
    error: Optional[str] = None
    retry_count: int = 0

class AgentInfo(BaseModel):
    """Agent information model"""
    agent_type: str
    queue_name: str
    queue_length: int
    active_tasks: int
    total_processed: int
    error_rate: float

class SystemHealth(BaseModel):
    """System health model"""
    status: str
    timestamp: str
    redis_connected: bool
    queues: List[Dict]
    total_tasks_pending: int

# ===========================================
# Application Lifecycle
# ===========================================
@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application startup and shutdown"""
    global redis_client

    # Startup
    logger.info("coordinator_starting")
    redis_client = RedisClient()

    # Test Redis connection
    try:
        redis_client.client.ping()
        logger.info("redis_connected")
    except Exception as e:
        logger.error("redis_connection_failed", error=str(e))
        raise

    yield

    # Shutdown
    logger.info("coordinator_shutting_down")
    redis_client.client.close()

# ===========================================
# FastAPI Application
# ===========================================
app = FastAPI(
    title="Goose Multi-Agent Factory",
    description="Production-ready AI agent orchestration system",
    version="1.0.0",
    lifespan=lifespan
)

# ===========================================
# API Endpoints
# ===========================================

@app.get("/")
async def root():
    """Root endpoint"""
    return {
        "service": "Goose Multi-Agent Factory",
        "version": "1.0.0",
        "status": "running",
        "documentation": "/docs"
    }

@app.get("/health", response_model=SystemHealth)
async def health_check(redis: RedisClient = Depends(get_redis)):
    """Health check endpoint"""
    try:
        redis.client.ping()
        redis_connected = True
    except:
        redis_connected = False

    queues = redis.get_all_queues()
    total_pending = sum(q["length"] for q in queues)

    return SystemHealth(
        status="healthy" if redis_connected else "unhealthy",
        timestamp=datetime.utcnow().isoformat(),
        redis_connected=redis_connected,
        queues=queues,
        total_tasks_pending=total_pending
    )

@app.post("/api/v1/tasks", response_model=TaskResponse)
async def submit_task(
    task: TaskInput,
    redis: RedisClient = Depends(get_redis)
):
    """
    Submit a new task to the appropriate agent queue

    Supported task types:
    - code_review: Review code quality and suggest improvements
    - test_generation: Generate unit tests for code
    - documentation: Create or update documentation
    """
    # Validate task type
    valid_types = {
        "code_review": "code_review_tasks",
        "test_generation": "test_generation_tasks",
        "documentation": "documentation_tasks"
    }

    if task.type not in valid_types:
        raise HTTPException(
            status_code=400,
            detail=f"Invalid task type. Must be one of: {', '.join(valid_types.keys())}"
        )

    # Generate task ID
    task_id = str(uuid.uuid4())

    # Prepare task data
    task_data = {
        "task_id": task_id,
        "agent_type": task.type.replace("_", "-"),
        "input": task.input,
        "priority": task.priority,
        "metadata": task.metadata or {},
        "created_at": datetime.utcnow().isoformat(),
        "timeout_seconds": settings.TASK_TIMEOUT_SECONDS
    }

    # Push to appropriate queue
    queue_name = valid_types[task.type]
    redis.push_task(queue_name, task_data)

    # Update metrics
    task_counter.labels(agent_type=task_data["agent_type"], status="queued").inc()
    active_tasks.labels(agent_type=task_data["agent_type"]).inc()

    logger.info(
        "task_submitted",
        task_id=task_id,
        task_type=task.type,
        queue=queue_name
    )

    return TaskResponse(
        task_id=task_id,
        status="queued",
        queue=queue_name,
        created_at=task_data["created_at"],
        message=f"Task successfully queued for {task.type}"
    )

@app.get("/api/v1/tasks/{task_id}", response_model=TaskStatus)
async def get_task(
    task_id: str,
    redis: RedisClient = Depends(get_redis)
):
    """Get task status and result"""
    task_data = redis.get_task_status(task_id)

    if not task_data:
        raise HTTPException(status_code=404, detail="Task not found")

    return TaskStatus(
        task_id=task_id,
        status=task_data.get("status", "unknown"),
        agent_type=task_data.get("agent_type", "unknown"),
        created_at=task_data.get("created_at", ""),
        completed_at=task_data.get("completed_at"),
        result=task_data.get("result"),
        error=task_data.get("error"),
        retry_count=int(task_data.get("retry_count", 0))
    )

@app.get("/api/v1/agents", response_model=List[AgentInfo])
async def list_agents(redis: RedisClient = Depends(get_redis)):
    """List all agents and their status"""
    queues = redis.get_all_queues()

    agents = []
    for queue in queues:
        agent_type = queue["agent_type"]

        # Get metrics from Prometheus (simplified - would query actual metrics)
        agents.append(AgentInfo(
            agent_type=agent_type,
            queue_name=queue["name"],
            queue_length=queue["length"],
            active_tasks=0,  # Would be populated from actual metrics
            total_processed=0,  # Would be populated from actual metrics
            error_rate=0.0  # Would be populated from actual metrics
        ))

    return agents

@app.get("/api/v1/metrics")
async def metrics():
    """Prometheus metrics endpoint"""
    return Response(
        content=generate_latest(),
        media_type=CONTENT_TYPE_LATEST
    )

@app.get("/api/v1/queues")
async def list_queues(redis: RedisClient = Depends(get_redis)):
    """List all queues and their status"""
    return redis.get_all_queues()

@app.post("/api/v1/agents/{agent_type}/scale")
async def scale_agent(agent_type: str, replicas: int):
    """
    Scale agent instances (placeholder for orchestration integration)

    In production, this would integrate with Docker Swarm or Kubernetes
    """
    if replicas < 0:
        raise HTTPException(status_code=400, detail="Replicas must be >= 0")

    logger.info("scale_request", agent_type=agent_type, replicas=replicas)

    return {
        "agent_type": agent_type,
        "requested_replicas": replicas,
        "message": "Scale request logged. Manual scaling required via Docker Compose."
    }

@app.delete("/api/v1/tasks/{task_id}")
async def cancel_task(
    task_id: str,
    redis: RedisClient = Depends(get_redis)
):
    """Cancel a pending task"""
    task_data = redis.get_task_status(task_id)

    if not task_data:
        raise HTTPException(status_code=404, detail="Task not found")

    if task_data.get("status") != "queued":
        raise HTTPException(
            status_code=400,
            detail=f"Cannot cancel task in status: {task_data.get('status')}"
        )

    # Update task status
    redis.client.hset(f"task:{task_id}", "status", "cancelled")

    logger.info("task_cancelled", task_id=task_id)

    return {"task_id": task_id, "status": "cancelled"}

# ===========================================
# Error Handlers
# ===========================================
@app.exception_handler(HTTPException)
async def http_exception_handler(request, exc):
    """Handle HTTP exceptions"""
    logger.error(
        "http_error",
        status_code=exc.status_code,
        detail=exc.detail,
        path=request.url.path
    )
    return JSONResponse(
        status_code=exc.status_code,
        content={"error": exc.detail, "status_code": exc.status_code}
    )

@app.exception_handler(Exception)
async def general_exception_handler(request, exc):
    """Handle general exceptions"""
    logger.error(
        "internal_error",
        error=str(exc),
        path=request.url.path,
        exc_info=True
    )
    return JSONResponse(
        status_code=500,
        content={"error": "Internal server error", "status_code": 500}
    )

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8080)
