# release-tools

Bookkeeping for a project that builds each release once, checks it on a staging
environment, and then puts that same build on production — with GitHub issues
as the record of what was fixed, which release it shipped in, and who checked
it.

The deploy and the promotion themselves are each project's own: a container on
a server, a Cloud Run service, anything. These tools are what goes around them,
so that "is this issue fixed?" has an answer nobody has to remember.

A library or tool, which other projects install and which has no site of its
own, uses them too: its releases are published by their tags, and its fixes
are checked in a project that uses it. This repository is one.

## How it fits together

1. **Every change has an issue.** Commits link to it with `See #12`. The git
   hooks refuse `Fixes #12` and the other closing keywords, because GitHub would
   close the issue the moment the commit reached the default branch, before
   anything was built.
2. **When a commit finishes an issue, it is tagged.** `fixes 12` tags it
   `fixes/12`; `fixes --partial 12` tags work that shipped while the issue
   stays open. From a browser session, the **Record a fix** button does the
   same thing.
3. **Deploying to staging cuts a release.** `mkversion repo-tag-patch` tags
   the commit `release-1.4.1+<UTC timestamp>Z`; `issue-sync` writes that release
   into each fixed issue's *Fixed in release* field and files it under a
   milestone for the release; then the project builds once and deploys.
4. **A person checks each fix on staging** and types the build they checked
   into the issue's *Verified in release* field. Nobody sets it for them.
5. **Promoting asks first.** `issue-gate` refuses unless every fix in the
   release staging serves records a verification against a build containing
   it. Production then gets the build staging runs. Afterwards `issue-close`
   closes the issues that just went live, so *closed* means live and checked,
   and `target-release clear` takes the "wanted next" label off them.

A library or tool sets `deploy.environments = none`. Steps 1 and 2 are the
same. Cutting a release publishes it: `mkversion repo-tag-patch`, then
`issue-sync`. A person checks each fix in a project that uses the release and
records the release they checked in *Verified in release*. `issue-gate` lists
every open issue whose fix is in a release and says whether it is verified,
and `issue-close` closes the verified ones: with no promotion to wait for,
*closed* still means released and checked.

Why each step is the way it is: [DECISIONS.md](DECISIONS.md).

## What is here

| Tool | Does |
|---|---|
| `fixes` | Tag the commit that fixes an issue, after checking the issue exists and the commit is pushed |
| `mkversion` | Cut and push a release tag; write version and build-info files |
| `issue-sync` | Copy which release each fix is in onto the issues, and file per-release milestones |
| `issue-gate` | Report whether every fix on staging (for a library, every released fix of an open issue) has been verified; non-zero if not |
| `issue-close` | Close the issues whose fixes are live and verified |
| `target-release` | List, check and clear the "wanted in the next release" label |
| `ci-explain` | Turn a failed run's log into one plain annotation and summary, starting with whether the site changed |
| `release-tools` | Read a setting, ask what an environment serves, check the installation |
| hooks: `commit-msg`, `pre-commit`, `pre-push` | Refuse closing keywords, and commits authored as Claude (an `@anthropic.com` address) |
| workflows: Record a fix, Auto-assign | The tag button, and assigning new unassigned issues for triage |

Each tool's opening comment is its manual: `<tool> --help` prints it.

## Installing

You need bash 3.2 or later, git, jq, curl, and the GitHub CLI (`gh`), signed in.

1. Copy [`release-tools.ini.example`](release-tools.ini.example) to
   `release-tools.ini` at the top of your repository and fill in every empty
   setting. There are no defaults; a tool that finds a setting missing, empty,
   misspelt or repeated stops and names it. The file is INI as git writes its
   own config, and `git config -f release-tools.ini --list` shows exactly what
   the tools will read. The example already names the two folders, for the
   layout below; keep them unless you have a reason not to.
2. From a checkout of this repository at a release tag:

       git clone https://github.com/Arrayscape/release-tools
       cd release-tools
       git tag -l 'release-*'          # the releases
       git checkout release-X.Y.Z+…    # the one you want
       ./install /path/to/your/project

   That copies the tools into `<install.tools-dir>`, the hooks into
   `<install.hooks-dir>` and the workflows into `.github/workflows`, and
   writes `<install.tools-dir>/release-tools.manifest`: the version, and a
   digest of every file.
3. Commit the installed files and `release-tools.ini` in your project, and
   merge them to the default branch: GitHub shows the two workflows only from
   there. [GITHUB.md](GITHUB.md) has the rest of what GitHub needs.
4. Enable the hooks once per clone:
   `git config core.hooksPath release-tools/hooks`.
5. Run `release-tools/release-tools check` as part of your project's lint. It
   fails if an installed file has been edited, if a setting that was written
   into the files has changed since the install, or if this clone's hooks
   point somewhere other than the installed ones.

With the example's settings, your project then has:

```
release-tools.ini               yours: the settings, the one file you edit
release-tools/                  installed: never edit anything in here
    fixes, mkversion, …         the tools
    release-tools-lib.sh        what they share
    hooks/                      commit-msg, pre-commit, pre-push
    release-tools.manifest      the version, and every installed file's digest
.github/workflows/
    record-fix.yml              installed too, and in the manifest: GitHub
    auto-assign.yml             reads workflows from this folder only
```

