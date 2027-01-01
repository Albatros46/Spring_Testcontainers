#!/bin/bash
set -euo pipefail

#------------------------------------------------------------------------------
# jenkins-build.sh: Trigger a Jenkins build, wait for finish, print summary.
# Usage: jenkins-build.sh [true|false]   (default: false)
# Requires: jq (for parsing JSON)
#
# Reads JENKINS_ADMIN_ID and JENKINS_ADMIN_PASSWORD from jenkins/.env
#------------------------------------------------------------------------------

JENKINS_ENV="jenkins/.env"
if [[ ! -f "$JENKINS_ENV" ]]; then
  echo "Error: .env file not found at $JENKINS_ENV"
  exit 1
fi

JENKINS_ADMIN_ID=$(grep "^JENKINS_ADMIN_ID=" "$JENKINS_ENV" | cut -d= -f2-)
JENKINS_ADMIN_PASSWORD=$(grep "^JENKINS_ADMIN_PASSWORD=" "$JENKINS_ENV" | cut -d= -f2-)

# Validate required variables
if [[ -z "${JENKINS_ADMIN_ID:-}" || -z "${JENKINS_ADMIN_PASSWORD:-}" ]]; then
  echo "Error: JENKINS_ADMIN_ID or JENKINS_ADMIN_PASSWORD not set in jenkins/.env"
  exit 1
fi

BASE_URL="http://127.0.0.1:8080"
JOB_NAME="spring-testcontainers"

# Parameter: whether to break the DB
BREAK_DB="${1:-false}"
if [[ "$BREAK_DB" != "true" && "$BREAK_DB" != "false" ]]; then
  echo "Usage: jenkins-build.sh [true|false] (default: false)"
  exit 1
fi

# Get Jenkins crumb and crumb field
CRUMB_JSON=$(curl -sf -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" \
    "${BASE_URL}/crumbIssuer/api/json" || true)
if [[ -n "$CRUMB_JSON" && "$CRUMB_JSON" =~ \"crumbRequestField\" ]]; then
  CRUMB_FIELD=$(echo "$CRUMB_JSON" | jq -r .crumbRequestField)
  CRUMB_VALUE=$(echo "$CRUMB_JSON" | jq -r .crumb)
  CRUMB_HEADER="-H ${CRUMB_FIELD}: ${CRUMB_VALUE}"
else
  # Try to extract with grep if jq fails or not installed
  CRUMB_FIELD=$(echo "$CRUMB_JSON" | grep -o '"crumbRequestField":"[^"]*"' | head -n1 | cut -d: -f2 | tr -d '"')
  CRUMB_VALUE=$(echo "$CRUMB_JSON" | grep -o '"crumb":"[^"]*"' | head -n1 | cut -d: -f2 | tr -d '"')
  if [[ -n "$CRUMB_FIELD" && -n "$CRUMB_VALUE" ]]; then
    CRUMB_HEADER="-H ${CRUMB_FIELD}: ${CRUMB_VALUE}"
  else
    CRUMB_HEADER=""
  fi
fi

# Trigger build via POST and capture Location header (queue item URL)
BUILD_WITH_PARAMS_URL="${BASE_URL}/job/${JOB_NAME}/buildWithParameters?BREAK_DB=${BREAK_DB}"
RESPONSE_HEADERS=$(mktemp)
curl -sf -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" ${CRUMB_HEADER} \
    -X POST -D "$RESPONSE_HEADERS" -o /dev/null "${BUILD_WITH_PARAMS_URL}"
QUEUE_URL=$(grep -Fi Location: "$RESPONSE_HEADERS" | tr -d '\r' | awk '{print $2}' | tr -d '\n')
rm -f "$RESPONSE_HEADERS"

if [[ -z "$QUEUE_URL" ]]; then
  echo "Error: Failed to obtain Jenkins queue item URL."
  exit 1
fi

# Poll the queue item until .executable.number exists (get BUILD_NUMBER)
MAX_WAIT=1800   # seconds
WAIT_INTERVAL=5 # seconds
BUILD_NUMBER=""
SECONDS_WAITED=0

while (( SECONDS_WAITED < MAX_WAIT )); do
  QUEUE_JSON=$(curl -sf -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" ${CRUMB_HEADER} "${QUEUE_URL}api/json")
  BUILD_NUMBER=$(echo "$QUEUE_JSON" | jq -r '.executable.number // empty')
  if [[ -n "$BUILD_NUMBER" && "$BUILD_NUMBER" != "null" ]]; then
    break
  fi
  sleep "$WAIT_INTERVAL"
  ((SECONDS_WAITED+=WAIT_INTERVAL))
done

if [[ -z "$BUILD_NUMBER" || "$BUILD_NUMBER" == "null" ]]; then
  echo "Error: Build was not assigned a build number in the queue."
  exit 1
fi

# Poll the build until .building == false
BUILD_API_URL="${BASE_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/api/json"
BUILD_RESULT=""
while (( SECONDS_WAITED < MAX_WAIT )); do
  BUILD_JSON=$(curl -sf -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" ${CRUMB_HEADER} "$BUILD_API_URL")
  BUILDING=$(echo "$BUILD_JSON" | jq -r .building)
  if [[ "$BUILDING" == "false" ]]; then
    BUILD_RESULT=$(echo "$BUILD_JSON" | jq -r .result)
    DURATION=$(echo "$BUILD_JSON" | jq -r .duration)
    break
  fi
  sleep "$WAIT_INTERVAL"
  ((SECONDS_WAITED+=WAIT_INTERVAL))
done

if [[ -z "$BUILD_RESULT" || "$BUILD_RESULT" == "null" ]]; then
  echo "Error: Build did not complete within the allowed time."
  exit 1
fi

# Collect test report counts (ignore errors, if test report not available)
TEST_API_URL="${BASE_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/testReport/api/json"
TEST_JSON=$(curl -sf -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" ${CRUMB_HEADER} "$TEST_API_URL" || echo "{}")
PASS_COUNT=$(echo "$TEST_JSON" | jq -r '.passCount // 0')
FAIL_COUNT=$(echo "$TEST_JSON" | jq -r '.failCount // 0')
SKIP_COUNT=$(echo "$TEST_JSON" | jq -r '.skipCount // 0')

echo "Build result: $BUILD_RESULT"
echo "Duration: $DURATION ms"
echo "Test counts: passCount=$PASS_COUNT, failCount=$FAIL_COUNT, skipCount=$SKIP_COUNT"

if [[ "$BUILD_RESULT" == "SUCCESS" ]]; then
  exit 0
else
  exit 1
fi
