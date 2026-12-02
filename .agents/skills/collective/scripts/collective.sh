#!/usr/bin/env bash
# collective.sh — Nextcloud Collectives (group wiki) client for agent use — OCS API v1.0
#
# Sites:
#   sites
# Collectives:
#   collectives
#   collective         <c>                    # full JSON incl. members
#   create-collective  <name> [emoji]
#   collective-emoji   <c> <emoji>
#   edit-level         <c> <0-admin|1-editor|2-member>
#   share-level        <c> <0-admin|1-editor|2-member>
#   page-mode          <c> <0-compact|1-full>
# Pages:
#   pages              <c>                    # indented tree: id | title | size
#   page               <c> <p>                # metadata JSON
#   content            <c> <p>                # page markdown (via WebDAV)
#   write              <c> <p> <file|->       # replace page markdown ('-' = stdin)
#   append             <c> <p> <text>
#   create-page        <c> <parent-p> <title> [content-file|-]
#   move               <c> <p> <target-p>
#   copy               <c> <p> <target-p>
#   rename             <c> <p> <new-title>
#   touch              <c> <p>                # force re-read/re-index
#   trash-page         <c> <p>                # recoverable, see restore
#   trash              <c>                    # trashed pages of one collective
#   restore            <c> <page-id>
# Search:
#   search             <c> <text>             # full-text search in one collective
#   recent             [limit]                # recently used pages, all collectives
# Tags:
#   tags               <c>
#   create-tag         <c> <name> <color>     # color e.g. ff0000
#   update-tag         <c> <tag> [name] [color]
#   tag                <c> <p> <tag>
#   untag              <c> <p> <tag>
# Page display:
#   emoji              <c> <p> <emoji>
#   fullwidth          <c> <p> <0|1>
#   subpage-order      <c> <p> <json-id-array|default>
# Templates:
#   templates          <c>
#   use-template       <c> <template> <parent-p> <title>
# Attachments (files next to the page):
#   attachments        <c> <p>                # id | type | name | size
#   attach             <c> <p> <file>
#   download-attach    <c> <p> <attachment-id> [out]   # via WebDAV
#   rename-attach      <c> <p> <attachment-id> <new-name>
# Shares (public links):
#   shares             <c>
#   share-collective   <c> [password]
#   share-page         <c> <p> [password]
# Settings:
#   get-setting        <key>
#   set-setting        <key> <value>
#
# "-" in an optional argument keeps the current value. No permanent-delete
# commands on purpose; trash-page is recoverable via restore.
#
# Config is resolved by the shared loader. Prefer one array per site:
#   COLLECTIVE_OSS=(url username app-password [proxy|nil])
# COLLECTIVE_SITE selects a profile; "default" uses COLLECTIVE_URL/USER/TOKEN.
# Legacy COLLECTIVE_SITE_<NAME>_URL/USER/TOKEN[/PROXY] profiles still load.
# Values exported in the real environment always win.
#
# A workspace profile can source a shared .credentials.sh first, then map a
# Nextcloud site once: COLLECTIVE_OSS=("${NC_OSS[@]}"). See config.sh.example.
#
# Page content is not served by the API: it lives as markdown files in the
# user's Nextcloud files under the hidden Collectives mount (per-server folder
# name, e.g. "Collectives" or ".知识库", taken from each page's
# collectivePath). Reads and writes go through WebDAV accordingly.
set -euo pipefail

# The shared loader owns config discovery and profile expansion. It is required:
# without it, this skill must not guess which workspace or config file to use.
_COL_LOADER="${SKILL_CONFIG_LOADER:-${HOME}/.config/skill-config/loader.sh}"
if [[ ! -f "$_COL_LOADER" ]]; then
  cat >&2 <<EOF
collective: shared config loader not found at $_COL_LOADER

  Install a bk-skills bundle, which carries the loader and bundled skills:
    gh release download --repo brucekomike/bk-skills --pattern '*.tar.gz'
    bash scripts/install-bundle.sh ./bk-skills-*.tar.gz
    # or: bash scripts/install-bundle.sh --latest

  Override the location with SKILL_CONFIG_LOADER=/path/to/loader.sh
EOF
  exit 3
fi
# shellcheck disable=SC1090
source "$_COL_LOADER"