So the tools are `release-tools/fixes 12`, `release-tools/mkversion
repo-tag-patch`, and so on.

To update, install again from a newer tag. Versions follow semantic
versioning, and while the major version is 0 any release may change a setting
or a command, so read what changed before updating. A Makefile target keeps
the version in one place:

```make
# A release tag of the release-tools repository.
RELEASE_TOOLS_VERSION := release-X.Y.Z+YYYY-MM-DD-HH-MM-SSZ
RELEASE_TOOLS_REPO    ?= https://github.com/Arrayscape/release-tools.git

release-tools:
	@tmp=$$(mktemp -d) || exit 1; \
	 git -c advice.detachedHead=false clone -q --depth 1 \
	     --branch '$(RELEASE_TOOLS_VERSION)' '$(RELEASE_TOOLS_REPO)' "$$tmp" \
	   && "$$tmp/install" . ; rc=$$?; \
	 [ -d "$$tmp" ] && rm -rf "$$tmp"; \
	 exit $$rc
```

Keep the comment off the version's line: make keeps the spaces before a
trailing comment as part of the value.

The tools are copies rather than a submodule or a fetch at run time, so a
fresh clone, a cloud session and a CI runner need nothing else. Change a tool
here and install it again; never edit the copy.

To move the tools, change `install.tools-dir` and `install.hooks-dir` and
install again. Install finds the previous manifest wherever it was and removes
the copies it lists, along with any folder that leaves empty. Then run
`git config core.hooksPath` with the new hooks folder in every clone: until a
clone does, git finds no hooks where it was told to look and runs none, and
`check` fails there to say so.

## Settings

All in `release-tools.ini`, all required, except that a library or tool
(`deploy.environments = none`) leaves out the ones marked "sites": nothing
reads them, so a tool that finds one stops. The example file explains each one.
Names are `section.key`, as git spells them, and `release-tools config NAME`
prints one for a Makefile or workflow.

| Setting | Used by |
|---|---|
| `github.repo` | the GitHub repository, `owner/name`; its owner holds the issue fields |
| `issues.fixed-field`, `issues.verified-field` | organization issue fields, both type text |
| `issues.unverified-value` | what `issue-sync` seeds into `issues.verified-field` so it shows |
| `issues.target-label` | `target-release` |
| `deploy.environments` | `staging production` for a site, `none` for a library or tool |
| `staging.name`, `production.name` | sites: messages and button names |
| `staging.version-url`, `production.version-url` | sites: where each environment reports what it serves |
| `deploy.live-marker` | sites: `ci-explain`, the line a deploy prints once the new version is serving |
| `issues.assignee` | Auto-assign |
| `install.tools-dir`, `install.hooks-dir` | `install` |

## What GitHub needs

[GITHUB.md](GITHUB.md) has the steps, who can take each one, and the deploy
and promote workflows a project with sites writes itself. In short:

- **A repository owned by an organization**, with **two organization issue
  fields, both type text**, named as `issues.fixed-field` and
  `issues.verified-field`, pinned so they show. Not a dropdown — see
  DECISIONS.md.
- **The label** named as `issues.target-label`.
- **Write access for whoever checks fixes**: GitHub lets only them set an
  issue field.
- **Actions turned on**, and the two installed workflows on the default
  branch.
- **A GitHub App** whose token a workflow gives `issue-sync`, `issue-gate`,
  `issue-close` and `target-release`. The workflow's own `GITHUB_TOKEN` has no
  organization permissions, so it cannot read the fields.

## What each environment must serve

For a project with sites, at `staging.version-url` and
`production.version-url`, JSON whose `version` is the release tag the running
build was made from:

```json
{"version": "release-1.4.1+2026-09-24-22-17-12Z", "describe": "…", "commit": "…", "dirty": false}
```

Only `version` is read. `mkversion buildinfo-make-json FILE` writes such a file
at build time. A build from a commit with no release tag on it reports
`(untagged)`, whatever releases come before or after it, and the tools treat
that as "not reporting a release".

Its `describe` says what a build is, for people: the nearest release, the
commits since it, the commit and `-dirty`, as
`release-1.4.1+2026-09-24-22-17-12Z-3-g1a2b3c4-dirty`. No tool reads it. git
takes a name ending in `-g<hash>` to be that commit, so the tools check that a
tag exists with `git show-ref`, which does not do that.

## Developing

`tests/run` runs every test. On a Mac that means bash 3.2 and the BSD tools,
the oldest the tools support. `tests/in-docker` runs the same tests on Debian,
in a throwaway Docker container, for Linux, the GNU tools and a current bash,
and leaves nothing behind in Docker. The tests never touch the network;
`tests/in-docker` cuts the container off before running them.

This repository is released the way it releases a project: on `main`, clean
and pushed, `bin/mkversion repo-tag-patch` (or `-minor`, `-major`) tags it
`release-X.Y.Z+<date and time in UTC>Z` and pushes that one tag. `install` refuses to
install from anything but such a tag unless given `--unreleased`.

Its issues are kept the same way, by the tools in `bin/`, as a tool's:
its `release-tools.ini` sets `deploy.environments = none`. So `bin/fixes 12`
records a fix, `bin/issue-sync` files it after a release, and once it has been
checked in a project using that release, `bin/issue-close` closes it.

## License

MIT — see [LICENSE](LICENSE).
