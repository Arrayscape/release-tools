#!/usr/bin/env bash
# What a recorded verification may say, exactly as issue-gate's header lists it.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"

git commit -q --allow-empty -m a
git tag 'release-1.5.3+2026-01-01-00-00-00'
A=$(git rev-parse HEAD)
git commit -q --allow-empty -m b
git tag 'release-1.5.30+2026-10-31-15-27-59'
B=$(git rev-parse HEAD)
git commit -q --allow-empty -m c
git tag 'release-1.6.0+2026-11-01-00-00-00'
git tag 'release-1.6.0+2026-11-02-00-00-00'
SHORT=$(git rev-parse --short "$A")

resolve() {
    ( RT_NAME=test
      . release-tools/release-tools-lib.sh
      RT_unverified_value="not verified"
      rt_recorded_commit "$1" )
}

resolves() {   # resolves VALUE COMMIT
    local got
    if got=$(resolve "$1") && [ "$got" = "$2" ] ; then
        passes=$((passes+1))
    else
        fail "'$1' should resolve to ${2:0:7}, got '${got:-nothing}'"
    fi
}

rejects() {    # rejects VALUE
    local got
    if got=$(resolve "$1") ; then
        fail "'$1' should be rejected, resolved to '$got'"
    else
        passes=$((passes+1))
    fi
}

resolves "1.5.30"                               "$B"
resolves "release-1.5.30"                       "$B"
resolves "release-1.5.30+2026-10-31-15-27-59"   "$B"
resolves "1.5.3"                                "$A"     # its own tag, not 1.5.30's
resolves "short $SHORT"                         "$A"

rejects  "1.5.30+2026-10-31-15-27-59"     # stamp but no release-
rejects  "release-1.5.30+wrong-stamp"
rejects  "$(git rev-parse "$A")"          # a bare sha needs `short `
rejects  " 1.5.30"
rejects  "1.5.30 "
rejects  "Release-1.5.30"
rejects  "v1.5.30"
rejects  "1.9.9"                          # not tagged
rejects  "release-1.5.30+2026-10-31-15-27-59-1-g$SHORT"   # git describe: a commit, not a release
rejects  "1.6.0"                          # cut twice: refused, not guessed
rejects  "not verified"                   # the sentinel
rejects  ""

finish
