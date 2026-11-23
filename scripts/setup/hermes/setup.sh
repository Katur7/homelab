#!/usr/bin/env bash
# setup.sh — Install and configure Hermes Agent host daemon (AI Chief of Staff)
#
# Usage:
#   ./scripts/setup/hermes/setup.sh
#
# Runs as non-root user (e.g. grimur) on Debian NAS host (pippinn).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
HERMES_DIR="${HOME}/.hermes"
AGENT_DATA_DIR="${REPO_ROOT}/services/hermes/data/agent"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"
LOCAL_BIN="${HOME}/.local/bin"

echo "==> Setting up Hermes Agent Host Daemon (AI Chief of Staff)..."

# 1. Ensure curl and git are available
for cmd in curl git; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Error: $cmd is required but not installed. Install with: sudo apt install -y $cmd" >&2
        exit 1
    fi
done

# 2. Run official installer if hermes binary is not present
mkdir -p "${LOCAL_BIN}"
if ! command -v hermes >/dev/null 2>&1 && [[ ! -x "${LOCAL_BIN}/hermes" ]]; then
    echo "==> Running official Hermes Agent installer..."
    curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
fi

# 3. Create Borg-backed agent data directory and symlinks
echo "==> Configuring Borg-backed state in ${AGENT_DATA_DIR}..."
mkdir -p "${HERMES_DIR}"
mkdir -p "${AGENT_DATA_DIR}/workspace" "${AGENT_DATA_DIR}/memories"
chmod 700 "${AGENT_DATA_DIR}" "${AGENT_DATA_DIR}/workspace" "${AGENT_DATA_DIR}/memories"

if [[ ! -f "${AGENT_DATA_DIR}/SOUL.md" ]]; then
    cp "${SCRIPT_DIR}/SOUL.md" "${AGENT_DATA_DIR}/SOUL.md"
    chmod 600 "${AGENT_DATA_DIR}/SOUL.md"
    echo "Seeded ${AGENT_DATA_DIR}/SOUL.md from template."
fi

if [[ ! -f "${AGENT_DATA_DIR}/config.yaml" ]]; then
    cat <<EOF > "${AGENT_DATA_DIR}/config.yaml"
model:
  default: gemini-4-hydrogen
  provider: copilot-acp
terminal:
  backend: local
  cwd: ${AGENT_DATA_DIR}/workspace
approvals:
  mode: smart
  timeout: 300
gateway:
  host: 172.17.0.1
  port: 8642
agent:
  max_turns: 25
  budget_warning_ratio: 0.75
  reasoning_effort: medium
auxiliary:
  vision:
    provider: gemini
    model: gemini-3.6-flash
  background_review:
    enabled: false
  title_generation:
    model_upgrade_enabled: false
  approval:
    provider: copilot-acp
    model: gemini-3.8-flash
  compression:
    provider: copilot-acp
    model: gemini-3.8-flash
  curator:
    provider: copilot-acp
    model: gemini-3.8-flash
  memory_query_rewrite:
    provider: copilot-acp
    model: gemini-3.8-flash
  skills_hub:
    provider: copilot-acp
    model: gemini-3.8-flash
  mcp:
    provider: copilot-acp
    model: gemini-3.8-flash
  profile_describer:
    provider: copilot-acp
    model: gemini-3.8-flash
  goal_judge:
    provider: copilot-acp
    model: gemini-3.8-flash
  monitor:
    provider: copilot-acp
    model: gemini-3.8-flash
telemetry:
  shared_metrics:
    enabled: false
    send: false
    offer_version: 2
onboarding:
  seen:
    tool_progress_prompt: true
_config_version: 50
EOF
    chmod 600 "${AGENT_DATA_DIR}/config.yaml"
    echo "Created ${AGENT_DATA_DIR}/config.yaml with copilot-acp (agy) & Tirith Smart approval mode."
fi

# Link ~/.hermes state to Borg-backed directory
ln -sfn "${AGENT_DATA_DIR}/SOUL.md" "${HERMES_DIR}/SOUL.md"
ln -sfn "${AGENT_DATA_DIR}/config.yaml" "${HERMES_DIR}/config.yaml"
if [[ -d "${HERMES_DIR}/memories" && ! -L "${HERMES_DIR}/memories" ]]; then
    cp -a "${HERMES_DIR}/memories/." "${AGENT_DATA_DIR}/memories/" 2>/dev/null || true
    rm -rf "${HERMES_DIR}/memories"
fi
ln -sfn "${AGENT_DATA_DIR}/memories" "${HERMES_DIR}/memories"
ln -sfn "${AGENT_DATA_DIR}/workspace" "${HERMES_DIR}/workspace"

# 4. Initialize .env template if not present
if [[ ! -f "${HERMES_DIR}/.env" ]]; then
    cat <<'EOF' > "${HERMES_DIR}/.env"
# Antigravity ACP provider binary & args
HERMES_COPILOT_ACP_COMMAND=/home/grimur/.local/bin/agy
HERMES_COPILOT_ACP_ARGS=acp

# Gemini API key (used by auxiliary.vision via gemini-3.6-flash)
GEMINI_API_KEY=

# API Server Configuration (required for Hermes Workspace)
API_SERVER_ENABLED=true
API_SERVER_HOST=172.17.0.1
API_SERVER_PORT=8642
API_SERVER_KEY=

# Discord Bot Configuration
DISCORD_BOT_TOKEN=
DISCORD_ALLOWED_USERS=
DISCORD_HOME_CHANNEL=
EOF
    chmod 600 "${HERMES_DIR}/.env"
    echo "Created ${HERMES_DIR}/.env (chmod 600)."
fi

# 5. Install systemd user services
echo "==> Installing systemd user services..."
mkdir -p "${SYSTEMD_USER_DIR}"
cp "${SCRIPT_DIR}/hermes-dashboard.service" "${SYSTEMD_USER_DIR}/hermes-dashboard.service"

systemctl --user daemon-reload
systemctl --user enable hermes-gateway.service 2>/dev/null || true
systemctl --user enable hermes-dashboard.service

if command -v loginctl >/dev/null 2>&1; then
    loginctl enable-linger "${USER}" 2>/dev/null || true
fi

echo "✅ Hermes Agent Chief of Staff setup complete!"
