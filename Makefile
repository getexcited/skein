.PHONY: help start stop restart logs health status clean build submit-task scale metrics dashboard costs test

# Default target
.DEFAULT_GOAL := help

# Load environment variables
include .env
export

help: ## Show this help message
	@echo 'Goose Multi-Agent Factory - Available Commands:'
	@echo ''
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'
	@echo ''
	@echo 'Examples:'
	@echo '  make start              # Start all services'
	@echo '  make logs service=redis # View Redis logs'
	@echo '  make submit-task type=code_review file=example.py'

start: ## Start all services
	@echo "Starting Goose Multi-Agent Factory..."
	docker-compose up -d
	@echo "Waiting for services to be healthy..."
	@sleep 10
	@make health

start-dev: ## Start services in development mode
	@echo "Starting in development mode with hot reload..."
	docker-compose -f docker-compose.yml -f docker-compose.dev.yml up -d

start-prod: ## Start services in production mode
	@echo "Starting in production mode..."
	docker-compose -f docker-compose.yml -f docker-compose.prod.yml up -d

stop: ## Stop all services
	@echo "Stopping all services..."
	docker-compose down

stop-volumes: ## Stop services and remove volumes (CAUTION: deletes data)
	@echo "WARNING: This will delete all data!"
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		docker-compose down -v; \
		echo "All services stopped and volumes removed."; \
	fi

restart: ## Restart all services
	@echo "Restarting services..."
	docker-compose restart
	@sleep 5
	@make health

restart-service: ## Restart specific service (usage: make restart-service service=coordinator)
	@if [ -z "$(service)" ]; then \
		echo "Error: Please specify service name"; \
		echo "Usage: make restart-service service=coordinator"; \
		exit 1; \
	fi
	@echo "Restarting $(service)..."
	docker-compose restart $(service)

logs: ## View logs (usage: make logs service=coordinator)
	@if [ -z "$(service)" ]; then \
		docker-compose logs -f --tail=100; \
	else \
		docker-compose logs -f --tail=100 $(service); \
	fi

logs-all: ## View all service logs
	docker-compose logs -f --tail=100

health: ## Check system health
	@echo "Checking system health..."
	@curl -s http://localhost:8080/health | jq '.' || echo "Coordinator not responding"
	@echo ""
	@echo "Service Status:"
	@docker-compose ps

status: ## Show detailed status of all services
	@echo "=== Service Status ==="
	@docker-compose ps
	@echo ""
	@echo "=== Queue Status ==="
	@curl -s http://localhost:8080/api/v1/queues | jq '.'
	@echo ""
	@echo "=== Agent Status ==="
	@curl -s http://localhost:8080/api/v1/agents | jq '.'

clean: ## Clean up containers and networks (keeps volumes)
	@echo "Cleaning up containers and networks..."
	docker-compose down
	docker system prune -f

build: ## Build all Docker images
	@echo "Building Docker images..."
	docker-compose build --parallel

build-no-cache: ## Build images without cache
	@echo "Building images without cache..."
	docker-compose build --no-cache --parallel

pull: ## Pull latest images
	@echo "Pulling latest images..."
	docker-compose pull

submit-task: ## Submit a task (usage: make submit-task type=code_review file=example.py)
	@if [ -z "$(type)" ] || [ -z "$(file)" ]; then \
		echo "Error: Missing required parameters"; \
		echo "Usage: make submit-task type=<task_type> file=<file_path>"; \
		echo ""; \
		echo "Task types:"; \
		echo "  code_review      - Review code quality"; \
		echo "  test_generation  - Generate unit tests"; \
		echo "  documentation    - Create documentation"; \
		exit 1; \
	fi
	@./examples/submit-task.sh $(type) $(file)

submit-code-review: ## Submit code review task (usage: make submit-code-review file=path/to/file.py)
	@if [ -z "$(file)" ]; then \
		echo "Usage: make submit-code-review file=path/to/file.py"; \
		exit 1; \
	fi
	@./examples/example-code-review.sh $(file)

submit-test-gen: ## Submit test generation task
	@if [ -z "$(file)" ]; then \
		echo "Usage: make submit-test-gen file=path/to/file.py"; \
		exit 1; \
	fi
	@./examples/example-test-generation.sh $(file)

submit-docs: ## Submit documentation task
	@if [ -z "$(file)" ]; then \
		echo "Usage: make submit-docs file=path/to/file.py"; \
		exit 1; \
	fi
	@./examples/example-documentation.sh $(file)

get-task: ## Get task status (usage: make get-task id=<task-id>)
	@if [ -z "$(id)" ]; then \
		echo "Usage: make get-task id=<task-id>"; \
		exit 1; \
	fi
	@curl -s http://localhost:8080/api/v1/tasks/$(id) | jq '.'

scale: ## Scale agent replicas (usage: make scale agent=code-reviewer replicas=3)
	@if [ -z "$(agent)" ] || [ -z "$(replicas)" ]; then \
		echo "Usage: make scale agent=<agent-name> replicas=<number>"; \
		echo ""; \
		echo "Available agents:"; \
		echo "  code-reviewer"; \
		echo "  test-generator"; \
		echo "  documentation-writer"; \
		exit 1; \
	fi
	@echo "Scaling $(agent) to $(replicas) replicas..."
	docker-compose up -d --scale $(agent)=$(replicas)
	@sleep 3
	@docker-compose ps $(agent)

