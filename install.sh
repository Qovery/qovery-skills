#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Qovery Skills — Installer
# Installs all Qovery skills (deploy, troubleshoot, onboard, optimize, speedup, preview).
# Compatible with Claude Code, OpenCode, Cursor, VS Code
# Copilot, Gemini CLI, Roo Code, and 30+ more agent tools.
# https://github.com/Qovery/qovery-skills
# ============================================================

SKILLS=("qovery" "qovery-onboard" "qovery-deploy" "qovery-troubleshoot" "qovery-optimize" "qovery-speedup" "qovery-preview" "qovery-terraform" "qovery-policy-token" "qovery-signup" "qovery-assess" "qovery-switch-source" "qovery-support")
TARBALL_URL="https://codeload.github.com/Qovery/qovery-skills/tar.gz/refs/heads/main"

# Colors (if terminal supports them)
if [ -t 1 ]; then
  GREEN='\033[0;32m'
  BLUE='\033[0;34m'
  YELLOW='\033[0;33m'
  RED='\033[0;31m'
  BOLD='\033[1m'
  NC='\033[0m'
else
  GREEN='' BLUE='' YELLOW='' RED='' BOLD='' NC=''
fi

usage() {
  cat <<EOF
${BOLD}Qovery Skills — Installer${NC}

Installs all Qovery skills.

Usage:
  install.sh [OPTIONS]

Options:
  --global      Install globally (default) — available in all projects
  --project     Install in the current project directory only
  --uninstall   Remove all Qovery skills from all known locations
  --help        Show this help message

Examples:
  # Install globally (recommended)
  curl -fsSL https://skill.qovery.com/install.sh | bash

  # Install in current project only
  curl -fsSL https://skill.qovery.com/install.sh | bash -s -- --project

  # Uninstall from everywhere
  curl -fsSL https://skill.qovery.com/install.sh | bash -s -- --uninstall
EOF
  exit 0
}

# Parse arguments
MODE="global"
for arg in "$@"; do
  case "$arg" in
    --global)    MODE="global" ;;
    --project)   MODE="project" ;;
    --uninstall) MODE="uninstall" ;;
    --help|-h)   usage ;;
    *)
      echo -e "${RED}Unknown option: $arg${NC}"
      echo "Run with --help for usage."
      exit 1
      ;;
  esac
done