# Capture the real environment before sourcing, so exported values always win.
_COL_ENV_URL="${COLLECTIVE_URL:-}"
_COL_ENV_USER="${COLLECTIVE_USER:-}"
_COL_ENV_TOKEN="${COLLECTIVE_TOKEN:-}"
_COL_ENV_SITE="${COLLECTIVE_SITE:-}"
_COL_ENV_PROXY="${COLLECTIVE_PROXY:-}"

# $COLLECTIVE_CONFIG -> nearest workspace .config/.collective-skill.sh ->
# ./config.sh -> ~/.config/collective-skill/config.sh. That profile may source
# the workspace's sibling .credentials.sh to reuse a Nextcloud app password.
_COL_CONFIG="$(skillconf_find COLLECTIVE || true)"
if [[ -n "$_COL_CONFIG" && -f "$_COL_CONFIG" ]]; then
  # shellcheck disable=SC1090
  source "$_COL_CONFIG"
fi

COLLECTIVE_SITE="${_COL_ENV_SITE:-${COLLECTIVE_SITE:-default}}"
if [[ ! "$COLLECTIVE_SITE" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
  echo "collective: invalid COLLECTIVE_SITE: $COLLECTIVE_SITE (letters, digits, underscores)" >&2
  exit 1
fi

# Snapshot the plain (default-site) settings before profile expansion for `sites`.
_COL_DEFAULT_URL="${_COL_ENV_URL:-${COLLECTIVE_URL:-}}"
_COL_DEFAULT_USER="${_COL_ENV_USER:-${COLLECTIVE_USER:-}}"
_COL_DEFAULT_TOKEN="${_COL_ENV_TOKEN:-${COLLECTIVE_TOKEN:-}}"

if [[ "${COLLECTIVE_SITE^^}" != "DEFAULT" ]]; then
  # The shared loader reads COLLECTIVE_<SITE>=(url user token [proxy]) or the
  # legacy COLLECTIVE_SITE_<NAME>_URL/USER/TOKEN form. Nil/absent proxy is unset.
  if ! skillconf_apply COLLECTIVE "$COLLECTIVE_SITE" && [[ -z "$_COL_ENV_URL" ]]; then
    echo "collective: unknown site profile: $COLLECTIVE_SITE" >&2
    echo "collective: define COLLECTIVE_${COLLECTIVE_SITE^^}=(\"<url>\" \"<username>\" \"<app-password>\" [proxy|nil]), or run 'collective.sh sites'" >&2
    exit 1
  fi
fi

# Explicit environment values always override file/profile values.
COLLECTIVE_URL="${_COL_ENV_URL:-${COLLECTIVE_URL:-}}"
COLLECTIVE_USER="${_COL_ENV_USER:-${COLLECTIVE_USER:-}}"
COLLECTIVE_TOKEN="${_COL_ENV_TOKEN:-${COLLECTIVE_TOKEN:-}}"
COLLECTIVE_PROXY="${_COL_ENV_PROXY:-${COLLECTIVE_PROXY:-}}"

# `sites` only reports what's configured, so it must work with a partial profile.
if [[ "${1:-collectives}" != "sites" ]]; then
  _missing=()
  [[ -n "$COLLECTIVE_URL" ]]   || _missing+=(COLLECTIVE_URL)
  [[ -n "$COLLECTIVE_USER" ]]  || _missing+=(COLLECTIVE_USER)
  [[ -n "$COLLECTIVE_TOKEN" ]] || _missing+=(COLLECTIVE_TOKEN)
  if [[ "${#_missing[@]}" -gt 0 ]]; then
    echo "collective: site '$COLLECTIVE_SITE' is missing ${_missing[*]}" >&2
    echo "collective: searched \$COLLECTIVE_CONFIG, <workspace>/.config/.collective-skill.sh, ./config.sh, ~/.config/collective-skill/config.sh (found: ${_COL_CONFIG:-none})" >&2
    echo "collective: copy config.sh.example to a workspace profile, or run 'collective.sh sites'" >&2
    exit 1
  fi
fi

OCS="${COLLECTIVE_URL%/}/ocs/v2.php/apps/collectives/api/v1.0"
DAV="${COLLECTIVE_URL%/}/remote.php/dav/files/$COLLECTIVE_USER"
AUTH=(curl -sS --fail-with-body -u "$COLLECTIVE_USER:$COLLECTIVE_TOKEN"
      -H 'OCS-APIRequest: true' -H 'Accept: application/json')
[[ -n "${COLLECTIVE_PROXY:-}" ]] && AUTH+=(--proxy "$COLLECTIVE_PROXY")
CURL=("${AUTH[@]}" -H 'Content-Type: application/json')
DAVC=(curl -sS --fail-with-body -u "$COLLECTIVE_USER:$COLLECTIVE_TOKEN")
[[ -n "${COLLECTIVE_PROXY:-}" ]] && DAVC+=(--proxy "$COLLECTIVE_PROXY")

api() { # api <METHOD> <path> [json-data]
  local method="$1" path="$2" data="${3:-}"
  if [[ -n "$data" ]]; then
    "${CURL[@]}" -X "$method" "$OCS/$path" --data "$data"
  else
    "${CURL[@]}" -X "$method" "$OCS/$path"
  fi
}

env() { jq '.ocs.data'; }

enc() { # url-encode a slash-separated path, segment by segment
  jq -rn --arg p "$1" '[$p / "/" | .[] | @uri] | join("/")'
}

collectives_json() { api GET collectives | env | jq '.collectives'; }

resolve_collective() { # name-or-id -> numeric id
  if [[ "$1" =~ ^[0-9]+$ ]]; then echo "$1"; return; fi
  local id
  id=$(collectives_json | jq -r --arg n "$(echo "$1" | tr '[:upper:]' '[:lower:]')" \
        '.[] | select((.name | ascii_downcase) == $n) | .id' | sed -n 1p)
  [[ -n "$id" ]] || { echo "collective: no collective named '$1'" >&2; exit 1; }
  echo "$id"
}

pages_json() { api GET "collectives/$1/pages" | env | jq '.pages'; }

PAGES=""; PAGES_COL=""
PAGE="" # metadata JSON of the page loaded by load_page
load_page() { # collective-id page-name-or-id -> sets PAGE (call bare, never in $())
  local c="$1" sel="$2" match
  if [[ "$PAGES_COL" != "$c" ]]; then
    PAGES=$(pages_json "$c"); PAGES_COL="$c"
  fi
  if [[ "$sel" =~ ^[0-9]+$ ]]; then
    match=$(jq -c --argjson i "$sel" '.[] | select(.id == $i)' <<<"$PAGES" | sed -n 1p)
    [[ -n "$match" ]] || { echo "collective: no page $sel in collective $c" >&2; exit 1; }
  else
    match=$(jq -c --arg n "$(echo "$sel" | tr '[:upper:]' '[:lower:]')" \
          '[.[] | select((.title | ascii_downcase) == $n)] | if length == 1 then .[0] else empty end' <<<"$PAGES")
    [[ -n "$match" ]] || {
      echo "collective: no unique page named '$sel' in collective $c (use a numeric page id)" >&2
      exit 1; }
  fi
  PAGE="$match"
}

pid_of_page() { jq -r '.id' <<<"$PAGE"; }

# user-folder-relative path of the page's markdown file, from its metadata
page_md_path() { jq -r '[.collectivePath, .filePath, .fileName] | map(select(. != "")) | join("/")' <<<"$1"; }

resolve_tag() { # collective-id tag-name-or-id -> numeric tag id
  if [[ "$2" =~ ^[0-9]+$ ]]; then echo "$2"; return; fi
  local id
  id=$(api GET "collectives/$1/tags" | env | jq -r --arg n "$(echo "$2" | tr '[:upper:]' '[:lower:]')" \
        '.tags[]? | select((.name | ascii_downcase) == $n) | .id' | sed -n 1p)
  [[ -n "$id" ]] || { echo "collective: no tag '$2' in collective $1" >&2; exit 1; }
  echo "$id"
}

dav_get() { "${DAVC[@]}" "$DAV/$(enc "$1")"; }

# RFC 4918: a lock token authorizes *modification*. The Collectives Text editor takes a
# files_lock lock for the life of a session, so a bare PUT is refused with 423 Locked.
# UNLOCK cannot be forced from here (the server answers 500, "only the lock owner can
# unlock", because it checks an owner credential rather than the published token), but the
# published token is exactly what If: needs. The token ROTATES whenever the session
# re-locks, so it is read per request and never cached.
dav_lock_token() { # <relative-path> -> token or empty string (always exit 0)
  # An unlocked page — or a file the server has not created yet — yields no
  # opaquelocktoken, so grep exits 1. Under `set -euo pipefail` that non-zero would
  # abort the caller's `tok=$(...)` assignment, making every write to an unlocked
  # page die silently with exit 1. `|| true` keeps the no-lock case a successful
  # empty result (no If: header) rather than a fatal error.
  curl -sS -u "$COLLECTIVE_USER:$COLLECTIVE_TOKEN" -X PROPFIND -H 'Content-Type: application/xml' \
    -H 'Depth: 0' --data '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:lockdiscovery/></d:prop></d:propfind>' \
    "$DAV/$(enc "$1")" 2>/dev/null | grep -oE 'opaquelocktoken:[^<]+' | head -1 || true
}

dav_put() { # <relative-path> <source-file>
  local p="$1" src="$2" tok code
  local -a hdr=()
  tok=$(dav_lock_token "$p")
  # An array, not ${tok:+-H "If: …"}: unquoted expansion splits on the space inside the
  # header value and silently sends a malformed header.
  [[ -n "$tok" ]] && hdr=(-H "If: (<${tok}>)")
  # --fail-with-body would turn a 4xx into an opaque curl exit, so state the call ourselves.
  code=$(curl -sS -o /dev/null -w '%{http_code}' -u "$COLLECTIVE_USER:$COLLECTIVE_TOKEN" \
    "${hdr[@]}" -T "$src" -H 'Content-Type: text/markdown' "$DAV/$(enc "$p")")
  case "$code" in
    2*) ;;
    423) echo "collective: $p is locked by an editor session that re-locked after the token read; close or reload that tab, then retry" >&2; return 1 ;;
    *) echo "collective: PUT $p failed with HTTP $code" >&2; return 1 ;;
  esac
  # A 2xx is not proof of content: re-read the size. Confirmed on a real page where the
  # editor had flushed a 2-byte buffer, so "no error" and "no content" were both true.
  local want got
  want=$(wc -c < "$src"); got=$(dav_get "$p" | wc -c)
  if [[ "$want" != "$got" ]]; then
    echo "collective: PUT $p accepted but the server holds $got of $want bytes" >&2; return 1
  fi
}

