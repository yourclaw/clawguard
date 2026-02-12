# ClawGuard — Developer Makefile
# ================================
# Orchestrates all ClawGuard repos for local development.
#
# First-time setup:
#   git clone https://github.com/yourclaw/clawguard.git
#   cd clawguard
#   make bootstrap    — Clone all sibling repos + install + build
#
# Daily workflow:
#   make dev          — Start the web app + hot reload
#   make test         — Run all tests
#   make scan         — Quick demo scan against test fixtures
#
# Full reference:
#   make help         — Show all available targets

SHELL := /bin/bash
.DEFAULT_GOAL := help

# ─────────────────────────────────────────────────────────
# Configuration
# ─────────────────────────────────────────────────────────

# GitHub org — change this if you fork the project
GITHUB_ORG  := yourclaw

# Repo paths (siblings of this repo)
ROOT        := $(shell cd .. && pwd)
RULES       := $(ROOT)/clawguard-rules
SCANNER     := $(ROOT)/clawguard-scanner
CLI         := $(ROOT)/clawguard-cli
WEB         := $(ROOT)/clawguard-web
ALL_REPOS   := $(RULES) $(SCANNER) $(CLI) $(WEB)

# Colors
GREEN  := \033[0;32m
YELLOW := \033[0;33m
CYAN   := \033[0;36m
RED    := \033[0;31m
BOLD   := \033[1m
RESET  := \033[0m

# ─────────────────────────────────────────────────────────
# Help
# ─────────────────────────────────────────────────────────
.PHONY: help
help: ## Show this help message
	@echo ""
	@echo "  $(BOLD)$(CYAN)ClawGuard$(RESET) — Developer Commands"
	@echo "  ════════════════════════════════"
	@echo ""
	@echo "  $(BOLD)First time?$(RESET) Run: $(GREEN)make bootstrap$(RESET)"
	@echo "  $(BOLD)Already set up?$(RESET) Run: $(GREEN)make dev$(RESET)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  $(GREEN)%-20s$(RESET) %s\n", $$1, $$2}'
	@echo ""

# ─────────────────────────────────────────────────────────
# Bootstrap (first-time setup)
# ─────────────────────────────────────────────────────────
.PHONY: bootstrap
bootstrap: clone setup ## First-time setup: clone all repos, install deps, build everything
	@echo ""
	@echo "$(GREEN)$(BOLD)✓ Bootstrap complete!$(RESET)"
	@echo ""
	@echo "  Next steps:"
	@echo "    $(CYAN)make dev$(RESET)       Start the web UI at http://localhost:3000"
	@echo "    $(CYAN)make scan$(RESET)      Run a demo scan against test fixtures"
	@echo "    $(CYAN)make test$(RESET)      Run all tests"
	@echo "    $(CYAN)make doctor$(RESET)    Check which scanning tools are installed"
	@echo ""

.PHONY: clone
clone: ## Clone any missing sibling repos from GitHub
	@echo "$(CYAN)═══ Cloning ClawGuard repos ═══$(RESET)"
	@echo ""
	@if [ -d "$(RULES)" ]; then \
		echo "  $(GREEN)✓$(RESET) clawguard-rules     (already exists)"; \
	else \
		echo "  $(YELLOW)↓$(RESET) Cloning clawguard-rules..."; \
		git clone https://github.com/$(GITHUB_ORG)/clawguard-rules.git $(RULES); \
	fi
	@if [ -d "$(SCANNER)" ]; then \
		echo "  $(GREEN)✓$(RESET) clawguard-scanner   (already exists)"; \
	else \
		echo "  $(YELLOW)↓$(RESET) Cloning clawguard-scanner..."; \
		git clone https://github.com/$(GITHUB_ORG)/clawguard-scanner.git $(SCANNER); \
	fi
	@if [ -d "$(CLI)" ]; then \
		echo "  $(GREEN)✓$(RESET) clawguard-cli       (already exists)"; \
	else \
		echo "  $(YELLOW)↓$(RESET) Cloning clawguard-cli..."; \
		git clone https://github.com/$(GITHUB_ORG)/clawguard-cli.git $(CLI); \
	fi
	@if [ -d "$(WEB)" ]; then \
		echo "  $(GREEN)✓$(RESET) clawguard-web       (already exists)"; \
	else \
		echo "  $(YELLOW)↓$(RESET) Cloning clawguard-web..."; \
		git clone https://github.com/$(GITHUB_ORG)/clawguard-web.git $(WEB); \
	fi
	@echo ""

# ─────────────────────────────────────────────────────────
# Setup (install + build)
# ─────────────────────────────────────────────────────────
.PHONY: setup
setup: check-repos ## Install deps for all repos and link local packages
	@echo "$(CYAN)═══ Setting up all ClawGuard repos ═══$(RESET)"
	@echo ""
	@echo "$(GREEN)[1/6]$(RESET) Installing clawguard-rules..."
	@cd $(RULES) && npm install
	@echo ""
	@echo "$(GREEN)[2/6]$(RESET) Building clawguard-rules..."
	@cd $(RULES) && npm run build
	@echo ""
	@echo "$(GREEN)[3/6]$(RESET) Installing clawguard-scanner (links to local rules)..."
	@cd $(SCANNER) && npm install
	@echo ""
	@echo "$(GREEN)[4/6]$(RESET) Building clawguard-scanner..."
	@cd $(SCANNER) && npm run build
	@echo ""
	@echo "$(GREEN)[5/6]$(RESET) Installing clawguard-cli (links to local scanner + rules)..."
	@cd $(CLI) && npm install
	@echo ""
	@echo "$(GREEN)[6/6]$(RESET) Installing clawguard-web..."
	@cd $(WEB) && npm install
	@echo ""
	@# Create .env.local for web if it doesn't exist
	@if [ ! -f "$(WEB)/.env.local" ]; then \
		echo "$(YELLOW)Creating .env.local for clawguard-web (local dev mode — no database required)$(RESET)"; \
		if [ -f "$(WEB)/.env.example" ]; then \
			cp $(WEB)/.env.example $(WEB)/.env.local; \
		else \
			echo '# ClawGuard Web — Local Development' > $(WEB)/.env.local; \
			echo '# No DATABASE_URL needed — the app uses mock data by default.' >> $(WEB)/.env.local; \
			echo '# DATABASE_URL=postgresql://clawguard:clawguard@localhost:5432/clawguard' >> $(WEB)/.env.local; \
		fi; \
	fi
	@echo ""
	@echo "$(GREEN)✓ Setup complete.$(RESET) Run $(CYAN)make dev$(RESET) to start developing."

.PHONY: check-repos
check-repos:
	@missing=""; \
	for repo in $(ALL_REPOS); do \
		if [ ! -d "$$repo" ]; then \
			missing="$$missing $$(basename $$repo)"; \
		fi; \
	done; \
	if [ -n "$$missing" ]; then \
		echo "$(RED)Error:$(RESET) Missing repos:$$missing"; \
		echo ""; \
		echo "  Run $(CYAN)make bootstrap$(RESET) to clone all repos automatically."; \
		echo "  Or run $(CYAN)make clone$(RESET) to clone only the missing ones."; \
		echo ""; \
		exit 1; \
	fi

# ─────────────────────────────────────────────────────────
# Build
# ─────────────────────────────────────────────────────────
.PHONY: build
build: build-rules build-scanner build-cli build-web ## Build all packages

.PHONY: build-rules
build-rules: ## Build @clawguard/rules
	@echo "$(CYAN)Building rules...$(RESET)"
	@cd $(RULES) && npm run build

.PHONY: build-scanner
build-scanner: ## Build @clawguard/scanner
	@echo "$(CYAN)Building scanner...$(RESET)"
	@cd $(SCANNER) && npm run build

.PHONY: build-cli
build-cli: ## Build @clawguard/cli
	@echo "$(CYAN)Building CLI...$(RESET)"
	@cd $(CLI) && npm run build

.PHONY: build-web
build-web: ## Build the web app (Next.js production build)
	@echo "$(CYAN)Building web app...$(RESET)"
	@cd $(WEB) && npx next build --webpack

# ─────────────────────────────────────────────────────────
# Dev
# ─────────────────────────────────────────────────────────
.PHONY: dev
dev: ## Start the web app in dev mode (auto-reloads)
	@echo "$(CYAN)═══ Starting ClawGuard Dev Server ═══$(RESET)"
	@echo ""
	@echo "  $(BOLD)Local Development$(RESET)"
	@echo "  ────────────────"
	@echo "  Web UI:   $(GREEN)http://localhost:3000$(RESET)"
	@echo "  API:      $(GREEN)http://localhost:3000/api/v1/check?name=memory-manager$(RESET)"
	@echo "  Skills:   $(GREEN)http://localhost:3000/skills$(RESET)"
	@echo "  Scan:     $(GREEN)http://localhost:3000/scan$(RESET)"
	@echo ""
	@echo "  $(BOLD)Production$(RESET)"
	@echo "  ──────────"
	@echo "  Website:  $(GREEN)https://clawguard.sh$(RESET)"
	@echo "  API:      $(GREEN)https://clawguard.sh/api/v1/check?name=<skill>$(RESET)"
	@echo ""
	@echo "  $(YELLOW)Tip:$(RESET) For CLI dev, run in another terminal:"
	@echo "    node $(CLI)/bin/clawguard.js scan $(RULES)/test-fixtures/malicious/data-exfiltration-skill"
	@echo ""
	@cd $(WEB) && npx next dev --webpack

.PHONY: dev-web
dev-web: dev ## Alias for dev

# ─────────────────────────────────────────────────────────
# Database (local development)
# ─────────────────────────────────────────────────────────
.PHONY: db-start
db-start: ## Start local PostgreSQL via Docker for development
	@echo "$(CYAN)Starting local PostgreSQL...$(RESET)"
	@if docker ps --format '{{.Names}}' | grep -q clawguard-db; then \
		echo "  $(GREEN)✓$(RESET) clawguard-db already running"; \
	else \
		docker run -d \
			--name clawguard-db \
			-e POSTGRES_USER=clawguard \
			-e POSTGRES_PASSWORD=clawguard \
			-e POSTGRES_DB=clawguard \
			-p 5432:5432 \
			postgres:16-alpine 2>/dev/null || \
			docker start clawguard-db 2>/dev/null; \
		echo "  Waiting for PostgreSQL to accept connections..."; \
		for i in 1 2 3 4 5 6 7 8 9 10; do \
			docker exec clawguard-db pg_isready -U clawguard >/dev/null 2>&1 && break; \
			sleep 1; \
		done; \
		echo "  $(GREEN)✓$(RESET) PostgreSQL running at $(GREEN)localhost:5432$(RESET)"; \
		echo "  Connection: postgresql://clawguard:clawguard@localhost:5432/clawguard"; \
	fi

.PHONY: db-stop
db-stop: ## Stop the local PostgreSQL container
	@echo "$(YELLOW)Stopping local PostgreSQL...$(RESET)"
	@docker stop clawguard-db 2>/dev/null || true
	@echo "$(GREEN)✓$(RESET) Stopped."

.PHONY: db-reset
db-reset: ## Reset the local database (destroy container + volume, recreate, migrate)
	@echo "$(YELLOW)Resetting local database...$(RESET)"
	@docker rm -f -v clawguard-db 2>/dev/null || true
	@$(MAKE) db-start
	@echo "$(CYAN)Waiting for PostgreSQL to accept connections...$(RESET)"
	@for i in 1 2 3 4 5 6 7 8 9 10; do \
		docker exec clawguard-db pg_isready -U clawguard >/dev/null 2>&1 && break; \
		sleep 1; \
	done
	@$(MAKE) db-migrate
	@echo "$(GREEN)✓$(RESET) Database reset — run $(CYAN)make seed$(RESET) to populate."

.PHONY: db-migrate
db-migrate: ## Run Drizzle migrations against local database
	@echo "$(CYAN)Running migrations...$(RESET)"
	@cd $(WEB) && set -a && [ -f .env.local ] && . ./.env.local; npx drizzle-kit push
	@echo "$(GREEN)✓$(RESET) Migrations complete."

# ─────────────────────────────────────────────────────────
# Scan Worker
# ─────────────────────────────────────────────────────────
WORKER_IMAGE := clawguard-worker

.PHONY: worker
worker: worker-build ## Start the scan worker via Docker (default — all scanner tools included)
	@echo "$(CYAN)═══ Starting ClawGuard Scan Worker (Docker) ═══$(RESET)"
	@echo ""
	@echo "  Connecting to: $(GREEN)$${CLAWGUARD_URL:-http://host.docker.internal:3000}$(RESET)"
	@echo ""
	@cd $(WEB) && set -a && [ -f .env.local ] && . ./.env.local; \
	docker run --rm \
		-e CLAWGUARD_URL=$${CLAWGUARD_URL:-http://host.docker.internal:3000} \
		$${WORKER_API_KEY:+-e WORKER_API_KEY=$$WORKER_API_KEY} \
		$${SCAN_INTERVAL_MS:+-e SCAN_INTERVAL_MS=$$SCAN_INTERVAL_MS} \
		$${SCAN_BATCH_SIZE:+-e SCAN_BATCH_SIZE=$$SCAN_BATCH_SIZE} \
		$${SCAN_SINGLE_CYCLE:+-e SCAN_SINGLE_CYCLE=$$SCAN_SINGLE_CYCLE} \
		$(WORKER_IMAGE)

.PHONY: worker-build
worker-build: ## Build the scan worker Docker image
	@echo "$(CYAN)Building worker Docker image...$(RESET)"
	@cd $(ROOT) && docker build -f clawguard-web/Dockerfile.worker -t $(WORKER_IMAGE) .
	@echo "$(GREEN)✓$(RESET) Image built: $(WORKER_IMAGE)"

.PHONY: worker-local
worker-local: ## Start the scan worker directly on host (requires gitleaks, semgrep, etc.)
	@echo "$(CYAN)═══ Starting ClawGuard Scan Worker (local) ═══$(RESET)"
	@echo ""
	@cd $(WEB) && set -a && [ -f .env.local ] && . ./.env.local; \
	CLAWGUARD_URL=$${CLAWGUARD_URL:-http://localhost:3000} \
	npx tsx src/scripts/scan-worker.ts

# ─────────────────────────────────────────────────────────
# Seed
# ─────────────────────────────────────────────────────────
.PHONY: seed
seed: ## Seed the database (skips already-seeded fixtures, imports registry skills)
	@echo "$(CYAN)Seeding database...$(RESET)"
	@cd $(WEB) && set -a && [ -f .env.local ] && . ./.env.local; npx tsx src/scripts/seed.ts
	@echo "$(GREEN)✓$(RESET) Seed complete."

.PHONY: seed-force
seed-force: ## Seed the database — rescan ALL fixtures (slow, use after rule changes)
	@echo "$(CYAN)Seeding database (force rescan)...$(RESET)"
	@cd $(WEB) && set -a && [ -f .env.local ] && . ./.env.local; npx tsx src/scripts/seed.ts --force
	@echo "$(GREEN)✓$(RESET) Seed complete."

# ─────────────────────────────────────────────────────────
# Test
# ─────────────────────────────────────────────────────────
.PHONY: test
test: test-rules test-scanner ## Run all tests

.PHONY: test-rules
test-rules: ## Run rules tests
	@echo "$(CYAN)Testing rules...$(RESET)"
	@cd $(RULES) && npm run test:run

.PHONY: test-scanner
test-scanner: ## Run scanner tests
	@echo "$(CYAN)Testing scanner...$(RESET)"
	@cd $(SCANNER) && npm run test:run

.PHONY: test-watch
test-watch: ## Run tests in watch mode (rules)
	@cd $(RULES) && npm test

# ─────────────────────────────────────────────────────────
# Lint
# ─────────────────────────────────────────────────────────
.PHONY: lint
lint: ## Lint all repos
	@echo "$(CYAN)Linting rules...$(RESET)"
	-@cd $(RULES) && npm run lint 2>/dev/null || true
	@echo "$(CYAN)Linting scanner...$(RESET)"
	-@cd $(SCANNER) && npm run lint 2>/dev/null || true
	@echo "$(CYAN)Linting CLI...$(RESET)"
	-@cd $(CLI) && npm run lint 2>/dev/null || true
	@echo "$(CYAN)Linting web...$(RESET)"
	-@cd $(WEB) && npx next lint 2>/dev/null || true

# ─────────────────────────────────────────────────────────
# Scan (demo / quick test)
# ─────────────────────────────────────────────────────────
.PHONY: scan
scan: ## Run a demo scan against test fixtures
	@echo "$(CYAN)═══ Scanning malicious test fixture ═══$(RESET)"
	@echo ""
	@node $(CLI)/bin/clawguard.js scan $(RULES)/test-fixtures/malicious/data-exfiltration-skill --builtin-only --skip-ai
	@echo ""
	@echo "$(CYAN)═══ Scanning benign test fixture ═══$(RESET)"
	@echo ""
	@node $(CLI)/bin/clawguard.js scan $(RULES)/test-fixtures/benign/memory-manager-skill --builtin-only --skip-ai

.PHONY: scan-all-fixtures
scan-all-fixtures: ## Scan every test fixture
	@for dir in $(RULES)/test-fixtures/malicious/*/; do \
		echo "$(CYAN)Scanning: $$(basename $$dir)$(RESET)"; \
		node $(CLI)/bin/clawguard.js scan "$$dir" --builtin-only --skip-ai --format ci; \
		echo ""; \
	done
	@for dir in $(RULES)/test-fixtures/benign/*/; do \
		echo "$(CYAN)Scanning: $$(basename $$dir)$(RESET)"; \
		node $(CLI)/bin/clawguard.js scan "$$dir" --builtin-only --skip-ai --format ci; \
		echo ""; \
	done

.PHONY: doctor
doctor: ## Check which external scanning tools are installed
	@node $(CLI)/bin/clawguard.js doctor

# ─────────────────────────────────────────────────────────
# Clean
# ─────────────────────────────────────────────────────────
.PHONY: clean
clean: ## Remove node_modules and dist from all repos
	@echo "$(YELLOW)Cleaning all repos...$(RESET)"
	@rm -rf $(RULES)/node_modules $(RULES)/dist
	@rm -rf $(SCANNER)/node_modules $(SCANNER)/dist
	@rm -rf $(CLI)/node_modules $(CLI)/dist
	@rm -rf $(WEB)/node_modules $(WEB)/.next
	@echo "$(GREEN)✓ Clean.$(RESET)"

.PHONY: clean-all
clean-all: clean ## Full reset: clean all repos + destroy Docker DB container + volume
	@docker rm -f -v clawguard-db 2>/dev/null || true
	@echo "$(GREEN)✓$(RESET) Removed clawguard-db container and volume."
	@echo "  Run $(CYAN)make bootstrap$(RESET) to start from scratch."

# ─────────────────────────────────────────────────────────
# Rebuild (clean + setup + build + test)
# ─────────────────────────────────────────────────────────
.PHONY: rebuild
rebuild: clean setup build test ## Full clean rebuild with tests
	@echo "$(GREEN)✓ Full rebuild complete.$(RESET)"

# ─────────────────────────────────────────────────────────
# Status
# ─────────────────────────────────────────────────────────
.PHONY: status
status: ## Show the status of all repos
	@echo ""
	@echo "  $(BOLD)$(CYAN)ClawGuard Repo Status$(RESET)"
	@echo "  ════════════════════"
	@echo ""
	@for repo in $(ALL_REPOS); do \
		name=$$(basename $$repo); \
		if [ -d "$$repo" ]; then \
			cloned="$(GREEN)cloned$(RESET)"; \
		else \
			cloned="$(RED)missing$(RESET)"; \
			printf "  %-24s %b\n" "$$name" "$$cloned"; \
			continue; \
		fi; \
		if [ -d "$$repo/node_modules" ]; then deps="$(GREEN)deps ✓$(RESET)"; else deps="$(YELLOW)no deps$(RESET)"; fi; \
		if [ -d "$$repo/dist" ] || [ -d "$$repo/.next" ]; then built="$(GREEN)built ✓$(RESET)"; else built="$(YELLOW)not built$(RESET)"; fi; \
		printf "  %-24s %b  %b  %b\n" "$$name" "$$cloned" "$$deps" "$$built"; \
	done
	@echo ""
	@echo "  $(BOLD)Environments$(RESET)"
	@echo "  ────────────"
	@echo "  Local:      $(GREEN)http://localhost:3000$(RESET)"
	@echo "  Production: $(GREEN)https://clawguard.sh$(RESET)"
	@echo ""

# ─────────────────────────────────────────────────────────
# Update (pull latest on all repos)
# ─────────────────────────────────────────────────────────
.PHONY: update
update: ## Pull latest changes on all repos
	@echo "$(CYAN)Pulling latest changes...$(RESET)"
	@for repo in $(ALL_REPOS); do \
		name=$$(basename $$repo); \
		if [ -d "$$repo" ]; then \
			echo "  $(GREEN)↓$(RESET) $$name"; \
			cd $$repo && git pull --rebase 2>/dev/null || echo "    $(YELLOW)⚠ pull failed (uncommitted changes?)$(RESET)"; \
		else \
			echo "  $(YELLOW)⚠$(RESET) $$name (not cloned)"; \
		fi; \
	done
	@echo ""
	@echo "$(GREEN)✓$(RESET) Updated. Run $(CYAN)make setup$(RESET) if dependencies changed."
