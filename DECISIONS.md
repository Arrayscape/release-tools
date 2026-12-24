# Why these tools work the way they do

Each section is a rule the tools enforce and the reason for it. Most were
learned by getting it wrong first, on a live site.

## A tag, not the commit message, records what fixed an issue

"This fixes #23" is usually only true once the change has been built and looked
at. Written in a commit message, it is asserted before anyone knows, and
correcting it means rewriting history. A tag — `fixes/23` — is made when it is
known, and moved or deleted when it was wrong.

The tags are then the one record everything else is derived from: which release
contains a fix is `git describe --contains`, and which fixes a release contains
is `git tag --merged`. Nothing has to be remembered.

The weak point is that a tag names a commit. Amend or rebase that commit and
the tag points at one nothing contains any more: the fix drops out of every
release and nothing reports an error. So `fixes` refuses a commit that is not
on the remote yet, which makes it immutable in practice.

`fixes` also prints the issue title next to the commit subject and asks before
tagging. Validation can show the issue number exists; only reading the two
together shows it is the right one, and only before the tag is pushed.

## Commit messages may not close issues

GitHub closes an issue as soon as a commit saying "Closes #12" reaches the
default branch, and there is no setting anywhere to turn that off. Closed then
means "somebody wrote some code" — the issue reads as done before the change is
released, deployed or seen. The only control is the words, so the `commit-msg`
hook refuses them, and `pre-push` refuses them again for commits made before
the hooks were enabled, since the close happens at push. Both accept `See #12`
and `refs #12`, which link without closing. `--no-verify` bypasses both, on
purpose: a hook should not trap someone who knows what they are doing.

## The commit's author is the person who decided the change

When an AI assistant does the typing, the commit is still the work of the
person directing it; the assistant's part goes in a `Co-Authored-By:` trailer.
The author field is what history attributes, what `git log --author` finds, and
what someone reading the repository later uses to work out who to ask. A cloud
environment typically sets the assistant's identity by default, and a sandbox
gets a fresh clone each session, so the `pre-commit` and `pre-push` hooks refuse
commits authored as the assistant rather than relying on anyone to remember.
They recognise Claude by its `@anthropic.com` address; a name alone is not
enough, since people are called Claude too.

## `partial/` is not `fixes/`

Some issues have real work ship while the issue stays open, waiting on a
decision that is not code. The release contains that work, but the issue is not
finished, and a promotion must not close it. `fixes --partial` tags it
`partial/N`: it is filed under the release like any fix, never closed by
`issue-close`, and never counted as satisfying a "wanted next" label. When the
issue is finished, `fixes N` supersedes it.

## The tracker is a projection of the tags

`issue-sync` copies onto each issue the release that first contains its fix,
and files it under a milestone named for that release. It is one-way: nothing
written on the issue feeds back. The milestones are generated, never kept by
hand, because hand-kept milestones drift from what actually shipped.

It asks about every fix every time, rather than walking the range since the
previous release. A range walk stamps an issue only if a sync happens to run
during the exact release that contains it, so a skipped sync loses issues for
good; asking per fix backfills them, and a second run changes nothing. That is
what makes it safe to require before every deploy, and `--check` runs the same
code with the writes turned off, so it cannot disagree with a real run.

GitHub does not display an issue field with no value, so the verified field
would be invisible on exactly the issues someone has to fill it in on.
`issue-sync` seeds it with `issues.unverified-value`, which never resolves to a
build and so is never mistaken for a sign-off. A value someone has set is never
overwritten.

## A verification names a build

The tester records which build they checked, not a checkbox. A "verified"
label cannot say which build was looked at, so it survives into releases that
changed the very thing it was about. A recorded build can be compared with the
fix: the gate accepts it if, and only if, that build contains the fix's commit.

That is containment, not equality with what staging serves now. Checking a fix
in release A and then shipping B for unrelated work does not make the check
wrong; requiring equality would demand every fix be re-checked whenever
anything ships. If the fix itself is redone, its tag moves to a new commit, the
old build no longer contains it, and the check stops counting by itself.

## The verified field is text, not a dropdown

A dropdown of releases looks friendlier, and it fails: GitHub caps a
single-select field at 100 options, and a project releasing several times a day
reaches that in weeks. When it does, adding the next option fails, `issue-sync`
fails, and with it every deploy. Deleting old options does not help when the
list is rebuilt from the tags on each run, and the field's type cannot be
changed in place — it is create-only, so converting means a new field and a
careful migration of every recorded value.

So the field is text and the value is typed. To make typing it bearable, a bare
version (`1.4.1`) or `release-1.4.1` is accepted as well as the full tag, matched
against each tag's version component rather than by prefix, so `1.4.1` can
never find `1.4.10`. Anything that does not resolve is reported back verbatim,
so a typo reads as a typo rather than as "not verified". `issue-sync` refuses
to run if the field is ever a dropdown again.

## The gate asks the site, and asks about each fix

`issue-gate` learns what staging and production are serving by asking each
site, at its version address, rather than asking the host what it started. That
is one step closer to what visitors see, and it needs no credentials. A site
built from an untagged tree reports `(untagged)` and is treated as not
reporting a release: the gate cannot say what is in it, so it does not pass it.

