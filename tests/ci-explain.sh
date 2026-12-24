#!/usr/bin/env bash
# ci-explain: the state of the site first, then what failed; never a second failure.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"
export GITHUB_STEP_SUMMARY=$T/summary

run() { : > "$GITHUB_STEP_SUMMARY"; release-tools/ci-explain "$@"; cat "$GITHUB_STEP_SUMMARY"; }

cat > "$T/before.log" <<'EOF'
building
  [OK]   image built
  [FAIL] certificate expires in -3 days
  [FAIL] something else
make: *** [Makefile:12: deploy-staging] Error 1
EOF
expect 0 "a failure before the swap" -- run "$T/before.log" test "Build and deploy"
said "says the site did not change" "test was not changed"
said "lists the failed check" "[FAIL] certificate expires in -3 days"
said "names the make target" "deploy-staging"
said "one annotation" "::error title=Deploy failed at deploy-staging::"

cat > "$T/after.log" <<'EOF'
swapping
    new version serving: release-1.0.0
  [FAIL] smoke test
EOF
expect 0 "a failure after the swap" -- run "$T/after.log" test "Build and deploy"
said "says the new version is live" "test is serving the new version"

cat > "$T/gate.log" <<'EOF'
still outstanding:
  #12   not verified     a title
make: *** [Makefile:40: promote] Error 1
EOF
expect 0 "the gate refusing" -- run "$T/gate.log" live "Promote"
said "it is the promotion" "The promotion did not finish"
said "names the field to set" "Verified in release"

cat > "$T/refused.log" <<'EOF'
still outstanding:
  #12   not verified     a title
EOF
expect 0 "the gate refusing outside make" -- run "$T/refused.log" live "Promote"
said "a run pointed at production is a promotion" "The promotion did not finish"
said "titled so" "::error title=Promote failed::"

expect 0 "a missing log is not a second failure" -- run "$T/nothing.log" test step

mv release-tools.ini "$T/cfg"
expect 0 "unreadable settings are not a second failure" -- run "$T/before.log" test step
said "says why it is silent" "cannot read the settings"
echo "[unfinished" > release-tools.ini
expect 0 "a settings file git cannot read is not a second failure" -- run "$T/before.log" test step
said "says why it is silent" "cannot read the settings"
mv "$T/cfg" release-tools.ini

finish
