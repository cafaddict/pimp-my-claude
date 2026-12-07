#!/bin/bash
# Antigravity (Gemini) CLI 환경 부트스트랩. Claude·Codex 설정은 건드리지 않는다.
# 사용법: ./setup-gemini.sh [--with-vault] [--with-mcp] [--with-hooks] [--all]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
GEMINI_CONFIG_DIR="${GEMINI_CONFIG_HOME:-$HOME/.gemini/config}"
SKILLS_DIR="$GEMINI_CONFIG_DIR/skills"
INSTALL_DIR="$GEMINI_CONFIG_DIR/pimp-my-gemini"
VAULT_DIR="${PIMP_MY_VAULT_DIR:-${CLAUDE_VAULT_DIR:-$HOME/Documents/vault}}"
# Personal global guidance kept in the vault. When present, ~/.gemini/config/GEMINI.md links to it.
USER_GEMINI_MD="$VAULT_DIR/config/gemini-global.md"
INSTALL_VAULT=false
INSTALL_MCP=false
INSTALL_HOOKS=false
FORCE_GEMINI=false
UPGRADE_HOOKS=false
DRY_RUN=false
GEMINI_HOOKS=(plain-words-remind block-dangerous notify-done)
HOOK_GROUP_NAME="pimp-my-gemini"

usage() {
  cat <<'EOF'
Usage: ./setup-gemini.sh [options]

Options:
  --with-vault       Create or update the shared knowledge vault
  --with-mcp         Install and register the local vault semantic-search MCP server in mcp_config.json
  --with-hooks       Install optional writing, safety, and completion hooks into hooks.json
  --all              Enable vault, MCP, and hooks
  --force-gemini     Replace ~/.gemini/config/GEMINI.md after a backup: with a link to the vault's
                     config/gemini-global.md when it exists, otherwise with the template
  --upgrade-hooks    Only update installed hook definitions and scripts to this version:
                     prints a diff, backs up, then applies. Edited ones are kept and reported.
  --dry-run          With --upgrade-hooks: show the changes, write nothing
  -h, --help         Show this help

Environment:
  PIMP_MY_VAULT_DIR  Vault path (default: ~/Documents/vault)
  GEMINI_CONFIG_HOME Antigravity config path (default: ~/.gemini/config)
EOF
}

for arg in "$@"; do
  case "$arg" in
    --with-vault) INSTALL_VAULT=true ;;
    --with-mcp) INSTALL_MCP=true ;;
    --with-hooks) INSTALL_HOOKS=true ;;
    --all) INSTALL_VAULT=true; INSTALL_MCP=true; INSTALL_HOOKS=true ;;
    --force-gemini) FORCE_GEMINI=true ;;
    --upgrade-hooks) UPGRADE_HOOKS=true ;;
    --dry-run) DRY_RUN=true ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

if [ "$DRY_RUN" = true ] && [ "$UPGRADE_HOOKS" = false ]; then
  echo "--dry-run only works with --upgrade-hooks" >&2
  exit 2
fi

# shellcheck source=lib/install-lib.sh
source "$SCRIPT_DIR/lib/install-lib.sh"
INSTALL_DIR_REPL="$(pimp_sed_repl "$INSTALL_DIR")"
GEMINI_CONFIG_DIR_REPL="$(pimp_sed_repl "$GEMINI_CONFIG_DIR")"
SKILLS_DIR_REPL="$(pimp_sed_repl "$SKILLS_DIR")"

# Checked before anything is written; any failure leaves every file as it was.
for path in "$INSTALL_DIR" "$SKILLS_DIR"; do
  [ "$UPGRADE_HOOKS" = true ] && [ "$path" = "$SKILLS_DIR" ] && continue
  if ! pimp_shell_safe_path "$path"; then
    echo "✗ Path contains spaces or shell metacharacters: $path" >&2
    echo "  Rendered hook and skill commands use it unquoted, so nothing was installed." >&2
    echo "  Set GEMINI_CONFIG_HOME to a path without them and re-run." >&2
    exit 2
  fi
done