What such a build is goes in a separate member, `describe`, for people: the
nearest release, the commits since it, the commit and `-dirty`, as
`git describe` writes it. It is not the version, because git resolves a name
ending in `-g<hash>` to that commit even with `refs/tags/` in front: a tool
asking git whether the version is a tag would be told yes, and the gate would
pass an unreleased build again. For the same reason every tool asks
`git show-ref` whether a tag exists, never `git rev-parse`.

The fixes it asks about are those in the release staging serves and not in the
one production serves. With no production release to compare against, it
treats every fix as new rather than none.

## The promotion closes the issue

Two facts make a fix finished: somebody checked it, and it is live. Only the
tester can say the first, so that is all they are asked to record. Asking them
to close the issue as well means asking them to mark something done while it is
still only on staging — which is not what "closed" means to anyone outside the
repository — and in practice issues sat verified and open.

So `issue-close` closes an issue when the promotion puts its fix live, and only
if its verification covers the fix: the gate can be skipped in an emergency,
and a hurried promotion must not close something nobody checked. `closed` then
means live and checked. The gate asks only about the verification; asking for
the issue to be closed before promoting would be a circle.

`issue-close` and `target-release clear` both work on a window: in the release
production now serves and not in the one it served before. "Is this fix in
production" is true forever once true, so without the lower bound every
promotion would sweep up every issue ever fixed.

## A library or tool has no sites

Not every project deploys. A library or a tool — this repository is one — is
installed by other projects, and its release is live as soon as its tag is
pushed: anyone can install it. Its fixes are checked afterwards, in a project
that uses the release. The questions are the same — which release has the
fix, has anyone checked it, is the issue done — but every tool that answered
them began by asking a staging or production site, and there is none.

So `deploy.environments` says which kind of project it is: `staging
production`, or `none`. It is a setting rather than something read from the
site settings being left out, because a missing setting is otherwise always a
mistake, and the tools say so. With `none`, the settings for sites are not
merely unused but refused: they would sit in the file unread, like a misspelt
one.

With no two sites to compare, there is no window, so the issue's own state
takes its place: `issue-gate` asks about every open issue whose fix is in a
release, and `issue-close` closes each one whose check covers its fix. The
order is reversed from a site's, where checking comes before going live; here
going live comes first and the check is the last thing to happen, so it is
what the close follows. Closed still means live and checked.

A window was also what kept a promotion from closing an issue reopened since
its first fix: it was outside the window. Asking only about open issues has no
such guard, and a reopened issue's old tag and old check would close it again
on the next run. So both tools leave a reopened issue to a person. The tags are
lightweight and carry no date, so whether its fix came before or after the
reopening is not something the tools can tell.

`target-release clear` needs a window too, and here one is easy to find:
every release is live as soon as it is tagged, so the window is the release
just cut and the one before it in its history.

## "Wanted next" is a label

What someone wants in the next release is a third fact, separate from what
shipped and what was checked, and it comes from people rather than from the
repository. It cannot be a milestone, because those are generated. It was tried
as an issue field, and failed for the reason above: a field with no value does
not display, there is no default value anywhere in GitHub's API, so every issue
needs a placeholder written onto it, and the next issue filed has none. A
label's absence is its own placeholder.

`target-release` filters issues by label itself rather than through the API's
`labels=` parameter, which is served from an index that lags behind writes by
seconds — enough for `check` to report "everything asked for is in this
release" while missing an ask made a moment before.

## mkversion: one tag prefix, a clean tree to tag, one tag pushed

Every tool matches `release-*`, so the prefix is fixed rather than a setting
that could disagree with them.

The stamp is the time the tag was cut, in UTC, and ends in `Z` to say so:
`release-1.4.1+2026-09-24-22-17-12Z`. It used to be the local time of whichever
machine cut the tag, with no zone, so a project releasing from both CI and a
laptop got stamps hours apart, and a later release could carry an earlier stamp.
Tags cut before the change keep their local stamps. No tool reads the stamp: the
version identifies a release.

Cutting a release requires a clean tree, because the tag is pushed at once and
would otherwise name a commit that does not contain the work still sitting in
the editor. Only tagging requires it: the version and build-info generators
must run on a dirty tree, or a local build could never be made, and the
build-info `dirty` field could never be true.

It pushes the one tag it made, not every local tag. A stale local tag — one
since moved on the remote — would otherwise fail the release for a reason
unrelated to it.

A commit is a release only if a release tag points at it. `verify-tag` and the
build info ask exactly that. Git's easier questions — which release contains
this commit, which release came before it — have an answer for nearly every
commit, so asking them let an unreleased commit pass as its neighbor. Only
`version-make-*` uses the nearest earlier release, because every local build
needs some version. Two release tags on one commit fail `verify-tag`, since
nothing says which of them a build is.

A version is cut once. Testers type versions without the timestamp, and
`issue-gate` refuses one that matches two tags. So `repo-tag-*` refuses a
version that already exists, on origin as well as in the clone, since the other
one was most likely cut somewhere else. It counts up from the highest release
the commit contains, not the nearest, which after a hotfix is merged back is the
hotfix. And it refuses a commit that is already in a later release. A hotfix to
an old release is a new commit on a branch from it, and is tagged as usual.

