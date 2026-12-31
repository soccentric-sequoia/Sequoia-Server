# Master Makefile for ACU Full Test Project
# Docker-based builds: the default (and only) build path is Docker.

.DEFAULT_GOAL := all

.PHONY: all build clean test format cppcheck doc help
.PHONY: docker-build docker-configure docker-clean docker-shell docker-install docker-image docker-test
.PHONY: docker-image-server docker-build-server docker-test-server docker-clean-server docker-shell-server
.PHONY: deploy deploy-a deploy-b run-a run-b list setup-completion

# Build directories (separate to avoid CMake cache conflicts)
CROSS_BUILD_DIR  := build/cross

# Parallel jobs (override with make JOBS=N)
JOBS := $(shell nproc)
# QEMU ARM64 emulation can't sustain as many parallel GCC processes as the
# host; cap Docker cross-builds to avoid cc1plus segfaults under heavy load.
DOCKER_JOBS := $(shell echo $$(( $(shell nproc) < 4 ? $(shell nproc) : 4 )))
DOCKER_IMAGE := sequoia

# Mount the *parent* Sequoia/ directory so both Sequoia-Client, Sequoia-Server, and
# Sequoia-HAL are visible inside the container.
Sequoia_ROOT := $(shell dirname $(realpath $(CURDIR)))
DOCKER_SRC_DIR         := /workspace/Sequoia-Client
DOCKER_CROSS_BUILD_DIR := $(DOCKER_SRC_DIR)/build/cross

# Server (x86 Ubuntu) Docker settings - use the unified image we just built
DOCKER_SERVER_IMAGE     := sequoia-dev
DOCKER_SERVER_SRC_DIR   := /workspace/Sequoia-Server
DOCKER_SERVER_BUILD_DIR := $(DOCKER_SERVER_SRC_DIR)/build/docker

# Host architecture as shown by file(1) (e.g. x86-64, aarch64)
HOST_ARCH := $(shell uname -m | sed 's/x86_64/x86-64/')

# IP addresses for NVIDIA devices
IP_A := 192.168.1.3
IP_B := 192.168.1.13

# User/Password for SSH/SCP
USER := nvidia
PASS := nvidia
SSHPASS := sshpass -p $(PASS)
SSH := $(SSHPASS) ssh -o StrictHostKeyChecking=no
SCP := $(SSHPASS) scp -o StrictHostKeyChecking=no

# Default target
all: docker-build-server ## Default target: x86 production build (Docker)

# Deploy to remote target: $(1)=IP address
define deploy_remote
	@echo "Deploying to $(1)..."
	$(SSH) $(USER)@$(1) "rm -rf /tmp/acu-test && mkdir -p /tmp/acu-test"
	$(SCP) -r $(CROSS_BUILD_DIR)/lib $(USER)@$(1):/tmp/acu-test/
	$(SCP) -r $(CROSS_BUILD_DIR)/bin $(USER)@$(1):/tmp/acu-test/
endef

# Run apps on remote target: $(1)=IP address
define run_remote
	@APP="$(word 2, $(MAKECMDGOALS))"; \
	ARGS="$(wordlist 3, $(words $(MAKECMDGOALS)), $(MAKECMDGOALS))"; \
	if [ -z "$$APP" ]; then \
		echo "Running all test applications on $(1)..."; \
		for name in $$($(SSH) $(USER)@$(1) "ls /tmp/acu-test/bin/"); do \
			echo "--- Running $$name ---"; \
			$(SSH) $(USER)@$(1) "cd /tmp/acu-test && ./bin/$$name" || true; \
		done; \
	else \
		echo "Running $$APP on $(1) with args: $$ARGS"; \
		$(SSH) $(USER)@$(1) "cd /tmp/acu-test && ./bin/$$APP $$ARGS"; \
	fi
endef

# =============================================================================
# Build & test (Docker)
# =============================================================================

build: docker-build-server ## Build the Server (x86) in Docker
test: docker-test-server ## Run server unit tests in Docker (x86)

# =============================================================================
# Common for native and Cross
# =============================================================================

clean: ## Remove build directory
	@echo "Cleaning build directory..."
	rm -rf build

list: ## List available test applications
	@echo "Cross ($(CROSS_BUILD_DIR)):"
	@ls -1 $(CROSS_BUILD_DIR)/bin/ 2>/dev/null | sed 's/^/    /' || echo "    (none - run 'make docker-build' first)"

# =============================================================================
# Cross builds (Docker)
# =============================================================================

# -t: allocate a pseudo-TTY so Ctrl-C (SIGINT) is forwarded to the container
# --init: use tini as PID 1 to properly propagate signals to child processes (e.g. ninja)
# ccache volume: persist compilation cache across docker runs
# Sequoia_ROOT is mounted so ../Sequoia-HAL/protos and ../Sequoia-HAL/src resolve inside the container.
# Only ask for a TTY when there is one, so CI/basecamp runs work unattended.
DOCKER_TTY := $(shell [ -t 0 ] && echo -t)
DOCKER_RUN := docker run --rm $(DOCKER_TTY) --init --platform linux/arm64 -v $(Sequoia_ROOT):/workspace -v ccache-sequoia-client:/home/rpi/.ccache $(DOCKER_IMAGE) bash -c