if [ "$INSTALL_HOOKS" = true ] || [ "$UPGRADE_HOOKS" = true ]; then
  if [ -L "$GEMINI_CONFIG_DIR/hooks.json" ]; then
    echo "✗ $GEMINI_CONFIG_DIR/hooks.json is a symlink ($(readlink "$GEMINI_CONFIG_DIR/hooks.json")); nothing was changed." >&2
    echo "  Edit the link target yourself (template: $SCRIPT_DIR/gemini/hooks.json)." >&2
    exit 1
  fi
  if [ -s "$GEMINI_CONFIG_DIR/hooks.json" ] && command -v jq >/dev/null; then
    if ! jq -e 'type == "object"' "$GEMINI_CONFIG_DIR/hooks.json" >/dev/null 2>&1; then
      echo "✗ $GEMINI_CONFIG_DIR/hooks.json is not a valid JSON object; nothing was changed." >&2
      exit 1
    fi
  fi
fi

if [ "$INSTALL_MCP" = true ]; then
  if [ -L "$GEMINI_CONFIG_DIR/mcp_config.json" ]; then
    echo "✗ $GEMINI_CONFIG_DIR/mcp_config.json is a symlink ($(readlink "$GEMINI_CONFIG_DIR/mcp_config.json")); nothing was changed." >&2
    exit 1
  fi
  if [ -s "$GEMINI_CONFIG_DIR/mcp_config.json" ] && command -v jq >/dev/null; then
    if ! jq -e 'type == "object"' "$GEMINI_CONFIG_DIR/mcp_config.json" >/dev/null 2>&1; then
      echo "✗ $GEMINI_CONFIG_DIR/mcp_config.json is not a valid JSON object; nothing was changed." >&2
      exit 1
    fi
  fi
fi

render_gemini_hooks_json() { sed "s|{{GEMINI_INSTALL_DIR}}|$INSTALL_DIR_REPL|g"; }

known_gemini_group_versions() {
  local commit
  {
    if git -C "$SCRIPT_DIR" rev-parse --git-dir >/dev/null 2>&1; then
      git -C "$SCRIPT_DIR" log --all --format=%H -- gemini/hooks.json 2>/dev/null | while IFS= read -r commit; do
        git -C "$SCRIPT_DIR" show "$commit:gemini/hooks.json" 2>/dev/null | render_gemini_hooks_json
      done
    fi
    render_gemini_hooks_json < "$SCRIPT_DIR/gemini/hooks.json"
  } | jq -s --arg g "$HOOK_GROUP_NAME" '[ .[] | objects | .[$g] | select(. != null) ] | unique'
}

