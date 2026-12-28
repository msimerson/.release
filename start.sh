#!/bin/sh

set -eu

# Absolute path captured before any cd so self_update can exec the new copy.
SELF_PATH="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

usage() {
    echo "start.sh { major | minor | patch | prerelease }"
    exit
}

# shellcheck source=./base.sh
. .release/base.sh

find_new_version() {
    local _semver="${1:-""}"

    if [ -f package.json ]; then
        local _current_version
        _current_version=$(node -e 'console.log(require("./package.json").version)')
    fi

    if git branch --show-current | grep -q ^release;
    then
        NEW_VERSION="$_current_version"
    else
        if [ -z "$_semver" ]; then
            if printf '%s' "$_current_version" | grep -q -- '-'; then
                _semver="prerelease"
            fi
        fi

        if [ -z "$_semver" ]; then
            set -- major minor patch prerelease
            printf 'Choose a semver release type: (https://semver.org)\n\n'
            printf '\t%s\n' "$@"; echo
            _semver=$(release_get_choice "$@")
        fi

        case "$_semver" in
            "major" ) ;;
            "minor" ) ;;
            "patch" ) ;;
            "prerelease" ) ;;
            *) usage ;;
        esac

        npm --no-git-tag-version version "$_semver" > /dev/null
        git add package.json
        if [ "$(node -e 'console.log(!!require("./package.json").workspaces)')" = "true" ]; then
            node .release/js/workspaces-version.mjs --git-add > /dev/null
            npm install --package-lock-only --no-audit --no-fund
            git add package-lock.json
        fi
        NEW_VERSION=$(node -e 'console.log(require("./package.json").version)')
    fi

    if [ -z "$NEW_VERSION" ]; then
        echo "Unable to determine version, cowardly bailing out!"
        exit
    fi
}

write_template() {
    cat > .release/new.txt <<EO_CHANGE

### [$NEW_VERSION] - $YMD
EO_CHANGE
}

changelog_append_release_link() {

    if grep -q "^\[$NEW_VERSION\]:" "$CHANGELOG"; then
        echo "CHANGELOG URL for $NEW_VERSION exists"
    else
        # the VERSION (added above) is a markdown [URL]. Add the
        # release URL to the bottom of the file.
        REPO_URL=$(gh repo view --json url -q ".url")
        echo "[$NEW_VERSION]: $REPO_URL/releases/tag/v$NEW_VERSION" >> "$CHANGELOG"
        npx prettier "$CHANGELOG" --write
        git add "$CHANGELOG"
        git commit -m "doc(CHANGELOG): add commit messages for $NEW_VERSION"
    fi
}

changelog_add_header() {

    if ! grep -qi '# Changelog' "$CHANGELOG"; then
        echo "inserting: # Changelog"
        sed -i '' \
            -e '1s|^|# Changelog\n\nThe format is based on [Keep a Changelog](https://keepachangelog.com/).\n\n|' \
            "$CHANGELOG"
    fi

    if ! grep -q '# Unreleased' "$CHANGELOG"; then
        echo "inserting: ### Unreleased"
        sed -i '' \
            -e '1,/##/ s/##/### Unreleased\n\n##/' \
            "$CHANGELOG"
    fi
}

changelog_add_release_template() {

    if grep -qE "^#* $NEW_VERSION|^#* \[$NEW_VERSION\]" "$CHANGELOG"; then
        echo "CHANGELOG entry for $NEW_VERSION exists"
    else
        write_template
        # hand-written entries already describe these commits
        if ! changelog_has_unreleased; then
            add_commit_messages
            echo "" >> .release/new.txt
        fi

        # insert contents of new.txt into CHANGELOG.md after marker
        sed -i '' -e "/## Unreleased$/r .release/new.txt" "$CHANGELOG"
        rm .release/new.txt
    fi

    changelog_append_release_link
    if   command -v open > /dev/null 2>&1; then open "$CHANGELOG";
    elif command -v xdg-open > /dev/null 2>&1; then xdg-open "$CHANGELOG";
    fi

    echo
    echo "AFTER editing $CHANGELOG, run: sh .release/submit.sh"
}

changelog_check_tag_urls() {
    echo "checking tag URLs..."
    git fetch --tags
    local REPO_URL; REPO_URL="$(gh repo view --json url -q '.url')"

    for _tag in $(git tag); do
        local _ver="${_tag#v}"
        local _ver_uri="[$_ver]: $REPO_URL/releases/tag/$_tag"

        if ! grep -Fq "$_ver_uri" "$CHANGELOG"; then
            if ! grep -Fq "[$_ver]:" "$CHANGELOG"; then
                if ! tag_is_prerelease "$_tag"; then
                    echo "$_ver_uri" >> "$CHANGELOG"
                fi
            else
                echo "INVALID URI in CHANGELOG"
                grep -F "[$_ver]:" "$CHANGELOG"
                echo "      ----- should be ------"
                echo "$_ver_uri"
                echo
            fi
        fi
    done
    echo
}

