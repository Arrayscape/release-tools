# release-tools-lib.sh -- sourced by the release tools, never run on its own.
#
# Two jobs: reading the project's settings, and holding the code that more than
# one tool needs, so there is one copy of it rather than copies kept in step by
# hand.
#
# THE SETTINGS FILE is release-tools.ini, at the top of the project's
# repository. Every setting has to be in it. There are no defaults: a tool never
# acts on a value nobody wrote down, and a missing setting is reported by name
# before the tool does anything. An unknown name is an error too, so a misspelt
# setting cannot sit there unread while the tool fails for some reason that
# looks unrelated. So is a setting given twice.
#
# The file is INI as git writes its own config, and `git config -f` reads it:
# git is already required, so no parser lives here. Setting names are
# section.key, as git spells them. The file is read, never executed.
#
# After rt_init, each setting is in the RT_ variable the table below names,
# along with
#
#   RT_ROOT   the top of the project's repository, which is also the cwd
#   RT_BIN    the directory holding the tools
#   RT_ORG    the owner half of github.repo: org issue fields belong to it
#
# Written for bash 3.2, because that is what macOS ships as /bin/bash.

# Each setting's name in release-tools.ini, and the variable it is read into.
RT_SETTINGS="
github.repo              repo
issues.fixed-field       fixed_field
issues.verified-field    verified_field
issues.unverified-value  unverified_value
issues.target-label      target_label
issues.assignee          assignee
staging.name             staging_name
staging.version-url      staging_version_url
production.name          production_name
production.version-url   production_version_url
deploy.live-marker       live_marker
install.tools-dir        tools_dir
install.hooks-dir        hooks_dir
"