# List the default site plus every COLLECTIVE_SITE_<NAME>_* profile found in the
# config. Reports whether a token is set; never prints one.
list-sites() {
  local nm key url user tok selected row
  local -a names=("default")
  local -A seen=()

  while read -r nm; do
    [[ -n "$nm" && -z "${seen[$nm]:-}" ]] && { names+=("$nm"); seen[$nm]=1; }
  done < <(skillconf_listsites COLLECTIVE)
  # Keep older flat profiles visible during migration too.
  while read -r key; do
    nm="${key#COLLECTIVE_SITE_}"; nm="${nm%_URL}"; nm="${nm,,}"
    [[ -n "$nm" && -z "${seen[$nm]:-}" ]] && { names+=("$nm"); seen[$nm]=1; }
  done < <(compgen -v 'COLLECTIVE_SITE_' | grep -E '_URL$' | sort -u)

  echo "collective: config ${_COL_CONFIG:-none found}; selected site: $COLLECTIVE_SITE" >&2
  printf '%-10s  %-42s  %-14s  %-8s  %s\n' SITE URL USER TOKEN SELECTED
  for nm in "${names[@]}"; do
    if [[ "$nm" == "default" ]]; then
      url="$_COL_DEFAULT_URL"
      user="$_COL_DEFAULT_USER"
      tok="$_COL_DEFAULT_TOKEN"
      [[ -n "$tok" ]] && tok="set" || tok="missing"
    else
      # Resolve in a subshell: listing must not alter the selected site's values.
      row="$(skillconf_apply COLLECTIVE "$nm" >/dev/null 2>&1 \
              && printf '%s\t%s\t%s' "${COLLECTIVE_URL:-}" "${COLLECTIVE_USER:-}" \
                   "$( [[ -n "${COLLECTIVE_TOKEN:-}" ]] && echo set || echo missing )")" \
        || row=$'\t\tmissing'
      IFS=$'\t' read -r url user tok <<<"$row"
    fi
    selected=""
    [[ "$nm" == "$COLLECTIVE_SITE" ]] && selected="yes"
    printf '%-10s  %-42s  %-14s  %-8s  %s\n' "$nm" "${url:--}" "${user:--}" \
      "${tok:-missing}" "$selected"
  done
}

