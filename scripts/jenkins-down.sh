#!/bin/bash

# Get the directory of the script
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
# Resolve repo root
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

# Stop and remove Docker Compose containers
docker compose -f "$REPO_ROOT/jenkins/compose.yaml" down
rc=$?

# List remaining volumes
VOLUME_LIST=$(docker volume ls --filter name=sta-jenkins -q)

# Check if any volumes remain
if [ -n "$VOLUME_LIST" ]; then
    echo "Remaining volumes:"
    echo "$VOLUME_LIST"
fi

# Exit with the Compose exit code
exit $rc
