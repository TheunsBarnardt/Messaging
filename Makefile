.PHONY: help setup dev dev.api dev.mobile dev.web dev.infra dev.infra.down dev.infra.logs test lint format clean build db.migrate db.reset db.seed

COMPOSE := docker compose -f infra/docker/docker-compose.dev.yml --env-file infra/docker/.env.dev

help: ## Show this help
	@grep -E '^[a-zA-Z_.]+:.*##' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

setup: ## Full first-time setup (idempotent)
	@bash scripts/setup.sh

dev: ## Start all services for local dev
	@echo "not implemented yet"

dev.api: ## Start API server
	@echo "not implemented yet"

dev.mobile: ## Start mobile dev server
	@echo "not implemented yet"

dev.web: ## Start web dev server
	@echo "not implemented yet"

dev.infra: ## Start local infrastructure (Postgres, Redis, MinIO, Mailhog)
	$(COMPOSE) up -d

dev.infra.down: ## Stop local infrastructure
	$(COMPOSE) down

dev.infra.logs: ## Tail logs from local infrastructure
	$(COMPOSE) logs -f

test: ## Run all tests
	@echo "not implemented yet"

lint: ## Run all linters
	@echo "not implemented yet"

format: ## Run all formatters
	@echo "not implemented yet"

clean: ## Clean all build artifacts
	@echo "not implemented yet"

build: ## Build all artifacts
	@echo "not implemented yet"

db.migrate: ## Run database migrations
	@echo "not implemented yet"

db.reset: ## Reset database
	@echo "not implemented yet"

db.seed: ## Seed database
	@echo "not implemented yet"
