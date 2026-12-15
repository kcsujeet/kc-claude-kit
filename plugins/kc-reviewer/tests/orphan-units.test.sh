#!/usr/bin/env bash
# Tests scripts/orphan-units.sh (kc-reviewer:skeptic, L11): a module whose last import the diff removes is listed as an
# orphan; a module another caller still imports, a module only a test imports, an entry point a framework loads
# by path, and a module the diff never took an import from are not. Real repos in a temp folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
orphan_units="$(dirname "$tests_dir")/scripts/orphan-units.sh"

repo=$work_dir/shop
mkdir -p "$repo/src/pages" "$repo/src/lib" "$repo/lib"
git init -q -b main "$repo"
write() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

write "$repo/src/lib/cornerRadius.ts" <<'EOF'
export const cornerRadius = 4
EOF
write "$repo/src/lib/cornerRadius.test.ts" <<'EOF'
import { cornerRadius } from './cornerRadius'
test('radius', () => expect(cornerRadius).toBe(4))
EOF
write "$repo/src/lib/shared.ts" <<'EOF'
export const shared = 1
EOF
write "$repo/src/lib/gap.ts" <<'EOF'
export const gap = 8
EOF
write "$repo/src/pages/Gallery.tsx" <<'EOF'
import { cornerRadius } from '../lib/cornerRadius'
import { shared } from '../lib/shared'
import { gap } from '../lib/gap'
export const Gallery = () => cornerRadius + shared + gap
EOF
write "$repo/src/pages/Other.tsx" <<'EOF'
import { shared } from '../lib/shared'
import { gap } from '../lib/gap'
import { Gallery } from './Gallery'
export const Other = () => shared + gap + Gallery()
EOF
write "$repo/src/pages/Landing.tsx" <<'EOF'
export const Landing = () => 1
EOF
write "$repo/src/lib/helpers.ts" <<'EOF'
import { Landing } from '../pages/Landing'
export const helpers = Landing
EOF
write "$repo/lib/pricing.rb" <<'EOF'
require_relative 'rounding'
class Pricing; end
EOF
write "$repo/lib/rounding.rb" <<'EOF'
module Rounding; end
EOF
write "$repo/lib/legacy.py" <<'EOF'
from shopcore.units import cents
EOF
write "$repo/shopcore/units.py" <<'EOF'
cents = 1
EOF
git -C "$repo" add -A
run_git_in "$repo" commit -q -m base
write "$repo/src/pages/Gallery.tsx" <<'EOF'
import { shared } from '../lib/shared'
export const Gallery = () => 4 + shared
EOF
write "$repo/src/lib/helpers.ts" <<'EOF'
export const helpers = 1
EOF
write "$repo/lib/pricing.rb" <<'EOF'
class Pricing; end
EOF
write "$repo/lib/legacy.py" <<'EOF'
EOF
git -C "$repo" add -A
run_git_in "$repo" commit -q -m change
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/change.diff"

out=$(cd "$repo" && bash "$orphan_units" "$work_dir/change.diff" .)
expect_contains "§SK8 the last import removed (only its test still imports it) lists the module" "orphan src/lib/cornerRadius.ts" "$out"
expect_contains "a Ruby require_relative removed lists the module" "orphan lib/rounding.rb" "$out"
expect_contains "a Python from-import removed lists the module" "orphan shopcore/units.py" "$out"
expect_eq "an import another caller keeps (and one a page still has) is not listed" "" "$(printf '%s\n' "$out" | grep -E 'shared|gap' || true)"
expect_eq "a page file that lost its importer is exempt" "" "$(printf '%s\n' "$out" | grep -F 'Landing' || true)"
expect_eq "three orphans, nothing else" 3 "$(printf '%s\n' "$out" | grep -c .)"
expect_eq "the diff on stdin lists the same" "$out" "$(cd "$repo" && bash "$orphan_units" - . < "$work_dir/change.diff")"

# A diff that removes no import lists nothing.
write "$repo/src/lib/gap.ts" <<'EOF'
export const gap = 9
EOF
git -C "$repo" add -A
run_git_in "$repo" commit -q -m tweak
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/tweak.diff"
expect_eq "no removed import: nothing listed" "" "$(cd "$repo" && bash "$orphan_units" "$work_dir/tweak.diff" .)"

# A removed line that starts "-- " (a SQL or Lua comment) shows in the diff as "--- ...": it is a line, not a file header.
write "$repo/src/pages/Report.ts" <<'EOF'
-- legacy note
import { helpers } from '../lib/helpers'
export const report = 2
EOF
git -C "$repo" add -A
run_git_in "$repo" commit -q -m report
write "$repo/src/pages/Report.ts" <<'EOF'
export const report = 2
EOF
git -C "$repo" add -A
run_git_in "$repo" commit -q -m drop
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/comment.diff"
expect_contains "a removed '-- ' line does not hide the importer of the import after it" "orphan src/lib/helpers.ts" "$(cd "$repo" && bash "$orphan_units" "$work_dir/comment.diff" .)"

set +e
bash "$orphan_units" > /dev/null 2>&1; no_args=$?
set -e
expect_eq "no arguments: exit 2" 2 "$no_args"
finish
