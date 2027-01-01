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

# One cookie jar for the whole run: Jenkins ties the crumb to the web session.
COOKIES=$(mktemp)
RESPONSE_HEADERS=$(mktemp)
trap 'rm -f "$COOKIES" "$RESPONSE_HEADERS"' EXIT
CRUMB_ARGS=()
jcurl() {
  curl -sS -f -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" -b "$COOKIES" -c "$COOKIES" "${CRUMB_ARGS[@]}" "$@"
}

# Get the Jenkins crumb (CSRF protection is on)
CRUMB_JSON=$(jcurl "${BASE_URL}/crumbIssuer/api/json") || { echo "Error: could not get a crumb from ${BASE_URL} (is Jenkins up, are the credentials in jenkins/.env right?)" >&2; exit 1; }
CRUMB_FIELD=$(echo "$CRUMB_JSON" | jq -r .crumbRequestField)
CRUMB_VALUE=$(echo "$CRUMB_JSON" | jq -r .crumb)
CRUMB_ARGS=(-H "${CRUMB_FIELD}: ${CRUMB_VALUE}")

# Trigger the build. The first build of a new job knows no parameters yet (Jenkins answers 400): then use /build.
trigger() {
  curl -sS -u "${JENKINS_ADMIN_ID}:${JENKINS_ADMIN_PASSWORD}" -b "$COOKIES" -c "$COOKIES" "${CRUMB_ARGS[@]}" \
    -X POST -D "$RESPONSE_HEADERS" -o /dev/null -w '%{http_code}' "$1"
}
STATUS=$(trigger "${BASE_URL}/job/${JOB_NAME}/buildWithParameters?BREAK_DB=${BREAK_DB}")
if [[ "$STATUS" == "400" ]]; then
  echo "The job has no parameters yet (first build): starting it without BREAK_DB." >&2
  STATUS=$(trigger "${BASE_URL}/job/${JOB_NAME}/build")
fi
if [[ "$STATUS" != "201" ]]; then
  echo "Error: Jenkins answered HTTP ${STATUS} when starting job ${JOB_NAME}." >&2
  exit 1
fi
QUEUE_URL=$(grep -Fi Location: "$RESPONSE_HEADERS" | tr -d '\r' | awk '{print $2}' | tr -d '\n')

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
  QUEUE_JSON=$(jcurl "${QUEUE_URL}api/json")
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
  BUILD_JSON=$(jcurl "$BUILD_API_URL")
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
TEST_JSON=$(jcurl "$TEST_API_URL" || echo "{}")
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
