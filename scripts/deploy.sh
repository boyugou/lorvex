#!/usr/bin/env bash
# Publishes the site.
#
# The site's source is the `site` branch of the app's repository, checked out in a working tree
# of its own. This script builds it, runs the site's verifier, and commits the built files to
# the `gh-pages` branch of the same repository, which GitHub Pages serves. Nothing is built by a
# hosted workflow, and the app's `main` branch is never touched.
#
#   scripts/deploy.sh            build, check, publish
#   scripts/deploy.sh --dry-run  build, check, prepare the commit, show it, and do not push
#
# It refuses to run unless the current branch is `site`, the working tree has no uncommitted
# change, and the commit is already on the remote. What is published is therefore always a
# commit that exists on the remote, and the published commit's message names it.
set -euo pipefail

dry_run=0
case "${1:-}" in
  "") ;;
  --dry-run) dry_run=1 ;;
  *) echo "usage: scripts/deploy.sh [--dry-run]" >&2; exit 2 ;;
esac

cd "$(dirname "$0")/.."
remote="${DEPLOY_REMOTE:-origin}"
source_branch="site"
publish_branch="gh-pages"

refuse() {
  echo "deploy: $1" >&2
  exit 1
}

# The site's files are the root of the `site` branch, not a folder of another branch.
if [ ! "$(git rev-parse --show-toplevel)" -ef "$PWD" ]; then
  refuse "this folder is not the top of a git working tree; the site lives at the root of the '$source_branch' branch."
fi
current_branch="$(git symbolic-ref --quiet --short HEAD || true)"
if [ "$current_branch" != "$source_branch" ]; then
  refuse "the current branch is '${current_branch:-none (detached)}'; the site is published from '$source_branch'."
fi
if [ -n "$(git status --porcelain)" ]; then
  refuse "the working tree has uncommitted changes; commit and push them first."
fi
if ! git fetch --quiet "$remote" "$source_branch"; then
  refuse "cannot fetch '$source_branch' from '$remote'; push it first (git push -u $remote $source_branch)."
fi
if [ "$(git rev-parse HEAD)" != "$(git rev-parse FETCH_HEAD)" ]; then
  refuse "this commit is not the one '$remote' has on '$source_branch'; push or pull first."
fi
source_commit="$(git rev-parse --short HEAD)"

npm ci
rm -rf _site
npm run build
npm run verify

work="$(mktemp -d)"
scratch_branch="deploy-$source_commit-$$"
cleanup() {
  git worktree remove --force "$work" >/dev/null 2>&1 || true
  git branch -D "$scratch_branch" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

# Start from the published branch when the remote has one, so its history continues; otherwise
# start a history of its own. The commit is made in a temporary working tree, on no local branch
# or on a scratch branch that is deleted afterwards, so the tree you work in is untouched.
found=0
git ls-remote --exit-code --heads "$remote" "$publish_branch" >/dev/null || found=$?
case "$found" in
  0)
    git fetch --quiet "$remote" "$publish_branch"
    git worktree add --quiet --detach "$work" FETCH_HEAD
    ;;
  2)
    git worktree add --quiet --detach "$work" HEAD
    git -C "$work" checkout --quiet --orphan "$scratch_branch"
    ;;
  *)
    refuse "cannot ask '$remote' whether '$publish_branch' exists."
    ;;
esac

# Replace everything in the temporary tree with the built site.
git -C "$work" rm -r --quiet --force --ignore-unmatch . >/dev/null
git -C "$work" clean -fdxq
cp -R _site/. "$work/"
touch "$work/.nojekyll"

git -C "$work" add --all
if git -C "$work" diff --cached --quiet; then
  echo "deploy: '$publish_branch' already holds the site built from $source_commit; nothing to do."
  exit 0
fi
git -C "$work" commit --quiet -m "Publish site from $source_branch@$source_commit"

if [ "$dry_run" -eq 1 ]; then
  echo "deploy: dry run. This commit was prepared and not pushed:"
  git -C "$work" show --stat --stat-count=40 --format='%h %s' HEAD
  exit 0
fi

# Pushed from this folder, by its hash: a remote given as a relative path is found from here and
# not from the temporary tree.
git push "$remote" "$(git -C "$work" rev-parse HEAD):refs/heads/$publish_branch"
echo "deploy: published $source_branch@$source_commit to $remote/$publish_branch."