constrain_publish() {
    local _files; _files=$(node -e 'console.log(require("./package.json").files)')
    if [ "$_files" = "undefined" ]; then
        echo "CONSIDER: package.json has no [files] section. You can likely reduce"
        echo "          the published package size by populating it."
        echo
        echo "   https://docs.npmjs.com/cli/v10/configuring-npm/package-json#files"
        echo
        echo 'HINT: "files": [ "CHANGELOG.md", "config" ],'

        local _main; _main=$(node -e 'console.log(require("./package.json").main)')
        if [ "$_main" = "undefined" ]; then
            echo "WARNING: package.json property 'main' is undefined. The default"
            echo "         index.js is NOT automatically included in [files]."
        fi
    fi

    # many modules have a .npmignore (one more file) to reduce/limit what
    # gets published.
    if [ -f .npmignore ]; then
        echo "CONSIDER: instead of maintaining .npmignore, add the much shorter list of"
        echo "          files that should be published to [files] in package.json. -^"
        echo
    fi
}

contributors_update() {
    # reminder: NPM site doesn't render it as markdown

    if [ ! -f CONTRIBUTORS.md ]; then
        node .release/js/contributors.cjs
        npx prettier CONTRIBUTORS.md --write
        git add CONTRIBUTORS.md
        git commit -m 'doc(CONTRIBUTORS): added'
        return
    fi

    node .release/js/contributors.cjs

    if file_has_changes CONTRIBUTORS.md; then
        npx prettier CONTRIBUTORS.md --write
        git add CONTRIBUTORS.md
        git commit -m 'doc(CONTRIBUTORS): updated'
    fi
}

upgrade_eslint9() {

    _eslint8=".eslintrc.yaml"
    if [ ! -f "$_eslint8" ]; then
        _eslint8=".eslintrc.json"
    fi

    if [ -f "$_eslint8" ]; then
        npx @eslint/migrate-config "$_eslint8"
        git rm "$_eslint8"
        git add eslint.config.mjs
        git commit -m 'dep(eslint): upgrade to v9'
    fi

    if grep -qs eslint-8 .codeclimate.yml; then
        sed -i '' \
            -e 's/eslint-8/eslint-9/' \
            -e 's/\.eslintrc.yaml/eslint.config.mjs/' \
            -e 's/\.eslintrc.json/eslint.config.mjs/' \
            .codeclimate.yml
    fi

    # eslint 9 deprecated code formatting features, prettier is the
    # de facto tool now, and we store the config in package.json
    if [ -f .prettierrc ];     then git rm .prettierrc; fi
    if [ -f .prettierrc.yml ]; then git rm .prettierrc.yml; fi

    node .release/js/standards.cjs
}

upgrade_eslint10() {
    if ! git remote -v | grep -q 'github.com[:/]haraka'; then
        echo "skipping eslint v10 upgrade, not on haraka repo"
        return
    fi

    local _major
    _major=$(jq -r '.devDependencies["@haraka/eslint-config"] // "" | sub("^[~^]"; "") | split(".")[0]' package.json)
    if [ "$_major" != "2" ]; then return; fi

    npm install --save-dev @haraka/eslint-config@^3
    printf "import haraka from '@haraka/eslint-config'\nexport default [...haraka]\n" > eslint.config.mjs
    git add eslint.config.mjs package.json
    git commit -m 'dep(eslint): upgrade to v10'
}

update_gh_workflows() {
    _installed=".github/workflows/$1.yml"
    _template="../.github/workflow-templates/$1.yml"
    if [ ! -f "$_template" ] && [ -f "../../.github/workflow-templates/$1.yml" ]; then
        _template="../../.github/workflow-templates/$1.yml"
    fi

    if [ ! -f "$_installed" ] && [ -f "$_template" ] && [ "$1" != "codeql" ]; then
        cp "$_template" "$_installed"
        return
    fi

    if [ -f "$_installed" ] && [ -f "$_template" ]; then
        if ! diff -u "$_installed" "$_template"; then
            printf "\n\nNOTICE: %s is not in sync with %s\n" "$_installed" "$_template"
            printf "suggestion:\tcp %s %s\n" "$_template" "$_installed"
            echo
        fi
    fi
}

check_dep_versions() {
    if grep -qs npm-dep-mgr package.json; then
        npm run versions
    fi
}

self_update() {
    # Guard: if we already re-exec'd this invocation, just re-source base.sh.
    if [ "${SELF_UPDATED:-}" = "1" ]; then
        # shellcheck source=./base.sh
        . .release/base.sh
        return
    fi

    local _old_head _new_head
    _old_head=$(git -C .release rev-parse HEAD 2>/dev/null || true)

    (
        cd .release

        if [ "$(git branch --show-current)" != "main" ]; then
            git checkout main
        fi

        git pull origin main -q
    )

    _new_head=$(git -C .release rev-parse HEAD 2>/dev/null || true)
    git add .release

    # If .release advanced, re-exec the (now-updated) script.
    if [ -n "$_new_head" ] && [ "$_old_head" != "$_new_head" ]; then
        export SELF_UPDATED=1
        exec "$SELF_PATH" "$@"
    fi

    # shellcheck source=./base.sh
    . .release/base.sh
}

self_update "$@"

find_new_version "$@"

YMD=$(date "+%Y-%m-%d")
# echo "Preparing $NEW_VERSION - $YMD"

if branch_is_main; then
    if repo_is_clean; then
        git pull
    fi
    git checkout -b "release-${NEW_VERSION}"
fi

find_changelog
changelog_add_header
changelog_add_release_template
changelog_check_tag_urls
constrain_publish
contributors_update
upgrade_eslint9
upgrade_eslint10
check_dep_versions
for _f in ci release publish; do
    update_gh_workflows "$_f"
done
