#!/usr/bin/env bash
# The settings file: INI that git reads, every setting required, nothing
# unknown, nothing twice.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
RT="$P/release-tools/release-tools"
INI=$P/release-tools.ini

expect 0 "a complete file is accepted" -- "$RT" config github.repo
said "a value is printed" "example-org/example-repo"

expect 0 "a value keeps its inner spaces" -- "$RT" config issues.fixed-field
said "inner spaces" "Fixed in release"

cp "$INI" "$T/good.ini"
edit() { cp "$T/good.ini" "$INI"; printf '%s\n' "$@" > "$T/sed"; sed -i.bak -f "$T/sed" "$INI"; }

edit '/^assignee/d'
expect 2 "a missing setting stops the tool" -- "$RT" config github.repo
said "names what is missing" "missing: issues.assignee"

edit 's/^assignee = .*/assignee =/'
expect 2 "an empty value stops the tool" -- "$RT" config github.repo
said "names the empty one" "'issues.assignee' has no value"

edit 's/^assignee = .*/assignee/'
expect 2 "a name with no = has no value" -- "$RT" config github.repo
said "names it" "'issues.assignee' has no value"

edit '/^assignee/a\
asignee = typo'
expect 2 "an unknown setting stops the tool" -- "$RT" config github.repo
said "names the unknown one" "unknown setting 'issues.asignee'"

edit '1i\
repo = outside-any/section'
expect 2 "a setting outside its section is unknown" -- "$RT" config github.repo
said "names it" "unknown setting 'repo'"

edit '$a\
[github]\
repo = another/repo'
expect 2 "a setting given twice stops the tool" -- "$RT" config github.repo
said "names the repeated one" "'github.repo' is set twice"

edit 's/^fixed-field/fixed_field/'
expect 2 "a line git cannot read stops the tool" -- "$RT" config github.repo
said "git says which line" "bad config line 6 in file release-tools.ini"

edit 's/^repo = .*/repo = just-a-name/'
expect 2 "repo must be owner/name" -- "$RT" config github.repo
said "explains repo" "github.repo must be owner/name"

edit 's|^tools-dir = .*|tools-dir = ../elsewhere|'
expect 2 "tools-dir must stay inside the repository" -- "$RT" config github.repo
said "explains tools-dir" "install.tools-dir must be a folder inside the repository"

edit 's/^target-label = target:next/target-label = target:next   /' 's/$/\r/'
expect 0 "trailing spaces and CRLF line endings are tolerated" -- "$RT" config issues.target-label
said "value trimmed" "target:next"
not_said "no carriage return" $'\r'

edit 's/^target-label = .*/target-label = target:next ; the label/'
expect 0 "a comment after a value is not part of it" -- "$RT" config issues.target-label
not_said "comment dropped" "the label"

edit 's/^live-marker = .*/live-marker = "serving # now; really"/'
expect 0 "a quoted value keeps # and ;" -- "$RT" config deploy.live-marker
said "quoted value" "serving # now; really"

edit 's/^\[github\]/[GitHub]/' 's/^repo =/Repo =/'
expect 0 "section and setting names ignore case" -- "$RT" config github.repo
said "still read" "example-org/example-repo"

edit 's/^repo/  repo/' '1i\
\
  ; an indented comment'
expect 0 "indentation, blank lines and both comment marks are fine" -- "$RT" config github.repo

edit '$a\
[include]\
path = other.ini'
expect 2 "includes are not followed" -- "$RT" config github.repo
said "an include is an unknown setting" "unknown setting 'include.path'"

cp "$T/good.ini" "$INI"
expect 0 "git's own overrides do not reach the settings" -- \
    env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=github.repo GIT_CONFIG_VALUE_0=evil/repo \
    "$RT" config github.repo
said "the file's value" "example-org/example-repo"

rm "$INI"
expect 2 "no settings file stops the tool" -- "$RT" config github.repo
said "says what to do" "release-tools.ini.example"

#
# deploy.environments: a site has staging and production, a library has neither.
#
edit '/^environments/d'
expect 2 "deploy.environments is required" -- "$RT" config github.repo
said "names it" "missing: deploy.environments"
not_said "and not the settings it decides" "staging.name"

edit 's/^environments = .*/environments = staging/'
expect 2 "deploy.environments takes two values" -- "$RT" config github.repo
said "names them" "must be 'staging production' or 'none', not 'staging'"

edit 's/^environments = .*/environments = staging    production/'
expect 0 "any run of spaces between the two" -- "$RT" config deploy.environments
said "read as one" "staging production"

edit '/^\[staging\]/,/^version-url/d'
expect 2 "a site needs its staging settings" -- "$RT" config github.repo
said "names them" "missing: staging.name staging.version-url"

edit 's/^environments = .*/environments = none/'
expect 2 "a library may not have them" -- "$RT" config github.repo
said "names the first" "deploy.environments is none, so staging.name is never read. Remove it."

edit 's/^environments = .*/environments = none/' '/^live-marker/d' '/^\[staging\]/,/^\[deploy\]/{/^\[deploy\]/!d;}'
expect 0 "a library without them is complete" -- "$RT" config deploy.environments
said "and reads as none" "none"
expect 2 "release-tools serving has nothing to ask" -- "$RT" serving staging
said "and says why" "there is no staging or production to ask"

cp "$T/good.ini" "$INI"
expect 2 "an unknown name for config" -- "$RT" config repo
said "names it" "no setting named 'repo'"

finish
