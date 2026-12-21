#!/bin/sh
# Decides whether HEAD is released and with which version.
# Prints GITHUB_OUTPUT lines: release=true|false, version=X.Y.Z (only when
# true), previous=<last v* tag or v0.0.0>.
# Release only if an image input changed since the last tag; the bump comes
# from the conventional commit subjects/bodies in that range.
# Needs full history and tags (actions/checkout fetch-depth: 0).
set -eu

# build.yaml counts as input: its release-only steps (login, push, gh release)
# run only during a release, so a change to them must be proven right away,
# not at the next exim fix.
inputs="Dockerfile exim.conf exim-wrapper.sh docker-compose.yaml .github/workflows/build.yaml"

if previous=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null); then
  range="$previous..HEAD"
  # shellcheck disable=SC2086 # word splitting of $inputs is intended
  if git diff --quiet "$previous" HEAD -- $inputs; then
    printf 'release=false\nprevious=%s\n' "$previous"
    exit 0
  fi
else
  previous=v0.0.0
  range=HEAD
fi

if git log --format=%s "$range" | grep -Eq '^[a-z]+(\([^)]*\))?!:' ||
   git log --format=%b "$range" | grep -Eq '^BREAKING[ -]CHANGE:'; then
  bump="major"
elif git log --format=%s "$range" | grep -Eq '^feat(\([^)]*\))?:'; then
  bump="minor"
else
  bump="patch"
fi

IFS=. read -r major minor patch <<EOF
${previous#v}
EOF
case $bump in
  major) major=$((major + 1)); minor=0; patch=0 ;;
  minor) minor=$((minor + 1)); patch=0 ;;
  patch) patch=$((patch + 1)) ;;
esac

printf 'release=true\nversion=%s.%s.%s\nprevious=%s\n' "$major" "$minor" "$patch" "$previous"
