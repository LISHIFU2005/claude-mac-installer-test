#!/usr/bin/env bash
set -u

title() {
  printf "\n==== %s ====\n" "$1"
}

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

node_major_version() {
  if ! command_exists node; then
    printf "0"
    return
  fi
  node --version 2>/dev/null | sed 's/^v//' | cut -d. -f1
}

append_or_replace_block() {
  local file="$1"
  local tmp
  tmp="$(mktemp)"

  if [ -f "$file" ]; then
    cp "$file" "$HOME/.claude-code-provider-profile-backup-$(date +%Y%m%d-%H%M%S)"
    awk '
      /# >>> claude-code-provider >>>/ { skip=1; next }
      /# <<< claude-code-provider <<</ { skip=0; next }
      /# >>> claude-code-deepseek >>>/ { skip=1; next }
      /# <<< claude-code-deepseek <<</ { skip=0; next }
      !skip { print }
    ' "$file" > "$tmp"
  else
    : > "$tmp"
  fi

  if [ "${CLAUDE_AUTH_MODE:-gateway}" = "anthropic_official" ]; then
    cat >> "$tmp" <<EOF

# >>> claude-code-provider >>>
unset ANTHROPIC_BASE_URL
unset ANTHROPIC_AUTH_TOKEN
unset CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY
export ANTHROPIC_API_KEY="$CLAUDE_API_KEY_INPUT"
export ANTHROPIC_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_OPUS_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_SONNET_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_HAIKU_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
export CLAUDE_CODE_SUBAGENT_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
export CLAUDE_CODE_EFFORT_LEVEL="max"
# <<< claude-code-provider <<<
EOF
  else
    cat >> "$tmp" <<EOF

# >>> claude-code-provider >>>
unset ANTHROPIC_API_KEY
export ANTHROPIC_BASE_URL="$CLAUDE_BASE_URL_INPUT"
export ANTHROPIC_AUTH_TOKEN="$CLAUDE_API_KEY_INPUT"
export ANTHROPIC_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_OPUS_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_SONNET_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
export ANTHROPIC_DEFAULT_HAIKU_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
export CLAUDE_CODE_SUBAGENT_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
export CLAUDE_CODE_EFFORT_LEVEL="max"
export CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY="1"
# <<< claude-code-provider <<<
EOF
  fi

  mv "$tmp" "$file"
}

fetch_gateway_models() {
  local base="$1"
  local key="$2"
  local clean endpoint tmp
  clean="${base%/}"
  tmp="$(mktemp)"

  for endpoint in "$clean/v1/models" "$clean/models"; do
    if curl -fsSL --connect-timeout 10 -H "Authorization: Bearer $key" -H "x-api-key: $key" "$endpoint" -o "$tmp"; then
      if command_exists python3; then
        python3 - "$tmp" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8")).get("data", [])
except Exception:
    data = []
for i, m in enumerate(data[:80], 1):
    mid = str(m.get("id", ""))
    owner = str(m.get("owned_by", "Unknown"))
    if mid:
        print(f"{i:3}. {mid:<45} [{owner}]")
PY
      fi
      rm -f "$tmp"
      return 0
    fi
  done

  rm -f "$tmp"
  return 1
}

title "Claude Code + Gateway One-Click Installer"
printf "This script installs Claude Code and can configure DeepSeek or any Anthropic-compatible gateway.\n"
printf "Important: Not every OpenAI-compatible gateway works with Claude Code.\n"
printf "The gateway must provide an Anthropic-compatible / Claude Code-compatible endpoint.\n"
printf "Fix: ask the gateway provider for its Anthropic/Claude Code Base URL, or use LiteLLM / CC Switch / One API / New API as a protocol adapter.\n"
printf "Your API key is saved in your shell profile as an environment variable.\n"
printf "Continue? Type YES: "
read -r confirm
if [ "$confirm" != "YES" ]; then
  printf "Cancelled.\n"
  exit 0
fi

title "Checking Node.js"
major="$(node_major_version)"
if [ "${major:-0}" -lt 18 ]; then
  printf "Node.js 18+ is required. Current major version: %s\n" "$major"
  if command_exists brew; then
    printf "Install Node.js with Homebrew? Type YES: "
    read -r install_node
    if [ "$install_node" = "YES" ]; then
      brew install node
    fi
  else
    printf "Homebrew was not found. Install Node.js 18+ from https://nodejs.org, then rerun this script.\n"
    exit 1
  fi
else
  printf "Node.js OK: "
  node --version
fi

title "Installing Claude Code"
if ! command_exists npm; then
  printf "npm was not found. Install Node.js first, then rerun this script.\n"
  exit 1
