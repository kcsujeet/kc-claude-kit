#!/usr/bin/env bash
# Checks that skills compose the way roles do in real life, with references pointing one way only.
#   - Plugins link one way: process -> roles (engineer, reviewer, qa) -> handbook. A plugin's skills
#     and agents name another plugin's skills and agents (written <plugin>:<name>) only when that
#     plugin is in a lower layer: kc-handbook 0, kc-engineer, kc-reviewer and kc-qa 1, kc-process 2.
#     So a role never names another role, and the handbook names nothing above it. A plugin outside
#     the layers (kc-autopilot, kc-instructions) may name any layer but no layered plugin names it.
#   - No cycle: when skill A names skill B, B never names A, directly or through others. A step
#     skill does not name the workflow that runs it, and siblings do not name each other: their
#     shared parent says which one runs when.
#
# Usage: check-skill-composition.sh [<repo root>]
#   Skills are the plugins/*/skills/<name> folders. Skill A names skill B when a Markdown file in
#   A's folder holds B written as <plugin>:<skill>. Prints one line per problem (a link against the
#   layers, or a cycle with the file and line of each link) and exits 1 when there is any, 0 when
#   none, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
[ -d "$repo_root/plugins" ] || { echo "$script_name: $repo_root has no plugins folder" >&2; exit 2; }

problems=0

# The layers, lowest first. A plugin's Markdown in skills/ and agents/ may name only plugins below it.
layers="kc-handbook=0 kc-engineer=1 kc-reviewer=1 kc-qa=1 kc-process=2"
direction=$(
  find "$repo_root"/plugins -type f -name '*.md' \( -path '*/skills/*' -o -path '*/agents/*' \) | sort | while IFS= read -r markdown_file; do
    from_plugin=${markdown_file#"$repo_root"/plugins/}
    from_plugin=${from_plugin%%/*}
    grep -noE '(^|[^a-z0-9:-])[a-z0-9-]+:[a-z0-9-]+' "$markdown_file" 2>/dev/null | sed -E 's/^([0-9]+):[^a-z0-9-]*/\1 /' | awk -v from="$from_plugin" -v file="${markdown_file#"$repo_root"/}" -v plugins_dir="$repo_root/plugins" -v layers="$layers" '
      BEGIN {
        count = split(layers, entries, " ")
        for (i = 1; i <= count; i++) { split(entries[i], pair, "="); layer[pair[1]] = pair[2] + 0 }
      }
      {
        token = $2; colon = index(token, ":"); target = substr(token, 1, colon - 1)
        if (target == from || !(from in layer)) next
        if (system("test -d \"" plugins_dir "/" target "\"") != 0) next
        target_layer = (target in layer) ? layer[target] : 99
        if (target_layer >= layer[from]) printf "%s:%s: %s names %s; links point one way: process -> roles -> handbook\n", file, $1, from, token
      }'
  done
)
if [ -n "$direction" ]; then
  printf '%s\n' "$direction"
  problems=$((problems + 1))
fi

# Every link "<from> <to> <file>:<line>" between two skill folders, one per pair (its first place).
names_file=$(mktemp)
trap 'rm -f "$names_file"' EXIT
# "<plugin>/<skill>" per skill: two plugins may hold a skill of the same name.
find "$repo_root"/plugins/*/skills -mindepth 2 -maxdepth 2 -name SKILL.md 2>/dev/null | awk -F/ '{ print $(NF - 3) "/" $(NF - 1) }' | sort -u > "$names_file"
links=$(
  for skill_dir in "$repo_root"/plugins/*/skills/*/; do
    [ -f "$skill_dir/SKILL.md" ] || continue
    from_plugin=$(basename "$(dirname "$(dirname "$skill_dir")")")
    from="$from_plugin/$(basename "$skill_dir")"
    grep -rnoE '(^|[^a-z0-9:-])[a-z0-9-]+:[a-z0-9-]+' --include='*.md' "$skill_dir" 2>/dev/null \
      | sed -E 's/^([^:]+):([0-9]+):[^a-z0-9-]*([a-z0-9-]+:[a-z0-9-]+)$/\1:\2 \3/' \
      | awk -v from="$from" -v from_plugin="$from_plugin" -v root="$repo_root/" -v names_file="$names_file" '
          BEGIN {
            while ((getline name < names_file) > 0) {
              is_skill[name] = 1; split(name, parts, "/")
              if (!(parts[2] in first_plugin)) first_plugin[parts[2]] = parts[1]
            }
          }
          {
            target = $2; plugin = ""; colon = index(target, ":")
            if (colon) { plugin = substr(target, 1, colon - 1); target = substr(target, colon + 1) }
            if (plugin == "") plugin = ((from_plugin "/" target) in is_skill) ? from_plugin : first_plugin[target]
            node = plugin "/" target
          }
          (node in is_skill) && node != from && !seen[node]++ { place = $1; sub("^" root, "", place); print from, node, place }'
  done
)
cycles=$(printf '%s\n' "$links" | awk '
  NF == 3 { targets[$1] = targets[$1] " " $2; place[$1 SUBSEP $2] = $3; nodes[$1] = 1; nodes[$2] = 1 }
  function walk_from(node,    count, list, i, next_node, j, path) {
    state[node] = 1; depth++; stack[depth] = node
    count = split(targets[node], list, " ")
    for (i = 1; i <= count; i++) {
      next_node = list[i]
      if (state[next_node] == 1) {
        path = next_node
        for (j = depth; j >= 1 && stack[j] != next_node; j--) path = stack[j] " -> " path
        path = next_node " -> " path
        print path
        for (j = depth; j >= 1 && stack[j] != next_node; j--) print "  " stack[j - 1] " names " stack[j] " at " place[stack[j - 1] SUBSEP stack[j]]
        print "  " node " names " next_node " at " place[node SUBSEP next_node]
      } else if (state[next_node] == 0) walk_from(next_node)
    }
    depth--; state[node] = 2
  }
  END { for (node in nodes) if (state[node] == 0) walk_from(node) }')
if [ -n "$cycles" ]; then
  echo "skills name each other in a cycle; references point one way: the workflow names its steps, a role names its topics, and a step or sibling never names back:"
  printf '%s\n' "$cycles"
  problems=$((problems + 1))
fi

# A skill is found by its folder and called by its front matter's name, so the two must agree: a moved
# folder that keeps its old name leaves every link here pointing at a skill nothing can load.
misnamed=$(
  for skill_file in "$repo_root"/plugins/*/skills/*/SKILL.md; do
    [ -f "$skill_file" ] || continue
    folder=$(basename "$(dirname "$skill_file")")
    awk -v folder="$folder" -v file="${skill_file#"$repo_root"/}" '
      NR == 1 && $0 != "---" { exit }
      NR > 1 && $0 == "---" { exit }
      /^name:/ { name = $2; if (name != folder) printf "%s:%d: the skill is named %s but sits in folder %s; make them match\n", file, NR, name, folder; exit }' "$skill_file"
  done
)
if [ -n "$misnamed" ]; then
  printf '%s\n' "$misnamed"
  problems=$((problems + 1))
fi
[ "$problems" -eq 0 ]
