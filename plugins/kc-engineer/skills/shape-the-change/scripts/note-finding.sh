#!/usr/bin/env bash
# Records a review finding for the shape file of the current branch: note-finding.sh "<unit>" "<reason>".
# Appends "unit<TAB>reason" to $(git rev-parse --git-path kc-shape)/<branch>.findings, which hooks/guard-shape.sh
# hands to check-shape.sh --findings: a unit with two findings needs a reopened line in the shape file.
# Run it from the checkout the work happens in. Exits 2 on a missing argument or a detached head.
set -euo pipefail

if [ "$#" -ne 2 ] || [ -z "${1// }" ] || [ -z "${2// }" ]; then
  echo 'usage: note-finding.sh "<unit>" "<reason>"' >&2
  exit 2
fi
branch=$(git symbolic-ref --quiet --short HEAD) || { echo "note-finding.sh: a detached head has no shape file" >&2; exit 2; }
findings_file=$(git rev-parse --path-format=absolute --git-path "kc-shape/$branch.findings")
mkdir -p "$(dirname "$findings_file")"
unit=${1//$'\t'/ }
reason=${2//$'\t'/ }
printf '%s\t%s\n' "$unit" "$reason" >> "$findings_file"
echo "noted for $branch: $unit"
