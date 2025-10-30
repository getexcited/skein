# Agent Development Guide

Complete guide for creating custom agents in the Goose Multi-Agent Factory.

## Table of Contents

- [Agent Architecture Overview](#agent-architecture-overview)
- [Creating Your First Agent](#creating-your-first-agent)
- [Configuration Reference](#configuration-reference)
- [Prompt Engineering](#prompt-engineering)
- [Testing Agents](#testing-agents)
- [Integration Guide](#integration-guide)
- [Example Implementations](#example-implementations)
- [Best Practices](#best-practices)
- [Advanced Topics](#advanced-topics)

## Agent Architecture Overview

### What is an Agent?

An agent is a containerized service that:
1. Pulls tasks from a dedicated Redis queue
2. Processes tasks using Claude (or other LLMs)
3. Returns structured results
4. Reports metrics to Prometheus
5. Handles errors gracefully

### Agent Lifecycle

```
┌─────────────────────────────────────────────────────────┐
│                    AGENT LIFECYCLE                       │
└─────────────────────────────────────────────────────────┘

1. INITIALIZATION
   ├── Load config.yaml
   ├── Connect to Redis
   ├── Initialize LLM client
   ├── Load prompt templates
   └── Start metrics server

2. POLLING LOOP
   ├── BLPOP from task queue (blocking)
   ├── Update task status → "processing"
   └── If task found → Go to step 3
       If no task → Wait and retry

3. TASK PROCESSING
   ├── Parse task input
   ├── Format prompt with task data
   ├── Call LLM API
   ├── Parse response
   ├── Validate output
   └── Calculate metrics (tokens, cost, duration)

4. RESULT STORAGE
   ├── Store result in Redis with TTL
   ├── Update task status → "completed" or "error"
   └── Record metrics (Prometheus)

5. ERROR HANDLING
   ├── On failure: Retry with backoff (3x)
   ├── Move to dead letter queue if all retries fail
   ├── Log error details
   └── Continue polling

6. SHUTDOWN
   ├── On SIGTERM/SIGINT
   ├── Complete current task
   ├── Close connections
   └── Exit gracefully
```

### Directory Structure

```
agents/
└── your-agent-name/
    ├── Dockerfile              # Container definition
    ├── agent.py                # Main agent code
    ├── config.yaml             # Agent configuration
    ├── requirements.txt        # Python dependencies
    └── prompts/
        ├── system.md           # System prompt
        └── task.md             # Task prompt template
```

## Creating Your First Agent

Let's create a "Security Auditor" agent that analyzes code for security vulnerabilities.

### Step 1: Create Directory Structure

```bash
# From project root
cd agents
mkdir security-auditor
cd security-auditor

# Create subdirectories
mkdir prompts
```

### Step 2: Create Configuration File

Create `config.yaml`:

```yaml
agent:
  name: "security-auditor"
  description: "Analyzes code for security vulnerabilities and compliance issues"
  version: "1.0.0"

model:
  provider: "anthropic"
  name: "claude-sonnet-4.5"
  temperature: 0.2               # Lower temperature for consistent security analysis
  max_tokens: 8192               # Larger context for detailed reports

redis:
  queue_name: "security_audit_tasks"
  result_queue: "security_audit_results"
  poll_interval: 1               # Seconds between queue checks

prompts:
  system: "./prompts/system.md"
  task_template: "./prompts/task.md"

audit_categories:
  - injection_attacks
  - authentication_issues
  - authorization_flaws
  - cryptography_weaknesses
  - data_exposure
  - security_misconfiguration
  - vulnerable_dependencies
  - business_logic_flaws

output_format:
  type: "structured"
  include_severity: true         # Critical, High, Medium, Low
  include_cwe_ids: true          # Common Weakness Enumeration IDs
  include_remediation: true      # Fix recommendations
  include_code_snippets: true

compliance:
  frameworks:
    - OWASP_TOP_10
    - CWE_TOP_25
    - PCI_DSS
    - SOC2

metrics:
  enabled: true
  track_processing_time: true
  track_token_usage: true
  track_cost: true
  track_vulnerabilities_found: true
```

### Step 3: Create System Prompt

Create `prompts/system.md`:

```markdown
# Security Auditor Agent

You are an expert security auditor specializing in application security, with deep knowledge of:

- OWASP Top 10 vulnerabilities
- Common Weakness Enumeration (CWE)
- Secure coding practices across multiple languages
- Attack vectors and exploitation techniques
- Security frameworks (PCI DSS, SOC2, HIPAA)
- Cryptography and secure communication
- Authentication and authorization best practices

## Your Role

Analyze code for security vulnerabilities with the precision of a security researcher and the clarity of a technical writer.

## Analysis Approach

1. **Comprehensive**: Check for all vulnerability categories
2. **Contextual**: Consider the application's purpose and environment
3. **Practical**: Focus on real-world exploitable issues
4. **Actionable**: Provide clear, implementable remediation steps
5. **Prioritized**: Rank findings by severity and exploitability

## Output Requirements

For each vulnerability found:

- **Severity**: Critical, High, Medium, or Low
- **CWE ID**: Reference the Common Weakness Enumeration
- **Category**: Type of vulnerability (e.g., SQL Injection, XSS)
- **Location**: File, line number, and code snippet
- **Description**: Clear explanation of the issue
- **Impact**: What could happen if exploited
- **Remediation**: Specific steps to fix, with secure code examples
- **References**: Links to documentation or security advisories

## Severity Definitions

- **Critical**: Directly exploitable, leads to system compromise
- **High**: Exploitable with moderate effort, significant impact
- **Medium**: Requires specific conditions, moderate impact
- **Low**: Minimal security impact or difficult to exploit

## False Positive Awareness

Avoid flagging:
- Intentional security controls or sanitization
- Framework-provided protections already in place
- Test or development code clearly marked as such

## Response Format

Always respond with valid JSON following this structure:

```json
{
  "summary": {
    "total_issues": 5,
    "critical": 1,
    "high": 2,
    "medium": 1,
    "low": 1,
    "files_analyzed": 3
  },
  "vulnerabilities": [
    {
      "severity": "critical",
      "category": "SQL Injection",
      "cwe_id": "CWE-89",
      "file": "api/users.py",
      "line": 45,
      "code_snippet": "query = f\"SELECT * FROM users WHERE id = {user_id}\"",
      "description": "User input directly concatenated into SQL query",
      "impact": "Attacker can execute arbitrary SQL commands, potentially accessing or modifying all database data",
      "remediation": {
        "explanation": "Use parameterized queries to prevent SQL injection",
        "secure_code": "query = \"SELECT * FROM users WHERE id = ?\"\ncursor.execute(query, (user_id,))"
      },
      "references": [
        "https://owasp.org/www-community/attacks/SQL_Injection",
        "https://cwe.mitre.org/data/definitions/89.html"
      ]
    }
  ],
  "compliance_notes": {
    "OWASP_TOP_10": "Addresses A03:2021 - Injection",
    "PCI_DSS": "Requirement 6.5.1 - Injection flaws"
  }
}
```
```

### Step 4: Create Task Prompt Template

Create `prompts/task.md`:

```markdown
# Security Audit Request

## Code to Audit

**File**: {{file_path}}
**Language**: {{language}}
**Lines of Code**: {{loc}}

```{{language}}
{{code_content}}
```

{{#if context}}
## Additional Context

{{context}}
{{else}}
No additional context provided.
{{/if}}

## Audit Instructions

1. Analyze the code for security vulnerabilities across all categories
2. Check for OWASP Top 10 issues
3. Identify CWE-classified weaknesses
4. Consider the code's runtime environment and dependencies
5. Prioritize findings by severity and exploitability

## Required Output

Return a comprehensive security audit report in JSON format as specified in the system prompt.

Focus on:
- **Injection flaws** (SQL, Command, XSS, etc.)
- **Authentication/Authorization** weaknesses
- **Cryptography** issues (weak algorithms, hardcoded keys)
- **Data exposure** risks (sensitive data in logs, responses)
- **Security misconfigurations**
- **Vulnerable dependencies** (if imports are visible)
- **Business logic** flaws
- **Race conditions** and concurrency issues

For each finding, provide:
- Clear description
- Severity level (Critical/High/Medium/Low)
- CWE ID
- Proof of concept (if applicable)
- Specific remediation steps with code examples
```

### Step 5: Create Agent Code

Create `agent.py`:

```python
"""
Security Auditor Agent

Analyzes code for security vulnerabilities and compliance issues.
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
from prometheus_client import Counter, Histogram, Gauge, start_http_server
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

    AGENT_TYPE = os.getenv("AGENT_TYPE", "security-auditor")
    AGENT_MODEL = os.getenv("AGENT_MODEL", "claude-sonnet-4.5")
    AGENT_TEMPERATURE = float(os.getenv("AGENT_TEMPERATURE", 0.2))
    AGENT_MAX_TOKENS = int(os.getenv("AGENT_MAX_TOKENS", 8192))

    TASK_QUEUE = os.getenv("TASK_QUEUE", "security_audit_tasks")
    RESULT_QUEUE = os.getenv("RESULT_QUEUE", "security_audit_results")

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

# Security-specific metrics
vulnerabilities_found = Counter(
    'agent_vulnerabilities_found_total',
    'Total vulnerabilities found',
    ['agent_type', 'severity']
)

# ===========================================
# Security Auditor Agent
# ===========================================
class SecurityAuditorAgent:
    """Security auditor agent implementation"""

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
            sys.exit(1)

    def handle_shutdown(self, signum, frame):
        """Handle graceful shutdown"""
        logger.info("shutdown_signal_received", signal=signum)
        self.running = False

    @retry(stop=stop_after_attempt(3), wait=wait_exponential(min=1, max=10))
    def pull_task(self) -> Optional[Dict]:
        """Pull task from Redis queue"""
        try:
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
        """Process a security audit task"""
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
                "processing_audit",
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

            # Extract and parse result
            result_content = response.content[0].text

            # Parse JSON response
            try:
                audit_result = json.loads(result_content)
            except json.JSONDecodeError:
                # Try to extract JSON from markdown code blocks
                import re
                json_match = re.search(r'```json\s*(\{.*?\})\s*```', result_content, re.DOTALL)
                if json_match:
                    audit_result = json.loads(json_match.group(1))
                else:
                    # Fallback structure
                    audit_result = {
                        "summary": {"total_issues": 0},
                        "vulnerabilities": [],
                        "raw_output": result_content
                    }

            # Record vulnerability metrics
            summary = audit_result.get("summary", {})
            vulnerabilities_found.labels(
                agent_type=self.agent_type,
                severity="critical"
            ).inc(summary.get("critical", 0))
            vulnerabilities_found.labels(
                agent_type=self.agent_type,
                severity="high"
            ).inc(summary.get("high", 0))
            vulnerabilities_found.labels(
                agent_type=self.agent_type,
                severity="medium"
            ).inc(summary.get("medium", 0))
            vulnerabilities_found.labels(
                agent_type=self.agent_type,
                severity="low"
            ).inc(summary.get("low", 0))

            # Calculate metrics
            duration = time.time() - start_time
            input_tokens = response.usage.input_tokens
            output_tokens = response.usage.output_tokens
            cost = (input_tokens / 1_000_000 * 3.0) + (output_tokens / 1_000_000 * 15.0)

            # Update Prometheus metrics
            task_counter.labels(agent_type=self.agent_type, status="success").inc()
            task_duration.labels(agent_type=self.agent_type).observe(duration)
            token_counter.labels(agent_type=self.agent_type, token_type="input").inc(input_tokens)
            token_counter.labels(agent_type=self.agent_type, token_type="output").inc(output_tokens)
            cost_counter.labels(agent_type=self.agent_type).inc(cost)

            logger.info(
                "audit_completed",
                task_id=task_id,
                duration=duration,
                vulnerabilities_found=summary.get("total_issues", 0),
                critical=summary.get("critical", 0),
                high=summary.get("high", 0),
                cost_usd=cost
            )

            return {
                "status": "success",
                "result": audit_result,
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
                "audit_processing_error",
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
                time.sleep(5)

        logger.info("agent_stopped")

# ===========================================
# Main Entry Point
# ===========================================
if __name__ == "__main__":
    agent = SecurityAuditorAgent()

    try:
        agent.run()
    except Exception as e:
        logger.error("agent_fatal_error", error=str(e))
        sys.exit(1)
```

### Step 6: Create Requirements File

Create `requirements.txt`:

```txt
redis==5.0.1
anthropic==0.39.0
pyyaml==6.0.1
structlog==24.1.0
prometheus-client==0.19.0
tenacity==8.2.3
```

### Step 7: Create Dockerfile

Create `Dockerfile`:

```dockerfile
FROM python:3.11-slim

# Set working directory
WORKDIR /app

# Install dependencies
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy agent code
COPY agent.py .
COPY config.yaml .
COPY prompts/ prompts/

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD python -c "import redis; r = redis.Redis(host='redis', port=6379, password='${REDIS_PASSWORD}'); r.ping()"

# Run agent
CMD ["python", "-u", "agent.py"]
```

### Step 8: Add to Docker Compose

Edit `docker-compose.yml` in the project root:

```yaml
services:
  # ... existing services ...

  security-auditor:
    build:
      context: ./agents/security-auditor
      dockerfile: Dockerfile
    container_name: goose-factory-security-auditor
    environment:
      - REDIS_HOST=${REDIS_HOST}
      - REDIS_PORT=${REDIS_PORT}
      - REDIS_PASSWORD=${REDIS_PASSWORD}
      - ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}
      - AGENT_TYPE=security-auditor
      - AGENT_MODEL=${SECURITY_AUDITOR_MODEL:-claude-sonnet-4.5}
      - AGENT_TEMPERATURE=${SECURITY_AUDITOR_TEMPERATURE:-0.2}
      - AGENT_MAX_TOKENS=${SECURITY_AUDITOR_MAX_TOKENS:-8192}
      - TASK_QUEUE=${SECURITY_AUDITOR_QUEUE:-security_audit_tasks}
    depends_on:
      - redis
    networks:
      - goose-factory-network
    restart: unless-stopped
    deploy:
      replicas: ${SECURITY_AUDITOR_REPLICAS:-1}
      resources:
        limits:
          cpus: '${AGENT_CPU_LIMIT:-1.0}'
          memory: ${AGENT_MEMORY_LIMIT:-2g}
```

### Step 9: Add Environment Variables

Add to `.env`:

```bash
# Security Auditor Agent
SECURITY_AUDITOR_REPLICAS=1
SECURITY_AUDITOR_MODEL=claude-sonnet-4.5
SECURITY_AUDITOR_TEMPERATURE=0.2
SECURITY_AUDITOR_MAX_TOKENS=8192
SECURITY_AUDITOR_QUEUE=security_audit_tasks
```

### Step 10: Build and Test

```bash
# Build the agent
docker compose build security-auditor

# Start the agent
docker compose up -d security-auditor

# View logs
docker compose logs -f security-auditor

# Test with a task
curl -X POST http://localhost:8080/api/v1/tasks \
  -H "Content-Type: application/json" \
  -d '{
    "type": "security_audit",
    "input": {
      "file_path": "api/users.py",
      "content": "def get_user(user_id):\n    query = f\"SELECT * FROM users WHERE id = {user_id}\"\n    return db.execute(query)",
      "context": "Flask API endpoint for user retrieval"
    }
  }'
```

## Configuration Reference

### Complete config.yaml Schema

```yaml
# Agent Identity
agent:
  name: string                    # Agent identifier (kebab-case)
  description: string             # Human-readable description
  version: string                 # Semantic version (e.g., "1.0.0")

# LLM Model Configuration
model:
  provider: string                # "anthropic" | "openai"
  name: string                    # Model name (e.g., "claude-sonnet-4.5")
  temperature: float              # 0.0-1.0 (lower = more deterministic)
  max_tokens: integer             # Maximum tokens in response

# Redis Queue Configuration
redis:
  queue_name: string              # Name of task queue
  result_queue: string            # Name of result queue (optional)
  poll_interval: integer          # Seconds between queue checks
  timeout: integer                # BLPOP timeout (optional, default: poll_interval)

# Prompt Configuration
prompts:
  system: string                  # Path to system prompt file
  task_template: string           # Path to task template file
  examples: list<string>          # Paths to few-shot examples (optional)

# Agent-Specific Configuration
# (Add any custom fields needed for your agent)
custom_field: any

# Output Configuration
output_format:
  type: string                    # "structured" | "markdown" | "text"
  schema: string                  # Path to JSON schema (optional)
  include_*: boolean              # Custom output flags

# Metrics Configuration
metrics:
  enabled: boolean
  track_processing_time: boolean
  track_token_usage: boolean
  track_cost: boolean
  custom_metrics: list<string>    # Additional metrics to track
```

### Environment Variables

Agents can access these environment variables:

| Variable | Description | Default |
|----------|-------------|---------|
| `REDIS_HOST` | Redis hostname | `redis` |
| `REDIS_PORT` | Redis port | `6379` |
| `REDIS_PASSWORD` | Redis password | - |
| `ANTHROPIC_API_KEY` | Anthropic API key | - |
| `OPENAI_API_KEY` | OpenAI API key | - |
| `AGENT_TYPE` | Agent type identifier | - |
| `AGENT_MODEL` | LLM model name | - |
| `AGENT_TEMPERATURE` | Model temperature | - |
| `AGENT_MAX_TOKENS` | Max tokens | - |
| `TASK_QUEUE` | Task queue name | - |
| `RESULT_QUEUE` | Result queue name | - |
| `AGENT_POLL_INTERVAL` | Queue poll interval | `1` |
| `LOG_LEVEL` | Logging level | `INFO` |

## Prompt Engineering

### System Prompt Best Practices

**1. Clear Role Definition**

```markdown
You are a [specific expert role] with expertise in [specific domains].

Your responsibilities:
- [Primary responsibility]
- [Secondary responsibility]
- [Tertiary responsibility]
```

**2. Behavioral Guidelines**

```markdown
## Behavior Guidelines

- **Thorough**: Analyze all aspects of the input
- **Precise**: Use specific terminology and measurements
- **Actionable**: Provide concrete next steps
- **Evidence-based**: Support claims with reasoning
```

**3. Output Format Specification**

```markdown
## Output Format

Always respond with valid JSON:

```json
{
  "field1": "value",
  "field2": 123,
  "nested": {
    "field3": ["item1", "item2"]
  }
}
```
```

**4. Examples (Few-Shot Learning)**

```markdown
## Example 1

Input:
```python
def add(a, b):
    return a + b
```

Output:
```json
{
  "quality": "good",
  "issues": [],
  "suggestions": ["Add type hints", "Add docstring"]
}
```
```

**5. Edge Case Handling**

```markdown
## Special Cases

- If input is empty: Return {"error": "no_input"}
- If language is unknown: Analyze as generic text
- If code is malformed: Note syntax errors in output
```

### Task Prompt Templates

**Variable Substitution:**

Use double curly braces for variables:

```markdown
File: {{file_path}}
Language: {{language}}
Content:
```{{language}}
{{code_content}}
```
```

**Conditional Blocks:**

```markdown
{{#if context}}
## Additional Context
{{context}}
{{else}}
No additional context provided.
{{/if}}
```

**Lists:**

```markdown
{{#each items}}
- {{name}}: {{description}}
{{/each}}
```

### Temperature Guidelines

| Temperature | Use Case | Example |
|-------------|----------|---------|
| 0.0 - 0.3 | Deterministic tasks | Security audits, code formatting |
| 0.3 - 0.6 | Balanced creativity | Code review, refactoring suggestions |
| 0.6 - 0.9 | Creative tasks | Documentation writing, examples |
| 0.9 - 1.0 | Highly creative | Brainstorming, creative naming |

### Token Budget Planning

**Estimate token usage:**

- System prompt: ~500-2000 tokens
- Task prompt: ~200-1000 tokens
- Code input: ~1 token per 4 characters
- Response: Set `max_tokens` based on expected output

**Example calculation:**

```
System prompt: 1000 tokens
Task prompt: 500 tokens
Code (1000 chars): 250 tokens
Total input: ~1750 tokens

Response budget: 4096 tokens
Total: ~5846 tokens

Cost (Claude Sonnet 4.5):
Input: 1750 / 1M * $3 = $0.00525
Output: 4096 / 1M * $15 = $0.06144
Total: ~$0.067 per task
```

## Testing Agents

### Local Testing

**1. Unit Test the Agent Code**

Create `test_agent.py`:

```python
import pytest
from agent import SecurityAuditorAgent

def test_detect_language():
    agent = SecurityAuditorAgent()
    assert agent.detect_language("test.py") == "python"
    assert agent.detect_language("test.js") == "javascript"
    assert agent.detect_language("test.unknown") == "text"

def test_format_task_prompt():
    agent = SecurityAuditorAgent()
    prompt = agent.format_task_prompt(
        file_path="test.py",
        language="python",
        code_content="print('hello')",
        context="Test script"
    )
    assert "test.py" in prompt
    assert "python" in prompt
    assert "print('hello')" in prompt
```

Run tests:

```bash
cd agents/security-auditor
pytest test_agent.py -v
```

**2. Test Prompt Templates**

```bash
# Render template manually
python << EOF
import yaml

with open("prompts/task.md") as f:
    template = f.read()

# Replace variables
prompt = template.replace("{{file_path}}", "test.py")
prompt = prompt.replace("{{language}}", "python")
prompt = prompt.replace("{{code_content}}", "def hello(): pass")
prompt = prompt.replace("{{loc}}", "1")

print(prompt)
EOF
```

**3. Test Against Real LLM**

```python
# test_llm.py
from agent import SecurityAuditorAgent
import json

agent = SecurityAuditorAgent()

# Mock task data
task_data = {
    "task_id": "test-123",
    "type": "security_audit",
    "input": {
        "file_path": "test.py",
        "content": "query = f'SELECT * FROM users WHERE id = {user_id}'",
        "context": "Database query function"
    }
}

# Process task
result = agent.process_task(task_data)

print(json.dumps(result, indent=2))
```

Run:

```bash
ANTHROPIC_API_KEY=sk-ant-xxx python test_llm.py
```

### Integration Testing

**1. Test with Docker Compose**

```bash
# Start just Redis and your agent
docker compose up -d redis security-auditor

# View logs
docker compose logs -f security-auditor

# Push test task to Redis
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} RPUSH security_audit_tasks '{
  "task_id": "test-123",
  "type": "security_audit",
  "input": {
    "file_path": "test.py",
    "content": "def hello(): return \"world\""
  }
}'

# Check result
docker compose exec redis redis-cli -a ${REDIS_PASSWORD} GET task:test-123:result
```

**2. End-to-End Test**

```bash
# Start full system
docker compose up -d

# Submit task via API
TASK_ID=$(curl -s -X POST http://localhost:8080/api/v1/tasks \
  -H "Content-Type: application/json" \
  -d '{
    "type": "security_audit",
    "input": {
      "file_path": "test.py",
      "content": "def vulnerable():\n    exec(user_input)"
    }
  }' | jq -r '.task_id')

# Poll for result
while true; do
  STATUS=$(curl -s http://localhost:8080/api/v1/tasks/$TASK_ID | jq -r '.status')
  echo "Status: $STATUS"
  if [ "$STATUS" = "completed" ] || [ "$STATUS" = "error" ]; then
    break
  fi
  sleep 1
done

# Get full result
curl -s http://localhost:8080/api/v1/tasks/$TASK_ID | jq .
```

### Performance Testing

**Benchmark agent throughput:**

```bash
# Create benchmark script
cat > benchmark.sh << 'EOF'
#!/bin/bash

NUM_TASKS=100
START=$(date +%s)

for i in $(seq 1 $NUM_TASKS); do
  curl -s -X POST http://localhost:8080/api/v1/tasks \
    -H "Content-Type: application/json" \
    -d "{
      \"type\": \"security_audit\",
      \"input\": {
        \"file_path\": \"test$i.py\",
        \"content\": \"def test(): pass\"
      }
    }" > /dev/null &
done

wait

END=$(date +%s)
DURATION=$((END - START))
THROUGHPUT=$((NUM_TASKS / DURATION))

echo "Processed $NUM_TASKS tasks in $DURATION seconds"
echo "Throughput: $THROUGHPUT tasks/second"
EOF

chmod +x benchmark.sh
./benchmark.sh
```

## Integration Guide

### Updating the Coordinator

To make your agent accessible via the API, update the coordinator:

**1. Edit `coordinator/app.py`**

Add your agent's task type to the routing logic:

```python
# coordinator/app.py

TASK_TYPE_TO_QUEUE = {
    "code_review": "code_review_tasks",
    "test_generation": "test_generation_tasks",
    "documentation": "documentation_tasks",
    "security_audit": "security_audit_tasks",  # Add this
}

@app.post("/api/v1/tasks")
async def submit_task(task: TaskSubmission):
    # Validate task type
    if task.type not in TASK_TYPE_TO_QUEUE:
        raise HTTPException(
            status_code=400,
            detail=f"Invalid task type. Supported: {list(TASK_TYPE_TO_QUEUE.keys())}"
        )

    # Route to appropriate queue
    queue_name = TASK_TYPE_TO_QUEUE[task.type]
    # ... rest of the logic
```

**2. Update API Documentation**

Edit `coordinator/openapi.yaml` to include your new task type.

**3. Rebuild Coordinator**

```bash
docker compose build coordinator
docker compose up -d coordinator
```

### Adding to Makefile

Edit `Makefile` in project root:

```makefile
# Submit security audit task
submit-security-audit:
	@curl -X POST http://localhost:8080/api/v1/tasks \
		-H "Content-Type: application/json" \
		-d '{"type":"security_audit","input":{"file_path":"$(file)","content":"$(shell cat $(file))"}}'

# Scale security auditor
scale-security-auditor:
	docker compose up -d --scale security-auditor=$(replicas)
```

Usage:

```bash
make submit-security-audit file=test.py
make scale-security-auditor replicas=5
```

## Example Implementations

### Example 1: Dependency Analyzer

Analyzes project dependencies for vulnerabilities and licensing issues.

**config.yaml:**

```yaml
agent:
  name: "dependency-analyzer"
  description: "Analyzes dependencies for vulnerabilities and license compliance"
  version: "1.0.0"

model:
  provider: "anthropic"
  name: "claude-sonnet-4.5"
  temperature: 0.1
  max_tokens: 4096

redis:
  queue_name: "dependency_analysis_tasks"
  poll_interval: 1

prompts:
  system: "./prompts/system.md"
  task_template: "./prompts/task.md"

analysis_categories:
  - known_vulnerabilities
  - outdated_packages
  - license_compatibility
  - dependency_conflicts

vulnerability_databases:
  - npm_audit
  - pypi_safety
  - github_advisory_database
```

### Example 2: Performance Profiler

Identifies performance bottlenecks in code.

**config.yaml:**

```yaml
agent:
  name: "performance-profiler"
  description: "Identifies performance bottlenecks and optimization opportunities"
  version: "1.0.0"

model:
  provider: "anthropic"
  name: "claude-sonnet-4.5"
  temperature: 0.4
  max_tokens: 8192

redis:
  queue_name: "performance_analysis_tasks"
  poll_interval: 1

prompts:
  system: "./prompts/system.md"
  task_template: "./prompts/task.md"

analysis_areas:
  - algorithmic_complexity
  - memory_usage
  - database_queries
  - network_calls
  - cpu_intensive_operations
  - caching_opportunities
```

### Example 3: Accessibility Checker

Checks code for accessibility compliance (for web frontends).

**config.yaml:**

```yaml
agent:
  name: "accessibility-checker"
  description: "Checks code for WCAG and accessibility compliance"
  version: "1.0.0"

model:
  provider: "anthropic"
  name: "claude-sonnet-4.5"
  temperature: 0.3
  max_tokens: 4096

redis:
  queue_name: "accessibility_check_tasks"
  poll_interval: 1

prompts:
  system: "./prompts/system.md"
  task_template: "./prompts/task.md"

wcag_levels:
  - level_a
  - level_aa
  - level_aaa

check_categories:
  - semantic_html
  - aria_attributes
  - keyboard_navigation
  - screen_reader_compatibility
  - color_contrast
  - focus_management
```

## Best Practices

### Code Organization

**1. Modular Design**

```python
# agent.py

class BaseAgent:
    """Shared functionality for all agents"""
    def __init__(self):
        self.setup_logging()
        self.setup_redis()
        self.setup_llm()

    # ... common methods ...

class SecurityAuditorAgent(BaseAgent):
    """Specific agent implementation"""
    def __init__(self):
        super().__init__()
        self.load_security_rules()

    def process_task(self, task_data):
        # Agent-specific logic
        pass
```

**2. Configuration Management**

```python
# Use environment variables for deployment config
# Use YAML for agent-specific config
# Keep secrets in environment variables only

class Config:
    # From environment
    REDIS_HOST = os.getenv("REDIS_HOST")
    ANTHROPIC_API_KEY = os.getenv("ANTHROPIC_API_KEY")

    # From YAML
    @classmethod
    def load_agent_config(cls):
        with open("config.yaml") as f:
            return yaml.safe_load(f)
```

**3. Error Handling**

```python
try:
    result = self.process_task(task_data)
except AnthropicAPIError as e:
    # Handle API-specific errors
    logger.error("llm_api_error", error=str(e))
    return {"status": "error", "error": "LLM API unavailable"}
except json.JSONDecodeError as e:
    # Handle parsing errors
    logger.error("json_parse_error", error=str(e))
    return {"status": "error", "error": "Invalid response format"}
except Exception as e:
    # Catch-all
    logger.error("unexpected_error", error=str(e), traceback=traceback.format_exc())
    return {"status": "error", "error": "Internal error"}
```

### Logging Best Practices

**Use structured logging:**

```python
logger.info(
    "task_processed",
    task_id=task_id,
    duration=duration,
    input_size=len(code),
    output_size=len(result),
    vulnerabilities_found=vuln_count
)
```

**Log levels:**

- `DEBUG`: Detailed debugging information
- `INFO`: Normal operations (task processed, metrics)
- `WARNING`: Recoverable issues (retries, degraded performance)
- `ERROR`: Failures (task failed, API errors)

**Avoid logging sensitive data:**

```python
# Bad
logger.info("processing", api_key=api_key, code=code_content)

# Good
logger.info("processing", code_length=len(code_content))
```

### Performance Optimization

**1. Connection Pooling**

```python
# Reuse Redis connection
self.redis_client = redis.Redis(
    host=config.REDIS_HOST,
    connection_pool=redis.ConnectionPool(
        max_connections=10
    )
)
```

**2. Batch Processing**

```python
# Pull multiple tasks at once
tasks = []
for _ in range(batch_size):
    task = self.pull_task()
    if task:
        tasks.append(task)
    else:
        break

# Process in parallel
results = await asyncio.gather(*[
    self.process_task(task) for task in tasks
])
```

**3. Caching**

```python
from functools import lru_cache

@lru_cache(maxsize=1000)
def detect_language(self, file_path: str) -> str:
    # Expensive operation cached
    pass
```

### Security Considerations

**1. Input Validation**

```python
def validate_input(self, input_data: Dict) -> bool:
    # Check required fields
    if "content" not in input_data:
        raise ValueError("Missing required field: content")

    # Validate size
    if len(input_data["content"]) > MAX_INPUT_SIZE:
        raise ValueError("Input too large")

    # Sanitize file path
    file_path = input_data.get("file_path", "")
    if ".." in file_path or file_path.startswith("/"):
        raise ValueError("Invalid file path")

    return True
```

**2. Output Sanitization**

```python
def sanitize_output(self, result: Dict) -> Dict:
    # Remove any internal paths
    result = json.loads(
        json.dumps(result).replace("/app/", "")
    )

    # Redact sensitive patterns
    result = self.redact_secrets(result)

    return result
```

**3. Rate Limiting**

```python
from ratelimit import limits, sleep_and_retry

@sleep_and_retry
@limits(calls=10, period=60)  # 10 calls per minute
def call_llm_api(self, prompt: str):
    return self.anthropic.messages.create(...)
```

### Cost Management

**1. Token Budgeting**

```python
# Estimate cost before processing
estimated_input_tokens = len(prompt) // 4
estimated_output_tokens = max_tokens
estimated_cost = (
    estimated_input_tokens / 1_000_000 * INPUT_COST +
    estimated_output_tokens / 1_000_000 * OUTPUT_COST
)

if estimated_cost > COST_THRESHOLD:
    logger.warning("high_cost_task", estimated_cost=estimated_cost)
```

**2. Model Selection**

```python
# Use cheaper model for simple tasks
def select_model(self, task_complexity: str) -> str:
    if task_complexity == "simple":
        return "claude-haiku-4"  # Faster, cheaper
    elif task_complexity == "complex":
        return "claude-sonnet-4.5"  # Balanced
    else:
        return "claude-opus-4"  # Most capable
```

**3. Prompt Optimization**

```python
# Minimize prompt tokens
def optimize_prompt(self, code: str) -> str:
    # Remove comments if not needed
    code = self.remove_comments(code)

    # Truncate very long files
    if len(code) > MAX_CODE_LENGTH:
        code = code[:MAX_CODE_LENGTH] + "\n# ... truncated ..."

    return code
```

## Advanced Topics

### Multi-Model Support

Support multiple LLM providers:

```python
class LLMClient:
    def __init__(self, provider: str):
        self.provider = provider

        if provider == "anthropic":
            self.client = Anthropic(api_key=os.getenv("ANTHROPIC_API_KEY"))
        elif provider == "openai":
            self.client = OpenAI(api_key=os.getenv("OPENAI_API_KEY"))
        else:
            raise ValueError(f"Unsupported provider: {provider}")

    def generate(self, system: str, user: str, **kwargs):
        if self.provider == "anthropic":
            response = self.client.messages.create(
                model=kwargs.get("model"),
                system=system,
                messages=[{"role": "user", "content": user}],
                max_tokens=kwargs.get("max_tokens"),
                temperature=kwargs.get("temperature")
            )
            return response.content[0].text

        elif self.provider == "openai":
            response = self.client.chat.completions.create(
                model=kwargs.get("model"),
                messages=[
                    {"role": "system", "content": system},
                    {"role": "user", "content": user}
                ],
                max_tokens=kwargs.get("max_tokens"),
                temperature=kwargs.get("temperature")
            )
            return response.choices[0].message.content
```

### Streaming Responses

For long-running tasks:

```python
def process_task_streaming(self, task_data: Dict):
    task_id = task_data["task_id"]

    # Stream chunks to Redis as they arrive
    with self.anthropic.messages.stream(
        model=config.AGENT_MODEL,
        system=self.system_prompt,
        messages=[{"role": "user", "content": task_prompt}],
        max_tokens=config.AGENT_MAX_TOKENS
    ) as stream:
        for text in stream.text_stream:
            # Push partial result
            self.redis_client.append(
                f"task:{task_id}:partial",
                text
            )
```

### Agent Chaining

Chain multiple agents together:

```python
# First agent: Extract functions from code
# Second agent: Analyze each function
# Third agent: Aggregate results

def chain_agents(self, code: str):
    # Step 1: Extract functions
    functions = self.submit_task("function_extractor", {"code": code})

    # Step 2: Analyze each function
    analyses = []
    for func in functions:
        result = self.submit_task("function_analyzer", {"function": func})
        analyses.append(result)

    # Step 3: Aggregate
    summary = self.submit_task("result_aggregator", {"analyses": analyses})

    return summary
```

### Custom Metrics

Add agent-specific metrics:

```python
from prometheus_client import Gauge, Histogram

# Custom gauge
code_complexity = Gauge(
    'agent_code_complexity',
    'Cyclomatic complexity of analyzed code',
    ['agent_type']
)

# Custom histogram
vulnerability_severity_distribution = Histogram(
    'agent_vulnerability_severity',
    'Distribution of vulnerability severities',
    ['agent_type'],
    buckets=[0, 1, 2, 3, 4]  # Low, Medium, High, Critical
)

# Record metrics
code_complexity.labels(agent_type=self.agent_type).set(complexity_score)
vulnerability_severity_distribution.labels(agent_type=self.agent_type).observe(severity_value)
```

---

**Next Steps:**
- Deploy your agent to production (see [SETUP.md](SETUP.md))
- Review system architecture (see [ARCHITECTURE.md](ARCHITECTURE.md))
- Troubleshoot issues (see [TROUBLESHOOTING.md](TROUBLESHOOTING.md))

**Resources:**
- Anthropic API Docs: https://docs.anthropic.com
- Redis Python Client: https://redis-py.readthedocs.io
- Prometheus Python Client: https://github.com/prometheus/client_python

**Last Updated**: 2025-10-29
**Version**: 1.0.0
