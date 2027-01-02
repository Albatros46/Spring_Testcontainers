#!/usr/bin/env bash
# Stops the local SonarQube stack. Volumes are kept (no -v): the analysis history stays on disk.
set -euo pipefail
cd "$(dirname "$0")/../sonar"
docker compose down
echo "SonarQube stack stopped. Volumes kept."
