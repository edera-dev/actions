# Advisory review

Two advisory checks for pull requests, shared by every repository that opts in:

- **PR review** reads the diff for serious defects, supply-chain changes,
  work quietly skipped, and tests that do not test anything.
- **Test coverage** asks whether the checks that exist would fail if the change
  were wrong, and names the one that is missing if they would not.

Both post into a single comment-only review on the pull request, one section
each, updated in place on every push. Neither can approve a pull request,
request changes on one, or turn one red.

## How it runs

`.github/workflows/advisory-review.yml` is a reusable workflow. Each check runs
as two jobs:

- `review` runs the model. Its token can read the repository and the pull
  request and nothing else, and it passes that token to the action explicitly,
  because without one the action exchanges the identity token for an app token
  with contents, pull request and issue write. The model writes its section to
  a file, which is handed over as an artifact.
- `publish` runs no model. It takes the section as data and posts it through
  `post-pr-review.sh`, which fixes the review event to `COMMENT`, keeps the
  other check's section, stamps each section with the commit it reviewed, and
  refuses a body that contains review markers or anything shaped like a
  credential.

The split means text anyone can leave on a public pull request never reaches a
model that holds a token able to write to it. The model can still read its own
environment, so a repository whose cloud federation trusts identity tokens
from pull request runs should scope that trust to specific workflows. The
review job blocks network egress except to GitHub, the model's API and the
action's installer, and the model has no web fetch or search tools.

A reusable workflow gets none of its own repository's files, so both jobs read
`job_workflow_ref` from their identity token and fetch `advisory-review/` from
exactly the commit they were called at.

The repository's own review files (the focus file, the test-layers file and
the instructions file) are read from the pull request's base commit, not from
its head, and the model session loads no project instruction, settings or
hook files from the checkout. A pull request that edits any of them is
reviewed under the versions it started from, so it cannot rewrite the
instructions its own review follows.

The review is skipped for fork pull requests, drafts, and events a bot
triggered. If the review was set up to run and produced nothing, the section
says so and links the run log; if the repository has not set the identifiers,
nothing is posted at all.

## Opting a repository in

1. Add `.github/workflows/pr-review.yml`:

   ```yaml
   name: PR review

   on:
     pull_request:
       types: [opened, synchronize, ready_for_review]
       branches: [main]

   permissions:
     contents: read

   concurrency:
     group: pr-review-${{ github.event.pull_request.number }}
     cancel-in-progress: true

   jobs:
     suggestions:
       uses: edera-dev/actions/.github/workflows/advisory-review.yml@<commit>
       permissions:
         contents: read
         pull-requests: write
         id-token: write
       with:
         check: pr-review-suggestions
         federation-rule-id: ${{ vars.PR_REVIEW_FEDERATION_RULE_ID }}
         organization-id: ${{ vars.PR_REVIEW_ORGANIZATION_ID }}
         service-account-id: ${{ vars.PR_REVIEW_SERVICE_ACCOUNT_ID }}
         workspace-id: ${{ vars.PR_REVIEW_WORKSPACE_ID }}

     coverage:
       # the same, with check: pr-test-coverage
   ```

   Pin the workflow to a commit, as for any other action here. Set `branches`
   to where pull requests in that repository actually land.

2. Say what matters in that repository. All three files are optional, and a
   repository that adds none gets a generic review:

   - `.github/review/instructions.md`, free-form instructions both checks
     apply on top of the shared method: what to look for, what is out of
     scope, how to write, and anything a tool reads from the review. This is
     the simplest place to start.
   - `.github/review/test-layers.md`, where the repository's checks live and
     what runs on a pull request.
   - `.github/review/focus.md`, which replaces the shared method's examples
     and lists section by section. See below.

   The `instructions`, `test-layers` and `focus` inputs change these paths. A
   path set there must exist on the base commit, or the check posts a note
   that it did not finish. The step summary of each run lists which files it
   used.

3. Set the four `PR_REVIEW_*` variables on the repository. The federation rule
   and service account are per repository; the organization and workspace are
   the same everywhere. Until all four are set, both checks skip quietly.

## The focus file

The review method is fixed and lives in `templates/`. Its repository-specific
parts are named sections, and `templates/focus-defaults.md` gives each one a
generic value. A focus file overrides any of them:

```markdown
<!-- focus: INTRO -->
What this repository is and why a defect in it matters.

<!-- focus: SERIOUS -->
## 1. Serious defects
...
```

A section runs from its marker to the next one. The templates fix the names.
A section the focus file leaves out takes its default, except `FORK_SCOPE`,
which has none and is left out. An empty section, or one no template uses,
fails the run with its name, rather than leaving the default in place
unnoticed.

To see exactly what the model will be given for a repository:

```bash
python3 advisory-review/assemble.py \
  --focus ../other-repo/.github/review/focus.md \
  --test-layers ../other-repo/.github/review/test-layers.md \
  --instructions ../other-repo/.github/review/instructions.md \
  --out /tmp/skills --var REPOSITORY=edera-dev/other-repo --var DEFAULT_BRANCH=main
```

Leave out the option for any file the repository does not have.

## Tests

`selftest.yml` runs everything in `tests/` on every pull request here:

- `post-pr-review.test.sh` drives the publisher against a fake `gh`.
- `assemble.test.sh` builds the skills from a fixture generated from the
  templates, from the defaults alone, with an instructions file, and from this
  repository's own focus file.
- `workflow.test.sh` asserts the workflow's permissions, gates, tool
  allowlist and failure handling, and runs the step that reads a repository's
  review files against a repository whose base commit and checkout differ.
