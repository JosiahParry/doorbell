#!/bin/sh
# Check that commit messages follow https://www.conventionalcommits.org.
#
#   tools/check-commit.sh FILE                  the message in a file, as a hook
#   tools/check-commit.sh --range main..HEAD    every commit in a range
set -eu

# git-sv can change the file, so it gets a copy.
check() {
  dir=$(mktemp -d)
  cp "$1" "$dir/message"
  status=0
  git sv --log-level error validate-commit-message \
    --path "$dir" --file message --source message || status=1
  rm -r "$dir"
  return $status
}

if [ "$1" != --range ]; then
  # Git writes the message of a merge.
  [ -e "$(git rev-parse --git-path MERGE_HEAD)" ] && exit 0
  check "$1"
  exit
fi

message=$(mktemp)
failed=0
for commit in $(git rev-list --no-merges "$2"); do
  git log -1 --format=%B "$commit" > "$message"
  if ! check "$message"; then
    echo "Not a conventional commit: $(git log -1 --format='%h %s' "$commit")"
    failed=1
  fi
done
rm "$message"
exit $failed
