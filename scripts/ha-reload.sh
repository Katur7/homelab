#!/usr/bin/env bash
# ha-reload.sh — Validate Home Assistant YAML configuration and trigger live reloads
# Usage: ./scripts/ha-reload.sh [all|<domain>|check|--check|--offline-check] [--skip-check]

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${REPO_ROOT}/services/home-assistant/.env"
HA_URL="${HA_URL:-http://127.0.0.1:8123}"
HA_URL="${HA_URL%/}"

API_TMP=""
cleanup() {
  if [[ -n "$API_TMP" && -f "$API_TMP" ]]; then
    rm -f "$API_TMP"
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: ha-reload.sh [TARGET] [OPTIONS]

Targets:
  all                 Validate config and reload all YAML (default)
  <domain>            Validate config and reload a specific domain
                      (e.g. automation, template, script, scene, group,
                      core, custom-templates)
  check, --check      Validate configuration via HA REST API only
  --offline-check     Validate configuration via `docker exec homeassistant`
                      (does not require HA_TOKEN or running HTTP API)

Options:
  --skip-check        Skip pre-reload API config validation
  -h, --help          Show this help message

Environment:
  HA_TOKEN            Long-Lived Access Token (falls back to
                      services/home-assistant/.env)
  HA_URL              Home Assistant base URL (default: http://127.0.0.1:8123)
EOF
}

MODE=""
TARGET=""
SKIP_CHECK=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --check)
      if [[ -n "$MODE" ]]; then
        echo "Error: multiple check modes specified." >&2
        exit 2
      fi
      MODE="check"
      ;;
    --offline-check)
      if [[ -n "$MODE" ]]; then
        echo "Error: multiple check modes specified." >&2
        exit 2
      fi
      MODE="offline-check"
      ;;
    --skip-check)
      SKIP_CHECK=1
      ;;
    -*)
      echo "Error: unknown option '$1'." >&2
      usage >&2
      exit 2
      ;;
    *)
      if [[ -n "$TARGET" ]]; then
        echo "Error: unexpected extra argument '$1'." >&2
        usage >&2
        exit 2
      fi
      TARGET="$1"
      ;;
  esac
  shift
done

if [[ "$TARGET" == "check" ]]; then
  if [[ -n "$MODE" ]]; then
    echo "Error: cannot combine 'check' with '--${MODE}'." >&2
    exit 2
  fi
  MODE="check"
  TARGET=""
fi

if [[ "$MODE" == "offline-check" ]]; then
  if [[ -n "$TARGET" || "$SKIP_CHECK" -eq 1 ]]; then
    echo "Error: --offline-check cannot be combined with a reload target or --skip-check." >&2
    exit 2
  fi
  exec docker exec homeassistant hass --script check_config -c /config
fi

if [[ "$MODE" == "check" && ( -n "$TARGET" || "$SKIP_CHECK" -eq 1 ) ]]; then
  echo "Error: --check cannot be combined with a reload target or --skip-check." >&2
  exit 2
fi

for cmd in curl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required dependency '$cmd' is not installed." >&2
    exit 1
  fi
done

# --- Resolve HA_TOKEN ---
if [[ -z "${HA_TOKEN:-}" && -f "$ENV_FILE" ]]; then
  raw_line=$(grep -m1 '^HA_TOKEN=' "$ENV_FILE" || true)
  if [[ -n "$raw_line" ]]; then
    val="${raw_line#HA_TOKEN=}"
    val="${val%$'\r'}"
    if [[ "$val" =~ ^\"(.*)\"$ ]]; then
      val="${BASH_REMATCH[1]}"
    elif [[ "$val" =~ ^\'(.*)\'$ ]]; then
      val="${BASH_REMATCH[1]}"
    fi
    HA_TOKEN="$val"
  fi
fi

if [[ -z "${HA_TOKEN:-}" ]]; then
  echo "Error: HA_TOKEN is not set." >&2
  echo "Create a Long-Lived Access Token in Home Assistant (Profile -> Security)" >&2
  echo "and save it as HA_TOKEN=<token> in ${ENV_FILE} (chmod 600)." >&2
  exit 1
fi

if [[ "$HA_TOKEN" == *'"'* || "$HA_TOKEN" =~ [[:cntrl:]] ]]; then
  echo "Error: HA_TOKEN contains invalid characters (quotes or control characters)." >&2
  exit 1
fi

API_TMP=$(mktemp)

api_post() {
  local path="$1"
  local http_code curl_rc=0

  http_code=$(curl -sS \
    --connect-timeout 5 \
    --max-time 30 \
    -o "$API_TMP" \
    -w "%{http_code}" \
    -K <(printf 'header = "Authorization: Bearer %s"\n' "$HA_TOKEN") \
    -H "Content-Type: application/json" \
    -X POST \
    "${HA_URL}${path}") || curl_rc=$?

  if [[ $curl_rc -ne 0 ]]; then
    echo "Error: failed to reach Home Assistant at ${HA_URL}${path} (curl exit ${curl_rc})." >&2
    return 1
  fi

  if [[ "$http_code" == "401" ]]; then
    echo "Error: Home Assistant rejected HA_TOKEN (HTTP 401 Unauthorized)." >&2
    return 1
  fi

  if [[ ! "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    echo "Error: POST ${path} failed with HTTP ${http_code}." >&2
    if [[ -s "$API_TMP" ]]; then
      cat "$API_TMP" >&2
      echo >&2
    fi
    return 1
  fi
}

check_config_api() {
  echo "Checking Home Assistant configuration..."
  api_post "/api/config/core/check_config"

  local result errors warnings
  result=$(jq -r '.result // empty' "$API_TMP")
  errors=$(jq -r '.errors // empty' "$API_TMP")
  warnings=$(jq -r '.warnings // empty' "$API_TMP")

  if [[ -n "$warnings" ]]; then
    echo "Warnings:" >&2
    printf '%s\n' "$warnings" >&2
  fi

  if [[ "$result" != "valid" ]]; then
    echo "Configuration check failed (result=${result:-unknown}):" >&2
    if [[ -n "$errors" ]]; then
      printf '%s\n' "$errors" >&2
    else
      cat "$API_TMP" >&2
      echo >&2
    fi
    return 1
  fi

  echo "Configuration is valid."
}

if [[ "$MODE" == "check" ]]; then
  check_config_api
  exit 0
fi

TARGET="${TARGET:-all}"
case "$TARGET" in
  all)
    endpoint="/api/services/homeassistant/reload_all"
    label="all YAML configuration"
    ;;
  core)
    endpoint="/api/services/homeassistant/reload_core_config"
    label="core configuration"
    ;;
  custom-templates)
    endpoint="/api/services/homeassistant/reload_custom_templates"
    label="custom templates"
    ;;
  *)
    if [[ ! "$TARGET" =~ ^[a-z0-9_]+$ ]]; then
      echo "Error: invalid reload target '${TARGET}'." >&2
      usage >&2
      exit 2
    fi
    endpoint="/api/services/${TARGET}/reload"
    label="${TARGET}"
    ;;
esac

if [[ "$SKIP_CHECK" -eq 0 ]]; then
  check_config_api
fi

echo "Reloading ${label}..."
api_post "$endpoint"
echo "Reload complete (${label})."