RT_NAME=${RT_NAME:-${0##*/}}

rt_die() {
    echo "$RT_NAME: $*" >&2
    exit 2
}

# rt_help -- print the running tool's opening comment, which is its manual.
rt_help() {
    awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"
}

# rt_setting_var NAME -- print the variable behind setting NAME (section.key),
# or fail if there is no such setting.
rt_setting_var() {
    local want=$1
    set -- $RT_SETTINGS
    while [ $# -ge 2 ] ; do
        [ "$1" = "$want" ] && { printf '%s' "$2"; return 0; }
        shift 2
    done
    return 1
}

# rt_load_config ROOT -- read ROOT/release-tools.ini into the RT_ variables, or stop.
rt_load_config() {
    local root=$1 entry key value var err seen=" " missing="" d
    [ -f "$root/release-tools.ini" ] || rt_die "no release-tools.ini in $root. Every setting is
    required and none has a default: copy release-tools.ini.example from the
    release-tools repository and fill in each line."

    # Read from inside ROOT, so that git names the file the way the person
    # editing it does.
    err=$(cd "$root" && git config -f release-tools.ini --list 2>&1 >/dev/null) ||
        rt_die "${err#fatal: }"

    # One entry per setting, NUL-terminated: the name, a newline, the value.
    # git lowercases the name. A name with no `=` after it has no newline.
    while IFS= read -r -d '' entry ; do
        key=${entry%%$'\n'*}
        var=$(rt_setting_var "$key") || rt_die "release-tools.ini: unknown setting '$key'"
        case "$seen" in
            *" $key "*) rt_die "release-tools.ini: '$key' is set twice" ;;
        esac
        seen="$seen$key "
        case "$entry" in
            *$'\n'*) value=${entry#*$'\n'} ;;
            *) value= ;;
        esac
        [ -n "$value" ] || rt_die "release-tools.ini: '$key' has no value"
        printf -v "RT_$var" '%s' "$value"
    done < <(cd "$root" && git config -f release-tools.ini --list -z)

    set -- $RT_SETTINGS
    while [ $# -ge 2 ] ; do
        case "$seen" in *" $1 "*) ;; *) missing="$missing $1" ;; esac
        shift 2
    done
    [ -z "$missing" ] || rt_die "release-tools.ini is missing:$missing"

    case "$RT_repo" in
        */*/*|/*|*/|*[[:space:]]*) rt_die "release-tools.ini: github.repo must be owner/name, not '$RT_repo'" ;;
        ?*/?*) ;;
        *) rt_die "release-tools.ini: github.repo must be owner/name, not '$RT_repo'" ;;
    esac
    RT_ORG=${RT_repo%%/*}

    for key in install.tools-dir install.hooks-dir ; do
        var=RT_$(rt_setting_var "$key"); d=${!var}
        case "$d" in
            /*|..|../*|*/..|*/../*|*[[:space:]]*)
                rt_die "release-tools.ini: $key must be a folder inside the repository, not '$d'" ;;
        esac
    done
}

# rt_init -- find the tools and their project, cd to it, read its settings.
#
# The project is the repository the tools are installed in, not whichever one
# the shell happens to be in, so running them by path from elsewhere still
# acts on the right repository.
rt_init() {
    RT_BIN=$(cd "$(dirname "$0")" && pwd)
    RT_ROOT=$(git -C "$RT_BIN" rev-parse --show-toplevel 2>/dev/null) \
        || rt_die "$RT_BIN is not inside a git repository"
    cd "$RT_ROOT"
    rt_load_config "$RT_ROOT"
}

# rt_hooks_in_use -- true unless this clone points git's core.hooksPath at a
# folder other than install.hooks-dir. Unset counts as true: a CI runner's clone
# never switches hooks on, and nothing should fail for that. The two are
# compared as real folders, not as text, so a trailing slash, a full path or a
# symlink in either does not matter. Run from the top of the project.
rt_hooks_in_use() {
    local have want
    have=$(git config --path --get core.hooksPath) || return 0
    want=$(cd "$RT_hooks_dir" 2>/dev/null && pwd -P) || return 1
    have=$(cd "$have" 2>/dev/null && pwd -P) || return 1
    [ "$have" = "$want" ]
}

# rt_sha256 FILE -- hex digest; FILE may be - for stdin.
rt_sha256() {
    if command -v sha256sum >/dev/null 2>&1 ; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

# rt_env_name staging|production -- what this project calls that environment.
rt_env_name() {
    case "$1" in
        staging)    printf '%s' "$RT_staging_name" ;;
        production) printf '%s' "$RT_production_name" ;;
        *) rt_die "'$1' is neither staging nor production" ;;
    esac
}

rt_version_url() {
    case "$1" in
        staging)    printf '%s' "$RT_staging_version_url" ;;
        production) printf '%s' "$RT_production_version_url" ;;
        *) rt_die "'$1' is neither staging nor production" ;;
    esac
}

# rt_serving staging|production -- the release that environment reports.
#
# Asked of the site, not of the host: what a server says it started is one
# inference further from the truth than what the site says it is serving, and
# asking the site needs no credentials. The answer is the `version` member of
# the JSON at the configured address, which has to be the release tag itself.
#
# Empty when the site does not answer, predates version reporting, or was built
# from an untagged tree (it then reports "(untagged)"). Those mean different
# things from "the site is down", so the caller decides what each one means.
rt_serving() {
    local url body
    url=$(rt_version_url "$1")
    body=$(curl -fsS -m 20 "$url" 2>/dev/null) || return 0
    printf '%s' "$body" | jq -r '.version // ""' 2>/dev/null | grep -v '^(untagged)$' || true
}

# rt_verified_value ISSUE_JSON -- what the tester recorded in issues.verified-field.
#
# A single_select keeps the option's numeric id in .value and its label in
# .single_select_option.name; a text field keeps the text in .value. Reading the
# label first and falling back to .value handles both, and tostring guards the
# fallback, because join() on a bare number is a jq error rather than an empty
# string, which would read as "not verified" for the wrong reason.
rt_verified_value() {
    printf '%s' "$1" | jq -r --arg f "$RT_verified_field" \
        '[.issue_field_values[]? | select(.issue_field_name==$f)
          | (.single_select_option.name // (.value | tostring) // "")] | join("")' 2>/dev/null || true
}

# rt_short_release VERSION -- the one release-* tag whose version is VERSION.
#
# Matched on the version component, not by prefix, so 1.5.3 finds its own tag
# and not 1.5.30. Two tags for one version means it was cut twice, and that is
# refused rather than guessed.
rt_short_release() {
    local want="${1#release-}" t v hit=""
    while read -r t ; do
        [ -n "$t" ] || continue
        v="${t#release-}"; v="${v%%+*}"
        [ "$v" = "$want" ] || continue
        [ -z "$hit" ] || return 1
        hit="$t"
    done < <(git tag -l 'release-*')
    [ -n "$hit" ] || return 1
    printf '%s' "$hit"
}

# rt_recorded_commit VALUE -- the commit a recorded verification names, or fail.
# What it accepts is WHAT THE FIELD ACCEPTS in issue-gate's opening comment.
rt_recorded_commit() {
    local v="$1" full
    case "$v" in
        ""|"$RT_unverified_value") return 1 ;;
        "short "*) git rev-parse -q --verify "${v#short }^{commit}" 2>/dev/null ;;
        *)
            # An explicit if, not `... && return`: set -e does not fire on the
            # left of an AND list, which is how a failed lookup here would read
            # as a success.
            #
            # show-ref first: rev-parse alone takes any name ending in -g<hash>
            # to be that commit, refs/tags/ in front or not, so a pasted
            # `git describe` would pass as a release.
            if git show-ref -q --verify "refs/tags/$v" &&
               full=$(git rev-parse -q --verify "refs/tags/$v^{commit}" 2>/dev/null) ; then
                printf '%s' "$full"; return 0
            fi
            full=$(rt_short_release "$v") || return 1
            git rev-parse -q --verify "refs/tags/$full^{commit}" 2>/dev/null
            ;;
    esac
}

rt_need() {   # rt_need CMD... -- stop unless each command is installed
    local c
    for c in "$@" ; do
        command -v "$c" >/dev/null 2>&1 || rt_die "$c is not installed"
    done
}

rt_need_gh() {
    rt_need gh jq
    gh auth status >/dev/null 2>&1 || rt_die "gh is not signed in -- run: gh auth login"
}
