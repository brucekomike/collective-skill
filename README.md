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

Install the skill (requires the shared bk-skills config loader):

```bash
bash install.sh
```

For a workspace using both Deck and Collectives, put the Nextcloud connection in
one shared credentials file and map it into each app profile:

```bash
mkdir -p <workspace-root>/.config
cp credentials.sh.example <workspace-root>/.config/.credentials.sh
cp config.sh.example <workspace-root>/.config/.collective-skill.sh
chmod 600 <workspace-root>/.config/.credentials.sh <workspace-root>/.config/.collective-skill.sh
```

`.credentials.sh` defines `NC_OSS=(url user app-password [proxy|nil])` once.
`.collective-skill.sh` sources it and maps `COLLECTIVE_OSS=("${NC_OSS[@]}")`.
The Deck profile can map `DECK_OSS` from the same array. Keep both files out of Git;
if the workspace root is a repository, ignore `.config/`.

Create an app password in Nextcloud: **Settings → Security → Devices/sessions
→ Create new token**. It needs Files access as well, since page content lives
as markdown files under the Collectives mount in your personal files. The
token lives only in the git-ignored local config with mode 600 — never in the
repo, a skill file, or a prompt.

Select a site with `COLLECTIVE_SITE=<name>`; `collective.sh sites` reports configured
sites without printing app passwords. Legacy flat profiles still work during migration.

## Requirements

Bash 4+, `curl`, `jq`, the shared bk-skills config loader, and Nextcloud with the
Collectives app (OCS API v1.0).