cmd="${1:-collectives}"; shift || true
case "$cmd" in
  sites)
    list-sites
    ;;

  collectives)
    collectives_json | jq -r \
      '.[] | "\(.id)\t\([.emoji, .name] | map(select(. != null)) | join(" "))\tcanEdit=\(.canEdit)"'
    ;;
  collective)
    c=$(resolve_collective "$1")
    collectives_json | jq --argjson i "$c" '.[] | select(.id == $i)'
    ;;
  create-collective)
    name="$1"; emoji="${2:-}"
    payload=$(jq -n --arg n "$name" --arg e "$emoji" \
      '{name: $n} + (if $e == "" or $e == "-" then {} else {emoji: $e} end)')
    api POST collectives "$payload" | env | jq -c '.collective | {id, name, emoji, canEdit}'
    ;;
  collective-emoji)
    c=$(resolve_collective "$1")
    api PUT "collectives/$c" "$(jq -n --arg e "$2" '{emoji: $e}')" | env >/dev/null
    echo "collective $c emoji set"
    ;;
  edit-level|share-level)
    c=$(resolve_collective "$1")
    ep=editLevel; [[ "$cmd" == "share-level" ]] && ep=shareLevel
    api PUT "collectives/$c/$ep" "$(jq -n --argjson l "$2" '{level: $l}')" | env >/dev/null
    echo "collective $c $ep set to $2"
    ;;
  page-mode)
    c=$(resolve_collective "$1")
    api PUT "collectives/$c/pageMode" "$(jq -n --argjson m "$2" '{mode: $m}')" | env >/dev/null
    echo "collective $c pageMode set to $2"
    ;;

  pages)
    c=$(resolve_collective "$1")
    pages_json "$c" | jq -r '
      . as $all
      | def emit($pid; $d):
          ([$all[] | select((.parentId // 0) == $pid and .trashTimestamp == null)] | sort_by(.title))[]
          | ((("  " * $d) + (.id | tostring)) + "\t" + .title + "\t" + ((.size // 0) | tostring) + "B"),
            emit(.id; $d + 1);
        emit(0; 0)'
    ;;
  page)
    c=$(resolve_collective "$1"); load_page "$c" "$2"
    echo "$PAGE"
    ;;
  content)
    c=$(resolve_collective "$1"); load_page "$c" "$2"
    dav_get "$(page_md_path "$PAGE")"
    ;;
  write)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); src="$3"
    if [[ "$src" == "-" ]]; then
      tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
      cat > "$tmp"
      src="$tmp"
    fi
    [[ -f "$src" ]] || { echo "collective: file not found: $src" >&2; exit 1; }
    dav_put "$(page_md_path "$PAGE")" "$src"
    echo "wrote $(wc -c < "$src") bytes to page $id ('$(jq -r .title <<<"$PAGE")')"
    ;;
  append)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); text="$3"
    p=$(page_md_path "$PAGE")
    tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
    { dav_get "$p"; printf '%s\n' "$text"; } > "$tmp"
    dav_put "$p" "$tmp"
    echo "appended to page $id ('$(jq -r .title <<<"$PAGE")')"
    ;;
  create-page)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; pid=$(pid_of_page); t="$3"; src="${4:-}"
    created=$(api POST "collectives/$c/pages/$pid" \
      "$(jq -n --arg t "$t" '{title: $t}')" | env | jq -c '.page')
    [[ -n "$created" && "$created" != "null" ]] || { echo "collective: page create failed" >&2; exit 1; }
    echo "$created" | jq -c '{id, title, parentId}'
    if [[ -n "$src" ]]; then
      if [[ "$src" == "-" ]]; then
        tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
        cat > "$tmp"
        src="$tmp"
      fi
      [[ -f "$src" ]] || { echo "collective: file not found: $src" >&2; exit 1; }
      dav_put "$(page_md_path "$created")" "$src"
      echo "wrote content to page $(jq -r '.id' <<<"$created")"
    fi
    ;;
  move|copy)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); load_page "$c" "$3"; dst=$(pid_of_page)
    payload=$(jq -n --argjson p "$dst" --arg mode "$cmd" \
      '{parentId: $p} + (if $mode == "copy" then {copy: true} else {} end)')
    api PUT "collectives/$c/pages/$id" "$payload" | env | jq -c '.page | {id, title, parentId}'
    ;;
  rename)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    api PUT "collectives/$c/pages/$id" "$(jq -n --arg t "$3" '{title: $t}')" \
      | env | jq -c '.page | {id, title}'
    ;;
  touch)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    api GET "collectives/$c/pages/$id/touch" | env | jq -c '.page | {id, title, timestamp}'
    ;;
  trash-page)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    api DELETE "collectives/$c/pages/$id" | env >/dev/null
    echo "page $id moved to trash of collective $c (recoverable via 'restore')"
    ;;
  trash)
    c=$(resolve_collective "$1")
    api GET "collectives/$c/pages/trash" | env \
      | jq -r '.pages[]? | "\(.id)\t\(.title)\t[\(.filePath // "")]"'
    ;;
  restore)
    c=$(resolve_collective "$1"); id="$2"
    api PATCH "collectives/$c/pages/trash/$id" | env
    ;;

  search)
    c=$(resolve_collective "$1"); q="$2"
    "${CURL[@]}" -G --data-urlencode "searchString=$q" "$OCS/collectives/$c/search" \
      | env | jq -r '.pages[]? | "\(.id)\t\(.title)\t[\(.filePath // "")]"'
    ;;
  recent)
    limit="${1:-20}"
    api GET "collectives/search/recent?limit=$limit" | env \
      | jq -r '.pages[]? | "\(.id)\t\(.title // .fileName // "?")\t\(.lastUse // .timestamp // "-")"'
    ;;

  tags)
    c=$(resolve_collective "$1")
    api GET "collectives/$c/tags" | env | jq -r '.tags[]? | "\(.id)\t\(.name)\t\(.color)"'
    ;;
  create-tag)
    c=$(resolve_collective "$1")
    api POST "collectives/$c/tags" \
      "$(jq -n --arg n "$2" --arg c "$3" '{name: $n, color: $c}')" | env | jq -c '.tag // .'
    ;;
  update-tag)
    c=$(resolve_collective "$1"); t=$(resolve_tag "$c" "$2")
    n="${3:-}"; color="${4:-}"
    cur=$(api GET "collectives/$c/tags" | env | jq --argjson i "$t" '.tags[] | select(.id == $i)')
    payload=$(jq -n --argjson cur "$cur" --arg n "$n" --arg c "$color" '{
      name: (if $n == "" or $n == "-" then $cur.name else $n end),
      color: (if $c == "" or $c == "-" then $cur.color else $c end)}')
    api PUT "collectives/$c/tags/$t" "$payload" | env | jq -c '.tag // .'
    ;;
  tag|untag)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); t=$(resolve_tag "$c" "$3")
    if [[ "$cmd" == "tag" ]]; then
      api PUT "collectives/$c/pages/$id/tags/$t" >/dev/null
      echo "tagged page $id with tag $t"
    else
      api DELETE "collectives/$c/pages/$id/tags/$t" >/dev/null
      echo "untagged page $id from tag $t"
    fi
    ;;

  emoji)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    api PUT "collectives/$c/pages/$id/emoji" "$(jq -n --arg e "$3" '{emoji: $e}')" \
      | env | jq -c '.page | {id, title, emoji}'
    ;;
  fullwidth)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    b=false; [[ "$3" == "1" || "$3" == "true" ]] && b=true
    api PUT "collectives/$c/pages/$id/fullWidth" "$(jq -n --argjson b "$b" '{fullWidth: $b}')" \
      | env >/dev/null
    echo "page $id fullWidth=$b"
    ;;
  subpage-order)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    if [[ "$3" == "default" ]]; then
      payload='{"subpageOrder": "[]"}'
    else
      payload=$(jq -n --arg s "$3" '{subpageOrder: $s}')
    fi
    api PUT "collectives/$c/pages/$id/subpageOrder" "$payload" | env >/dev/null
    echo "page $id subpageOrder set"
    ;;

  templates)
    c=$(resolve_collective "$1")
    api GET "collectives/$c/pages/templates" | env \
      | jq -r '.templates[]? | "\(.id)\t\(.title)\t[\(.filePath // "")]"'
    ;;
  use-template)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; tpl=$(pid_of_page)
    load_page "$c" "$3"; pid=$(pid_of_page); t="$4"
    api POST "collectives/$c/pages/templates/$tpl" \
      "$(jq -n --arg t "$t" --argjson p "$pid" '{title: $t, parentId: $p}')" \
      | env | jq -c '.page | {id, title, parentId}'
    ;;

  attachments)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page)
    api GET "collectives/$c/pages/$id/attachments" | env \
      | jq -r '.attachments[]? | "\(.id)\t\(.type)\t\(.name)\t\(.filesize // "?")"'
    ;;
  attach)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); f="$3"
    [[ -f "$f" ]] || { echo "collective: file not found: $f" >&2; exit 1; }
    "${AUTH[@]}" -X POST -F "file=@${f}" \
      "$OCS/collectives/$c/pages/$id/attachments" | env \
      | jq -c '(.attachment // .) | {id, name, filesize, type}'
    ;;
  download-attach)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); a="$3"; out="${4:-}"
    apath=$(api GET "collectives/$c/pages/$id/attachments" | env \
           | jq -r --argjson i "$a" '.attachments[]? | select(.id == $i) | .path // empty')
    [[ -n "$apath" ]] || { echo "collective: no attachment $a on page $id" >&2; exit 1; }
    if [[ -n "$out" ]]; then
      "${DAVC[@]}" -o "$out" "$DAV/$(enc "$apath")"; echo "saved attachment $a -> $out"
    else
      dav_get "$apath"
    fi
    ;;
  rename-attach)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); a="$3"
    api PUT "collectives/$c/pages/$id/attachments/$a" \
      "$(jq -n --arg n "$4" '{name: $n}')" | env >/dev/null
    echo "attachment $a renamed to $4"
    ;;

  shares)
    c=$(resolve_collective "$1")
    api GET "collectives/$c/shares" | env
    ;;
  share-collective)
    c=$(resolve_collective "$1"); pw="${2:-}"
    payload=$(jq -n --arg p "$pw" 'if $p == "" or $p == "-" then {} else {password: $p} end')
    tok=$(api POST "collectives/$c/shares" "$payload" | env \
          | jq -r '(.share // .) | if type == "object" then .token // .shareToken // "" else . end')
    [[ -n "$tok" && "$tok" != "null" ]] || { echo "collective: share create returned no token" >&2; exit 1; }
    echo "share token: $tok"
    echo "url: ${COLLECTIVE_URL%/}/apps/collectives/p/$tok"
    ;;
  share-page)
    c=$(resolve_collective "$1"); load_page "$c" "$2"; id=$(pid_of_page); pw="${3:-}"
    payload=$(jq -n --arg p "$pw" 'if $p == "" or $p == "-" then {} else {password: $p} end')
    tok=$(api POST "collectives/$c/pages/$id/shares" "$payload" | env \
          | jq -r '(.share // .) | if type == "object" then .token // .shareToken // "" else . end')
    [[ -n "$tok" && "$tok" != "null" ]] || { echo "collective: share create returned no token" >&2; exit 1; }
    echo "share token: $tok"
    echo "url: ${COLLECTIVE_URL%/}/apps/collectives/p/$tok"
    ;;

  get-setting)
    api GET "settings/user/$1" | env
    ;;
  set-setting)
    api POST settings/user "$(jq -n --arg k "$1" --arg v "$2" '{key: $k, value: $v}')" | env
    ;;

  *)
    cat >&2 <<'EOF'
