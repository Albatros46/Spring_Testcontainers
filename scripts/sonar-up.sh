#!/usr/bin/env bash
# Starts the local SonarQube Community Build and, on first start, sets the admin password,
# creates an analysis token and the quality gate portfolio-gate. Secrets go only to sonar/.env.
# Exit codes: 0 ok, 1 docker/compose/API failed, 2 not UP within 600 s, 3 admin password already changed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SONAR_DIR="$ROOT/sonar"
ENV_FILE="$SONAR_DIR/.env"
BASE="http://127.0.0.1:9000"
cd "$SONAR_DIR"

if [ ! -f "$ENV_FILE" ]; then
  cp .env.example "$ENV_FILE"
fi

get_env() {
  grep -m1 "^$1=" "$ENV_FILE" | cut -d= -f2- || true
}

set_env() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp)"
  awk -v k="$key" -v v="$value" 'BEGIN { FS = OFS = "=" } $1 == k { print k "=" v; next } { print }' "$ENV_FILE" > "$tmp"
  mv "$tmp" "$ENV_FILE"
}

new_secret() {
  local out
  out="$(LC_ALL=C tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%^*-_=+' < /dev/urandom | head -c "$1")" || true
  printf '%s' "$out"
}

if ! docker info > /dev/null 2>&1; then
  echo "Docker is not running. Start Docker Desktop first."
  exit 1
fi

# First start: one random database password, used by Postgres and by SonarQube's JDBC connection.
if [ -z "$(get_env POSTGRES_PASSWORD)" ]; then
  db_pw="$(new_secret 32)"
  set_env POSTGRES_PASSWORD "$db_pw"
  set_env SONAR_JDBC_PASSWORD "$db_pw"
fi

if ! docker compose up -d; then
  echo "docker compose up failed."
  exit 1
fi

start="$(date +%s)"
up=0
while [ "$up" -eq 0 ] && [ $(( $(date +%s) - start )) -lt 600 ]; do
  if curl -fsS --max-time 10 "$BASE/api/system/status" 2> /dev/null | grep -q '"status":"UP"'; then
    up=1
  else
    sleep 5
  fi
done
if [ "$up" -ne 1 ]; then
  echo "SonarQube did not reach status UP within 600 seconds."
  exit 2
fi
elapsed=$(( $(date +%s) - start ))

admin_pw="$(get_env SONAR_ADMIN_PASSWORD)"
if [ -z "$admin_pw" ]; then
  new_pw="$(new_secret 24)"
  if ! curl -fsS -u admin:admin -X POST "$BASE/api/users/change_password" \
      --data-urlencode login=admin --data-urlencode "password=$new_pw" --data-urlencode previousPassword=admin \
      -o /dev/null; then
    echo "The default admin login was refused: the admin password was already changed. Check sonar/.env by hand."
    exit 3
  fi
  set_env SONAR_ADMIN_PASSWORD "$new_pw"
  admin_pw="$new_pw"
fi

if [ -z "$(get_env SONAR_TOKEN)" ]; then
  token="$(curl -fsS -u "admin:$admin_pw" -X POST "$BASE/api/user_tokens/generate" \
      --data-urlencode name=stc-analysis | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')"
  if [ -z "$token" ]; then
    echo "Token generation failed."
    exit 1
  fi
  set_env SONAR_TOKEN "$token"
fi

gate_json="$(curl -fsS -u "admin:$admin_pw" "$BASE/api/qualitygates/show?name=portfolio-gate" 2> /dev/null || true)"
if [ -z "$gate_json" ]; then
  curl -fsS -u "admin:$admin_pw" -X POST "$BASE/api/qualitygates/create" \
      --data-urlencode name=portfolio-gate -o /dev/null
  for condition in "coverage LT 90" "duplicated_lines_density GT 3" "reliability_rating GT 1" "security_rating GT 1" "sqale_rating GT 1"; do
    read -r metric op threshold <<< "$condition"
    curl -fsS -u "admin:$admin_pw" -X POST "$BASE/api/qualitygates/create_condition" \
        --data-urlencode gateName=portfolio-gate --data-urlencode "metric=$metric" \
        --data-urlencode "op=$op" --data-urlencode "error=$threshold" -o /dev/null
  done
  # SonarQube adds "new code" clean-as-you-code conditions on creation; the gate judges overall code only.
  gate_json="$(curl -fsS -u "admin:$admin_pw" "$BASE/api/qualitygates/show?name=portfolio-gate")"
  for id in $(printf '%s' "$gate_json" | grep -o '{"id":"[^"]*","metric":"new_[^"]*"' | grep -o '"id":"[^"]*"' | cut -d'"' -f4); do
    curl -fsS -u "admin:$admin_pw" -X POST "$BASE/api/qualitygates/delete_condition" \
        --data-urlencode "id=$id" -o /dev/null
  done
fi

# Idempotent: make the gate the default for new projects on every run.
curl -fsS -u "admin:$admin_pw" -X POST "$BASE/api/qualitygates/set_as_default" \
    --data-urlencode name=portfolio-gate -o /dev/null

echo "SonarQube status UP after ${elapsed} s. Quality gate portfolio-gate present: yes."
