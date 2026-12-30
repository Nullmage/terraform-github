# terraform-github

Terraform configuration that applies secure, consistent settings to GitHub
repositories. It can either **create** a new repository or **adopt** an existing one:
Terraform looks the repository up, and if it exists it is adopted, otherwise it
is created.

The defaults follow current [best practices](#best-practices) and are in three files, for
[repositories](defaults.repository.auto.tfvars),
[deployment environments](defaults.environment.auto.tfvars) and
[organizations](defaults.organization.auto.tfvars). A repository opts out of a
setting in its own configuration.

Optionally, it also manages an organization: settings, members, teams and more. See
[docs/organizations.md](docs/organizations.md).

## Prerequisites

- Terraform >= 1.15
- [GitHub CLI](https://cli.github.com/), logged in (`gh auth login`). It applies
  the settings the provider doesn't support (see [Known gaps](#known-gaps)).
- A token with admin rights on the target repo, exported as `GITHUB_TOKEN`:
  - classic PAT / `gh auth token`: `repo` and `workflow` scopes (a default `gh auth login` token has both)
  - fine-grained PAT or GitHub App: repository permissions **Administration**,
    **Contents**, **Actions**, **Code scanning alerts** (`security_events`) and
    **Dependabot alerts**, all read & write. [Environments](#deployment-environments) also
    need **Environments**, read & write

Managing an organization also needs the `admin:org` scope, see
[docs/organizations.md](docs/organizations.md#set-up).

```powershell
$env:GITHUB_TOKEN = gh auth token     # bash: export GITHUB_TOKEN="$(gh auth token)"
```

## Layout

| Path | Contents |
|---|---|
| `*.tf` | Root module: checks the configuration, adopts what already exists and calls the modules |
| [`defaults.repository.auto.tfvars`](defaults.repository.auto.tfvars) | The hardened defaults for repositories. Terraform loads this file and the next two by itself |
| [`defaults.environment.auto.tfvars`](defaults.environment.auto.tfvars) | The hardened defaults for [deployment environments](#deployment-environments) |
| [`defaults.organization.auto.tfvars`](defaults.organization.auto.tfvars) | The hardened defaults for organizations |
| [`modules/repository`](modules/repository) | Everything that is managed for one repository |
| [`modules/environment`](modules/environment) | Everything that is managed for one [deployment environment](#deployment-environments) (optional) |
| [`modules/organization`](modules/organization) | Everything that is managed for an organization (optional) |
| [`REVIEW.md`](REVIEW.md) | What Gemini or Claude looks for in [pull request reviews](#pull-request-reviews) |
| `owners/` | Your configuration, one `.tfvars` file per owner (not in this git repository) |

## Usage

Each owner, a GitHub user or organization, is described by one file,
`owners/<owner>.tfvars`, which lists its repositories. Each owner also has its own
Terraform workspace, and so its own state. The workspace name **is** the owner.

```powershell
# Once
terraform init
New-Item -ItemType Directory -Force owners

# Once per owner
Copy-Item owner.tfvars.example owners/my-user.tfvars      # then edit
terraform workspace new my-user

terraform workspace select my-user
terraform plan -var-file="owners/my-user.tfvars"
terraform apply -var-file="owners/my-user.tfvars"
```

The plan fails if you forget `-var-file`, or if the workspace and the file belong to
different owners. Applying one owner's file to another owner's state would archive
repositories.

Each file must also state the owner's GitHub plan in `subscription`, because the defaults
[depend on it](#github-plans).

[defaults.repository.auto.tfvars](defaults.repository.auto.tfvars) shows what a
repository gets if you set nothing but its `visibility`. Your file only needs what differs.
[modules/repository/variables.tf](modules/repository/variables.tf) describes the
settings, except `existing_ruleset_id` (see below) and
[`environments`](#deployment-environments). The plan also fails on an unknown setting. Two mistakes are harder to spot:

- A value of the wrong type fails with, for example, `a bool is required`, without
  naming the repository or the setting.
- A repository that is listed twice isn't reported. The last entry wins.

`owners/` and the state are ignored by git, because they describe your own
repositories. Make `owners/` a private git repository of its own to keep its
history, and back up `terraform.tfstate.d/`. The pre-commit hooks here don't run for
that repository.

If the state is lost, set `existing_ruleset_id` for every repository and apply.
The repositories and those rulesets are imported again and the remaining
settings are re-applied. Delete the *Protect release tags* rulesets first, or
they are duplicated.

### GitHub plans

`subscription` is `free`, `pro` (personal accounts only), `team` or `enterprise`. Public
repositories get the same defaults on every plan. Otherwise, the defaults leave out what
GitHub doesn't offer:

| | Free | Pro | Team, Enterprise |
|---|---|---|---|
| Private repositories: rulesets, auto-merge | ✘ | ✔ | ✔ |
| Private repositories: secret scanning, CodeQL | ✘ | ✘ | opt-in, paid add-ons |
| Private repositories: private vulnerability reporting | ✘ | ✘ | ✘ |
| Private repositories: [environments](#deployment-environments) | ✘ | ✔, without reviewers and wait timer | ✔, on Team without reviewers and wait timer |
| [Organization](docs/organizations.md) rulesets, for every repository | ✘ | - | ✔ |

- On GitHub Free, **nothing protects the default branch of a private repository**: anyone
  with write access can push to it, force-push it or delete it.
- If you pay for GitHub Secret Protection or Code Security, turn on
  `enable_secret_scanning`, or `enable_codeql_default_setup` and
  `require_code_scanning_results`, for the private repositories that use it.
- Internal repositories get the same defaults as private ones.
- Change `subscription` when the plan changes. Terraform warns if it is wrong for an
  organization that it manages, but it can't check a personal account.

### Share settings between repositories

`repository_overrides` holds settings that every repository of the owner inherits:

```hcl
# owners/my-user.tfvars
repository_overrides = {
  has_wiki                 = true
  allowed_actions_patterns = ["my-org/my-action@*"]
}

repositories = {
  my-repo    = { visibility = "public" }                   # has a wiki
  my-library = { visibility = "public", has_wiki = false } # doesn't
}
```

- A repository's own setting wins, then `repository_overrides`, then the defaults in
  [defaults.repository.auto.tfvars](defaults.repository.auto.tfvars): the exceptions for
  private repositories and GitHub Free, then `repository_defaults`.
- `repository_overrides` also applies to private repositories. Set what only works for
  public ones in the repository itself.
- Values are replaced as a whole. A repository that sets `allowed_actions_patterns`
  must list every pattern it needs.
- To inherit a setting, leave it out. `null` is only a value for `license_template` (no
  licence) and `required_status_checks_integration_id` (any app). For most other
  settings, it fails the plan.
- `visibility` and `existing_ruleset_id` must be set for each repository.
- Don't set `repository_defaults`, or any other variable in the `defaults.*.auto.tfvars`
  files, in an owner's file. It would replace the whole list.

Changing a `defaults.*.auto.tfvars` file changes the defaults for every owner.

### Adopt an existing repository

```hcl
repositories = {
  my-repo = {
    visibility = "private" # the visibility it has today
    # existing_ruleset_id = 12345678 # if the repo already has a default-branch ruleset
  }
}
```

The repository exists, so an `import` block brings it into state. Check the
plan: it must show `will be imported` and in-place updates only, never a
destroy or replace. Read the in-place updates too:

- `visibility` must not change unless you mean it to. It has no default, and the
  plan warns when it would make a repository public.
- Issues, Projects, the wiki and Discussions switch to the defaults
  [below](#what-is-managed). Opt out with `has_wiki = true` and so on.
- `description`, `homepage_url` and `topics` keep their current values unless
  you set them. Set `""` or `[]` to clear them.

**Private repositories** get fewer settings, see [GitHub plans](#github-plans).

If the repo already has a branch ruleset, set `existing_ruleset_id`
(`gh api repos/OWNER/REPO/rulesets`) so that ruleset is adopted. Otherwise a
second one is created next to it.

### Create a new repository

```hcl
repositories = {
  my-new-project = {
    visibility = "public"
    template_repository = {
      owner      = "my-org"
      repository = "my-template"
    }
  }
}
```

The repository doesn't exist, so the plan shows `will be created`. If you
expected to adopt an existing repository, stop: the name is misspelled, or the
token can't see the repository (a private repo the token has no access to looks
missing).

Without a template, the repository is initialised with an MIT licence
(`license_template`). A public repository then has no workflows for CodeQL to analyse, so
no PR can be merged until you set `enable_codeql_default_setup = false` and
`require_code_scanning_results = false`. Remove both once the repository contains
code in `codeql_languages`.

Once the repository has CI, list its jobs in `required_status_checks`. Until then,
PRs can be merged without passing any CI.

### Deployment environments

A repository's `environments` protect what its workflows deploy to, and the secrets they
use for it:

```hcl
repositories = {
  my-repo = {
    visibility = "public"
    environments = {
      staging = {}
      production = {
        reviewer_users          = ["alice"]
        reviewer_teams          = ["platform"] # organizations only
        deployment_tag_patterns = ["v*"]
        variables               = { REGION = "eu-north-1" }
      }
    }
  }
}
```

By default, only the default branch can deploy, and admins can't bypass the rules.
[defaults.environment.auto.tfvars](defaults.environment.auto.tfvars) lists every setting and
[modules/environment/variables.tf](modules/environment/variables.tf) describes them.

> [!WARNING]
> Removing or renaming an environment **deletes it on GitHub, with its secrets**. So does
> removing its repository from the file, although the repository itself is only archived.

- An existing environment is adopted. Its reviewers, wait timer and admin bypass change to
  what you list, so read the plan.
- The plan warns about branch and tag patterns that exist on GitHub but aren't listed, and
  leaves them alone. The same goes for variables and other environments, without a warning.
- One approval is enough, however many reviewers there are. Reviewers need read access to
  the repository.
- In private and internal repositories, reviewers, wait timers and turning off
  `can_admins_bypass` need GitHub Enterprise.
- Secrets aren't managed, because they could end up in the state. Avoid them with
  [OpenID Connect](https://docs.github.com/en/actions/concepts/security/openid-connect), or
  use `gh secret set MY_SECRET --env production --repo my-user/my-repo`.
- An environment only protects jobs that name it, with `environment: production`. Other
  jobs can't read its secrets.

To stop managing an environment without deleting it, change the state first, then remove
its entry:

```powershell
terraform state rm 'module.environments["my-repo/production"]'
```

### Stop managing or rename a repository

> [!WARNING]
> Removing or renaming an entry in `repositories` **archives** that repository on the
> next apply, or deletes it if it was applied with `archive_on_destroy = false`. Its
> [environments](#deployment-environments) are deleted, with their secrets.

Select the owner's workspace and change the state first. These commands are for bash or PowerShell 7.3+; Windows
PowerShell 5.1 needs `\"` instead of `"` inside the single quotes.

```powershell
# Stop managing it, then remove its entry from the owner's file
terraform state rm 'module.repositories["my-repo"]'

# Rename it on GitHub first, then run this and rename its entry
terraform state mv 'module.repositories["my-repo"]' 'module.repositories["new-name"]'
```

Do the same for each of its environments, for example
`module.environments["my-repo/production"]`.

Check the plan after a rename: it must not create, replace or destroy the
repository or its environments.

### Move from the YAML configuration

Earlier versions read `repos/<repository>.yml` and `organization.yml`, and used the
`default` workspace for one of the owners. To move to one file per owner:

1. Copy the settings of each YAML file into `owners/<owner>.tfvars`.
2. Copy the state of the `default` workspace to one named after its owner. The
   original `terraform.tfstate` stays where it is, as a backup:

   ```powershell
   terraform workspace new -state="terraform.tfstate" my-user
   ```

3. These defaults are now empty or shorter. To keep the old ones, set them:

   ```hcl
   repository_overrides = {
     required_status_checks   = ["check"]
     codeql_languages         = ["actions", "python"]
     allowed_actions_patterns = ["astral-sh/setup-uv@*"]
   }
   ```

   If the owner is an organization that restricts actions, set
   `allowed_actions_patterns` in `organization` instead.

4. Set `subscription`, and read [what it changes](#upgrade-to-subscription).
5. Run `terraform plan` with the new file. Apart from that, it must show no changes that
   the old configuration didn't show.

### Upgrade to `subscription`

Earlier versions had the same defaults for every plan. Add `subscription` to each owner's
file, and check the next plan for:

- **Private repositories:** secret scanning, CodeQL and requiring its results are now off by
  default. If you use them, turn them on in `repository_overrides` or the repository.
- **Organizations on Team or Enterprise:** new rulesets cover every repository, see
  [Rulesets](docs/organizations.md#rulesets).
- **Organizations:** deploy keys are turned off, see
  [Deploy keys](docs/organizations.md#deploy-keys).

## What is managed

These are the defaults for public repositories. Private ones get fewer, see
[GitHub plans](#github-plans).

| Area | Setting | Resource |
|---|---|---|
| General | visibility (required, no default), Issues ✔, Projects ✔, Wiki ✘, Discussions ✘ | `github_repository` |
| Pull requests | squash merge only (title = PR title, message = PR body), auto-delete head branches, auto-merge allowed, "update branch" suggested | `github_repository` |
| Ruleset *Protect main* (default branch) | block deletion and force push, require PR (0 approvals, only the merge methods above, resolved conversations, stale approvals dismissed), signed commits, linear history, no serious CodeQL alerts; opt-in: status checks from GitHub Actions on an up-to-date branch | `github_repository_ruleset` |
| Ruleset *Protect release tags* | `v*` tags can't be deleted or moved | `github_repository_ruleset` |
| Releases | immutable (tag and assets locked once published) | `terraform_data` + `gh api` |
| Secret scanning | enabled + push protection | `github_repository` |
| Dependabot | alerts + security updates | `github_repository_vulnerability_alerts`, `github_repository_dependabot_security_updates` |
| Private vulnerability reporting | enabled | `terraform_data` + `gh api` |
| CodeQL | default setup (`actions`, which means workflows, unless you add languages; default suite) | `terraform_data` + `gh api` |
| Actions | only GitHub-owned, verified and explicitly allowed actions, **full-length SHA pinning required** | `github_actions_repository_permissions` |
| Workflow token | `GITHUB_TOKEN` read-only, Actions can't create or approve PRs | `github_workflow_repository_permissions` |
| Fork pull requests | workflows need approval for all external contributors (public repositories) | `terraform_data` + `gh api` |
| Environments (opt-in) | only the default branch can deploy, no admin bypass; opt-in: reviewers, wait timer, other branches and tags, variables | `github_repository_environment`, `github_repository_environment_deployment_policy`, `github_actions_environment_variable` |

Not managed: labels, collaborators, webhooks, Pages, autolinks, secrets, and variables
outside environments.
Repository *content* such as `.github/dependabot.yml` and CI workflows is not
managed either.

## Known gaps

`integrations/github` v6.13 has no support for:

1. **Private vulnerability reporting**, **CodeQL default setup**, **immutable
   releases** and **fork pull request approval**. These are applied by `terraform_data` resources running `gh api`.
   They re-run when their inputs change, but drift made in the UI is **not
   detected**. To re-apply, run for example
   `terraform apply -var-file="owners/my-user.tfvars" -replace='module.repositories["my-repo"].terraform_data.codeql_default_setup[0]'`
   (for quoting in Windows PowerShell 5.1, see
   [above](#stop-managing-or-rename-a-repository)).
2. **Actions lockfile policy.** `require_actions_lockfile = true` creates it,
   also with `gh api`, but setting the variable back to `false` leaves it in place.
   Delete or disable it under Settings > Actions > Policies. Don't use
   `-replace` on it either: that creates a second policy.
3. **Ruleset "require an additional approval for unattributed Copilot pull
   requests"**. GitHub enables it by default and the provider can't set it. It
   has no effect while `required_approving_review_count` is 0.
4. **Private repositories: turning off secret scanning, CodeQL or private vulnerability
   reporting.** Terraform then stops managing the feature, because GitHub may refuse the
   request where it isn't available. If it was on, turn it off on GitHub.
5. **Environments: removing all reviewers.** If someone does that on GitHub, the provider
   doesn't notice. It does notice other changes to an environment.
6. **Squash commit title and message without squash merging.** With
   `allow_squash_merge = false`, the provider doesn't send `squash_merge_commit_title` and
   `squash_merge_commit_message`, but still compares them. If every plan shows a change, set
   both to the values that GitHub has.

`archive_on_destroy = true` (default) means `terraform destroy` **archives**
every managed repository and never deletes it. It does delete the managed
[environments](#deployment-environments).

## Best practices

[defaults.repository.auto.tfvars](defaults.repository.auto.tfvars) has the value of every
setting. This is why the most important ones are what they are.

### On by default

| Variable | Why |
|---|---|
| `dismiss_stale_reviews_on_push` | An approval covers the code that is merged, not an earlier revision. Only matters once approvals are required. |
| `required_review_thread_resolution` | No unresolved review feedback is merged by accident. |
| `strict_required_status_checks` | Required checks must have run against the latest base branch, which avoids "green PR, red main". `allow_update_branch` and `allow_auto_merge` keep it painless. |
| `required_status_checks_integration_id` | Only GitHub Actions can report the required checks. Set `null` if another CI system reports them. |
| `require_signed_commits` | Commits on `main` are verifiably authored (squash merges made in the UI are signed by GitHub). |
| `require_linear_history` | Makes "no merge commits" an explicit rule instead of a side effect of squash-only. Turn it off to use `allow_merge_commit`. |
| `require_code_scanning_results` | Blocks merges when CodeQL finds errors or high/critical security alerts. Change what blocks with `code_scanning_alerts_threshold` and `code_scanning_security_alerts_threshold`. |
| `protect_release_tags` | Release tags (`v*`) can't be deleted or moved. |
| `enable_immutable_releases` | A published release's tag and assets can't be changed. Attach assets to a draft, then publish. |
| `restrict_actions_to_verified` (+ `allowed_actions_patterns`) | Only GitHub-owned, verified-creator and explicitly allowed actions run. This adds to SHA pinning. |
| `fork_pr_approval_policy` | A fork PR can't run workflows without approval, even from someone who has contributed before. |
| `archive_on_destroy` | `terraform destroy` can never delete code. |

### Opt-in

| Variable | When |
|---|---|
| `required_status_checks` | As soon as the repository has CI: the listed jobs must pass before merging. |
| `codeql_languages` | The repository contains code in a language that CodeQL supports. |
| `codeql_query_suite = "extended"` | You want CodeQL to find more, and accept more false positives. |
| `required_approving_review_count = 1` | Four-eyes principle, with 2+ maintainers. A solo maintainer can't approve their own PRs. |
| `require_last_push_approval` | With 2+ maintainers: someone other than the last pusher must approve. |
| `require_code_owner_review` | With 2+ maintainers: owners of sensitive paths (workflows, infra) must approve. Needs a `CODEOWNERS` file. |
| `web_commit_signoff_required` | Projects that use the DCO. |
| `allow_actions_to_create_and_approve_prs` | Workflows create PRs with `GITHUB_TOKEN`, for example with release-please. GitHub has one setting for both, so workflows can then also approve PRs, which counts towards `required_approving_review_count`. The workflow itself must ask for `pull-requests: write`. An [organization](docs/organizations.md#actions-policy-and-repositories) must allow it too. |
| `secret_scanning_non_provider_patterns` | Where GitHub offers it: also catches generic secrets such as private keys and connection strings. On public repositories of a personal account, GitHub accepts the setting but leaves it off. |
| `require_actions_lockfile` | Recommended for every repository with workflows, once it has an Actions lockfile, see below. |

### Actions lockfile

GitHub [recommends](https://docs.github.com/en/actions/reference/security/secure-use)
a workflow lockfile over SHA pinning alone, because it also locks the actions
that your actions use. It works on every plan, so use it in every repository with
workflows. It is off by default because the policy blocks every workflow that isn't in the
lockfile, so commit the lockfile first:

1. In a checkout of the target repository, on a new branch:

   ```powershell
   gh extension install github/gh-actions-lock
   gh actions-lock
   git add .github/workflows/
   ```

2. Open a PR and merge it.
3. Set `require_actions_lockfile = true` for the repository and apply.

Run `gh actions-lock` again after adding a workflow or changing a `uses:`.
Dependabot updates the lockfile in its own PRs. SHA pinning stays required.

Neither policy covers reusable workflows (`jobs.<job_id>.uses`). Pin those to a
full-length commit SHA yourself.

### In the repository itself

- **CODEOWNERS** with at least `/.github/ @owner`, so workflow changes need owner review.
- **SECURITY.md** describing how to use private vulnerability reporting.
- **dependabot.yml** covering `github-actions` (keeps the pinned SHAs current)
  and the package managers the repository uses.
- An explicit least-privilege `permissions:` block in every workflow.

### For this Terraform project

- **Run the tests** after changing the configuration. They only plan, against a
  mocked provider, so they never contact GitHub or run `gh`:

  ```powershell
  terraform test
  ```

- **Run the pre-commit hooks** before you push, because CI requires them. This needs
  [uv](https://docs.astral.sh/uv/) and [tflint](https://github.com/terraform-linters/tflint).
  The first run takes longer, because it installs the other linters:

  ```powershell
  uvx pre-commit run --all-files
  ```

- **Remote state with locking** (see the commented block in [versions.tf](versions.tf)).
  The state contains repository metadata and must not be lost.
- Authenticate with a **GitHub App or fine-grained PAT** scoped to the target
  repos rather than a classic PAT.
- **CI** runs the pre-commit hooks, including the tests and the linters for the workflows and
  scripts, on every PR ([ci.yml](.github/workflows/ci.yml)). That workflow needs no secrets.
  Running `terraform plan` or `apply` in CI would also need remote state and a checkout of
  your private `owners/` repository.
- **Automated AI reviews run on every PR**, see [below](#pull-request-reviews).
- **Keep the provider current**: Dependabot proposes provider bumps in
  `.terraform.lock.hcl`. Newer versions may add native support for the [Known gaps](#known-gaps).

### Pull request reviews

[pull-request.yml](.github/workflows/pull-request.yml) labels each PR with its risk, and
reviews it with **Gemini 4 Neon** via the
[Antigravity CLI (`agy`)](https://antigravity.google/docs/cli/headless) by default (or
[Claude](https://code.claude.com/docs/en/github-actions) if `REVIEW_PROVIDER` is set to
`claude`):

| Label | Changes | Merged |
|---|---|---|
| `risk: green` | Under 50 lines, and only docs or new lines in `tests/`. Patch updates of the provider lock file by Dependabot | By itself, after the review and CI |
| `risk: yellow` | Everything else. Minor updates by Dependabot | By you |
| `risk: red` | Over 400 lines, or workflows, pre-commit hooks, defaults, provider versions, or a module's rulesets, security, Actions policy, members or teams. Major updates by Dependabot | By you |

[risk.sh](.github/scripts/risk.sh) has the exact rules, and
[risk.test.sh](.github/scripts/risk.test.sh) tests them in CI;
[review.sh](.github/scripts/review.sh) runs the review steps and
[review.test.sh](.github/scripts/review.test.sh) tests them. Gemini, Claude and later
pushes can raise the level, but never lower it. You can undo that by changing the label,
but not go below what the script computes.

- **Important findings** are inline comments, which block merging until you resolve them. If
  one is wrong, say why when you resolve it, and correct [REVIEW.md](REVIEW.md). For Gemini,
  inline comments are posted in a separate step so `GH_TOKEN` is never exposed to the model;
  any finding outside the diff falls back to the summary comment and raises a `green` PR to
  `yellow` so it cannot auto-merge unaddressed.
- **Each review** posts one summary comment, and collapses the earlier ones as outdated,
  except those with an Important finding outside the diff. Don't delete them: they tell the
  next review which commits are new.
- **After a push**, the AI review doesn't run again, a green PR no longer merges by itself, and
  the check `reviewed` blocks merging until the latest commit has a review. Add the label
  `ai-review` when you are done. Updating the branch from `main` is also a push.
- **If the review fails** because the provider is down, switch to the other one with the
  variable `REVIEW_PROVIDER` and add the label.
- **Patch updates by Dependabot** merge without anyone looking at them if they only change the
  provider lock file. Updates of actions, pre-commit hooks and `versions.tf` are always red.
- **PRs from forks** get no label and no review. Dependabot's are only reviewed if you add
  `ai-review`, and `reviewed` passes without a review until someone else pushes to them.

To set it up:

1. Configure credentials for your chosen provider:
   - **Gemini (default):** create a Gemini API key in
     [Google AI Studio](https://aistudio.google.com/apikey) on a paid-tier project (personal
     Google AI Pro subscribers can claim monthly Developer Program credits in AI Studio;
     `gemini-4-neon-high` requires a paid tier, and keys must not have IP restrictions because
     GitHub Actions runners use dynamic IPs), then save it with `gh secret set GEMINI_API_KEY`.
     Usage bills to the Gemini API / credits rather than your Antigravity subscription quota.
     Optionally override the model or thinking effort with
     `gh variable set REVIEW_MODEL --body gemini-helium-high` or
     `gh variable set REVIEW_EFFORT --body xhigh` (default is `gemini-4-neon-high`).
   - **Claude (opt-in):** run `gh variable set REVIEW_PROVIDER --body claude`, then run
     `claude setup-token` (needs a Claude subscription) and save the result with
     `gh secret set CLAUDE_CODE_OAUTH_TOKEN`. It expires after a year and reviews count towards
     the limits of your subscription.
2. Create the labels `risk: green`, `risk: yellow`, `risk: red` and `ai-review`.
3. Set `required_status_checks = ["check", "risk", "reviewed"]` for the repository and apply.
4. To let green PRs merge by themselves, run `gh variable set AUTO_MERGE_GREEN --body true`.
   Delete the variable to stop it.
