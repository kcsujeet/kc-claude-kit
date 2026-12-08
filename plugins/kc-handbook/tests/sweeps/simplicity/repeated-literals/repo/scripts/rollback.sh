#!/usr/bin/env bash
build_dir=dist
[ "$#" -ge 1 ] || print_failure "usage: rollback <environment>"
cp "$build_dir/release/manifest.json" .
# "a comment quoting a long phrase twice over"
