# Sourced by each test: a scratch directory, a throwaway project with the tools
# installed in it, and a few checks. Nothing here touches the network or a real
# repository; a project's "origin" is a bare repository next to it.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

passes=0
fails=0

# A fixed identity for the commits the tests make, and none from the machine
# running them: a developer's own git config must not change what passes.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

fail() { fails=$((fails+1)); echo "  FAIL: $*" >&2; }

# expect CODE DESCRIPTION -- COMMAND...  run it; its output is left in $T/out
expect() {
    local want=$1 desc=$2 got=0
    shift 3
    "$@" >"$T/out" 2>&1 || got=$?
    if [ "$got" = "$want" ] ; then
        passes=$((passes+1))
    else
        fail "$desc: exit $got, wanted $want"
        sed 's/^/        | /' "$T/out" >&2
    fi
}

# said DESCRIPTION TEXT  -- the last command's output contains TEXT
said() {
    if grep -qF -- "$2" "$T/out" ; then
        passes=$((passes+1))
    else
        fail "$1: output lacks '$2'"
        sed 's/^/        | /' "$T/out" >&2
    fi
}

# not_said DESCRIPTION TEXT
not_said() {
    if grep -qF -- "$2" "$T/out" ; then
        fail "$1: output has '$2'"
        sed 's/^/        | /' "$T/out" >&2
    else
        passes=$((passes+1))
    fi
}

finish() {
    if [ "$fails" = 0 ] ; then
        echo "  $passes passed"
    else
        echo "  $passes passed, $fails FAILED"
        exit 1
    fi
}

write_settings() {   # write_settings DIR -- a complete settings file
    cat > "$1/release-tools.ini" <<'EOF'
# a complete settings file, for the tests
[github]
repo = example-org/example-repo

[issues]
fixed-field = Fixed in release
verified-field = Verified in release
unverified-value = not verified
target-label = target:next
assignee = triage-person

[staging]
name = test
version-url = http://127.0.0.1:9/staging.json

[production]
name = live
version-url = http://127.0.0.1:9/production.json

[deploy]
environments = staging production
live-marker = new version serving:

[install]
tools-dir = release-tools
hooks-dir = release-tools/hooks
EOF
}

# library_settings DIR -- turn DIR's settings into a library's: no sites.
library_settings() {
    git config -f "$1/release-tools.ini" deploy.environments none
    git config -f "$1/release-tools.ini" --unset deploy.live-marker
    git config -f "$1/release-tools.ini" --remove-section staging
    git config -f "$1/release-tools.ini" --remove-section production
}

# make_project DIR [library] -- a repository with a bare origin, settings, the
# tools installed and committed, and main pushed. A library has no sites.
make_project() {
    local d=$1
    git init -q --bare "$d.origin.git"
    git init -q -b main "$d"
    write_settings "$d"
    [ "${2:-}" != library ] || library_settings "$d"
    "$ROOT/install" --unreleased "$d" >/dev/null
    git -C "$d" add -A
    git -C "$d" commit -q -m "install the release tools"
    git -C "$d" remote add origin "$d.origin.git"
    git -C "$d" push -q origin main
}

# fake_gh -- put a gh on PATH that answers from files in $FAKE_GH and writes
# down, in $FAKE_GH/changes, what it was asked to change. The tests then run
# with or without gh, and never on the network.
#
#   labels.json     gh label list
#   open.json       the open issues        all.json   every issue
#   issue-N.json    issue N
fake_gh() {
    FAKE_GH=$T/gh
    export FAKE_GH
    mkdir -p "$T/bin" "$FAKE_GH"
    cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
repo=repos/example-org/example-repo
case "$1 ${2:-}" in
    "auth status") exit 0 ;;
    "label list")  cat "$FAKE_GH/labels.json" ;;
    "issue close"|"issue edit") printf '%s\n' "$*" >> "$FAKE_GH/changes" ;;
    api*)
        shift; [ "$1" != --paginate ] || shift
        case "$1" in
            "$repo/issues?state=open&per_page=100") cat "$FAKE_GH/open.json" ;;
            "$repo/issues?state=all&per_page=100")  cat "$FAKE_GH/all.json" ;;
            "$repo/issues/"[0-9]*) cat "$FAKE_GH/issue-${1##*/}.json" 2>/dev/null ;;
            *) echo "fake gh: no answer for api $1" >&2; exit 1 ;;
        esac ;;
    *) echo "fake gh: not faked: $*" >&2; exit 1 ;;
esac
EOF
    chmod +x "$T/bin/gh"
    PATH="$T/bin:$PATH"
}
