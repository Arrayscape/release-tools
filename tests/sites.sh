#!/usr/bin/env bash
# A project with sites: issue-gate asks about the fixes between what production
# and staging serve, and issue-close about what a promotion put live. The sites
# are files, and GitHub is fake_gh, from helpers.sh.
. "$(dirname "$0")/helpers.sh"

fake_gh

P=$T/p
make_project "$P"
cd "$P"
RT=release-tools

git config -f release-tools.ini staging.version-url "file://$T/staging.json"
git config -f release-tools.ini production.version-url "file://$T/production.json"
serve() { printf '{"version":"%s"}\n' "$2" > "$T/$1.json"; }

#
#   c1  fixes/3                         release 1.0.0
#   c2  fixes/4 fixes/11 partial/12     release 1.1.0
#
R1=release-1.0.0+2001-01-01-00-00-00Z
R2=release-1.1.0+2001-01-02-00-00-00Z
git commit -q --allow-empty -m c1
git tag fixes/3; git tag "$R1"
git commit -q --allow-empty -m c2
for t in fixes/4 fixes/11 partial/12 "$R2" ; do git tag "$t" ; done

issue() {   # issue N STATE VERIFIED
    printf '{"number":%s,"title":"issue %s","state":"%s","issue_field_values":[{"issue_field_name":"Verified in release","value":"%s"}]}\n' \
        "$1" "$1" "$2" "$3" > "$FAKE_GH/issue-$1.json"
}
issue 3  closed 1.0.0
issue 4  open   "not verified"
issue 11 open   1.1.0
issue 12 open   1.0.0

serve staging "$R2"
serve production "$R1"

expect 1 "the gate fails while a fix on staging is unchecked" -- $RT/issue-gate
said "takes the window from the sites" "range: $R1..$R2"
said "counts what is in it" "verified: 1 of 3"
said "lists the unchecked one" "not verified"
said "and the one checked before its fix" "1.0.0 predates this fix"
not_said "not what production already has" "issue 3"
said "says the promotion closes them" "the promotion closes what it puts live"

issue 4  open 1.1.0
issue 12 open 1.1.0
expect 0 "the gate passes once each one is checked" -- $RT/issue-gate
said "says so" "every fix in $R2 is verified -- clear to promote."
issue 4 open "not verified"

expect 2 "issue-close needs the window" -- $RT/issue-close
said "and says why" "needs --since RELEASE"

expect 0 "a dry run after the promotion" -- $RT/issue-close --since "$R1" "$R2" --dry-run
said "would close the checked one" "#11    would close (verified in 1.1.0)"
said "leaves the unchecked one" "#4     left open   (not verified)"
not_said "never a partial" "#12"
said "counts without claiming" "would close 1, leave 1 open"
[ ! -e "$FAKE_GH/changes" ] && passes=$((passes+1)) || fail "the dry run changed something: $(cat "$FAKE_GH/changes")"

serve production "$R2"
expect 0 "closing, with the release read from production" -- $RT/issue-close --since "$R1"
said "names the window" "closing what $R1..$R2 put on live"
said "counts" "closed 1, left 1 open"
grep -qxF "issue close 11 --repo example-org/example-repo --comment Live on live in \`$R2\`, verified in \`1.1.0\`. Closed by the promotion." "$FAKE_GH/changes" \
    && [ "$(wc -l < "$FAKE_GH/changes" | tr -d ' ')" = 1 ] \
    && passes=$((passes+1)) || fail "closed the wrong issues, or with the wrong words: $(cat "$FAKE_GH/changes")"

finish
