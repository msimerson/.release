#!/bin/sh

set -eu

# shellcheck source=./base.sh
. .release/base.sh

CURRENT_BRANCH=$(git branch --show-current)
PKG_VERSION=$(node -e 'console.log(require("./package.json").version)')

get_main_branch

delete_remote_branch()
{
    echo "deleting the remote branch"
    git push origin ":$CURRENT_BRANCH" || echo "Delete failed, already deleted?"
    BRANCH_DEL="-D"
}

edit_release_body()
{
    PR_BODY="$(gh pr view --json body --jq .body)"
    if [ -n "$PR_BODY" ]; then
        echo "Setting release body to the PR body contents"
        gh release edit "v$PKG_VERSION" --notes "$PR_BODY"
    fi
}

update_major_version_tag()
{
    if [ -z "$PKG_VERSION" ]; then return; fi

    MAJOR=${PKG_VERSION%%.*}
    if ! git tag -l | grep -q "^v${MAJOR}$"; then return; fi

    git fetch origin "$MAIN_BRANCH"
    git tag -d "v$MAJOR"
    git tag "v$MAJOR" "origin/$MAIN_BRANCH"
    git push --force origin "v$MAJOR"
}

if command -v gh; then
    PR_STATE=$(gh pr view "$CURRENT_BRANCH" | grep -i ^state: | awk '{ print $2 }')
    REL_IS_DRAFT=$(gh release view "v$PKG_VERSION" --json isDraft --jq '.isDraft') \
        || REL_IS_DRAFT=false
    if [ "$PR_STATE" != "MERGED" ]; then
        echo "WARNING: PR not merged, bailing out"
        exit 1
    fi

    if [ "$REL_IS_DRAFT" = "true" ]; then
        echo "Publishing v$PKG_VERSION to GH release"
        gh release edit "v$PKG_VERSION" --draft=false
        update_major_version_tag
    fi
fi

if [ "$CURRENT_BRANCH" != "$MAIN_BRANCH" ];
then
    if [ "$PR_STATE" = "MERGED" ]; then
        delete_remote_branch
        edit_release_body
    fi

    git checkout "$MAIN_BRANCH"
    git pull
    git branch "${BRANCH_DEL:='-d'}" "$CURRENT_BRANCH"
fi
