# Setting up GitHub

What a project needs on GitHub before the tools work, who can set up each
part, and the workflows a project with sites writes itself. The tools
themselves are installed as the [README](README.md) says.

## At a glance

| What | Who can do it | Needed by |
|---|---|---|
| [A repository owned by an organization](#the-repository) | — | the issue fields |
| [Two issue fields, type text](#the-issue-fields) | an organization owner | `issue-sync`, `issue-gate`, `issue-close`, `target-release` |
| [The "wanted next" label](#the-label) | someone with write access | `target-release` |
| [Write access for whoever checks fixes](#people) | a repository admin | recording *Verified in release* |
| [Actions turned on](#actions) | a repository admin | every workflow |
| [A GitHub App, and its key as a secret](#the-github-app) | an organization owner; a repository admin for the secret | any workflow that runs the issue tools |
| [The deploy and promote workflows](#workflows-a-project-with-sites-writes) | the project | a project with sites |

A library or tool (`deploy.environments = none`) needs the first four. It
needs Actions only for the two installed workflows, and the App only if it
runs the issue tools in a workflow: see [A library or tool](#a-library-or-tool).

## The repository

The fixed and verified records are issue fields, which belong to the account
that owns the repository. Personal accounts have issue fields too, but the
tools look them up through the organization's API, so the repository has to be
owned by an organization. `github.repo` names the repository, and its owner is
the organization that holds the fields.

## The issue fields

Two fields, both type **text**, named exactly as `issues.fixed-field` and
`issues.verified-field` say (for example *Fixed in release* and *Verified in
release*). Text, not single-select: see "The verified field is text, not a
dropdown" in [DECISIONS.md](DECISIONS.md).

An organization owner creates them: the organization's **Settings**, then
**Planning > Issue fields > New field**. A field belongs to the organization
and applies to every repository it owns, so one pair serves all of its
projects. An organization can have 25 fields. Keep the names short: the
tools' messages and the sidebar both show them.

**Pin both fields** to *Issues without a type*, and to each issue type the
organization uses. GitHub shows a field in an issue's sidebar only if it is
pinned to the issue's type or already has a value. `issue-sync` writes both
fields on every fixed issue, but the person checking a fix should not have to
go looking for the field.

A field's **visibility** matters only for a public repository. The default,
*Restricted*, shows the values to organization members and collaborators
only. Choose *Public* if the people who report issues should see which
release fixed them.

## The label

Create the label named in `issues.target-label` in the repository, for
example `target:next`:

    gh label create 'target:next' --description 'Wanted in the next release'

`target-release` stops and says so if it is missing.

## People

**Whoever checks fixes needs write access to the repository.** GitHub lets
only users with push access set an issue field, and *Verified in release* is
how a check is recorded. Without it, the field cannot be changed.

**Whoever runs the tools from a laptop** needs `gh auth login`, write access
to the repository, and git push access for the tags. The scopes `gh` asks for
by default, `repo` and `read:org`, are enough: `read:org` is what lets
`issue-sync` look up the organization's fields.

**`issues.assignee`** has to be someone who can be assigned issues in the
repository: someone with access to it.

## Actions

Turn Actions on in the repository (**Settings > Actions > General**). If the
organization allows only selected actions, allow `actions/checkout`, and
`actions/create-github-app-token` for the App.

The two installed workflows, **Record a fix** and **Auto-assign new issues**,
appear only once they are on the default branch: GitHub runs a manually
started workflow, and one triggered by new issues, only from there. Commit
them with the rest of the install and merge it before expecting the buttons.

Both use the workflow's own `GITHUB_TOKEN`. Record a fix asks for
`contents: write`, to push one tag, and `issues: read`, to check the issue.
Auto-assign asks for `issues: write`.

**Tag rules.** The tools push tags: `release-*` from wherever a release is
cut, and `fixes/*` and `partial/*` from `fixes` or Record a fix. `fixes`
moves a tag when told to (`-f`), and deletes `partial/N` when `fixes/N`
replaces it. If the repository or the organization has rulesets on tags,
they must allow creating all three, and updating and deleting `fixes/*` and
`partial/*`, for people and for GitHub Actions. Nothing pushes to a branch,
so branch protection on `main` does not get in the way.

## The GitHub App

The issue tools read and write the issue fields, and the workflow's own
`GITHUB_TOKEN` cannot: it has no organization permissions. A workflow that
runs `issue-sync`, `issue-gate`, `issue-close` or `target-release` gives them
a token from a GitHub App instead, minted for each run. That is all four, not
only `issue-sync`: the gate and the close read *Verified in release*, and
`target-release` reads *Fixed in release*.

An organization owner registers it: the organization's **Settings >
Developer settings > GitHub Apps > New GitHub App**.

- Any name and homepage URL. No webhook: clear **Active** under Webhook.
- **Repository permissions:** Issues, *Read and write*. Metadata, *Read-only*,
  is added by itself.
- **Organization permissions:** Issue Fields, *Read-only*.
- **Where can this GitHub App be installed:** only on this account.

Nothing more. Anyone with write access can push a branch whose workflow
prints a secret, so what the key can do, any writer can do. The tools only
look the fields up, which is the read permission. Setting a field's value on
an issue, like setting its milestone, comes under Issues. *Read and write* on
Issue Fields would also let the key change or delete the organization's field
definitions, for every repository at once. The release tag is pushed with the
workflow's own `GITHUB_TOKEN`, so the App needs no `contents` permission
either.

Then:

1. **Generate a private key** on the App's page, and **install** the App on
   the organization, for the repositories that use the tools.
2. In each repository, or once for the organization, store the private key
   as an Actions **secret**, say `RELEASE_TOOLS_APP_KEY`, and the App's
   **Client ID** as a **variable**, say `RELEASE_TOOLS_APP_CLIENT_ID`. The
   client ID is not secret.
3. Mint the token at the start of each job that needs it:

```yaml
      - name: Token for the issue tools
        id: app
        uses: actions/create-github-app-token@v3
        with:
          client-id: ${{ vars.RELEASE_TOOLS_APP_CLIENT_ID }}
          private-key: ${{ secrets.RELEASE_TOOLS_APP_KEY }}
          owner: ${{ github.repository_owner }}
```

and give it to each step that runs an issue tool as `GH_TOKEN: ${{
steps.app.outputs.token }}`.

**`owner:` is required.** Without it the action mints a token scoped to the
repository, which lacks the organization permission. `issue-sync` then fails
on the organization's fields in a way that looks like a broken App.

## Workflows a project with sites writes

The deploy and the promotion are each project's own, so release-tools does
not install them. What they must do around the deploy, and in what order, is
the same everywhere. Below are the two, with your own build and deploy as
`make deploy-staging` and `make promote`.

**Both workflows share one concurrency group.** A promotion checks the build
staging is serving, then puts staging's build on production. A deploy that
finished between the two would put a build on production that nobody
checked. In one group, a deploy waits for a promotion to finish, and the
other way round. `queue: max` keeps every waiting run: without it a group
holds one waiting run, and a newer one cancels it.

### Deploy staging

In this order:

1. **Check out `main`, with every commit and tag.** `main` by name, because a
   manually started workflow can be started from any branch. All the history,
   because the tools work out versions and releases from the tags.
2. **Cut the release, or insist there is one.** `mkversion repo-tag-patch`
   (or `-minor`, `-major`) tags `main` and pushes the tag. To deploy again
   what is already released, `mkversion verify-tag` refuses a commit with no
   release tag.
3. **`issue-sync`, before the build.** It needs the release to exist, and the
   tracker should name the release before anyone starts checking it on
   staging.
4. **Build once, then deploy.** After the tag, so the build info carries it:
   `mkversion buildinfo-make-json` writes what the site serves at
   `staging.version-url`, and a build from an untagged commit reports
   `(untagged)`, which `issue-gate` will not promote.
5. **Print `deploy.live-marker` only once the new version is answering.**
   `ci-explain` reads it to say whether staging changed.

```yaml
name: Deploy staging

on:
  workflow_dispatch:
    inputs:
      bump:
        description: "patch, minor or major ships what is on main; none deploys again what is already released"
        type: choice
        default: none
        options: [patch, minor, major, none]

# Shared with Promote production, so neither runs while the other does.
# Never cancelled halfway, and nothing waiting is dropped.
concurrency:
  group: deploy-and-promote
  cancel-in-progress: false
  queue: max

permissions:
  contents: write   # mkversion pushes the release tag
  issues: read      # the App's token carries the issue writes

jobs:
  deploy:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
        with:
          ref: main
          fetch-depth: 0
          fetch-tags: true

      - name: Token for the issue tools
        id: app
        uses: actions/create-github-app-token@v3
        with:
          client-id: ${{ vars.RELEASE_TOOLS_APP_CLIENT_ID }}
          private-key: ${{ secrets.RELEASE_TOOLS_APP_KEY }}
          owner: ${{ github.repository_owner }}

      - name: Cut the release
        env:
          BUMP: ${{ inputs.bump }}
        run: |
          if [ "$BUMP" = none ] ; then
              release-tools/mkversion verify-tag
          else
              release-tools/mkversion "repo-tag-$BUMP"
          fi

      - name: File the fixes under it
        env:
          GH_TOKEN: ${{ steps.app.outputs.token }}
        run: release-tools/issue-sync

      - name: Build and deploy
        id: deploy
        env:
          GH_TOKEN: ${{ steps.app.outputs.token }}
        run: |
          set -o pipefail
          make deploy-staging 2>&1 | tee "$RUNNER_TEMP/deploy.log"
          release-tools/target-release check || true   # advisory

      - name: Why it stopped
        if: failure() && steps.deploy.conclusion == 'failure'
        run: release-tools/ci-explain "$RUNNER_TEMP/deploy.log" staging "Build and deploy"
```

### Promote production

In this order:

1. **Check out `main`, with every commit and tag**, as for the deploy.
2. **Note what staging and production serve, first.** Staging's release is
   the one the gate is about to check. Production's is gone after the swap,
   and it is the lower end of the window the last step needs.
3. **`issue-gate`**, unless the person promoting has chosen to skip it, for a
   hotfix or when the gate itself is broken. It asks staging and production
   what they serve and refuses unless every fix between them is verified.
4. **Refuse if staging has changed since step 2.** The shared group keeps
   this project's own deploy workflow out, but not a deploy from anywhere
   else.
5. **Promote the build staging runs.** Production never gets a build of its
   own.
6. **`target-release clear` and `issue-close`, with `--since` production's
   previous release and the release staging served.** Not production read
   again after the swap: it may not have switched yet. Both are advisory: a
   failure there leaves a label or an open issue, not a bad deploy.

```yaml
name: Promote production

on:
  workflow_dispatch:
    inputs:
      allow_unverified:
        description: "Skip the gate: a hotfix, or the gate itself is broken"
        type: boolean
        default: false

# Shared with Deploy staging: see above.
concurrency:
  group: deploy-and-promote
  cancel-in-progress: false
  queue: max

permissions:
  contents: read
  issues: read      # the App's token carries the issue writes

jobs:
  promote:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
        with:
          ref: main
          fetch-depth: 0
          fetch-tags: true

      - name: Token for the issue tools
        id: app
        uses: actions/create-github-app-token@v3
        with:
          client-id: ${{ vars.RELEASE_TOOLS_APP_CLIENT_ID }}
          private-key: ${{ secrets.RELEASE_TOOLS_APP_KEY }}
          owner: ${{ github.repository_owner }}

      - name: Promote
        id: promote
        env:
          GH_TOKEN: ${{ steps.app.outputs.token }}
          ALLOW_UNVERIFIED: ${{ inputs.allow_unverified }}
        run: |
          set -o pipefail
          {
              rel=$(release-tools/release-tools serving staging)
              prev=$(release-tools/release-tools serving production)
              [ "$ALLOW_UNVERIFIED" = true ] || release-tools/issue-gate
              now=$(release-tools/release-tools serving staging)
              if [ "$now" != "$rel" ] ; then
                  echo "Staging changed from $rel to $now while the gate ran. Nothing was promoted."
                  exit 1
              fi
              make promote
              if [ -n "$prev" ] ; then
                  release-tools/target-release clear --since "$prev" "$rel" || true
                  release-tools/issue-close --since "$prev" "$rel" || true
              else
                  echo "Could not read what production served before. Run by hand:"
                  echo "  release-tools/issue-close --since <that release> $rel"
              fi
          } 2>&1 | tee "$RUNNER_TEMP/promote.log"

      - name: Why it stopped
        if: failure() && steps.promote.conclusion == 'failure'
        run: release-tools/ci-explain "$RUNNER_TEMP/promote.log" production "Promote"
```

A text input the person has to fill in with the release staging serves,
checked against `release-tools serving staging` before anything else, is
worth adding: a promotion started from the wrong tab then fails instead.

### Both

- **One concurrency group for both**, with `cancel-in-progress: false` and
  `queue: max`: a deploy stopped halfway is worse than a queue, and a deploy
  during a promotion can put an unchecked build on production.
- **`set -o pipefail` before `tee`.** A step with no `shell:` runs under
  `bash -e`, without `pipefail`, so without it the step's result is `tee`'s,
  and every failure reads as a success.
- **`ci-explain` on failure**, with the log the step saved and, as its
  second argument, `staging.name` or `production.name`.
- **Keep the checkout clean.** `mkversion` and `issue-sync` refuse a tree
  with changes, and untracked files count. Anything the job writes goes
  under `$RUNNER_TEMP`, or in a folder the project's `.gitignore` covers.

## A library or tool

A project with `deploy.environments = none` has no deploy or promotion to
write. A release is cut where someone runs `mkversion repo-tag-patch` and then
`issue-sync`; once a fix has been checked in a project that uses the release,
`issue-close` closes its issue. All of that runs from a laptop with `gh auth
login`, and needs no App.

To cut releases from a button instead, use the deploy workflow above with
the build and deploy steps left out: checkout, the App's token, `mkversion`,
`issue-sync`.
