#!/usr/bin/env bash
# The git hooks: no closing keywords, no commits authored by the assistant.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
H="$P/release-tools/hooks"

msg() { printf '%s\n' "$@" > "$T/msg"; }

for m in "Fixes #12" "this closes #3" "Resolved: #40" "fix #7 at last" \
         "Closes https://github.com/a/b/issues/9" ; do
    msg "Subject" "" "$m"
    expect 1 "commit-msg refuses '$m'" -- "$H/commit-msg" "$T/msg"
done
said "points at the fixes tool where install put it" " release-tools/fixes 12"

for m in "See #12" "refs #12" "the five staging fixes" "tag it fixes/44" \
         "prefixes #12 are not keywords" ; do
    msg "Subject" "" "$m"
    expect 0 "commit-msg allows '$m'" -- "$H/commit-msg" "$T/msg"
done

msg "Subject" "# Fixes #12 in a comment line"
expect 0 "commit-msg ignores comment lines" -- "$H/commit-msg" "$T/msg"

cd "$P"
expect 1 "pre-commit refuses the assistant as author" -- \
    env GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=noreply@anthropic.com "$H/pre-commit"
said "says what to set" "Co-Authored-By: Claude <noreply@anthropic.com>"
expect 0 "pre-commit allows a person, even one called Claude" -- \
    env GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=someone@example.com "$H/pre-commit"

#
# pre-push reads the refs being pushed on stdin, as git gives them.
#
base=$(git rev-parse HEAD)
git commit -q --allow-empty -m "Fixes #12"
bad_msg=$(git rev-parse HEAD)
git reset -q --hard "$base"
GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=noreply@anthropic.com git commit -q --allow-empty -m "fine words"
bad_author=$(git rev-parse HEAD)
git reset -q --hard "$base"
git commit -q --allow-empty -m "See #12"
good=$(git rev-parse HEAD)

push() { printf 'refs/heads/main %s refs/heads/main %s\n' "$1" "$base" | "$H/pre-push" origin x; }
expect 1 "pre-push refuses a closing keyword" -- push "$bad_msg"
expect 1 "pre-push refuses the assistant as author" -- push "$bad_author"
said "names the hooks folder" "release-tools/hooks/pre-commit"
expect 0 "pre-push allows the rest" -- push "$good"

finish
