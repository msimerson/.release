#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

# Tests run in a throwaway repo, so they never move branches, stash work,
# or rewrite files in the checkout being tested.
setup() {
  export BASE_SH="$BATS_TEST_DIRNAME/../base.sh"
  cd "$BATS_TEST_TMPDIR" || return 1
  git init -q -b main repo
  cd repo || return 1
  git config user.email "test@test.com"
  git config user.name "Test"
  echo "# test" > README.md
  echo "# ChangeLog" > CHANGELOG.md
  git add README.md CHANGELOG.md
  git commit -q -m "initial commit"
}

@test "get_yes_or_no returns 0 for y" {
  run bash -c '. "$BASE_SH"; echo y | get_yes_or_no "Continue"'
  [ "$status" -eq 0 ]
}

@test "get_yes_or_no returns 1 for n" {
  run bash -c '. "$BASE_SH"; echo n | get_yes_or_no "Continue"'
  [ "$status" -eq 1 ]
}

@test "get_yes_or_no returns 0 for Y (uppercase)" {
  run bash -c '. "$BASE_SH"; echo Y | get_yes_or_no "Continue"'
  [ "$status" -eq 0 ]
}

@test "release_get_choice returns valid option" {
  run bash -c '. "$BASE_SH"; echo foo | release_get_choice foo bar'
  assert_output --partial 'foo'
}

@test "release_get_choice rejects invalid then accepts valid" {
  run bash -c '. "$BASE_SH"; printf "bad\nfoo\n" | release_get_choice foo bar'
  assert_output --partial 'foo'
  [ "$status" -eq 0 ]
}

@test "get_main_branch finds main" {
  run bash -c '. "$BASE_SH"; get_main_branch; echo $MAIN_BRANCH'
  assert_output 'main'
}

@test "get_main_branch finds master" {
  git branch -q -m master
  run bash -c '. "$BASE_SH"; get_main_branch; echo $MAIN_BRANCH'
  assert_output 'master'
}

@test "branch_is_main returns 0 on main branch" {
  run bash -c '. "$BASE_SH"; branch_is_main'
  [ "$status" -eq 0 ]
}

@test "branch_is_main returns 1 on another branch" {
  git switch -q -c feature
  run bash -c '. "$BASE_SH"; branch_is_main'
  [ "$status" -eq 1 ]
}

@test "find_changelog finds CHANGELOG.md" {
  run bash -c '. "$BASE_SH"; find_changelog; echo $CHANGELOG'
  assert_output 'CHANGELOG.md'
}

@test "repo_is_clean returns 0 on clean repo" {
  run bash -c '. "$BASE_SH"; repo_is_clean'
  [ "$status" -eq 0 ]
}

@test "repo_is_clean returns 1 on dirty repo" {
  echo foo > temp.txt
  run bash -c '. "$BASE_SH"; repo_is_clean'
  [ "$status" -eq 1 ]
}

@test "assure_repo_is_clean returns 0 on clean repo" {
  run bash -c '. "$BASE_SH"; assure_repo_is_clean'
  [ "$status" -eq 0 ]
}

@test "assure_repo_is_clean returns 1 on dirty repo" {
  echo foo > temp.txt
  run bash -c '. "$BASE_SH"; assure_repo_is_clean'
  [ "$status" -eq 1 ]
}

@test "file_has_changes returns 1 for unchanged file" {
  run bash -c '. "$BASE_SH"; file_has_changes README.md'
  [ "$status" -eq 1 ]
}

@test "file_has_changes returns 0 for modified file" {
  echo "more" >> README.md
  run bash -c '. "$BASE_SH"; file_has_changes README.md'
  [ "$status" -eq 0 ]
}

@test "add_commit_messages categorizes conventional commits" {
  git commit -q --allow-empty -m "feat: add something"
  git commit -q --allow-empty -m "fix: fix a bug"
  git commit -q --allow-empty -m "chore: tidy up"
  mkdir .release
  : > .release/new.txt
  run bash -c '
    . "$BASE_SH"
    NEW_VERSION=9.9.9 YMD=2026-01-01
    add_commit_messages
    cat .release/new.txt
  '
  assert_output --partial 'Added'
  assert_output --partial 'Fixed'
  assert_output --partial 'Changed'
}

@test "add_commit_messages falls back to flat list for non-conventional commits" {
  git commit -q --allow-empty -m "some random commit message"
  mkdir .release
  : > .release/new.txt
  run bash -c '
    . "$BASE_SH"
    NEW_VERSION=9.9.9 YMD=2026-01-01
    add_commit_messages
    cat .release/new.txt
  '
  assert_output --partial 'some random commit message'
}

changelog_with() {
  printf '# Changelog\n\n### Unreleased\n\n%b### [1.0.0] - 2026-01-01\n\n- old entry\n\n[1.0.0]: https://example.com\n' "$1" > CHANGELOG.md
}

@test "changelog_has_unreleased returns 0 when Unreleased has entries" {
  changelog_with '#### Fixed\n\n- fix: a bug\n\n'
  run bash -c '. "$BASE_SH"; CHANGELOG=CHANGELOG.md changelog_has_unreleased'
  [ "$status" -eq 0 ]
}

@test "changelog_has_unreleased returns 1 when Unreleased is empty" {
  changelog_with ''
  run bash -c '. "$BASE_SH"; CHANGELOG=CHANGELOG.md changelog_has_unreleased'
  [ "$status" -eq 1 ]
}

@test "changelog_has_unreleased returns 1 when Unreleased has only headings" {
  changelog_with '#### Added\n\n#### Fixed\n\n'
  run bash -c '. "$BASE_SH"; CHANGELOG=CHANGELOG.md changelog_has_unreleased'
  [ "$status" -eq 1 ]
}

@test "changelog_has_unreleased returns 1 when no release follows" {
  printf '# Changelog\n\n### Unreleased\n\n[1.0.0]: https://example.com\n' > CHANGELOG.md
  run bash -c '. "$BASE_SH"; CHANGELOG=CHANGELOG.md changelog_has_unreleased'
  [ "$status" -eq 1 ]
}

@test "tag_is_prerelease matches alpha, beta and rc tags" {
  for tag in v4.0.0-alpha.0 v1.0.0-beta v4.0.0-rc.1 haraka@4.0.0-alpha.10; do
    run bash -c '. "$BASE_SH"; tag_is_prerelease "$1"' _ "$tag"
    [ "$status" -eq 0 ]
  done
  for tag in v3.5.6 dev-2.6.2-4 v4; do
    run bash -c '. "$BASE_SH"; tag_is_prerelease "$1"' _ "$tag"
    [ "$status" -eq 1 ]
  done
}
