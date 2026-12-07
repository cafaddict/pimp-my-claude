#!/bin/bash
# Gemini (Antigravity) payload & hook contracts; temporary HOME only, no real config or network.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PORT_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pimp-gemini-port.XXXXXX")"
trap 'rm -rf "$PORT_TMP"' EXIT
export HOME="$PORT_TMP/home"
export GEMINI_CONFIG_HOME="$PORT_TMP/gemini-config"
export PIMP_MY_VAULT_DIR="$PORT_TMP/vault"
mkdir -p "$HOME/.claude" "$HOME/.codex" "$GEMINI_CONFIG_HOME"
printf '%s\n' 'claude sentinel' > "$HOME/.claude/settings.json"
printf '%s\n' 'codex sentinel' > "$HOME/.codex/config.toml"
printf '%s\n' '# Existing GEMINI guidance' > "$GEMINI_CONFIG_HOME/GEMINI.md"
cat <<'EOF' > "$GEMINI_CONFIG_HOME/hooks.json"
{
  "user-custom-hook": {
    "Stop": [
      {
        "type": "command",
        "command": "echo custom"
      }
    ]
  }
}
EOF
cp "$GEMINI_CONFIG_HOME/GEMINI.md" "$PORT_TMP/gemini.before"

bash "$REPO_DIR/setup-gemini.sh" > "$PORT_TMP/install.out"
cmp "$GEMINI_CONFIG_HOME/GEMINI.md" "$PORT_TMP/gemini.before"
test "$(cat "$HOME/.claude/settings.json")" = 'claude sentinel'
test "$(cat "$HOME/.codex/config.toml")" = 'codex sentinel'
test ! -e "$PIMP_MY_VAULT_DIR"
# Without --with-hooks, hooks.json must remain untouched.
jq -e 'has("user-custom-hook") and (has("pimp-my-gemini") | not)' "$GEMINI_CONFIG_HOME/hooks.json" >/dev/null

python3 - "$REPO_DIR" <<'PY'
import os
from pathlib import Path
import re
import sys

repo = Path(sys.argv[1])
gcfg = Path(os.environ['GEMINI_CONFIG_HOME'])
skills = gcfg / 'skills'
expected = {p.parent.name for p in (repo / 'skills').glob('*/SKILL.md')}
actual = {p.parent.name for p in skills.glob('*/SKILL.md')}
assert expected == actual, (expected - actual, actual - expected)
assert len(actual) == 24

for skill in actual:
    content = (skills / skill / 'SKILL.md').read_text()
    header = content.split('---', 2)[1]
    assert re.search(rf'^name: {re.escape(skill)}$', header, re.M), skill
    assert re.search(r'^description:', header, re.M), skill
    assert not re.search(r'^(allowed-tools|argument-hint|effort|disable-model-invocation):', header, re.M), skill
    assert not re.search(r'\{\{(GEMINI_CONFIG_DIR|SKILLS_DIR|INSTALL_DIR|SOURCE_DIR|REPO_DIR)\}\}|\$ARGUMENTS|subagent_type:|isolation: worktree', content), skill
    if (repo / 'gemini' / 'skills' / skill / 'SKILL.md').is_file():
        assert '.claude' not in content and 'CLAUDE_' not in content and '.codex' not in content, skill

templates = gcfg / 'pimp-my-gemini' / 'rules-templates'
for source in (repo / 'rules-templates').glob('*.md'):
    assert (templates / source.name).read_bytes() == source.read_bytes()
checker = skills / 'plain-words' / 'scripts' / 'check.py'
assert checker.is_file() and os.access(checker, os.X_OK)
print(f'{len(actual)} Gemini skills, templates, and resource paths verified')
PY

# Install hooks and verify non-destructive merge + hook contracts.
bash "$REPO_DIR/setup-gemini.sh" --with-hooks > "$PORT_TMP/hooks.out"
jq -e 'has("user-custom-hook") and has("pimp-my-gemini")' "$GEMINI_CONFIG_HOME/hooks.json" >/dev/null
jq -e '.["pimp-my-gemini"].PreInvocation | length == 1' "$GEMINI_CONFIG_HOME/hooks.json" >/dev/null
jq -e '.["pimp-my-gemini"].PreToolUse[0].matcher == "run_command"' "$GEMINI_CONFIG_HOME/hooks.json" >/dev/null
jq -e '.["pimp-my-gemini"].Stop | length == 1' "$GEMINI_CONFIG_HOME/hooks.json" >/dev/null