metrics: ## View Prometheus metrics
	@echo "Opening Prometheus..."
	@open http://localhost:9090 || xdg-open http://localhost:9090 || echo "Open http://localhost:9090 in your browser"

dashboard: ## Open Grafana dashboard
	@echo "Opening Grafana..."
	@echo "Default credentials: admin / admin"
	@open http://localhost:3000 || xdg-open http://localhost:3000 || echo "Open http://localhost:3000 in your browser"

costs: ## Show API cost summary
	@echo "=== API Cost Summary ==="
	@echo "Fetching cost metrics from Prometheus..."
	@curl -s 'http://localhost:9090/api/v1/query?query=agent_cost_usd_total' | jq -r '.data.result[] | "\(.metric.agent_type): $\(.value[1])"'
	@echo ""
	@echo "=== Hourly Costs ==="
	@curl -s 'http://localhost:9090/api/v1/query?query=increase(agent_cost_usd_total[1h])' | jq -r '.data.result[] | "\(.metric.agent_type): $\(.value[1])"'

test: ## Run tests (placeholder - implement your tests)
	@echo "Running tests..."
	@echo "TODO: Implement test suite"
	# pytest tests/ -v

test-integration: ## Run integration tests
	@echo "Running integration tests..."
	@./examples/example-batch-processing.sh

setup: ## Initial setup (copy .env and check requirements)
	@echo "=== Initial Setup ==="
	@if [ ! -f .env ]; then \
		echo "Creating .env from .env.example..."; \
		cp .env.example .env; \
		echo "✓ .env created"; \
		echo ""; \
		echo "⚠️  IMPORTANT: Edit .env and add your API keys!"; \
		echo "   Required: ANTHROPIC_API_KEY"; \
		echo "   Required: REDIS_PASSWORD (change default)"; \
		echo "   Required: GRAFANA_ADMIN_PASSWORD (change default)"; \
	else \
		echo "✓ .env already exists"; \
	fi
	@echo ""
	@echo "Checking requirements..."
	@command -v docker >/dev/null 2>&1 || { echo "✗ Docker not found. Please install Docker."; exit 1; }
	@echo "✓ Docker installed"
	@command -v docker-compose >/dev/null 2>&1 || { echo "✗ Docker Compose not found. Please install Docker Compose."; exit 1; }
	@echo "✓ Docker Compose installed"
	@echo ""
	@echo "Setup complete! Next steps:"
	@echo "1. Edit .env with your API keys"
	@echo "2. Run 'make start' to start services"
	@echo "3. Run 'make health' to verify everything is working"

redis-cli: ## Open Redis CLI
	@docker-compose exec redis redis-cli -a $(REDIS_PASSWORD)

redis-monitor: ## Monitor Redis commands
	@docker-compose exec redis redis-cli -a $(REDIS_PASSWORD) monitor

backup: ## Backup Redis data
	@echo "Backing up Redis data..."
	@mkdir -p backups
	@docker-compose exec redis redis-cli -a $(REDIS_PASSWORD) BGSAVE
	@sleep 2
	@docker cp $$(docker-compose ps -q redis):/data/dump.rdb backups/redis-dump-$$(date +%Y%m%d-%H%M%S).rdb
	@echo "Backup saved to backups/"

restore: ## Restore Redis data from backup (usage: make restore file=backups/redis-dump-xxx.rdb)
	@if [ -z "$(file)" ]; then \
		echo "Usage: make restore file=backups/redis-dump-xxx.rdb"; \
		ls -lh backups/; \
		exit 1; \
	fi
	@echo "Restoring Redis data from $(file)..."
	@docker-compose stop redis
	@docker cp $(file) $$(docker-compose ps -q redis):/data/dump.rdb
	@docker-compose start redis
	@echo "Restore complete"

install-dev-tools: ## Install development tools (jq, httpie, etc.)
	@echo "Installing development tools..."
	@if [ "$$(uname)" = "Darwin" ]; then \
		brew install jq httpie; \
	elif [ "$$(uname)" = "Linux" ]; then \
		sudo apt-get update && sudo apt-get install -y jq httpie; \
	fi

version: ## Show version information
	@echo "Goose Multi-Agent Factory v1.0.0"
	@echo ""
	@echo "Component versions:"
	@docker-compose version
	@docker version --format 'Docker: {{.Server.Version}}'

update: ## Update to latest version
	@echo "Pulling latest changes..."
	git pull
	@echo "Rebuilding images..."
	@make build
	@echo "Restarting services..."
	@make restart
	@echo "Update complete!"

docs: ## Open documentation
	@echo "Available documentation:"
	@echo "  README.md           - Quick start guide"
	@echo "  docs/ARCHITECTURE.md     - System architecture"
	@echo "  docs/SETUP.md           - Detailed setup guide"
	@echo "  docs/AGENT_GUIDE.md     - Create custom agents"
	@echo "  docs/TROUBLESHOOTING.md - Common issues"
	@echo ""
	@echo "API Documentation: http://localhost:8080/docs"

api-docs: ## Open API documentation
	@open http://localhost:8080/docs || xdg-open http://localhost:8080/docs || echo "Open http://localhost:8080/docs in your browser"
