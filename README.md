# terraform-github

Terraform configuration that gives a GitHub repository the same settings as
[Nullmage/python-base](https://github.com/Nullmage/python-base). It can either
**create** a new repository or **adopt** an existing one. It also provides
opt-in [best practices](#best-practices) that go beyond the reference.
Terraform looks the repository up: if it exists it is adopted, otherwise it is
created.

With default variables the result matches python-base exactly. Every best
practice is off until you enable it.

## Prerequisites

- Terraform >= 1.9
- [GitHub CLI](https://cli.github.com/), logged in (`gh auth login`). It applies
  the two settings the provider doesn't support (see [Known gaps](#known-gaps)).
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
terraform init

# Once per repository
Copy-Item terraform.tfvars.example repos/my-repo.tfvars   # then edit

terraform workspace select -or-create my-repo
terraform plan  -var-file=repos/my-repo.tfvars
terraform apply -var-file=repos/my-repo.tfvars
```

The workspace name must equal `repository_name`; a variable validation fails
the plan otherwise.

`repos/*.tfvars` are committed. State files are not: back up
`terraform.tfstate.d/`. If a state is lost, recreate the workspace, make sure
`existing_ruleset_id` is set, and apply. The repository and ruleset are
imported again and the remaining settings are re-applied.

### Adopt an existing repository

```hcl
owner           = "my-user"
repository_name = "my-repo"
# existing_ruleset_id = 12345678   # if the repo already has a default-branch ruleset
```

The repository exists, so an `import` block brings it into state. Check the
plan: it must show `will be imported` and in-place updates only, never a
destroy or replace.
If the repo already has a branch ruleset, set `existing_ruleset_id`
(`gh api repos/OWNER/REPO/rulesets`) so that ruleset is adopted. Otherwise a
second one is created next to it.

### Create a new repository

```hcl
owner           = "my-user"
repository_name = "my-new-project"
is_template     = false
template_repository = { owner = "Nullmage", repository = "python-base" }
```

The repository doesn't exist, so the plan shows `will be created`. If you
expected to adopt an existing repository, stop: the name is misspelled, or the
token can't see the repository (a private repo the token has no access to looks
missing).

Creating from the python-base template brings its CI workflow. That workflow's
`check` job provides the status check the ruleset requires. Without a template
the repository is initialised with an MIT licence (`license_template`). In that
case, set `required_status_checks = []` until a CI job called `check` exists,
or no PR can be merged.

## What is managed

| Area | Setting | Resource |
|---|---|---|
| General | public, template repository, Issues ✔, Projects ✔, Wiki ✘, Discussions ✘ | `github_repository` |
| Pull requests | squash merge only (title = PR title, message = PR body), auto-delete head branches, no auto-merge, no "update branch" suggestion | `github_repository` |
| Ruleset *Protect main* (default branch) | block deletion, block force push, require PR (0 approvals, squash only), require status check `check` | `github_repository_ruleset` |
| Secret scanning | enabled + push protection | `github_repository` |
| Dependabot | alerts + security updates | `github_repository_vulnerability_alerts`, `github_repository_dependabot_security_updates` |
| Private vulnerability reporting | enabled | `terraform_data` + `gh api` |
| CodeQL | default setup (actions, python; default suite) | `terraform_data` + `gh api` |
| Actions | all actions allowed, **full-length SHA pinning required** | `github_actions_repository_permissions` |
| Workflow token | `GITHUB_TOKEN` read-only, Actions can't approve PRs | `github_workflow_repository_permissions` |

Not managed (python-base uses GitHub defaults or nothing): labels,
collaborators, environments, webhooks, Pages, autolinks, secrets/variables.
Repository *content* such as `.github/dependabot.yml` and CI workflows is not
managed either.

## Known gaps

`integrations/github` v6.13 has no support for:

1. **Private vulnerability reporting** and **CodeQL default setup**. These are
   applied by `terraform_data` resources running `gh api`. They re-run when
   their inputs change, but drift made in the UI is **not detected**. To
   re-apply, run `terraform apply -replace=terraform_data.codeql_default_setup`.
   CodeQL default setup fails on a repository without code in
   `codeql_languages`. Disable it (`enable_codeql_default_setup = false`) until
   code is pushed.
2. **Ruleset "require extra approval for unattributed changes"**. It is enabled
   on python-base (a GitHub default). The provider can't set it, and GitHub
   keeps its current/default value.

`archive_on_destroy = true` (default) means `terraform destroy` **archives**
the repository and never deletes it.

## Best practices

### Opt-in via variables

| Variable | Why |
|---|---|
| `required_approving_review_count = 1` | Four-eyes principle. Only useful with 2+ maintainers: a solo maintainer can't approve their own PRs. |
| `dismiss_stale_reviews_on_push`, `require_last_push_approval` | An approval covers the code that is merged, not an earlier revision. |
| `required_review_thread_resolution` | No unresolved review feedback is merged by accident. |
| `require_code_owner_review` | Owners of sensitive paths (workflows, infra) must approve. Needs a `CODEOWNERS` file. |
| `strict_required_status_checks` | CI must have run against the latest base branch, which avoids "green PR, red main". Pair with `allow_update_branch` / `allow_auto_merge` to keep it painless. |
| `require_signed_commits` | Commits on `main` are verifiably authored (squash merges made in the UI are signed by GitHub). |
| `require_linear_history` | Makes "no merge commits" an explicit rule instead of a side effect of squash-only. |
| `require_code_scanning_results` | Blocks merges when CodeQL finds errors or high/critical security alerts. |
| `protect_release_tags` | Release tags (`v*`) can't be deleted or moved, so published versions are immutable. |
| `secret_scanning_non_provider_patterns` | Also catches generic secrets such as private keys and connection strings. |
| `restrict_actions_to_verified` (+ `allowed_actions_patterns`) | Only GitHub-owned, verified-creator and explicitly allowed actions run. This adds to SHA pinning. |
| `archive_on_destroy` (**on** by default) | `terraform destroy` can never delete code. |

### In the repository itself

- **CODEOWNERS** with at least `/.github/ @owner`, so workflow changes need owner review.
- **SECURITY.md** describing how to use private vulnerability reporting.
- **dependabot.yml** covering `github-actions` (keeps the pinned SHAs current)
  and the Python ecosystem (`uv` / `pip`).
- An explicit least-privilege `permissions:` block in every workflow.
  python-base already does this.

### For this Terraform project

- **Remote state with locking** (see the commented block in [versions.tf](versions.tf)).
  The state contains repository metadata and must not be lost.
- Authenticate with a **GitHub App or fine-grained PAT** scoped to the target
  repos rather than a classic PAT.
- **CI for the configuration**: `terraform fmt -check`, `terraform validate`,
  `tflint` and `trivy config .` on every PR. `terraform plan` on PR, `apply` on merge.
- **Keep the provider current**: commit `.terraform.lock.hcl` and let
  Dependabot (`package-ecosystem: terraform`) propose provider bumps. Newer
  versions may add native support for the [Known gaps](#known-gaps).
- With many near-identical repositories, consider a single state instead of one
  workspace per repository: wrap this configuration in a module and call it with
  `for_each` over a map of repositories.
