#!/usr/bin/env bash
# A library or tool: deploy.environments = none, no sites. A release is live
# once tagged, so issue-gate and issue-close ask about open issues with a
# released fix, and target-release clear finds its own window.
#
# GitHub is fake_gh, from helpers.sh.
. "$(dirname "$0")/helpers.sh"

fake_gh

P=$T/p
make_project "$P" library
cd "$P"
RT=release-tools

#
# The history:
#
#   c1  fixes/3 partial/5 fixes/7 fixes/8 fixes/9   release 1.0.0
#   c2  fixes/4 fixes/11                            release 1.1.0
#   c3  fixes/6                                     not released
#
R1=release-1.0.0+2001-01-01-00-00-00Z
R2=release-1.1.0+2001-01-02-00-00-00Z
git commit -q --allow-empty -m c1
for t in fixes/3 partial/5 fixes/7 fixes/8 fixes/9 "$R1" ; do git tag "$t" ; done
git commit -q --allow-empty -m c2
for t in fixes/4 fixes/11 "$R2" ; do git tag "$t" ; done
git commit -q --allow-empty -m c3
git tag fixes/6

# verified N VALUE -- the issue fields of an issue whose check says VALUE
verified() { printf '[{"issue_field_name":"Verified in release","value":"%s"}]' "$1"; }

#
# The open issues. #7 is closed, so it is not here. #9 is a pull request, which
# the list includes and the tools must not. #10 has no tag.
#
open_issues() {
    cat <<EOF
[
 {"number":3,  "title":"three",  "state_reason":null,       "issue_field_values":$(verified 1.0.0)},
 {"number":4,  "title":"four",   "state_reason":null,       "issue_field_values":$(verified "not verified")},
 {"number":5,  "title":"five",   "state_reason":null,       "issue_field_values":$(verified 1.0.0)},
 {"number":6,  "title":"six",    "state_reason":null,       "issue_field_values":[]},
 {"number":8,  "title":"eight",  "state_reason":"reopened", "issue_field_values":$(verified 1.0.0)},
 {"number":9,  "title":"a pull request", "pull_request":{}, "state_reason":null},
 {"number":10, "title":"ten",    "state_reason":null,       "issue_field_values":[]},
 {"number":11, "title":"eleven", "state_reason":null,       "issue_field_values":$(verified 1.0.0)}
]
EOF
}
open_issues > "$FAKE_GH/open.json"

# ---- issue-gate -------------------------------------------------------------

expect 1 "the gate fails while released fixes are unchecked" -- $RT/issue-gate
said "says how releases are published" "published by their tags"
said "counts the open issues with a released fix" "verified: 2 of 5"
said "lists the unchecked one" "not verified"
said "and the one checked before its fix" "1.0.0 predates this fix"
said "and the reopened one" "reopened -- a person closes it"
said "names an unreleased fix apart" "not in a release yet: #6"
not_said "leaves out a closed issue" "#7 "
not_said "leaves out a pull request" "#9 "
not_said "lists only what is outstanding" "three"
said "says what to do" "set to the release"

printf '%s\n' "$(open_issues)" | jq '[.[] | select(.number == 3 or .number == 5)]' > "$FAKE_GH/open.json"
expect 0 "the gate passes when every one is checked" -- $RT/issue-gate
said "says so" "every released fix of an open issue is verified"

echo '[]' > "$FAKE_GH/open.json"
expect 0 "nothing open is nothing to verify" -- $RT/issue-gate
said "says so" "nothing to verify"
open_issues > "$FAKE_GH/open.json"

# ---- issue-close ------------------------------------------------------------

expect 2 "issue-close takes no window" -- $RT/issue-close --since "$R1"
said "and says why" "no promotion and no"
expect 2 "nor a release" -- $RT/issue-close "$R2"

expect 0 "a dry run" -- $RT/issue-close --dry-run
said "would close the checked one" "#3     would close (verified in 1.0.0)"
said "leaves the unchecked one" "#4     left open   (not verified)"
said "and the one checked before its fix" "#11    left open   (1.0.0 predates this fix)"
said "and the reopened one" "#8     left open   (reopened"
said "and the unreleased one" "#6     left open   (not in a release yet)"
not_said "never a partial" "#5 "
said "counts without claiming" "would close 1, leave 4 open"
[ ! -e "$FAKE_GH/changes" ] && passes=$((passes+1)) || fail "the dry run changed something: $(cat "$FAKE_GH/changes")"