install_hooks() {
  local mode=merge work hook dest changed=false hooks_file="$GEMINI_CONFIG_DIR/hooks.json"
  local install=() replace=() pending=() held=()
  local group_state=missing
  [ "$UPGRADE_HOOKS" = true ] && mode=upgrade

  if ! command -v jq >/dev/null; then
    echo "⚠ jq is required to merge hooks; install it and re-run --with-hooks" >&2
    [ "$mode" = upgrade ] && exit 1
    return 0
  fi
  if [ -s "$hooks_file" ] && ! jq -e 'type == "object"' "$hooks_file" >/dev/null 2>&1; then
    echo "✗ $hooks_file is not a valid JSON object; nothing was changed." >&2
    exit 1
  fi

  work="$(mktemp -d "${TMPDIR:-/tmp}/pimp-gemini-hooks.XXXXXX")"
  # shellcheck disable=SC2064
  trap "rm -rf '$work'" EXIT

  for hook in "${GEMINI_HOOKS[@]}"; do
    cp "$SCRIPT_DIR/gemini/hooks/$hook.sh" "$work/$hook.sh"
    dest="$INSTALL_DIR/hooks/$hook.sh"
    case "$(pimp_classify "$work/$hook.sh" "$dest" "gemini/hooks/$hook.sh" cat)" in
      missing) install+=("$hook") ;;
      shipped) if [ "$mode" = upgrade ]; then replace+=("$hook"); else pending+=("$hook"); fi ;;
      modified) held+=("$hook") ;;
    esac
  done

  render_gemini_hooks_json < "$SCRIPT_DIR/gemini/hooks.json" > "$work/template.json"
  if [ -s "$hooks_file" ]; then
    local has_group
    has_group="$(jq -r --arg g "$HOOK_GROUP_NAME" 'has($g)' "$hooks_file")"
    if [ "$has_group" = "false" ]; then
      group_state=missing
      jq -s '.[0] * .[1]' "$hooks_file" "$work/template.json" > "$work/hooks.json"
      changed=true
    else
      local cur_norm tpl_norm
      cur_norm="$(jq -S --arg g "$HOOK_GROUP_NAME" '.[$g]' "$hooks_file")"
      tpl_norm="$(jq -S --arg g "$HOOK_GROUP_NAME" '.[$g]' "$work/template.json")"
      if [ "$cur_norm" = "$tpl_norm" ]; then
        group_state=current
        cp "$hooks_file" "$work/hooks.json"
      else
        local known_groups is_shipped
        known_groups="$(known_gemini_group_versions)"
        is_shipped="$(jq -n --argjson cur "$cur_norm" --argjson known "$known_groups" 'any($known[]; . == $cur)')"
        if [ "$is_shipped" = "true" ]; then
          group_state=shipped
          if [ "$mode" = upgrade ]; then
            jq -s '.[0] * .[1]' "$hooks_file" "$work/template.json" > "$work/hooks.json"
            changed=true
          else
            cp "$hooks_file" "$work/hooks.json"
            echo "⚠ Installed $HOOK_GROUP_NAME hook definition has a newer version — review: ./setup-gemini.sh --upgrade-hooks --dry-run"
          fi
        else
          group_state=modified
          cp "$hooks_file" "$work/hooks.json"
          echo "⚠ Kept edited $HOOK_GROUP_NAME entry in $hooks_file (compare with $SCRIPT_DIR/gemini/hooks.json)"
        fi
      fi
    fi
    if [ "$changed" = true ] && [ "$mode" = upgrade ]; then
      diff -u "$hooks_file" "$work/hooks.json" || true
    fi
  else
    cp "$work/template.json" "$work/hooks.json"
    changed=true
  fi

  for hook in ${replace[@]+"${replace[@]}"}; do
    echo "hook script update: $INSTALL_DIR/hooks/$hook.sh"
    diff -u "$INSTALL_DIR/hooks/$hook.sh" "$work/$hook.sh" || true
  done
  for hook in ${held[@]+"${held[@]}"}; do
    echo "⚠ Kept edited hook script: $INSTALL_DIR/hooks/$hook.sh (compare with the repository version before replacing it)"
  done
  if [ "${#pending[@]}" -gt 0 ]; then
    echo "⚠ ${#pending[@]} installed hook script(s) have a newer version — review: ./setup-gemini.sh --upgrade-hooks --dry-run"
  fi

  if [ "$changed" = false ] && [ "${#install[@]}" -eq 0 ] && [ "${#replace[@]}" -eq 0 ]; then
    echo "✓ Hooks unchanged"
    return 0
  fi
  if [ "$DRY_RUN" = true ]; then
    echo "(--dry-run) Nothing was changed."
    return 0
  fi

  local backup="" restore=""
  if [ "${#replace[@]}" -gt 0 ] || { [ "$changed" = true ] && [ -s "$hooks_file" ]; }; then
    backup="$(pimp_new_backup_dir "$INSTALL_DIR/backups")"
    restore="$backup/restore-commands.txt"
    echo "# pimp-my-gemini hook backup. Run these commands to undo this run." > "$restore"
    if [ "$changed" = true ] && [ -s "$hooks_file" ]; then
      cp -p "$hooks_file" "$backup/hooks.json"
      printf 'cp -p %q %q\n' "$backup/hooks.json" "$hooks_file" >> "$restore"
    fi
    for hook in ${replace[@]+"${replace[@]}"}; do
      mkdir -p "$backup/hooks"
      cp -p "$INSTALL_DIR/hooks/$hook.sh" "$backup/hooks/$hook.sh"
      printf 'cp -p %q %q\n' "$backup/hooks/$hook.sh" "$INSTALL_DIR/hooks/$hook.sh" >> "$restore"
    done
  fi

  mkdir -p "$GEMINI_CONFIG_DIR" "$INSTALL_DIR/hooks"
  for hook in ${install[@]+"${install[@]}"} ${replace[@]+"${replace[@]}"}; do
    pimp_install_file "$work/$hook.sh" "$INSTALL_DIR/hooks/$hook.sh" 755
  done
  if [ "$changed" = true ]; then
    pimp_install_file "$work/hooks.json" "$hooks_file" 644
  fi
  echo "✓ Optional hooks merged into $hooks_file (existing hook groups preserved)"
  if [ -n "$backup" ]; then
    echo "  Backup: $backup — undo with the commands in $restore"
  fi
  echo "  Installed hook script files are never deleted."
}