usage: collective.sh <command> [args...]   (see script header for the full annotated list)
  sites | collectives | collective <c> | create-collective <name> [emoji] | collective-emoji <c> <e>
  edit-level <c> <l> | share-level <c> <l> | page-mode <c> <m>
  pages <c> | page <c> <p> | content <c> <p> | write <c> <p> <file|-> | append <c> <p> <text>
  create-page <c> <parent> <title> [content] | move <c> <p> <t> | copy <c> <p> <t> | rename <c> <p> <t>
  touch <c> <p> | trash-page <c> <p> | trash <c> | restore <c> <id>
  search <c> <text> | recent [limit]
  tags <c> | create-tag <c> <name> <color> | update-tag <c> <t> [name] [color] | tag <c> <p> <t> | untag <c> <p> <t>
  emoji <c> <p> <e> | fullwidth <c> <p> <0|1> | subpage-order <c> <p> <json|default>
  templates <c> | use-template <c> <tpl> <parent> <title>
  attachments <c> <p> | attach <c> <p> <file> | download-attach <c> <p> <a> [out] | rename-attach <c> <p> <a> <name>
  shares <c> | share-collective <c> [password] | share-page <c> <p> [password]
  get-setting <key> | set-setting <key> <value>
EOF
    exit 2
    ;;
esac
