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
    echo -e "${RED}Error: Go is not installed. Please install Go 1.23 or later.${NC}"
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

# Install and configure pre-commit hooks using the version pinned in .tool-versions
PRE_COMMIT_VERSION=$(awk '$1 == "pre-commit" {print $2; exit}' "$PROJECT_ROOT/.tool-versions")
if [ -z "$PRE_COMMIT_VERSION" ]; then
    echo -e "${RED}Error: pre-commit version not found in .tool-versions${NC}"
    exit 1
fi

if command -v pre-commit &> /dev/null; then
    echo -e "${GREEN}pre-commit is already installed${NC}"
    echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
    (cd "$PROJECT_ROOT" && pre-commit install)
elif command -v mise &> /dev/null; then
    echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via mise...${NC}"
    mise install pre-commit@"${PRE_COMMIT_VERSION}"
    echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
    (cd "$PROJECT_ROOT" && mise exec pre-commit@"${PRE_COMMIT_VERSION}" -- pre-commit install)
elif command -v pip3 &> /dev/null; then
    echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via pip3...${NC}"
    pip3 install "pre-commit==${PRE_COMMIT_VERSION}"
    echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
    (cd "$PROJECT_ROOT" && pre-commit install)
elif command -v pip &> /dev/null; then
    echo -e "${YELLOW}Installing pre-commit==${PRE_COMMIT_VERSION} via pip...${NC}"
    pip install "pre-commit==${PRE_COMMIT_VERSION}"
    echo -e "${YELLOW}Installing pre-commit hooks...${NC}"
    (cd "$PROJECT_ROOT" && pre-commit install)
else
    echo -e "${YELLOW}Note: mise/pip not found. Please install pre-commit==${PRE_COMMIT_VERSION} manually.${NC}"
    echo -e "${YELLOW}Visit: https://pre-commit.com/#install${NC}"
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