if [ "$UPGRADE_HOOKS" = true ]; then
  echo "=== Gemini (Antigravity) hooks upgrade ==="
  install_hooks
  exit 0
fi

echo "=== Gemini (Antigravity) setup ==="
mkdir -p "$GEMINI_CONFIG_DIR" "$SKILLS_DIR" "$INSTALL_DIR/bin"

case "$(pimp_classify "$SCRIPT_DIR/bin/vault-sync.sh" "$INSTALL_DIR/bin/vault-sync.sh" bin/vault-sync.sh)" in
  current) ;;
  modified) echo "⚠ Kept edited $INSTALL_DIR/bin/vault-sync.sh (not overwritten)" ;;
  *) pimp_install_file "$SCRIPT_DIR/bin/vault-sync.sh" "$INSTALL_DIR/bin/vault-sync.sh" 755 ;;
esac

# Shared workflows are rendered from skills/; Antigravity-specific workflows have
# native sources in gemini/skills/. Keep the complete, reviewed set explicit.
GEMINI_SKILLS=(
  debugit review perf prompt plain-words herdr-spawn
  vault-note vault-save vault-recall vault-search vault-daily vault-distill
  config-review debug-team feature-team guide harness research-team review-team
  sdd taskloop tdd vault-add-project vault-promote
)

render_gemini_skill() {
  awk '
    NR == 1 && $0 == "---" { frontmatter = 1 }
    frontmatter && /^(allowed-tools|argument-hint|effort|disable-model-invocation):/ { next }
    { print }
    frontmatter && NR > 1 && $0 == "---" { frontmatter = 0 }
  ' \
    | sed \
      -e 's|{{REPO_DIR}}/skills/plain-words|__PIMP_SKILLS_DIR__/plain-words|g' \
      -e 's|{{REPO_DIR}}|__PIMP_INSTALL_DIR__|g' \
      -e "s/\\\$ARGUMENTS/the user's supplied arguments/g" \
      -e 's/CLAUDE_VAULT_DIR/PIMP_MY_VAULT_DIR/g' \
      -e 's#- 변경사항: !`.*#- 변경사항: PR 번호가 있으면 `gh pr diff <번호>`로, 없으면 `git diff`로 확인한다.#' \
      -e 's#- PR 설명: !`.*#- PR 번호가 있으면 `gh pr view <번호>`로 의도와 설명을 확인한다.#' \
    | sed -E 's#(^|[[:space:]`(])/(vault-[a-z-]+|plain-words|review)#\1\2#g' \
    | sed \
      -e "s|__PIMP_SKILLS_DIR__|$SKILLS_DIR_REPL|g" \
      -e "s|__PIMP_INSTALL_DIR__|$INSTALL_DIR_REPL|g"
}

render_gemini_native() {
  sed \
    -e "s|{{GEMINI_CONFIG_DIR}}|$GEMINI_CONFIG_DIR_REPL|g" \
    -e "s|{{SKILLS_DIR}}|$SKILLS_DIR_REPL|g" \
    -e "s|{{INSTALL_DIR}}|$INSTALL_DIR_REPL|g" \
    -e "s|{{SOURCE_DIR}}|$(pimp_sed_repl "$SCRIPT_DIR")|g"
}

SKILL_WORK="$(mktemp -d "${TMPDIR:-/tmp}/pimp-gemini-skills.XXXXXX")"
# shellcheck disable=SC2064
trap "rm -rf '$SKILL_WORK'" EXIT
SKILL_HELD=()
SKILL_WRITTEN=0

install_skill_file() {
  local new="$1" dest="$2" path="$3" mode="$4" renderer="$5" state
  state="$(pimp_classify "$new" "$dest" "$path" "$renderer")"
  case "$state" in
    missing|shipped)
      mkdir -p "$(dirname "$dest")"
      pimp_install_file "$new" "$dest" "$mode"
      SKILL_WRITTEN=$((SKILL_WRITTEN + 1))
      ;;
    modified) SKILL_HELD+=("$dest") ;;
  esac
}

