#!/usr/bin/env bash
# install.sh — install the collective skill for Agent Skills-compatible clients
#
# Installs the canonical skill to ~/.agents/skills/collective and creates a
# Claude Code compatibility link at ~/.claude/skills/collective. Seeds
# ~/.config/collective-skill/config.sh from the bundled example when absent.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SKILLS_SRC="${SCRIPT_DIR}/.agents/skills"
SKILLS_DST="${HOME}/.agents/skills"
CLAUDE_SKILLS_DST="${HOME}/.claude/skills"
CONFIG_DIR="${HOME}/.config/collective-skill"

echo "==> Installing skill to ${SKILLS_DST}"
mkdir -p "$SKILLS_DST" "$CLAUDE_SKILLS_DST" "$CONFIG_DIR"

for skill in "$SKILLS_SRC"/*; do
  name="$(basename "$skill")"
  rm -rf "${SKILLS_DST:?}/$name"
  cp -r "$skill" "$SKILLS_DST/"
  ln -sfn "$SKILLS_DST/$name" "$CLAUDE_SKILLS_DST/$name"
done

if [[ ! -f "$CONFIG_DIR/config.sh" ]]; then
  cp "${SCRIPT_DIR}/config.sh.example" "$CONFIG_DIR/config.sh"
  chmod 600 "$CONFIG_DIR/config.sh"
  echo "==> Seeded $CONFIG_DIR/config.sh — fill in COLLECTIVE_URL/USER/TOKEN"
fi

echo "==> Done. Test: bash ${SKILLS_DST}/collective/scripts/collective.sh collectives"
