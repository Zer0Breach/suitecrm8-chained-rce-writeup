#!/usr/bin/env bash
# Shared environment for the SuiteCRM 8.10.2 chain scripts.
# Source this file from other scripts; all values are overridable via env.

export PATH=/usr/bin:/bin:$PATH

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

# --- target ---------------------------------------------------------------
export SUITECRM_BASE="${SUITECRM_BASE:-http://localhost:8104}"

# --- containers (match cve-lab/suitecrm8 docker-compose defaults) ---------
export SUITECRM_CONTAINER="${SUITECRM_CONTAINER:-suitecrm8-suitecrm-1}"
export MARIA_CONTAINER="${MARIA_CONTAINER:-suitecrm8-mariadb-1}"

# --- database -------------------------------------------------------------
export DB_NAME="${DB_NAME:-suitecrm}"
export DB_USER="${DB_USER:-suitecrm}"
export DB_PASS="${DB_PASS:-SuitecrmLabDb@2026}"

# --- lab accounts ---------------------------------------------------------
export LOW_USER="${LOW_USER:-auditor8}"
export LOW_PASS="${LOW_PASS:-Auditor@1234567890!}"
export ADMIN_USER="${ADMIN_USER:-admin}"
export ADMIN_PASS="${ADMIN_PASS:-Admin@1234567890!}"

# --- payload / artifacts --------------------------------------------------
export PAYLOAD_DIR="${PAYLOAD_DIR:-$REPO_ROOT/payloads/cvelabmod_rce_unauth}"

# Optional: path to the lab docker-compose.yml, only needed by helpers that
# use `docker compose cp`. Falls back to sibling of the parent lab directory.
export LAB_COMPOSE="${LAB_COMPOSE:-$(dirname "$REPO_ROOT")/docker-compose.yml}"

# Helper: run a SQL statement against the lab database.
maria() {
  docker exec "$MARIA_CONTAINER" mariadb \
    -u"$DB_USER" -p"$DB_PASS" "$DB_NAME" -N -e "$1"
}
export -f maria

# Helper: simple Symfony login, writes cookie jar to $1.
symfony_login() {
  local cj="$1" user="$2" pass="$3" x1
  curl -s -c "$cj" -b "$cj" "$SUITECRM_BASE/login" >/dev/null
  x1=$(grep -i XSRF "$cj" | awk '{print $7}' \
    | python3 -c 'import urllib.parse,sys; print(urllib.parse.unquote(sys.stdin.read().strip()))')
  curl -s -o /dev/null -c "$cj" -b "$cj" -X POST "$SUITECRM_BASE/login" \
    -H 'Content-Type: application/json' -H "X-XSRF-TOKEN: $x1" \
    -d "{\"username\":\"$user\",\"password\":\"$pass\"}"
}
export -f symfony_login

# Helper: read the current CSRF token from a cookie jar.
xsrf_of() {
  grep -i XSRF "$1" | awk '{print $7}' \
    | python3 -c 'import urllib.parse,sys; print(urllib.parse.unquote(sys.stdin.read().strip()))'
}
export -f xsrf_of