fi

npm install -g @anthropic-ai/claude-code
if [ "$?" -ne 0 ]; then
  printf "Global npm install failed. Trying user-local npm prefix...\n"
  mkdir -p "$HOME/.npm-global"
  npm config set prefix "$HOME/.npm-global"
  export PATH="$HOME/.npm-global/bin:$PATH"
  npm install -g @anthropic-ai/claude-code
  if [ "$?" -ne 0 ]; then
    printf "Claude Code installation failed. Check npm permissions, then rerun this script.\n"
    exit 1
  fi
fi

title "Configuring Claude Code provider"
printf "1. Official provider presets\n"
printf "2. Custom gateway / relay station, any Anthropic-compatible Base URL + API Key\n"
printf "3. Install Claude Code only, do not configure provider\n"
printf "Choose 1 / 2 / 3: "
read -r provider_choice

case "$provider_choice" in
  1)
    printf "\nOfficial provider presets\n"
    printf "1. Anthropic official Claude API\n"
    printf "2. DeepSeek official Anthropic-compatible endpoint\n"
    printf "3. OpenAI official API - not directly supported by Claude Code; use option 2 custom gateway/adapter\n"
    printf "4. Google Gemini official API - not directly supported by Claude Code; use option 2 custom gateway/adapter\n"
    printf "5. Qwen/DashScope official API - not directly supported by Claude Code; use option 2 custom gateway/adapter\n"
    printf "6. Moonshot/Kimi official API - not directly supported unless it gives you an Anthropic-compatible URL\n"
    printf "7. Zhipu/GLM official API - not directly supported by Claude Code; use option 2 custom gateway/adapter\n"
    printf "8. xAI/Grok official API - not directly supported by Claude Code; use option 2 custom gateway/adapter\n"
    printf "Choose official preset: "
    read -r official_choice
    case "$official_choice" in
      1)
        CLAUDE_AUTH_MODE="anthropic_official"
        printf "Paste your Anthropic API Key: "
        stty -echo
        read -r CLAUDE_API_KEY_INPUT
        stty echo
        printf "\n"
        printf "Main Claude model, default claude-sonnet-4-5: "
        read -r CLAUDE_MAIN_MODEL_INPUT
        CLAUDE_MAIN_MODEL_INPUT="${CLAUDE_MAIN_MODEL_INPUT:-claude-sonnet-4-5}"
        printf "Small/Haiku/subagent model, default claude-3-5-haiku-latest: "
        read -r CLAUDE_SMALL_MODEL_INPUT
        CLAUDE_SMALL_MODEL_INPUT="${CLAUDE_SMALL_MODEL_INPUT:-claude-3-5-haiku-latest}"
        ;;
      2)
        CLAUDE_AUTH_MODE="gateway"
        CLAUDE_BASE_URL_INPUT="https://api.deepseek.com/anthropic"
        printf "Paste your DeepSeek API Key: "
        stty -echo
        read -r CLAUDE_API_KEY_INPUT
        stty echo
        printf "\n"
        printf "Main DeepSeek model, default deepseek-v4-pro[1m]: "
        read -r CLAUDE_MAIN_MODEL_INPUT
        CLAUDE_MAIN_MODEL_INPUT="${CLAUDE_MAIN_MODEL_INPUT:-deepseek-v4-pro[1m]}"
        printf "Small/Haiku/subagent model, default deepseek-v4-flash: "
        read -r CLAUDE_SMALL_MODEL_INPUT
        CLAUDE_SMALL_MODEL_INPUT="${CLAUDE_SMALL_MODEL_INPUT:-deepseek-v4-flash}"
        ;;
      *)
        printf "Claude Code cannot directly use most official OpenAI-compatible APIs.\n"
        printf "Use an Anthropic-compatible adapter/relay, then choose option 2 Custom gateway.\n"
        CLAUDE_SKIP_PROVIDER="1"
        ;;
    esac
    ;;
  2)
    CLAUDE_AUTH_MODE="gateway"
    printf "\nCustom gateway notes:\n"
    printf "Important: An OpenAI-compatible Base URL alone may not work with Claude Code.\n"
    printf "- The Base URL must be Anthropic-compatible for Claude Code.\n"
    printf "- AIHubMix example: https://aihubmix.com\n"
    printf "- Some gateways use https://example.com or https://example.com/v1; enter what the gateway docs tell you.\n"
    printf "- If it fails, ask for the gateway's Anthropic/Claude Code endpoint, or put LiteLLM / CC Switch / One API / New API in front of it.\n"
    printf "Paste custom gateway Base URL: "
    read -r CLAUDE_BASE_URL_INPUT
    CLAUDE_BASE_URL_INPUT="${CLAUDE_BASE_URL_INPUT%/}"
    printf "Paste custom gateway API Key: "
    stty -echo
    read -r CLAUDE_API_KEY_INPUT
    stty echo
    printf "\n"
    if [ -n "$CLAUDE_BASE_URL_INPUT" ] && [ -n "$CLAUDE_API_KEY_INPUT" ]; then
      printf "\nTrying to read model list from the gateway...\n"
      if fetch_gateway_models "$CLAUDE_BASE_URL_INPUT" "$CLAUDE_API_KEY_INPUT"; then
        printf "If the list above is useful, copy/type one model id below.\n"
      else
        printf "Could not read model list. You can still type the model id manually.\n"
      fi
    fi
    printf "Enter main model id: "
    read -r CLAUDE_MAIN_MODEL_INPUT
    printf "Small/Haiku/subagent model id, leave empty to use the same model: "
    read -r CLAUDE_SMALL_MODEL_INPUT
    if [ -z "$CLAUDE_SMALL_MODEL_INPUT" ]; then
      CLAUDE_SMALL_MODEL_INPUT="$CLAUDE_MAIN_MODEL_INPUT"
    fi
    ;;
  3)
    printf "Claude Code installed. Provider configuration skipped.\n"
    CLAUDE_SKIP_PROVIDER="1"
    ;;
  *)
    printf "Invalid choice. Claude Code installed, but provider was not configured.\n"
    CLAUDE_SKIP_PROVIDER="1"
    ;;