HOOK_DIR="$GEMINI_CONFIG_HOME/pimp-my-gemini/hooks"

# 1. plain-words-remind (PreInvocation)
out="$(printf '{"invocationNum":1,"hookEventName":"PreInvocation"}' | GEMINI_CONFIG_DIR="$GEMINI_CONFIG_HOME" bash "$HOOK_DIR/plain-words-remind.sh")"
printf '%s' "$out" | jq -e '.injectSteps[0].systemMessage.systemMessage | contains("plain-words:")' >/dev/null
out2="$(printf '{"invocationNum":2,"hookEventName":"PreInvocation"}' | GEMINI_CONFIG_DIR="$GEMINI_CONFIG_HOME" bash "$HOOK_DIR/plain-words-remind.sh")"
printf '%s' "$out2" | jq -e '. == {}' >/dev/null
touch "$GEMINI_CONFIG_HOME/.plain-words-off"
out_off="$(printf '{"invocationNum":1,"hookEventName":"PreInvocation"}' | GEMINI_CONFIG_DIR="$GEMINI_CONFIG_HOME" bash "$HOOK_DIR/plain-words-remind.sh")"
printf '%s' "$out_off" | jq -e '. == {}' >/dev/null
rm -f "$GEMINI_CONFIG_HOME/.plain-words-off"

# 2. block-dangerous (PreToolUse, camelCase Antigravity contract)
for safe_cmd in 'ls -la' 'rm -rf ./build' 'git push origin main' 'echo "rm -rf /"'; do
  out="$(jq -nc --arg c "$safe_cmd" '{"toolCall":{"name":"run_command","args":{"CommandLine":$c}}}' | bash "$HOOK_DIR/block-dangerous.sh")"
  printf '%s' "$out" | jq -e '.decision == "allow"' >/dev/null || { echo "Unexpected block for: $safe_cmd -> $out" >&2; exit 1; }
done
for bad_cmd in 'rm -rf /' 'sudo rm -rf ~' 'git push --force origin main' 'git reset --hard HEAD~1' 'git clean -fd' 'psql -c "DROP TABLE users;"'; do
  out="$(jq -nc --arg c "$bad_cmd" '{"toolCall":{"name":"run_command","args":{"CommandLine":$c}}}' | bash "$HOOK_DIR/block-dangerous.sh")"
  printf '%s' "$out" | jq -e '.decision == "deny" and (.reason | length > 0)' >/dev/null || { echo "Expected deny for: $bad_cmd -> $out" >&2; exit 1; }
done

# 3. notify-done (Stop)
out_stop="$(printf '{"terminationReason":"USER_CANCELED","continuationActive":false}' | bash "$HOOK_DIR/notify-done.sh")"
printf '%s' "$out_stop" | jq -e '. == {}' >/dev/null

# Re-running preserves user edits and symlinks.
printf '\nMy custom task rule\n' >> "$GEMINI_CONFIG_HOME/skills/taskloop/SKILL.md"
printf '\n# custom comment\n' >> "$HOOK_DIR/block-dangerous.sh"
snapshot() { find "$GEMINI_CONFIG_HOME" -type f -exec cksum {} + | sort; }
snapshot > "$PORT_TMP/before.sum"
bash "$REPO_DIR/setup-gemini.sh" --with-hooks > "$PORT_TMP/rerun.out"
snapshot > "$PORT_TMP/after.sum"
cmp "$PORT_TMP/before.sum" "$PORT_TMP/after.sum"
bash "$REPO_DIR/setup-gemini.sh" --upgrade-hooks --dry-run > "$PORT_TMP/dry.out"
cmp "$PORT_TMP/before.sum" "$PORT_TMP/after.sum"

echo 'Gemini (Antigravity) port contracts passed'
