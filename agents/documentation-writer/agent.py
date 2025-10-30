"""
Code Reviewer Agent

Pulls code review tasks from Redis queue, processes them, and returns results.
"""

import os
import sys
import json
import time
import signal
from typing import Dict, Any, Optional
from datetime import datetime

import redis
import yaml
import structlog
from anthropic import Anthropic
from prometheus_client import Counter, Histogram, start_http_server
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
class AgentConfig:
    """Agent configuration from environment"""
    REDIS_HOST = os.getenv("REDIS_HOST", "redis")
    REDIS_PORT = int(os.getenv("REDIS_PORT", 6379))
    REDIS_PASSWORD = os.getenv("REDIS_PASSWORD", "")

    AGENT_TYPE = os.getenv("AGENT_TYPE", "code-reviewer")
    AGENT_MODEL = os.getenv("AGENT_MODEL", "claude-sonnet-4.5")
    AGENT_TEMPERATURE = float(os.getenv("AGENT_TEMPERATURE", 0.7))
    AGENT_MAX_TOKENS = int(os.getenv("AGENT_MAX_TOKENS", 4096))

    TASK_QUEUE = os.getenv("TASK_QUEUE", "code_review_tasks")
    RESULT_QUEUE = os.getenv("RESULT_QUEUE", "code_review_results")

    AGENT_POLL_INTERVAL = int(os.getenv("AGENT_POLL_INTERVAL", 1))

    ANTHROPIC_API_KEY = os.getenv("ANTHROPIC_API_KEY")

config = AgentConfig()

# ===========================================
# Prometheus Metrics
# ===========================================
task_counter = Counter(
    'agent_tasks_processed_total',
    'Total tasks processed',
    ['agent_type', 'status']
)

task_duration = Histogram(
    'agent_task_duration_seconds',
    'Task processing duration',
    ['agent_type']
)

token_counter = Counter(
    'agent_tokens_used_total',
    'Total tokens used',
    ['agent_type', 'token_type']
)

cost_counter = Counter(
    'agent_cost_usd_total',
    'Total API cost in USD',
    ['agent_type']
)