esac

if [ "${CLAUDE_SKIP_PROVIDER:-0}" != "1" ]; then
  if [ -z "${CLAUDE_API_KEY_INPUT:-}" ] || [ -z "${CLAUDE_MAIN_MODEL_INPUT:-}" ]; then
    printf "Missing Base URL, API key, or model id. Claude Code was installed, but provider was not configured.\n"
    exit 1
  fi
  if [ "${CLAUDE_AUTH_MODE:-gateway}" != "anthropic_official" ] && [ -z "${CLAUDE_BASE_URL_INPUT:-}" ]; then
    printf "Missing Base URL. Claude Code was installed, but provider was not configured.\n"
    exit 1
  fi
fi

shell_name="$(basename "${SHELL:-zsh}")"
case "$shell_name" in
  zsh) profile="$HOME/.zshrc" ;;
  bash) profile="$HOME/.bash_profile" ;;
  *) profile="$HOME/.zshrc" ;;
esac

if [ "${CLAUDE_SKIP_PROVIDER:-0}" != "1" ]; then
  append_or_replace_block "$profile"
fi

if [ -d "$HOME/.npm-global/bin" ]; then
  if ! grep -q '# >>> npm-global-bin >>>' "$profile" 2>/dev/null; then
    cat >> "$profile" <<'EOF'

# >>> npm-global-bin >>>
export PATH="$HOME/.npm-global/bin:$PATH"
# <<< npm-global-bin <<<
EOF
  fi
fi

if [ "${CLAUDE_SKIP_PROVIDER:-0}" != "1" ]; then
  if [ "${CLAUDE_AUTH_MODE:-gateway}" = "anthropic_official" ]; then
    unset ANTHROPIC_BASE_URL
    unset ANTHROPIC_AUTH_TOKEN
    unset CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY
    export ANTHROPIC_API_KEY="$CLAUDE_API_KEY_INPUT"
  else
    unset ANTHROPIC_API_KEY
    export ANTHROPIC_BASE_URL="$CLAUDE_BASE_URL_INPUT"
    export ANTHROPIC_AUTH_TOKEN="$CLAUDE_API_KEY_INPUT"
    export CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY="1"
  fi
  export ANTHROPIC_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
  export ANTHROPIC_DEFAULT_OPUS_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
  export ANTHROPIC_DEFAULT_SONNET_MODEL="$CLAUDE_MAIN_MODEL_INPUT"
  export ANTHROPIC_DEFAULT_HAIKU_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
  export CLAUDE_CODE_SUBAGENT_MODEL="$CLAUDE_SMALL_MODEL_INPUT"
  export CLAUDE_CODE_EFFORT_LEVEL="max"
fi

title "Verification"
if command_exists claude; then
  claude --version
  printf "\nClaude Code is installed.\n"
  printf "Open a new terminal, cd into a project folder, then run: claude\n"
  printf "Profile updated: %s\n" "$profile"
else
  printf "claude command is not visible in this terminal yet.\n"
  printf "Open a new terminal and run: claude --version\n"
fi
