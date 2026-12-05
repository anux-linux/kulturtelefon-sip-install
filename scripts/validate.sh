#!/usr/bin/env bash
# Sanity-check the harness: valid JSON, executable hooks, frontmatter present.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
err() { echo "FAIL: $*" >&2; fail=1; }

jq empty .claude/settings.json || err ".claude/settings.json is not valid JSON"

# bashOutputMaxChars is clamped by Claude Code to 4000..128000; reject values outside it.
cap=$(jq -r '.bashOutputMaxChars // empty' .claude/settings.json)
if [ -n "$cap" ]; then
  [[ "$cap" =~ ^[0-9]+$ ]] && [ "$cap" -ge 4000 ] && [ "$cap" -le 128000 ] \
    || err "bashOutputMaxChars must be an integer from 4000 to 128000 (got '$cap')"
fi

for h in .claude/hooks/*.sh; do
  [ -x "$h" ] || err "$h is not executable"
  bash -n "$h" || err "$h has syntax errors"
done

for f in .claude/agents/*.md .claude/commands/*.md .claude/skills/*/SKILL.md; do
  [ "$(head -n1 "$f")" = "---" ] || err "$f is missing YAML frontmatter"
  grep -q '^description:' "$f" || err "$f is missing a description"
done

for f in .claude/agents/*.md; do
  grep -q '^name:' "$f" || err "$f is missing a name"
done

# Agents that pin a model must use a known alias or a claude-* id.
for f in .claude/agents/*.md; do
  m=$(sed -n '2,/^---$/{s/^model:[[:space:]]*//p}' "$f")
  [ -z "$m" ] || [[ "$m" =~ ^(haiku|sonnet|opus|inherit|claude-[a-z0-9-]+)$ ]] || err "$f has unknown model '$m'"
done

# Risk tiers: the map is well-formed and CODEOWNERS covers every high-risk path.
while read -r t p; do
  case "$t" in ''|'#'*) continue ;; esac
  case "$t" in low|medium|high) ;; *) err ".github/risk-tiers.conf: unknown tier '$t'"; continue ;; esac
  [ -n "$p" ] || { err ".github/risk-tiers.conf: tier '$t' has no pattern"; continue; }
  [ "$t" = high ] || continue
  q=${p%\*}
  grep -q "^/${q} " .github/CODEOWNERS || err ".github/CODEOWNERS does not cover high-risk path '$p'"
done < .github/risk-tiers.conf

# Plans: one document per plan in docs/plans/plans/, listed in exactly one status index
# that matches its "State:" line, and every index row links a plan that exists.
states="research backlog implementing done"
for s in $states; do
  [ -f "docs/plans/$s.md" ] || err "docs/plans/$s.md is missing"
done
for p in docs/plans/plans/*.md; do
  [ -e "$p" ] || break
  name=${p##*/}
  n=0
  listed=""
  for s in $states; do
    if grep -qF "(plans/$name)" "docs/plans/$s.md" 2>/dev/null; then
      n=$((n + 1)); listed=$s
    fi
  done
  [ "$n" -eq 1 ] || { err "$p must be listed in exactly one of docs/plans/{research,backlog,implementing,done}.md (found $n)"; continue; }
  state=$(sed -n 's/^\*\*State:\*\* *\([a-z]*\).*/\1/p' "$p" | head -n1)
  [ "$state" = "$listed" ] || err "$p has State '$state' but is listed in docs/plans/$listed.md"
done
for s in $states; do
  [ -f "docs/plans/$s.md" ] || continue
  while read -r link; do
    [ -e "docs/plans/$link" ] || err "docs/plans/$s.md links missing plan docs/plans/$link"
  done < <(grep -oE '\(plans/[^)]+\.md\)' "docs/plans/$s.md" | tr -d '()' || true)
done

[ "$fail" -eq 0 ] && echo "OK: harness is valid"
exit "$fail"
