#!/usr/bin/env bash
set -euo pipefail

# Full verify (tests + JaCoCo check), SonarQube analysis, then the gate status and measures from the API.
# Needs sonar-up.sh to have run once (sonar/.env with SONAR_TOKEN). The token is never printed.
# Exit codes: 0 verify and gate OK, 1 verify failed, 2 SonarQube not reachable, no token or API read failed, 3 gate ERROR, 4 analysis failed, 64 wrong usage or no python.
# --report-only: skip verify and analysis, only read the gate, measures and hotspots of the last analysis.

usage() {
    echo "Usage: $0 [--report-only]" 1>&2
    exit 64
}

if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--report-only" ]; }; then
    usage
fi
REPORT_ONLY=0
if [ "$#" -eq 1 ]; then REPORT_ONLY=1; fi
verify_exit=0
analysis_exit=0

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SONAR_DIR="$ROOT/sonar"
ENV_PATH="$SONAR_DIR/.env"
PROJECT_KEY="io.github.albatros46:spring-testcontainers"
MAVEN_REPO=${MAVEN_REPO_LOCAL:-}
SCANNER="org.sonarsource.scanner.maven:sonar-maven-plugin:5.9.0.7382:sonar"
BASE="http://127.0.0.1:9000"

# Read SONAR_TOKEN from .env
TOKEN=""
if [ -f "$ENV_PATH" ]; then
    TOKEN=$(grep -m1 '^SONAR_TOKEN=' "$ENV_PATH" | cut -d= -f2- | tr -d '\r' || true)
fi
if [ -z "$TOKEN" ]; then
    echo "SONAR_TOKEN not found or empty in $ENV_PATH. Run scripts/sonar-up.sh first." 1>&2
    exit 2
fi
export SONAR_TOKEN=$TOKEN
export SONAR_HOST_URL=$BASE

# Check if SonarQube is up
if ! curl -fsS --max-time 10 "$BASE/api/system/status" | grep -q '"status":"UP"'; then
    echo "SonarQube is not UP at $BASE. Run scripts/sonar-up.sh." 1>&2
    exit 2
fi

# python3 on Linux, python on Git Bash (python3 there can be a non-working Store stub).
PY=""
for candidate in python3 python; do
    if "$candidate" -c "" > /dev/null 2>&1; then PY=$candidate; break; fi
done
if [ -z "$PY" ]; then
    echo "python3 or python is required to read the SonarQube API." 1>&2
    exit 64
fi

# The token goes to curl over stdin, so it is not in the process list.
api_get() {
    printf 'user = "%s:"\n' "$TOKEN" | curl -fsS --max-time 30 -K - "$BASE/api/$1"
}

json() {
    "$PY" -c "import json,sys; d=json.load(sys.stdin); $1" | tr -d '\r'
}

api_failed() {
    echo "SonarQube API call failed or returned unexpected JSON: $1" 1>&2
    if [ "$verify_exit" -ne 0 ]; then exit 1; fi
    if [ "$analysis_exit" -ne 0 ]; then exit 4; fi
    exit 2
}

cd "$ROOT"

if [ "$REPORT_ONLY" -eq 0 ]; then
    set +e
    mvn_opts=(-B)
    [ -n "$MAVEN_REPO" ] && mvn_opts+=("-Dmaven.repo.local=$MAVEN_REPO")
    ./mvnw "${mvn_opts[@]}" clean verify
    verify_exit=$?
    set -e
    echo "verify exit code: $verify_exit"
    if [ "$verify_exit" -eq 0 ]; then
        set +e
        ./mvnw "${mvn_opts[@]}" "$SCANNER"
        analysis_exit=$?
        set -e
        echo "sonar analysis exit code (gate wait on): $analysis_exit"
    fi
fi

# Read quality gate status
gate_json=$(api_get "qualitygates/project_status?projectKey=$PROJECT_KEY") || api_failed "quality gate"
gate=$(printf '%s' "$gate_json" | json 'print(d["projectStatus"]["status"])') || api_failed "quality gate"
echo "Quality gate: $gate"
printf '%s' "$gate_json" | json '[print("  {:<28} {:<6} actual={} threshold={}".format(c["metricKey"], c["status"], c.get("actualValue", ""), c.get("errorThreshold", ""))) for c in d["projectStatus"].get("conditions", [])]' || api_failed "gate conditions"

# Read measures
METRICS="coverage,branch_coverage,line_coverage,duplicated_lines_density,bugs,vulnerabilities,code_smells,security_hotspots,reliability_rating,security_rating,sqale_rating"
measures_json=$(api_get "measures/component?component=$PROJECT_KEY&metricKeys=$METRICS") || api_failed "measures"
echo "Measures:"
printf '%s' "$measures_json" | json '[print("  {:<28} {}".format(m["metric"], m.get("value", ""))) for m in d["component"]["measures"]]' || api_failed "measures"

# Read hotspots
hotspots_json=$(api_get "hotspots/search?project=$PROJECT_KEY&status=TO_REVIEW&ps=500") || api_failed "hotspots"
printf '%s' "$hotspots_json" | json 'from collections import Counter; print("Security hotspots to review: {}".format(d["paging"]["total"])); [print("  {}: {}".format(k, n)) for k, n in sorted(Counter(h["ruleKey"] for h in d["hotspots"]).items())]' || api_failed "hotspots"

# Exit logic
if [ "$verify_exit" -ne 0 ]; then
    exit 1
fi
if [ "$analysis_exit" -ne 0 ] && [ "$gate" = "ERROR" ]; then
    exit 3
fi
if [ "$analysis_exit" -ne 0 ]; then
    exit 4
fi
exit 0
