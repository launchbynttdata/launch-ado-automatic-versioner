#!/bin/bash

# Setup script for AI Code Template Go
# This script helps set up the development environment

set -e

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

echo -e "${GREEN}Setting up AI Code Template Go development environment...${NC}"

# Check if Go is installed
if ! command -v go &> /dev/null; then
    echo -e "${RED}Error: Go is not installed. Please install Go 1.27.5 or later.${NC}"
    echo -e "${YELLOW}Visit: https://golang.org/doc/install${NC}"
    exit 1
fi

# Check Go version
GO_VERSION=$(go version | awk '{print $3}' | sed 's/go//')
echo -e "${GREEN}Found Go version: ${GO_VERSION}${NC}"

# Install Go tools and dependencies via Makefile
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
echo -e "${YELLOW}Installing Go tools and dependencies...${NC}"
(cd "$PROJECT_ROOT" && make deps)

install_pre_commit_hooks() {
    local expected_version="$1"
    shift

    if command -v pre-commit &> /dev/null; then
        echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
        (cd "$PROJECT_ROOT" && pre-commit install)
        return 0
    fi

    local py_cmd=""
    local candidate
    local py_ver
    for candidate in "$@"; do
        if command -v "$candidate" &> /dev/null && \
           py_ver=$("$candidate" -m pre_commit --version 2>/dev/null) && \
           printf '%s\n' "$py_ver" | awk -v ver="$expected_version" '$1 == "pre-commit" && $2 == ver {found=1} END {exit !found}'; then
            py_cmd="$candidate"
            break
        fi
    done

    if [ -n "$py_cmd" ]; then
        echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
        (cd "$PROJECT_ROOT" && "$py_cmd" -m pre_commit install)
        echo -e "${YELLOW}Note: pre-commit hooks installed, but 'pre-commit' is not on PATH; add pip's script directory to PATH to run 'pre-commit' directly${NC}"
    else
        echo -e "${YELLOW}Skipping pre-commit hooks installation (pre-commit ${expected_version} not found on PATH or via python -m pre_commit; ensure pip's script directory is on PATH and run 'pre-commit install')${NC}"
    fi
}

# Install and configure pre-commit hooks (reading pinned version from .tool-versions only if needed)
if command -v pre-commit &> /dev/null; then
    echo -e "${GREEN}pre-commit is already installed${NC}"
    install_pre_commit_hooks ""
else
    if [ ! -f "$PROJECT_ROOT/.tool-versions" ]; then
        echo -e "${RED}Error: .tool-versions file not found${NC}"
        exit 1
    fi

    PRE_COMMIT_VERSION=$(awk '$1 == "pre-commit" {print $2; exit}' "$PROJECT_ROOT/.tool-versions")
    if [ -z "$PRE_COMMIT_VERSION" ]; then
        echo -e "${RED}Error: pre-commit version not found in .tool-versions${NC}"
        exit 1
    fi

    if command -v mise &> /dev/null; then
        echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via mise...${NC}"
        mise install pre-commit@"${PRE_COMMIT_VERSION}"
        echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
        (cd "$PROJECT_ROOT" && mise exec pre-commit@"${PRE_COMMIT_VERSION}" -- pre-commit install)
    elif command -v pip3 &> /dev/null; then
        echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via pip3...${NC}"
        pip_bin="$(command -v pip3)"
        if ! pip3 install "pre-commit==${PRE_COMMIT_VERSION}"; then
            echo -e "${YELLOW}Warning: pip3 install failed (for example PEP 668 externally-managed-environment); install pre-commit==${PRE_COMMIT_VERSION} via mise or pipx and run 'pre-commit install'${NC}"
        else
            install_pre_commit_hooks "$PRE_COMMIT_VERSION" "$(dirname "$pip_bin")/python3" python3
        fi
    elif command -v pip &> /dev/null; then
        echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via pip...${NC}"
        pip_bin="$(command -v pip)"
        if ! pip install "pre-commit==${PRE_COMMIT_VERSION}"; then
            echo -e "${YELLOW}Warning: pip install failed (for example PEP 668 externally-managed-environment); install pre-commit==${PRE_COMMIT_VERSION} via mise or pipx and run 'pre-commit install'${NC}"
        else
            install_pre_commit_hooks "$PRE_COMMIT_VERSION" "$(dirname "$pip_bin")/python" "$(dirname "$pip_bin")/python3" python python3
        fi
    else
        echo -e "${YELLOW}Note: mise/pip not found. Please install pre-commit==${PRE_COMMIT_VERSION} manually.${NC}"
        echo -e "${YELLOW}Visit: https://pre-commit.com/#install${NC}"
    fi
fi

# Create .env file from example if it doesn't exist
if [ ! -f .env ]; then
    if [ -f .env.example ]; then
        echo -e "${YELLOW}Creating .env file from .env.example...${NC}"
        cp .env.example .env
        echo -e "${YELLOW}Please review and update .env with your configuration${NC}"
    fi
fi

# Run initial tests
echo -e "${YELLOW}Running initial tests...${NC}"
go test ./...

# Run initial linting
echo -e "${YELLOW}Running initial linting...${NC}"
if command -v golangci-lint &> /dev/null; then
    golangci-lint run
else
    echo -e "${YELLOW}Skipping linting (golangci-lint not found)${NC}"
fi

echo -e "${GREEN}Setup completed successfully!${NC}"
echo -e "${YELLOW}Next steps:${NC}"
echo -e "  1. Review and update .env file with your configuration"
echo -e "  2. Run 'make help' to see available commands"
echo -e "  3. Run 'make test' to run tests"
echo -e "  4. Run 'make build' to build the application"
echo -e "  5. Run 'make docker-build' to build Docker image"
echo -e "  6. Start developing your application!"