for skill in "${GEMINI_SKILLS[@]}"; do
  skill_path="skills/$skill"
  renderer=render_gemini_skill
  if [ -f "$SCRIPT_DIR/gemini/skills/$skill/SKILL.md" ]; then
    skill_path="gemini/skills/$skill"
    renderer=render_gemini_native
  fi
  src="$SCRIPT_DIR/$skill_path"
  "$renderer" < "$src/SKILL.md" > "$SKILL_WORK/$skill.md"
  install_skill_file "$SKILL_WORK/$skill.md" "$SKILLS_DIR/$skill/SKILL.md" "$skill_path/SKILL.md" 644 "$renderer"
  for resource_dir in scripts references assets examples resources; do
    [ -d "$src/$resource_dir" ] || continue
    while IFS= read -r rel; do
      mode=644
      [ -x "$src/$resource_dir/$rel" ] && mode=755
      install_skill_file "$src/$resource_dir/$rel" "$SKILLS_DIR/$skill/$resource_dir/$rel" \
        "$skill_path/$resource_dir/$rel" "$mode" cat
    done < <(cd "$src/$resource_dir" && find . -type f | sed 's|^\./||' | sort)
  done
done

for template in "$SCRIPT_DIR/rules-templates/"*.md; do
  install_skill_file "$template" "$INSTALL_DIR/rules-templates/$(basename "$template")" \
    "rules-templates/$(basename "$template")" 644 cat
done
rm -rf "$SKILL_WORK"

echo "✓ Gemini skills (${#GEMINI_SKILLS[@]}) → $SKILLS_DIR: $SKILL_WRITTEN file(s) installed or updated"
if [ "${#SKILL_HELD[@]}" -gt 0 ]; then
  echo "⚠ Kept ${#SKILL_HELD[@]} skill file(s) or support file(s) that match no version this repository installed"
  for f in "${SKILL_HELD[@]}"; do echo "    $f"; done
fi

GEMINI_MD_DEST="$GEMINI_CONFIG_DIR/GEMINI.md"
case "$(pimp_user_config_state "$USER_GEMINI_MD" "$GEMINI_MD_DEST")" in
  absent)
    if [ -f "$GEMINI_MD_DEST" ] && [ "$FORCE_GEMINI" = false ]; then
      echo "⚠ Existing GEMINI.md preserved — template: $SCRIPT_DIR/gemini/GEMINI.md"
    elif [ -f "$GEMINI_MD_DEST" ]; then
      cp "$GEMINI_MD_DEST" "$GEMINI_MD_DEST.bak"
      cp "$SCRIPT_DIR/gemini/GEMINI.md" "$GEMINI_MD_DEST"
      echo "✓ GEMINI.md replaced (backup: $GEMINI_MD_DEST.bak)"
    else
      cp "$SCRIPT_DIR/gemini/GEMINI.md" "$GEMINI_MD_DEST"
      echo "✓ Global Gemini guidance installed: $GEMINI_MD_DEST"
    fi
    ;;
  linked)
    echo "✓ GEMINI.md → $USER_GEMINI_MD (linked to the vault copy)"
    ;;
  missing|same)
    pimp_install_symlink "$USER_GEMINI_MD" "$GEMINI_MD_DEST"
    echo "✓ GEMINI.md → $USER_GEMINI_MD linked"
    ;;
  other-link|differs)
    if [ "$FORCE_GEMINI" = true ]; then
      link_backup="$(pimp_new_backup_dir "$INSTALL_DIR/backups")"
      if [ -L "$GEMINI_MD_DEST" ]; then
        printf 'ln -sfn %q %q\n' "$(readlink "$GEMINI_MD_DEST")" "$GEMINI_MD_DEST" > "$link_backup/restore-commands.txt"
      else
        cp -p "$GEMINI_MD_DEST" "$link_backup/GEMINI.md"
        printf 'rm -f %q && cp -p %q %q\n' "$GEMINI_MD_DEST" "$link_backup/GEMINI.md" "$GEMINI_MD_DEST" > "$link_backup/restore-commands.txt"
      fi
      pimp_install_symlink "$USER_GEMINI_MD" "$GEMINI_MD_DEST"
      echo "✓ GEMINI.md → $USER_GEMINI_MD linked (backup: $link_backup)"
    elif [ -L "$GEMINI_MD_DEST" ]; then
      echo "⚠ GEMINI.md is a symlink to something else (→ $(readlink "$GEMINI_MD_DEST")) — left as is."
      echo "  To link it to the vault copy ($USER_GEMINI_MD): ./setup-gemini.sh --force-gemini"
    else
      echo "⚠ GEMINI.md differs from the vault copy — left as is. Compare: diff -u $GEMINI_MD_DEST $USER_GEMINI_MD"
      echo "  To link it to the vault copy (the current file is backed up): ./setup-gemini.sh --force-gemini"
    fi
    ;;