expect 0 "closing" -- $RT/issue-close
said "closes the checked one" "#3     closed      (verified in 1.0.0)"
said "counts" "closed 1, left 4 open"
grep -qxF "issue close 3 --repo example-org/example-repo --comment Released in \`$R1\`, verified in \`1.0.0\`. Closed by issue-close." "$FAKE_GH/changes" \
    && passes=$((passes+1)) || fail "closed with the wrong words: $(cat "$FAKE_GH/changes")"
[ "$(wc -l < "$FAKE_GH/changes" | tr -d ' ')" = 1 ] \
    && passes=$((passes+1)) || fail "closed more than #3: $(cat "$FAKE_GH/changes")"
rm -f "$FAKE_GH/changes"

# ---- target-release clear ---------------------------------------------------

echo '[{"name":"target:next"}]' > "$FAKE_GH/labels.json"
cat > "$FAKE_GH/all.json" <<'EOF'
[
 {"number":3, "title":"three", "state":"open", "labels":[{"name":"target:next"}], "issue_field_values":[]},
 {"number":4, "title":"four",  "state":"open", "labels":[{"name":"target:next"}], "issue_field_values":[]},
 {"number":6, "title":"six",   "state":"open", "labels":[{"name":"target:next"}], "issue_field_values":[]},
 {"number":11,"title":"eleven","state":"open", "labels":[],                       "issue_field_values":[]}
]
EOF

expect 2 "clear needs a release on HEAD when none is given" -- $RT/target-release clear
said "says so" "HEAD carries no release tag"

git checkout -q "$R2"
expect 0 "clear on a release takes the one before it as the window" -- $RT/target-release clear
said "names the window" "from what $R1..$R2 delivered"
said "unlabels what that release delivered" "#4     unlabelled  (delivered by this release)"
grep -qxF "issue edit 4 --repo example-org/example-repo --remove-label target:next" "$FAKE_GH/changes" \
    && [ "$(wc -l < "$FAKE_GH/changes" | tr -d ' ')" = 1 ] \
    && passes=$((passes+1)) || fail "unlabelled the wrong issues: $(cat "$FAKE_GH/changes")"
rm -f "$FAKE_GH/changes"
git checkout -q main

expect 0 "a first release has nothing before it" -- $RT/target-release clear "$R1"
said "says so" "from what (the start)..$R1 delivered"
grep -qxF "issue edit 3 --repo example-org/example-repo --remove-label target:next" "$FAKE_GH/changes" \
    && [ "$(wc -l < "$FAKE_GH/changes" | tr -d ' ')" = 1 ] \
    && passes=$((passes+1)) || fail "unlabelled the wrong issues: $(cat "$FAKE_GH/changes")"
rm -f "$FAKE_GH/changes"

expect 0 "--since still names the window" -- $RT/target-release clear --since "$R1" "$R2"
said "the one given" "from what $R1..$R2 delivered"
rm -f "$FAKE_GH/changes"

# ---- the rest ---------------------------------------------------------------

expect 2 "release-tools serving has nothing to ask" -- $RT/release-tools serving production
said "says why" "there is no staging or production to ask"

grep -qF '**cut a release**' .github/workflows/record-fix.yml \
    && passes=$((passes+1)) || fail "Record a fix does not say to cut a release"
expect 0 "it checks clean" -- $RT/release-tools check

export GITHUB_STEP_SUMMARY=$T/summary
cat > "$T/test.log" <<'EOF'
  [FAIL] a test
make: *** [Makefile:3: test] Error 1
EOF
expect 0 "ci-explain" -- sh -c ': > "$GITHUB_STEP_SUMMARY"; '"$RT"'/ci-explain "$1" tests "Run the tests"; cat "$GITHUB_STEP_SUMMARY"' - "$T/test.log"
said "calls it a run" "## The tests run did not finish"
said "titles it a run" "::error title=Run failed at test::[FAIL] a test"
not_said "says nothing about a site" "changed"
not_said "nor in the annotation" "live"

git config -f release-tools.ini deploy.environments "staging production"
git config -f release-tools.ini deploy.live-marker "serving:"
git config -f release-tools.ini staging.name test
git config -f release-tools.ini staging.version-url http://127.0.0.1:9/s.json
git config -f release-tools.ini production.name live
git config -f release-tools.ini production.version-url http://127.0.0.1:9/p.json
expect 1 "becoming a site means installing again" -- $RT/release-tools check
said "says which settings" "deploy.environments or staging.name changed since the install"

finish
