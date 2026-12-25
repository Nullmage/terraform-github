# terraform-github

Terraform configuration that applies secure, consistent settings to GitHub
repositories such as [Nullmage/python-base](https://github.com/Nullmage/python-base).
It can either **create** a new repository or **adopt** an existing one:
Terraform looks the repository up, and if it exists it is adopted, otherwise it
is created.

The defaults follow current [best practices](#best-practices). A repository opts
out of a setting in its own variables file.

## Prerequisites

- Terraform >= 1.9
- [GitHub CLI](https://cli.github.com/), logged in (`gh auth login`). It applies
  the settings the provider doesn't support (see [Known gaps](#known-gaps)).
- A token with admin rights on the target repo, exported as `GITHUB_TOKEN`:
  - classic PAT / `gh auth token`: `repo` and `workflow` scopes (a default `gh auth login` token has both)
  - fine-grained PAT or GitHub App: repository permissions **Administration**,
    **Contents**, **Actions**, **Code scanning alerts** (`security_events`) and
    **Dependabot alerts**, all read & write

```powershell
$env:GITHUB_TOKEN = gh auth token     # bash: export GITHUB_TOKEN="$(gh auth token)"
```

## Usage

Each managed repository has its own variables file, `repos/<repository>.tfvars`,
and its own [workspace](https://developer.hashicorp.com/terraform/language/state/workspaces)
named after the repository. The workspace keeps the repository's local state
separate, in `terraform.tfstate.d/<repository>/`.

```powershell
# Once
terraform init
New-Item -ItemType Directory -Force repos

# Once per repository
Copy-Item terraform.tfvars.example repos/my-repo.tfvars   # then edit

terraform workspace select -or-create my-repo
terraform plan  -var-file=repos/my-repo.tfvars
terraform apply -var-file=repos/my-repo.tfvars
```

The workspace name must equal `repository_name`; a variable validation fails
the plan otherwise.

`repos/` and the state files are ignored by git, because they describe your own
repositories. Make `repos/` a private git repository of its own to keep its
history, and back up `terraform.tfstate.d/`.

If a state is lost, recreate the workspace, make sure `existing_ruleset_id` is
set, and apply. The repository and ruleset are imported again and the remaining
settings are re-applied.

### Adopt an existing repository

```hcl
owner           = "my-user"
repository_name = "my-repo"
visibility      = "private"   # the visibility it has today
# existing_ruleset_id = 12345678   # if the repo already has a default-branch ruleset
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

**Private repositories** need a paid GitHub plan for some of these settings. On
GitHub Free, rulesets are refused, so the apply fails partway through.

If the repo already has a branch ruleset, set `existing_ruleset_id`
(`gh api repos/OWNER/REPO/rulesets`) so that ruleset is adopted. Otherwise a
second one is created next to it.

### Create a new repository

```hcl
owner           = "my-user"
repository_name = "my-new-project"
visibility      = "public"
template_repository = { owner = "Nullmage", repository = "python-base" }
```

The repository doesn't exist, so the plan shows `will be created`. If you
expected to adopt an existing repository, stop: the name is misspelled, or the
token can't see the repository (a private repo the token has no access to looks
missing).

Creating from the python-base template brings its CI workflow. That workflow's
`check` job provides the status check the ruleset requires. Without a template
the repository is initialised with an MIT licence (`license_template`). In that
case, no PR can be merged until you turn these off:

- `required_status_checks = []` until a CI job called `check` exists
- `enable_codeql_default_setup = false` and
  `require_code_scanning_results = false` until the repository contains code in
  `codeql_languages`

## What is managed

| Area | Setting | Resource |
|---|---|---|
| General | visibility (required, no default), Issues ✔, Projects ✔, Wiki ✘, Discussions ✘ | `github_repository` |
| Pull requests | squash merge only (title = PR title, message = PR body), auto-delete head branches, auto-merge allowed, "update branch" suggested | `github_repository` |
| Ruleset *Protect main* (default branch) | block deletion and force push, require PR (0 approvals, squash only, resolved conversations, stale approvals dismissed), signed commits, linear history, up-to-date branch, status check `check` from GitHub Actions, no serious CodeQL alerts | `github_repository_ruleset` |
| Ruleset *Protect release tags* | `v*` tags can't be deleted or moved | `github_repository_ruleset` |
| Releases | immutable (tag and assets locked once published) | `terraform_data` + `gh api` |
| Secret scanning | enabled + push protection | `github_repository` |
| Dependabot | alerts + security updates | `github_repository_vulnerability_alerts`, `github_repository_dependabot_security_updates` |
| Private vulnerability reporting | enabled | `terraform_data` + `gh api` |
| CodeQL | default setup (actions, python; default suite) | `terraform_data` + `gh api` |
| Actions | only GitHub-owned, verified and explicitly allowed actions, **full-length SHA pinning required** | `github_actions_repository_permissions` |
| Workflow token | `GITHUB_TOKEN` read-only, Actions can't approve PRs | `github_workflow_repository_permissions` |
| Fork pull requests | workflows need approval for all external contributors (public repositories) | `terraform_data` + `gh api` |

Not managed: labels,
collaborators, environments, webhooks, Pages, autolinks, secrets/variables.
Repository *content* such as `.github/dependabot.yml` and CI workflows is not
managed either.

## Known gaps

`integrations/github` v6.13 has no support for:

1. **Private vulnerability reporting**, **CodeQL default setup**, **immutable
   releases** and **fork pull request approval**. These are applied by `terraform_data` resources running `gh api`.
   They re-run when their inputs change, but drift made in the UI is **not
   detected**. To re-apply, run for example
   `terraform apply -replace=terraform_data.codeql_default_setup`.
2. **Actions lockfile policy.** `require_actions_lockfile = true` creates it,
   also with `gh api`, but setting the variable back to `false` leaves it in place.
   Delete or disable it under Settings > Actions > Policies. Don't use
   `-replace` on it either: that creates a second policy.
3. **Ruleset "require an additional approval for unattributed Copilot pull
   requests"**. GitHub enables it by default and the provider can't set it. It
   has no effect while `required_approving_review_count` is 0.

`archive_on_destroy = true` (default) means `terraform destroy` **archives**
the repository and never deletes it.

## Best practices

### On by default

| Variable | Why |
|---|---|
| `dismiss_stale_reviews_on_push` | An approval covers the code that is merged, not an earlier revision. Only matters once approvals are required. |
| `required_review_thread_resolution` | No unresolved review feedback is merged by accident. |
| `strict_required_status_checks` | CI must have run against the latest base branch, which avoids "green PR, red main". `allow_update_branch` and `allow_auto_merge` keep it painless. |
| `required_status_checks_integration_id` | Only GitHub Actions can report the required checks. Set `null` if another CI system reports them. |
| `require_signed_commits` | Commits on `main` are verifiably authored (squash merges made in the UI are signed by GitHub). |
| `require_linear_history` | Makes "no merge commits" an explicit rule instead of a side effect of squash-only. |
| `require_code_scanning_results` | Blocks merges when CodeQL finds errors or high/critical security alerts. |
| `protect_release_tags` | Release tags (`v*`) can't be deleted or moved. |
| `enable_immutable_releases` | A published release's tag and assets can't be changed. Attach assets to a draft, then publish. |
| `restrict_actions_to_verified` (+ `allowed_actions_patterns`) | Only GitHub-owned, verified-creator and explicitly allowed actions run. This adds to SHA pinning. |
| `fork_pr_approval_policy` | A fork PR can't run workflows without approval, even from someone who has contributed before. |
| `archive_on_destroy` | `terraform destroy` can never delete code. |

### Opt-in

| Variable | When |
|---|---|
| `required_approving_review_count = 1` | Four-eyes principle, with 2+ maintainers. A solo maintainer can't approve their own PRs. |
| `require_last_push_approval` | With 2+ maintainers: someone other than the last pusher must approve. |
| `require_code_owner_review` | With 2+ maintainers: owners of sensitive paths (workflows, infra) must approve. Needs a `CODEOWNERS` file. |
| `web_commit_signoff_required` | Projects that use the DCO. |
| `secret_scanning_non_provider_patterns` | Where GitHub offers it: also catches generic secrets such as private keys and connection strings. On python-base (public, personal account) GitHub accepts the setting but leaves it off. |
| `require_actions_lockfile` | Once the repository has an Actions lockfile, see below. |

### Actions lockfile

GitHub [recommends](https://docs.github.com/en/actions/reference/security/secure-use)
a workflow lockfile over SHA pinning alone, because it also locks the actions
that your actions use. The policy blocks every workflow that isn't in the
lockfile, so commit the lockfile first:

1. In a checkout of the target repository, on a new branch:

   ```powershell
   gh extension install github/gh-actions-lock
   gh actions-lock
   git add .github/workflows/
   ```

2. Open a PR and merge it.
3. Set `require_actions_lockfile = true` in `repos/<repository>.tfvars` and apply.

Run `gh actions-lock` again after adding a workflow or changing a `uses:`.
Dependabot updates the lockfile in its own PRs. SHA pinning stays required.

### In the repository itself

- **CODEOWNERS** with at least `/.github/ @owner`, so workflow changes need owner review.
- **SECURITY.md** describing how to use private vulnerability reporting.
- **dependabot.yml** covering `github-actions` (keeps the pinned SHAs current)
  and the Python ecosystem (`uv` / `pip`).
- An explicit least-privilege `permissions:` block in every workflow.
  python-base already does this.

### For this Terraform project

- **Run the tests** after changing the configuration. They only plan, against a
  mocked provider, so they never contact GitHub or run `gh`. They need the
  `default` workspace:

  ```powershell
  terraform workspace select default
  terraform test
  ```

- **Remote state with locking** (see the commented block in [versions.tf](versions.tf)).
  The state contains repository metadata and must not be lost.
- Authenticate with a **GitHub App or fine-grained PAT** scoped to the target
  repos rather than a classic PAT.
- **CI for the configuration**: `terraform fmt -check`, `terraform validate`,
  `tflint` and `trivy config .` on every PR. Running `terraform plan` or `apply`
  in CI also needs remote state and a checkout of your private `repos/` repository.
- **Keep the provider current**: commit `.terraform.lock.hcl` and let
  Dependabot (`package-ecosystem: terraform`) propose provider bumps. Newer
  versions may add native support for the [Known gaps](#known-gaps).
- With many near-identical repositories, consider a single state instead of one
  workspace per repository: wrap this configuration in a module and call it with
  `for_each` over a map of repositories.