esac

if [ "$INSTALL_VAULT" = true ]; then
  if [ -d "$VAULT_DIR" ] && [ "$(ls -A "$VAULT_DIR" 2>/dev/null)" ]; then
    mkdir -p "$VAULT_DIR/templates"
    cp "$SCRIPT_DIR/vault-template/templates/"*.md "$VAULT_DIR/templates/"
    echo "✓ Existing vault templates updated: $VAULT_DIR"
  else
    mkdir -p "$VAULT_DIR"
    cp -R "$SCRIPT_DIR/vault-template/." "$VAULT_DIR/"
    git -C "$VAULT_DIR" init --quiet
    git -C "$VAULT_DIR" add -A
    if ! git -C "$VAULT_DIR" commit -m "Initial vault structure" --quiet; then
      echo "✗ Initial vault commit failed — configure git user.name/user.email, then run setup again." >&2
      exit 1
    fi
    echo "✓ Vault created and initial commit recorded: $VAULT_DIR"
  fi
fi

if [ "$INSTALL_MCP" = true ]; then
  if ! command -v python3 >/dev/null; then
    echo "✗ python3 is required for the vault MCP server" >&2
  elif ! command -v jq >/dev/null; then
    echo "✗ jq is required to update $GEMINI_CONFIG_DIR/mcp_config.json" >&2
  else
    MCP_DIR="$INSTALL_DIR/mcp"
    mkdir -p "$MCP_DIR"
    cp "$SCRIPT_DIR/mcp/requirements.txt" "$SCRIPT_DIR/mcp/server.py" \
      "$SCRIPT_DIR/mcp/db.py" "$SCRIPT_DIR/mcp/indexer.py" "$SCRIPT_DIR/mcp/searcher.py" "$MCP_DIR/"
    VENV_DIR="$MCP_DIR/.venv"
    [ -d "$VENV_DIR" ] || python3 -m venv "$VENV_DIR"
    "$VENV_DIR/bin/pip" install -q -r "$MCP_DIR/requirements.txt"
    echo "Downloading the embedding model and indexing the vault (1-2 min)..."
    if PREPARE_OUT=$(PIMP_MY_VAULT_DIR="$VAULT_DIR" "$VENV_DIR/bin/python" "$MCP_DIR/server.py" --prepare 2>/dev/null); then
      echo "✓ $PREPARE_OUT"
    else
      echo "⚠ Model/index preparation failed; the first search will retry."
    fi
    MCP_CFG="$GEMINI_CONFIG_DIR/mcp_config.json"
    MCP_WORK="$(mktemp "${TMPDIR:-/tmp}/pimp-gemini-mcp.XXXXXX")"
    if [ -s "$MCP_CFG" ]; then
      BASE_MCP="$MCP_CFG"
    else
      printf '{}\n' > "$MCP_WORK.base"
      BASE_MCP="$MCP_WORK.base"
    fi
    jq --arg py "$VENV_DIR/bin/python" --arg srv "$MCP_DIR/server.py" --arg vdir "$VAULT_DIR" \
      '.mcpServers = ((.mcpServers // {}) + {vault: {command: $py, args: [$srv], env: {PIMP_MY_VAULT_DIR: $vdir}}})' \
      "$BASE_MCP" > "$MCP_WORK"
    pimp_install_file "$MCP_WORK" "$MCP_CFG" 644
    rm -f "$MCP_WORK" "$MCP_WORK.base"
    echo "✓ Vault MCP registered in $MCP_CFG"
  fi
fi

if [ "$INSTALL_HOOKS" = true ]; then
  install_hooks
fi

echo
echo "=== Gemini (Antigravity) setup complete ==="
echo "Start a new agy session to load skills, GEMINI.md, hooks, and MCP servers from $GEMINI_CONFIG_DIR."
echo "For a shared vault outside the default path, export PIMP_MY_VAULT_DIR before starting agy."
