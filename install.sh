#!/usr/bin/env bash
# install.sh — install the collective skill for Agent Skills-compatible clients.
#
# Installs the skill and compatibility links only. It never creates or copies
# credentials; those belong in a workspace's ignored .config/.credentials.sh.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SKILLS_SRC="${SCRIPT_DIR}/.agents/skills"
SKILLS_DST="${HOME}/.agents/skills"
LINK_ROOTS=("${HOME}/.claude/skills" "${HOME}/.qwen/skills")

[[ -d "$SKILLS_SRC" ]] || { echo "no skills to install in ${SKILLS_SRC}" >&2; exit 1; }

LOADER="${SKILL_CONFIG_LOADER:-${HOME}/.config/skill-config/loader.sh}"
if [[ ! -f "$LOADER" ]]; then
  cat >&2 <<EOF
install.sh: shared config loader not found at ${LOADER}

  Install a bk-skills bundle, which carries the loader and bundled skills:
    gh release download --repo brucekomike/bk-skills --pattern '*.tar.gz'
    bash scripts/install-bundle.sh ./bk-skills-*.tar.gz
    # or: bash scripts/install-bundle.sh --latest

  Nothing was installed. Override with SKILL_CONFIG_LOADER=/path/to/loader.sh
EOF
  exit 3
fi

mkdir -p "$SKILLS_DST"
for skill in "$SKILLS_SRC"/*/; do
  name="$(basename "$skill")"
  rm -rf "${SKILLS_DST:?}/$name"
  mkdir -p "$SKILLS_DST/$name"
  cp -R "$skill/." "$SKILLS_DST/$name/"
  chmod 755 "$SKILLS_DST/$name/scripts/"*.sh 2>/dev/null || true
  for root in "${LINK_ROOTS[@]}"; do
    mkdir -p "$root"
    rm -rf "${root:?}/$name"
    ln -s "$SKILLS_DST/$name" "$root/$name"
  done
  printf '%-14s %s\n' "$name" "$([[ -f "$SKILLS_DST/$name/SKILL.md" ]] && echo OK || echo MISSING)"
done

echo
echo "No credentials were installed. See credentials.sh.example and config.sh.example"
echo "for <workspace-root>/.config/.credentials.sh and .collective-skill.sh."
