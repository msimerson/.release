#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
  tmpdir=$(mktemp -d)
  mkdir -p "$tmpdir/p/a" "$tmpdir/p/b"
  echo '{"name":"root","version":"2.0.0-1","private":true,"workspaces":["p/*"]}' > "$tmpdir/package.json"
  echo '{"name":"a","version":"2.0.0-0"}' > "$tmpdir/p/a/package.json"
  echo '{"name":"@s/b","version":"2.0.0-0","dependencies":{"a":"2.0.0-0","x":"1.0.0"},"devDependencies":{"a":"*"}}' > "$tmpdir/p/b/package.json"
}

teardown() {
  rm -rf "$tmpdir"
}

@test "workspaces-version sets every workspace to the root's version" {
  run bash -c "cd '$tmpdir' && node '$BATS_TEST_DIRNAME/../js/workspaces-version.mjs'"
  [ "$status" -eq 0 ]
  assert_output "p/a/package.json
p/b/package.json"
  run jq -r .version "$tmpdir/p/a/package.json" "$tmpdir/p/b/package.json"
  assert_output "2.0.0-1
2.0.0-1"
}

@test "workspaces-version moves exact pins on a workspace, and leaves ranges and other packages" {
  run bash -c "cd '$tmpdir' && node '$BATS_TEST_DIRNAME/../js/workspaces-version.mjs'"
  run jq -c '[.dependencies, .devDependencies]' "$tmpdir/p/b/package.json"
  assert_output '[{"a":"2.0.0-1","x":"1.0.0"},{"a":"*"}]'
}

@test "workspaces-version --git-add stages each file, spaces and all" {
  mkdir -p "$tmpdir/p/c d"
  echo '{"name":"c","version":"2.0.0-0"}' > "$tmpdir/p/c d/package.json"
  run bash -c "cd '$tmpdir' && git init -q && node '$BATS_TEST_DIRNAME/../js/workspaces-version.mjs' --git-add >/dev/null && git diff --cached --name-only"
  [ "$status" -eq 0 ]
  assert_output "p/a/package.json
p/b/package.json
p/c d/package.json"
}
