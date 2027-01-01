#!/bin/bash
set -euo pipefail

# Resolve repo root
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

# Step 1: Copy .env.example to .env if missing
if [ ! -f "$REPO_ROOT/jenkins/.env" ]; then
    cp "$REPO_ROOT/jenkins/.env.example" "$REPO_ROOT/jenkins/.env"
fi

# Step 2: Generate SSH key pair if missing
SSH_KEY_DIR="$REPO_ROOT/jenkins/secrets"
SSH_KEY_FILE="$SSH_KEY_DIR/agent_key"
SSH_KEY_PUB_FILE="$SSH_KEY_DIR/agent_key.pub"

if [ ! -f "$SSH_KEY_FILE" ]; then
    mkdir -p "$SSH_KEY_DIR"
    ssh-keygen -t ed25519 -N "" -C "sta-jenkins-agent" -f "$SSH_KEY_FILE"
    chmod 600 "$SSH_KEY_FILE"
fi

# Fixed agent host key: the controller pins its public key, so it must survive container restarts.
HOST_KEY_FILE="$SSH_KEY_DIR/ssh_host_ed25519_key"
if [ -d "$HOST_KEY_FILE" ] && [ -z "$(ls -A "$HOST_KEY_FILE")" ]; then rmdir "$HOST_KEY_FILE"; fi
if [ ! -f "$HOST_KEY_FILE" ]; then
    mkdir -p "$SSH_KEY_DIR"
    ssh-keygen -t ed25519 -N "" -C "sta-jenkins-agent-host" -f "$HOST_KEY_FILE" -q
fi
HOST_PUB=$(cat "$HOST_KEY_FILE.pub")
# Step 3: Update .env with SSH public key
TMP_ENV="$REPO_ROOT/jenkins/.env.tmp"
grep -v -e '^JENKINS_AGENT_SSH_PUBKEY=' -e '^JENKINS_AGENT_HOST_PUBKEY=' "$REPO_ROOT/jenkins/.env" > "$TMP_ENV"
echo "JENKINS_AGENT_HOST_PUBKEY=$HOST_PUB" >> "$TMP_ENV"
echo "JENKINS_AGENT_SSH_PUBKEY=$(cat "$SSH_KEY_PUB_FILE")" >> "$TMP_ENV"
mv "$TMP_ENV" "$REPO_ROOT/jenkins/.env"

# Step 4: Run docker compose
docker compose -f "$REPO_ROOT/jenkins/compose.yaml" up -d --build

# Step 5: Wait for sta-jenkins-controller to be healthy
MAX_WAIT=360
START_TIME=$(date +%s)
while true; do
    HEALTH_STATUS=$(docker inspect --format '{{.State.Health.Status}}' sta-jenkins-controller)
    if [ "$HEALTH_STATUS" == "healthy" ]; then
        echo "http://127.0.0.1:8080/"
        echo "Agent was started."
        exit 0
    fi
    if [ $(( $(date +%s) - START_TIME )) -ge $MAX_WAIT ]; then
        echo "Failed to start Jenkins controller within 6 minutes."
        exit 1
    fi
    sleep 10
done