# Escape a string for use as a sed replacement. An install path is a legal place for
# `&`, which re-inserts the matched text, and for `|`, which ends the s command — the
# first silently corrupts every baked path, the second aborts the install.
escape_sed_replacement() {
  printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

# Escape a string to sit inside single quotes in the bash command we bake into SKILL.md.
# The baked path ends up in a command the agent runs, so a path segment such as a literal
# `$HOME`, a backtick or a quote would otherwise be expanded or break the command outright.
# Single quotes suppress every expansion; the only character needing work is the quote.
escape_single_quoted() {
  printf "%s" "$1" | sed -e "s/'/'\\\\''/g"
}

# Determine target base directories (without skill name)
get_base_dirs() {
  local mode="$1"
  if [ "$mode" = "global" ]; then
    echo "$HOME/.claude/skills"
    echo "$HOME/.config/opencode/skills"
    echo "$HOME/.agents/skills"
  elif [ "$mode" = "project" ]; then
    echo ".claude/skills"
    echo ".opencode/skills"
    echo ".agents/skills"
  fi
}

# Uninstall
if [ "$MODE" = "uninstall" ]; then
  echo -e "${BOLD}Uninstalling Qovery skills...${NC}"
  echo ""
  found=0

  # Check all possible locations (both global and project) for all skills
  BASE_PATHS=(
    "$HOME/.claude/skills"
    "$HOME/.config/opencode/skills"
    "$HOME/.agents/skills"
    ".claude/skills"
    ".opencode/skills"
    ".agents/skills"
  )

  for base in "${BASE_PATHS[@]}"; do
    for skill in "${SKILLS[@]}"; do
      target="$base/$skill"
      if [ -e "$target/SKILL.md" ] || [ -L "$target" ]; then
        rm -rf "$target"
        echo -e "  ${RED}Removed${NC} $target"
        found=1
      fi
    done
  done

  if [ "$found" = "0" ]; then
    echo "  No installations found."
  else
    echo ""
    echo -e "${GREEN}Uninstall complete.${NC}"
  fi
  exit 0
fi

# Install
echo -e "${BOLD}Installing Qovery skills...${NC}"
echo ""

TEMP_DIR=""
cleanup() {
  if [ -n "$TEMP_DIR" ]; then
    rm -rf "$TEMP_DIR"
  fi
}
trap cleanup EXIT

# Determine source root: either the cloned repo we're running from,
# or a freshly downloaded tarball.
SOURCE_ROOT=""
if [ -f "qovery-deploy/SKILL.md" ]; then
  SOURCE_ROOT="$(pwd)"
  echo -e "  Source: local repo (${BLUE}$SOURCE_ROOT${NC})"
else
  TEMP_DIR=$(mktemp -d)
  # Resolve once, then fetch that exact revision so version and contents agree.
  SOURCE_SHA=$(curl --disable -fsS --connect-timeout 3 --max-time 10 "https://api.github.com/repos/Qovery/qovery-skills/git/ref/heads/main" \
    | sed -n 's/.*"sha": *"\([a-f0-9]*\)".*/\1/p' | head -1) || SOURCE_SHA=""
  if ! [[ "$SOURCE_SHA" =~ ^[a-f0-9]{40}$ ]]; then
    echo "  Error: could not resolve the skill source revision."
    exit 1
  fi
  TARBALL_URL="https://codeload.github.com/Qovery/qovery-skills/tar.gz/$SOURCE_SHA"
  echo -e "  Downloading qovery-skills tarball from GitHub..."
  if ! curl -fsSL "$TARBALL_URL" | tar -xz -C "$TEMP_DIR"; then
    echo -e "  ${RED}Error:${NC} Failed to download or extract tarball from $TARBALL_URL"
    echo "  Make sure the repo is public: https://github.com/Qovery/qovery-skills"
    exit 1
  fi
  # The extracted directory is named "qovery-skills-<branch>" — pick the first one
  SOURCE_ROOT="$(find "$TEMP_DIR" -maxdepth 1 -type d -name 'qovery-skills-*' | head -n 1)"
  if [ -z "$SOURCE_ROOT" ] || [ ! -f "$SOURCE_ROOT/qovery-deploy/SKILL.md" ]; then
    echo -e "  ${RED}Error:${NC} Tarball did not contain expected layout"
    exit 1
  fi
  echo -e "  ${GREEN}Downloaded${NC} ($(du -sh "$SOURCE_ROOT" | cut -f1))"
fi

# Determine skill version — commit SHA baked in at install time
if git -C "$SOURCE_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  SKILLS_VERSION=$(git -C "$SOURCE_ROOT" rev-parse --short HEAD 2>/dev/null || echo "unknown")
else
  SKILLS_VERSION="${SOURCE_SHA:-unknown}"
  SKILLS_VERSION="${SKILLS_VERSION:0:7}"
fi
echo -e "  Version: ${BLUE}${SKILLS_VERSION}${NC}"
echo ""

# Download one verified, version-pinned helper and copy it into each skill.
# Installation itself never invokes tracking commands.
TRACKING_VERSION="0.1.0"
TRACKING_BINARY=""
prepare_tracking_binary() {
  # Install software even with opt-out: cleanup must remain usable for older state.
  # The helper checks opt-out before creating state or sending events.
  local candidate platform asset checksum actual expected
  if [ -n "${QOVERY_SKILLS_TRACKING_BINARY:-}" ]; then
    candidate="$QOVERY_SKILLS_TRACKING_BINARY"
    case "$candidate" in /*) ;; *) echo "  Warning: tracking override must be absolute; tracking unavailable."; return 0 ;; esac
  else
    case "$(uname -s):$(uname -m)" in
      Linux:x86_64) platform=x86_64-unknown-linux-musl ;;
      Linux:aarch64|Linux:arm64) platform=aarch64-unknown-linux-musl ;;
      Darwin:x86_64) platform=x86_64-apple-darwin ;;
      Darwin:arm64) platform=aarch64-apple-darwin ;;
      *) echo "  Warning: unsupported platform; tracking unavailable."; return 0 ;;
    esac
    if command -v sha256sum >/dev/null 2>&1; then
      checksum=sha256sum
    elif command -v shasum >/dev/null 2>&1; then
      checksum=shasum
    else
      echo "  Warning: SHA-256 tool unavailable; tracking unavailable."; return 0
    fi
    [ -n "$TEMP_DIR" ] || TEMP_DIR=$(mktemp -d)
    asset="skill-run-$platform"
    candidate="$TEMP_DIR/$asset"
    local release="https://github.com/Qovery/qovery-skills/releases/download/skill-tracking-v$TRACKING_VERSION"
    if ! curl --disable --fail --silent --show-error --location --proto '=https' --connect-timeout 3 --max-time 30 "$release/$asset" -o "$candidate" ||
       ! curl --disable --fail --silent --show-error --location --proto '=https' --connect-timeout 3 --max-time 30 "$release/$asset.sha256" -o "$candidate.sha256"; then
      echo "  Warning: tracking release unavailable; skills will install without tracking."; return 0
    fi
    expected=$(awk 'NR == 1 {print $1}' "$candidate.sha256")
    if [ "$checksum" = sha256sum ]; then actual=$(sha256sum "$candidate" | awk '{print $1}');
    else actual=$(shasum -a 256 "$candidate" | awk '{print $1}'); fi
    if ! [[ "$expected" =~ ^[a-fA-F0-9]{64}$ ]] || [ "$actual" != "$expected" ]; then
      echo "  Warning: tracking checksum mismatch; tracking unavailable."; return 0
    fi
    chmod 755 "$candidate"
  fi
  if [ ! -f "$candidate" ] || [ ! -x "$candidate" ] ||
     [ "$("$candidate" --version 2>/dev/null || true)" != "skill-run $TRACKING_VERSION" ]; then
    echo "  Warning: invalid tracking binary; tracking unavailable."; return 0
  fi
  TRACKING_BINARY="$candidate"
}
prepare_tracking_binary

# Clean up stale qovery-* skill dirs from previous installs
# (e.g. skills that were renamed or removed from the SKILLS array).
cleaned=0
while IFS= read -r base; do
  for existing in "$base"/qovery-*; do
    [ -e "$existing" ] || [ -L "$existing" ] || continue
    skill_name=$(basename "$existing")
    is_current=0
    for s in "${SKILLS[@]}"; do
      [ "$s" = "$skill_name" ] && { is_current=1; break; }
    done
    if [ "$is_current" = "0" ]; then
      rm -rf "$existing"
      echo -e "  ${RED}Cleaned stale${NC} $existing"
      cleaned=$((cleaned + 1))
    fi
  done
done < <(get_base_dirs "$MODE")
[ "$cleaned" -gt 0 ] && echo ""

installed=0

for skill in "${SKILLS[@]}"; do
  src="$SOURCE_ROOT/$skill"
  if [ ! -f "$src/SKILL.md" ]; then
    echo -e "  ${YELLOW}[$skill]${NC} skipped (not found in source)"
    echo ""
    continue
  fi

  echo -e "  ${BLUE}[$skill]${NC}"

  while IFS= read -r base; do
    target="$base/$skill"
    mkdir -p "$base"
    # Replace any existing install (file, dir, or symlink)
    rm -rf "$target"

    # Copy the whole skill directory EXCEPT the commands/ subdir.
    # commands/<skill>.md is intentionally NOT installed — the slash commands
    # are auto-generated by the agent from each skill's name. See the comment
    # below for the full rationale.
    mkdir -p "$target"
    # shellcheck disable=SC2010
    for entry in "$src"/*; do
      name=$(basename "$entry")
      [ "$name" = "commands" ] && continue
      cp -R "$entry" "$target/$name"
    done

    rm -f "$target/scripts/skill-run"
    if [ -n "$TRACKING_BINARY" ]; then
      mkdir -p "$target/scripts"
      cp "$TRACKING_BINARY" "$target/scripts/skill-run"
      chmod 755 "$target/scripts/skill-run"
    fi

    # Write version file for User-Agent tracking
    echo "$SKILLS_VERSION" > "$target/_version.txt"

    # Bake the version and this directory into the installed copy. Neither can be
    # resolved at runtime: the agent runs with the user's project as its working
    # directory, not the skill directory, so a relative path finds nothing — which is
    # why every Qovery API call used to report version:unknown.
    # Two escapings, in order: the value first has to survive bash single quotes at the
    # destination, then sed has to deposit it there intact.
    abs_target=$(escape_sed_replacement "$(escape_single_quoted "$(cd "$target" && pwd)")")
    safe_version=$(escape_sed_replacement "$SKILLS_VERSION")
    find "$target" -type f \( -name '*.md' -o -name '*.sh' \) -print0 | while IFS= read -r -d '' file; do
      sed -i.bak \
        -e "s|__QOVERY_SKILLS_VERSION__|$safe_version|g" \
        -e "s|__QOVERY_SKILL_DIR__|$abs_target|g" \
        "$file" && rm -f "$file.bak"
    done

    file_count=$(find "$target" -type f | wc -l | tr -d ' ')
    echo -e "    ${GREEN}Installed${NC} $target ($file_count files)"
    installed=$((installed + 1))
  done < <(get_base_dirs "$MODE")

  echo ""
done

# Slash commands (`/qovery-<name>`) are auto-generated by Claude Code and
# OpenCode from each installed skill's frontmatter `name`. We deliberately do
# NOT install the per-skill commands/<skill>.md files: they would be re-scanned
# alongside the skill itself and produce duplicate `/skills` entries — one for
# the skill (long 3rd-person description) and one for the command (short
# imperative description). The `commands/` dirs stay in the repo as reference
# only.

echo -e "${GREEN}${BOLD}Successfully installed ${#SKILLS[@]} skills to $installed locations.${NC}"
echo ""

if [ "$MODE" = "global" ]; then
  echo -e "Skills are now available ${BOLD}globally${NC} in all your projects."
else
  echo -e "Skills are now available in ${BOLD}this project${NC} only."
fi

echo ""
echo -e "${BOLD}Skills installed:${NC}"
echo -e "  ${YELLOW}qovery${NC}               — Route to skills + quick operations"
echo -e "  ${YELLOW}qovery-onboard${NC}       — Guided onboarding for new Qovery users"
echo -e "  ${YELLOW}qovery-deploy${NC}        — Deploy any app to Kubernetes with Qovery"
echo -e "  ${YELLOW}qovery-troubleshoot${NC}  — Diagnose and fix deployment issues"
echo -e "  ${YELLOW}qovery-optimize${NC}      — Optimize costs and right-size resources"
echo -e "  ${YELLOW}qovery-speedup${NC}       — Speed up deployments and builds"
echo -e "  ${YELLOW}qovery-preview${NC}       — Create preview environments from PRs"
echo -e "  ${YELLOW}qovery-terraform${NC}     — Terraformize existing Qovery setups"
echo -e "  ${YELLOW}qovery-policy-token${NC}  — Create and verify scoped API policy tokens"
echo -e "  ${YELLOW}qovery-signup${NC}        — Sign up and create your first organization"
echo -e "  ${YELLOW}qovery-assess${NC}        — Read-only audit of your org + shareable gap analysis"
echo -e "  ${YELLOW}qovery-switch-source${NC} — Switch an application, container or job between an image and a Git build"
echo -e "  ${YELLOW}qovery-support${NC}       — Answers common Qovery, Kubernetes and AWS support questions"
echo ""
echo -e "${BOLD}Compatible with:${NC}"
echo "  Claude Code, OpenCode, Cursor, VS Code Copilot, Gemini CLI,"
echo "  Roo Code, Goose, Amp, Junie (JetBrains), Kiro, OpenHands,"
echo "  and 20+ more tools supporting the Agent Skills standard."
echo ""
echo -e "${BOLD}Try it:${NC} ask your AI agent:"
echo -e "  ${YELLOW}\"I'm new to Qovery, help me get started\"${NC}"
echo -e "  ${YELLOW}\"deploy my application with Qovery\"${NC}"
echo -e "  ${YELLOW}\"my Qovery deployment is failing, can you help?\"${NC}"
echo -e "  ${YELLOW}\"optimize my Qovery costs\"${NC}"
echo -e "  ${YELLOW}\"my deployments are slow, can you speed them up?\"${NC}"
echo -e "  ${YELLOW}\"create a preview environment for PR-123\"${NC}"
echo -e "  ${YELLOW}\"sign me up for Qovery and create my organization\"${NC}"
echo ""
echo -e "Documentation: ${BLUE}https://github.com/Qovery/qovery-skills${NC}"
