# collective-skill

Portable [Agent Skills](https://agentskills.io) package for managing
[Nextcloud Collectives](https://apps.nextcloud.com/apps/collectives) group
wikis from any skills-compatible agent CLI (Qoder, Claude Code, OpenCode,
Qwen Code, ...).

One skill, `collective`, wraps the Collectives OCS API v1.0 plus WebDAV for
page content (the API itself does not serve markdown):

```bash
collective.sh collectives
collective.sh search "Work" 预算
collective.sh content "Work" 预算
printf '# 预算\n\ntext here\n' | collective.sh write "Work" 预算 -
collective.sh create-page "Work" 预算 "Q4 details" ./notes.md
collective.sh move "Work" "Q4 details" 预算
collective.sh append "Work" 预算 "- reviewed 2026-11-10"
```

Tested against Nextcloud 35.0.2 with a current Collectives app.

## Setup

```bash
bash install.sh          # copies skill to ~/.agents/skills, links ~/.claude/skills
$EDITOR ~/.config/collective-skill/config.sh   # COLLECTIVE_URL / USER / TOKEN
```

Create an app password in Nextcloud: **Settings → Security → Devices/sessions
→ Create new token**. It needs Files access as well, since page content lives
as markdown files under the Collectives mount in your personal files. The
token lives only in the git-ignored local config with mode 600 — never in the
repo, a skill file, or a prompt.

Multiple Nextcloud sites: add `COLLECTIVE_SITE_<NAME>_URL/USER/TOKEN` profiles
to the same config and select one via `COLLECTIVE_SITE=<name>`;
`collective.sh sites` shows what is configured.

## Requirements

Bash 4+, `curl`, `jq`, Nextcloud with the Collectives app (OCS API v1.0).