# Run command for the server x86 container
DOCKER_SERVER_RUN := docker run --rm $(DOCKER_TTY) --init --platform linux/amd64 -v $(Sequoia_ROOT):/workspace -v ccache-sequoia-server:/home/sequoia/.ccache $(DOCKER_SERVER_IMAGE) bash -c

# Host prerequisites. Never uses sudo: Docker must already be installed and
# the current user must be in the docker group. Everything else (buildx,
# emulation, toolchains) is fetched through Docker into $$HOME.
.PHONY: setup docker-install
setup: docker-install ## Prepare host: Docker access, buildx, emulation (no sudo)
	@docker buildx version >/dev/null 2>&1 || { \
		echo "Installing docker buildx plugin into $$HOME/.docker/cli-plugins..."; \
		mkdir -p "$$HOME/.docker/cli-plugins" && \
		c=$$(docker create docker/buildx-bin /buildx) && \
		docker cp "$$c:/buildx" "$$HOME/.docker/cli-plugins/docker-buildx" && \
		docker rm "$$c" >/dev/null; }
	@[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ] || docker run --privileged --rm tonistiigi/binfmt --install arm64
	@[ -d ../Sequoia-HAL ] || { echo "Fetching soccentric-sequoia/Sequoia-HAL into ../Sequoia-HAL..."; \
		if command -v git >/dev/null 2>&1; then git clone --depth 1 https://github.com/soccentric-sequoia/Sequoia-HAL.git ../Sequoia-HAL; \
		else mkdir -p ../Sequoia-HAL && { curl -fsSL https://github.com/soccentric-sequoia/Sequoia-HAL/archive/HEAD.tar.gz 2>/dev/null || \
		     wget -qO- https://github.com/soccentric-sequoia/Sequoia-HAL/archive/HEAD.tar.gz; } | tar xz --strip-components=1 -C ../Sequoia-HAL; fi; }
	@echo "Host is ready."

docker-install: ## Verify Docker is installed and usable without sudo
	@command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker is not installed. Ask an admin to install it and add $$(id -un) to the docker group."; exit 1; }
	@docker info >/dev/null 2>&1 || { echo "ERROR: cannot reach the Docker daemon as $$(id -un). Add this user to the docker group."; exit 1; }

docker-image: docker-install ## Build Docker image (ARM64) if not exists
	@if ! docker image inspect $(DOCKER_IMAGE) >/dev/null 2>&1; then \
		echo "Building Docker image $(DOCKER_IMAGE)..."; \
		$(MAKE) -C docker build; \
	else \
		echo "Docker image $(DOCKER_IMAGE) already exists."; \
	fi

docker-configure: docker-image ## Configure project with Docker/Ninja
	@echo "Configuring project with Docker/Ninja..."
	$(DOCKER_RUN) "mkdir -p $(DOCKER_CROSS_BUILD_DIR) && cd $(DOCKER_CROSS_BUILD_DIR) && cmake -GNinja -DBUILD_TESTS=ON $(DOCKER_SRC_DIR)"

docker-build: docker-image ## Build project with Docker/Ninja
	@echo "Building project with Docker/Ninja..."
	$(DOCKER_RUN) "if [ ! -f $(DOCKER_CROSS_BUILD_DIR)/build.ninja ]; then mkdir -p $(DOCKER_CROSS_BUILD_DIR) && cd $(DOCKER_CROSS_BUILD_DIR) && cmake -GNinja -DBUILD_TESTS=ON $(DOCKER_SRC_DIR); fi && cd $(DOCKER_CROSS_BUILD_DIR) && ninja -j$(DOCKER_JOBS)"

docker-test: docker-build
	@echo "Running tests in Docker (ARM64 via QEMU)..."
	$(DOCKER_RUN) "cd $(DOCKER_CROSS_BUILD_DIR) && ctest --output-on-failure"

docker-clean: docker-image ## Clean Docker build artifacts
	@echo "Cleaning Docker build directory..."
	$(DOCKER_RUN) "rm -rf $(DOCKER_CROSS_BUILD_DIR)"

docker-shell: docker-image ## Start Docker shell for development
	@echo "Starting Docker shell for development..."
	docker run -it --rm --platform linux/arm64 -v $(Sequoia_ROOT):/workspace -v ccache-sequoia-client:/home/rpi/.ccache $(DOCKER_IMAGE) bash

# =============================================================================
# Server builds (x86 Ubuntu 22.04 via Docker)
# =============================================================================

docker-image-server: ## Build server Docker image (x86) if not exists
	@if ! docker image inspect $(DOCKER_SERVER_IMAGE) >/dev/null 2>&1; then \
		echo "Building Docker image $(DOCKER_SERVER_IMAGE) for x86 Ubuntu..."; \
		$(MAKE) -C docker build-server IMAGE_NAME=$(DOCKER_SERVER_IMAGE); \
	else \
		echo "Docker image $(DOCKER_SERVER_IMAGE) already exists."; \
	fi

docker-build-server: docker-image-server ## Build Sequoia Server (x86) with Docker/Ninja
	@echo "Building Sequoia Server in Docker (x86 Ubuntu 22.04)..."
	$(DOCKER_SERVER_RUN) "if [ ! -f $(DOCKER_SERVER_BUILD_DIR)/build.ninja ]; then \
		mkdir -p $(DOCKER_SERVER_BUILD_DIR) && \
		cd $(DOCKER_SERVER_BUILD_DIR) && \
		cmake -GNinja -DBUILD_TESTS=ON $(DOCKER_SERVER_SRC_DIR); \
	fi && cd $(DOCKER_SERVER_BUILD_DIR) && ninja -j$(DOCKER_JOBS)"

docker-test-server: docker-build-server ## Run server unit tests in Docker (x86)
	@echo "Running Sequoia Server unit tests in Docker (x86)..."
	$(DOCKER_SERVER_RUN) "cd $(DOCKER_SERVER_BUILD_DIR) && ctest --output-on-failure"

docker-clean-server: docker-image-server ## Clean server Docker build artifacts
	@echo "Cleaning Sequoia Server Docker build directory..."
	$(DOCKER_SERVER_RUN) "rm -rf $(DOCKER_SERVER_BUILD_DIR)"

docker-shell-server: docker-image-server ## Start server Docker shell (x86)
	@echo "Starting Sequoia Server Docker shell (x86 Ubuntu)..."
	docker run -it --rm --platform linux/amd64 -v $(Sequoia_ROOT):/workspace -v ccache-sequoia-server:/home/sequoia/.ccache $(DOCKER_SERVER_IMAGE) bash

# =============================================================================
# Deploy & Run (on target device)
# =============================================================================

deploy: deploy-a deploy-b ## Deploy to all devices (deploy-a + deploy-b)

deploy-a: docker-build ## Deploy lib and bin to $(IP_A)
	$(call deploy_remote,$(IP_A))

deploy-b: docker-build ## Deploy lib and bin to $(IP_B)
	$(call deploy_remote,$(IP_B))

run-a: deploy-a ## Run test app on $(IP_A) (usage: make run-a [name] [args...], no args = run all)
	$(call run_remote,$(IP_A))

run-b: deploy-b ## Run test app on $(IP_B) (usage: make run-b [name] [args...], no args = run all)
	$(call run_remote,$(IP_B))

# =============================================================================
# Code quality & Docs (run inside the Docker build container)
# =============================================================================

format: docker-image ## Format code with clang-format (in Docker)
	@echo "Running clang-format in Docker..."
	$(DOCKER_RUN) "cd $(DOCKER_CROSS_BUILD_DIR) && ninja format"

cppcheck: docker-image ## Run static analysis with cppcheck (in Docker)
	@echo "Running cppcheck in Docker..."
	$(DOCKER_RUN) "cd $(DOCKER_CROSS_BUILD_DIR) && ninja cppcheck"

doc: docker-image ## Generate Doxygen documentation (in Docker)
	@echo "Generating documentation in Docker..."
	$(DOCKER_RUN) "cd $(DOCKER_CROSS_BUILD_DIR) && ninja doc_doxygen"

# =============================================================================
# Misc
# =============================================================================

setup-completion:
	@echo "Setting up bash completion for make..."
	@if ! grep -q "source $(CURDIR)/make_completion.bash" ~/.bashrc; then \
		echo "source $(CURDIR)/make_completion.bash" >> ~/.bashrc; \
		echo "Added completion to ~/.bashrc. Restart your shell or run 'source ~/.bashrc' to activate."; \
	else \
		echo "Completion already set up in ~/.bashrc."; \
	fi

# =============================================================================
# Help
# =============================================================================

# ── Fleet-standard aliases ────────────────────────────────────────────────────
# Same verbs mean the same thing in every repo; these forward to this
# repo's own targets rather than duplicating their recipes.
.PHONY: fmt lint
fmt: format ## Alias for format
lint: cppcheck ## Alias for cppcheck

# ── Help ──────────────────────────────────────────────────────────────────────
# Targets are self-documenting: text after `## ` on a target line is picked up
# by `make help` automatically, so the listing can never drift from the rules.
.PHONY: help
help: ## Show this help
	@printf '\n  \033[1m%s\033[0m\n' 'Sequoia-Server'
	@printf '  Usage: make <target> [VAR=value ...]\n'
	@printf '\n'
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z0-9_.\/-]+:.*?## / { printf "    \033[36m%-24s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf '\n'

# Standard fleet target: run the same stages as .basecamp.yml locally.
.PHONY: ci
ci: ## Run the Basecamp pipeline stages locally (setup, build, test, lint)
	@./bootstrap.sh
