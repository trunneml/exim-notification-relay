#!/usr/bin/env bash
# Tests for release-info.sh. Usage: bash .github/scripts/release-info.test.sh
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/release-info.sh"
failures=0

# new_repo [tag]: fresh repo in a temp dir with one initial commit, optionally tagged.
new_repo() {
  cd "$(mktemp -d)"
  git init -q
  git config user.email t@t.test
  git config user.name t
  echo base > Dockerfile
  echo base > README.md
  git add . && git commit -qm "feat: initial"
  if [ -n "${1:-}" ]; then git tag "$1"; fi
}

# change <file> <message...>: append to file and commit with the given message.
change() {
  local file=$1; shift
  echo "$RANDOM" >> "$file"
  git add "$file" && git commit -q "$@"
}

expect() {
  local name=$1 want=$2 got
  got=$(sh "$script")
  if [ "$got" != "$want" ]; then
    echo "FAIL $name"; echo " want: $(echo "$want" | tr '\n' ' ')"; echo " got:  $(echo "$got" | tr '\n' ' ')"
    failures=$((failures + 1))
  else
    echo "ok   $name"
  fi
}

new_repo v1.2.3; change README.md -m "docs: x"
expect "docs only" "release=false
previous=v1.2.3"

new_repo v1.2.3; change exim.conf -m "fix: x"
expect "fix" "release=true
version=1.2.4
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "feat: x"; change README.md -m "fix: y"
expect "feat" "release=true
version=1.3.0
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "feat!: x"
expect "bang" "release=true
version=2.0.0
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "fix(deps)!: x"
expect "bang with scope" "release=true
version=2.0.0
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "fix: x" -m "BREAKING CHANGE: y"
expect "footer" "release=true
version=2.0.0
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "fix: x" -m "BREAKING-CHANGE: y"
expect "footer with hyphen" "release=true
version=2.0.0
previous=v1.2.3"

new_repo v1.2.3; change exim.conf -m "chore: x"
expect "chore on input" "release=true
version=1.2.4
previous=v1.2.3"

new_repo v1.2.3; change exim-wrapper.sh -m "fix: x"
expect "wrapper is input" "release=true
version=1.2.4
previous=v1.2.3"

new_repo v1.2.3; change docker-compose.yaml -m "fix: x"
expect "compose is input" "release=true
version=1.2.4
previous=v1.2.3"

new_repo v1.2.3; mkdir -p .github/workflows; change .github/workflows/build.yaml -m "fix(deps): update action"
expect "release workflow is input" "release=true
version=1.2.4
previous=v1.2.3"

new_repo v1.2.3; change Dockerfile -m "docs: mention feat: in text"
expect "feat only at subject start" "release=true
version=1.2.4
previous=v1.2.3"

new_repo; change Dockerfile -m "feat: x"
expect "no tag" "release=true
version=0.1.0
previous=v0.0.0"

if [ "$failures" -ne 0 ]; then echo "$failures failed"; exit 1; fi
echo "all passed"