# ===========================================
# Agent Base Class
# ===========================================
class BaseAgent:
    """Base agent class for all agent types"""

    def __init__(self):
        self.agent_type = config.AGENT_TYPE
        self.running = True

        # Initialize Redis
        self.redis_client = redis.Redis(
            host=config.REDIS_HOST,
            port=config.REDIS_PORT,
            password=config.REDIS_PASSWORD,
            decode_responses=True
        )

        # Initialize Anthropic client
        self.anthropic = Anthropic(api_key=config.ANTHROPIC_API_KEY)

        # Load configuration
        self.load_config()

        # Load prompts
        self.load_prompts()

        # Set up signal handlers
        signal.signal(signal.SIGTERM, self.handle_shutdown)
        signal.signal(signal.SIGINT, self.handle_shutdown)

        logger.info(
            "agent_initialized",
            agent_type=self.agent_type,
            model=config.AGENT_MODEL,
            queue=config.TASK_QUEUE
        )

    def load_config(self):
        """Load agent configuration from YAML"""
        try:
            with open("config.yaml", "r") as f:
                self.agent_config = yaml.safe_load(f)
        except FileNotFoundError:
            logger.warning("config_file_not_found", using="defaults")
            self.agent_config = {}

    def load_prompts(self):
        """Load prompt templates"""
        try:
            with open("prompts/system.md", "r") as f:
                self.system_prompt = f.read()

            with open("prompts/task.md", "r") as f:
                self.task_template = f.read()

            logger.info("prompts_loaded")
        except FileNotFoundError as e:
            logger.error("prompt_file_not_found", error=str(e))
            self.system_prompt = "You are a helpful AI assistant."
            self.task_template = "{{task_description}}"

    def handle_shutdown(self, signum, frame):
        """Handle graceful shutdown"""
        logger.info("shutdown_signal_received", signal=signum)
        self.running = False

    @retry(stop=stop_after_attempt(3), wait=wait_exponential(min=1, max=10))
    def pull_task(self) -> Optional[Dict]:
        """Pull task from Redis queue"""
        try:
            # BLPOP with timeout
            result = self.redis_client.blpop(config.TASK_QUEUE, timeout=config.AGENT_POLL_INTERVAL)

            if result:
                queue_name, task_json = result
                task_data = json.loads(task_json)

                # Update task status
                self.redis_client.hset(
                    f"task:{task_data['task_id']}",
                    "status",
                    "processing"
                )
                self.redis_client.hset(
                    f"task:{task_data['task_id']}",
                    "started_at",
                    datetime.utcnow().isoformat()
                )

                logger.info("task_pulled", task_id=task_data["task_id"])
                return task_data

            return None

        except Exception as e:
            logger.error("task_pull_error", error=str(e))
            return None

    def process_task(self, task_data: Dict) -> Dict:
        """Process a code review task"""
        task_id = task_data["task_id"]
        start_time = time.time()

        try:
            # Extract input data
            input_data = task_data.get("input", {})
            file_path = input_data.get("file_path", "unknown")
            code_content = input_data.get("content", "")
            language = self.detect_language(file_path)
            context = input_data.get("context", "")

            # Format the task prompt
            task_prompt = self.format_task_prompt(
                file_path=file_path,
                language=language,
                code_content=code_content,
                context=context
            )

            logger.info(
                "processing_task",
                task_id=task_id,
                file_path=file_path,
                language=language,
                code_length=len(code_content)
            )

            # Call Claude API
            response = self.anthropic.messages.create(
                model=config.AGENT_MODEL,
                max_tokens=config.AGENT_MAX_TOKENS,
                temperature=config.AGENT_TEMPERATURE,
                system=self.system_prompt,
                messages=[
                    {
                        "role": "user",
                        "content": task_prompt
                    }
                ]
            )

            # Extract result
            result_content = response.content[0].text

            # Try to parse as JSON
            try:
                result = json.loads(result_content)
            except json.JSONDecodeError:
                # If not JSON, wrap in structure
                result = {
                    "summary": "Code review completed",
                    "content": result_content
                }

            # Calculate metrics
            duration = time.time() - start_time
            input_tokens = response.usage.input_tokens
            output_tokens = response.usage.output_tokens

            # Calculate cost (Claude Sonnet 4.5 pricing)
            cost = (input_tokens / 1_000_000 * 3.0) + (output_tokens / 1_000_000 * 15.0)

            # Update Prometheus metrics
            task_counter.labels(agent_type=self.agent_type, status="success").inc()
            task_duration.labels(agent_type=self.agent_type).observe(duration)
            token_counter.labels(agent_type=self.agent_type, token_type="input").inc(input_tokens)
            token_counter.labels(agent_type=self.agent_type, token_type="output").inc(output_tokens)
            cost_counter.labels(agent_type=self.agent_type).inc(cost)

            logger.info(
                "task_completed",
                task_id=task_id,
                duration=duration,
                input_tokens=input_tokens,
                output_tokens=output_tokens,
                cost_usd=cost
            )

            return {
                "status": "success",
                "result": result,
                "metrics": {
                    "duration_seconds": duration,
                    "input_tokens": input_tokens,
                    "output_tokens": output_tokens,
                    "cost_usd": round(cost, 4)
                }
            }

        except Exception as e:
            duration = time.time() - start_time
            task_counter.labels(agent_type=self.agent_type, status="error").inc()

            logger.error(
                "task_processing_error",
                task_id=task_id,
                error=str(e),
                duration=duration
            )

            return {
                "status": "error",
                "error": str(e),
                "metrics": {
                    "duration_seconds": duration
                }
            }

    def format_task_prompt(self, file_path: str, language: str, code_content: str, context: str) -> str:
        """Format the task prompt with actual values"""
        prompt = self.task_template.replace("{{file_path}}", file_path)
        prompt = prompt.replace("{{language}}", language)
        prompt = prompt.replace("{{code_content}}", code_content)
        prompt = prompt.replace("{{loc}}", str(len(code_content.split("\n"))))

        # Handle conditional context
        if context:
            prompt = prompt.replace("{{#if context}}", "")
            prompt = prompt.replace("{{/if}}", "")
            prompt = prompt.replace("{{context}}", context)
            prompt = prompt.replace("{{else}}", "")
            prompt = prompt.replace("No additional context provided.", "")
        else:
            # Remove the if block and keep the else content
            import re
            prompt = re.sub(r'{{#if context}}.*?{{else}}', '', prompt, flags=re.DOTALL)
            prompt = prompt.replace("{{/if}}", "")

        return prompt

    def detect_language(self, file_path: str) -> str:
        """Detect programming language from file extension"""
        ext_map = {
            ".py": "python",
            ".js": "javascript",
            ".ts": "typescript",
            ".java": "java",
            ".go": "go",
            ".rs": "rust",
            ".rb": "ruby",
            ".php": "php",
            ".cpp": "cpp",
            ".c": "c",
            ".cs": "csharp",
            ".swift": "swift",
            ".kt": "kotlin",
        }

        for ext, lang in ext_map.items():
            if file_path.endswith(ext):
                return lang

        return "text"

    @retry(stop=stop_after_attempt(3), wait=wait_exponential(min=1, max=10))
    def push_result(self, task_id: str, result: Dict):
        """Push result back to Redis"""
        try:
            # Store result
            result_key = f"task:{task_id}:result"
            self.redis_client.setex(
                result_key,
                3600,  # 1 hour TTL
                json.dumps(result)
            )

            # Update task status
            self.redis_client.hset(
                f"task:{task_id}",
                "status",
                result["status"]
            )
            self.redis_client.hset(
                f"task:{task_id}",
                "completed_at",
                datetime.utcnow().isoformat()
            )

            if result["status"] == "error":
                self.redis_client.hset(
                    f"task:{task_id}",
                    "error",
                    result.get("error", "Unknown error")
                )

            logger.info("result_pushed", task_id=task_id, status=result["status"])

        except Exception as e:
            logger.error("result_push_error", task_id=task_id, error=str(e))
            raise

    def run(self):
        """Main agent loop"""
        logger.info("agent_started", agent_type=self.agent_type)

        # Start Prometheus metrics server
        start_http_server(8000)
        logger.info("metrics_server_started", port=8000)

        while self.running:
            try:
                # Pull task from queue
                task_data = self.pull_task()

                if task_data:
                    # Process task
                    result = self.process_task(task_data)

                    # Push result
                    self.push_result(task_data["task_id"], result)

                else:
                    # No task available, wait
                    time.sleep(config.AGENT_POLL_INTERVAL)

            except KeyboardInterrupt:
                logger.info("keyboard_interrupt")
                break

            except Exception as e:
                logger.error("agent_loop_error", error=str(e))
                time.sleep(5)  # Wait before retrying

        logger.info("agent_stopped")

# ===========================================
# Main Entry Point
# ===========================================
if __name__ == "__main__":
    agent = BaseAgent()

    try:
        agent.run()
    except Exception as e:
        logger.error("agent_fatal_error", error=str(e))
        sys.exit(1)