## ci-explain says whether the site changed, first

A failed run's own annotation is "Process completed with exit code 2", and the
line that mattered is usually hundreds of lines up in a collapsed step. The
person who sees it first wants to know whether the site is broken, and the
answer is usually no: a deploy should swap only after the new version passes its
checks. So `ci-explain` answers that first, from whether the log contains
`deploy.live-marker` — printed by the deploy only once the new version has
answered a real request — and then lists the `[FAIL]` lines, or the log's last
lines when there are none.

It runs only after something has already failed, so it never fails itself: a
missing log, an unreadable settings file or an unfamiliar shape means no
explanation, not a second error.

## Record a fix is a button

From a laptop, `fixes` pushes the tag itself. A Claude Code session on the web
reaches GitHub through a proxy that allows branch pushes and refuses tag pushes
with a bare HTTP 403, so someone working there could commit and deploy but not
record what they had fixed. A workflow runs `fixes` on a runner, which has no
such limit. It runs the tool rather than reimplementing it in YAML, so the
checks are the same, and it is its own button so that a mistyped issue number
fails in seconds rather than minutes into a build — and so that it can repair a
fix that shipped untagged, which the next deploy's sync then picks up.

## One settings file, every setting required

Everything that differs between projects is in `release-tools.ini`, and nothing
has a default. A default is a value nobody chose: the tools were first written
for one project, and a default that quietly pointed a second project at the
first one's repository or website would do real damage while looking like it
worked. A missing, empty, repeated or unknown setting stops the tool and names
the setting, so a typo cannot sit there unread.

The file is INI as git writes its own config, and the tools read it with
`git config -f`. A format of our own would need a parser of our own and its
own description of what is allowed; this one is already documented, already
installed wherever the tools run, and familiar to anyone who has edited a
`.gitconfig`. Its two surprises are git's: names use `-`, never `_`, and an
unquoted `#` or `;` starts a comment anywhere on a line, so a value containing
either is quoted. git's reader also ignores `-c` and `GIT_CONFIG_*` overrides
and does not follow includes when given a file, so what is in the file is all
the tools see.

The file is read, never executed. A settings file that was sourced as shell
would run whatever it contained, on a runner holding a token.

The one exception to "every setting required" is a library or tool, which sets
`deploy.environments = none` and leaves out the settings for sites. It still
says so in a setting, so a missing setting is still always a mistake.

## Copies, installed at a version, checked for edits

Each project carries the tools it runs, installed by `install` from a tagged
release. Not a submodule, and nothing fetched at run time: a fresh clone, a
cloud session and a CI runner then need nothing else, and a build never depends
on another repository being reachable. The workflows are installed the same way
rather than called across repositories, so a project pins one version of
everything, and an organization does not have to allow workflows from outside
itself.

Copies drift, which is how this repository started: two projects' versions of
one tool had already diverged. So `install` records a digest of every file, and
`release-tools check` fails when a copy has been edited in place. The fix is
always to change the tool here and install it again.

The few settings a file cannot read at run time — a hook should never fail
because the settings file is broken, and a workflow should not need it to know
who to assign — are written into the files as they are installed, and `check`
also fails when one of those settings has changed since.

## One folder, apart from what GitHub decides

The example settings, and the tests, put the tools, their hooks and the
manifest in one folder, `release-tools/`. Nothing in it is the project's to
edit, so that rule needs no list: an installed file can be told by where it
is. The first project to use these tools had them among more than a hundred
scripts of its own, plus a hooks folder, and only the manifest could tell which
were which.

Two files cannot be in it. The workflows, because GitHub runs only what is
directly in `.github/workflows`; they are in the manifest, and `check` covers
them. And `release-tools.ini`: it is the one file the project writes, so it
does not belong in a folder whose rule is not to edit anything in it, and
`install` has to read it before it knows where the folder is.

The two settings stay, so a project can put the tools elsewhere, and moving
them is install's job: it finds the previous manifest wherever it is and
removes what it lists, so no copies stay behind looking installed. A move
leaves every existing clone pointing git at the old hooks folder, though, and
git runs no hooks at all, silently, when that folder has gone. So `check` also
fails on a clone whose `core.hooksPath` names any other folder, which is when
someone next runs lint there. A clone that never switched hooks on, such as a
CI runner's, is not asked.

## Released with its own mkversion

This repository's releases are tagged by its own `mkversion repo-tag-*`, the
same way a project's are, and its issues are kept by its own tools, with
`deploy.environments = none`. The tagging path then runs on every release of the
tools, not only in the tests, and the version a project pins has the same form
as the releases it makes itself: `release-X.Y.Z+<date and time>`, not `vX.Y.Z`.
While the major version is 0, any release may change a setting or a command.

## What is not gated

Two gaps, stated rather than hidden. A release with no `fixes/` tags in it has
nothing to verify and passes the gate at once — including a release that
changes the deploy itself. And the person who records a verification can be the
person who promotes: the gate checks that someone looked, not that two people
did.
