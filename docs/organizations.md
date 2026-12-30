# Organizations

Optional. Terraform can also manage an organization: its settings, Actions
policy, security defaults for new repositories, rulesets, members and teams.
Nothing of this is looked up or changed until you set `organization` in the owner's
file.

- [Set up](#set-up)
- [Adopt an organization](#adopt-an-organization)
- [What is managed](#what-is-managed)
- [Change on GitHub](#change-on-github)
- [Members and teams](#members-and-teams)
- [Stop managing an organization](#stop-managing-an-organization)
- [Known gaps](#known-gaps)

## Set up

The token must belong to an organization owner and have the `admin:org` scope:

```powershell
gh auth refresh -h github.com -s admin:org
$env:GITHUB_TOKEN = gh auth token     # bash: export GITHUB_TOKEN="$(gh auth token)"
```

An organization is an owner like any other, with its own file and workspace (see
[Usage](../README.md#usage)). Its settings go in `organization`, next to
`repositories`:

```hcl
# owners/my-org.tfvars
owner       = "my-org"
subscription = "free" # or team, enterprise

organization = {
  default_repository_permission = "none"
}

repositories = {
  my-repo = { visibility = "private" }
}
```

```powershell
Copy-Item owner.tfvars.example owners/my-org.tfvars       # then edit
terraform workspace new my-org        # later: terraform workspace select my-org

terraform plan -var-file="owners/my-org.tfvars"
terraform apply -var-file="owners/my-org.tfvars"
```

[defaults.organization.auto.tfvars](../defaults.organization.auto.tfvars) shows what an
organization gets if you set nothing but `default_repository_permission`; your file only needs
what differs.
[modules/organization/variables.tf](../modules/organization/variables.tf) describes
the settings. In addition, `existing_ruleset_id` adopts an existing default-branch
ruleset instead of adding a second one.

An organization can be managed without any of its repositories. If `repositories` is
empty, Terraform therefore only warns. Take that warning seriously if you
do manage repositories: applying would archive them.

## Adopt an organization

An organization always exists already, so it is adopted, never created. Check the
first plan: it must show `will be imported` for the settings, the Actions policy
and the workflow permissions. Read the in-place updates:

- `default_repository_permission` has no default. Lowering it can remove members'
  access to private repositories and delete their private forks.
- Members lose the right to create repositories and Pages, and to fork private
  repositories, unless you allow it.
- Actions is restricted to GitHub-owned, verified and listed actions, pinned to a
  full-length SHA, in **every** repository, including those not managed here. It is
  also turned on for all repositories if it was limited to selected ones.
- On GitHub Team and Enterprise, new [rulesets](#rulesets) cover **every** repository.
- [Deploy keys](#deploy-keys) are turned off, which disables the existing ones.
- `web_commit_signoff_required` is turned off unless you set it.
- The profile and billing email keep their current values unless you set them.

## What is managed

| Area | Setting | Resource |
|---|---|---|
| Member privileges | base permission (required, no default), creating repositories ✘ and Pages ✘, forking private repositories ✘ | `github_organization_settings` |
| Deploy keys | ✘ | `terraform_data` + `gh api` |
| Projects | organization ✔, repositories ✔ | `github_organization_settings` |
| Actions | only GitHub-owned, verified and explicitly allowed actions, full-length SHA pinning required | `github_actions_organization_permissions` |
| Workflow token | read-only, Actions can't create or approve PRs | `github_actions_organization_workflow_permissions` |
| Fork pull requests | workflows need approval for all external contributors | `terraform_data` + `gh api` |
| New public repositories | Dependabot alerts and security updates, secret scanning, push protection, private vulnerability reporting | `terraform_data` + `gh api` |
| New private and internal repositories | Dependabot alerts and security updates; secret scanning is opt-in, because it turns on GitHub Advanced Security, which uses paid licences | `terraform_data` + `gh api` |
| Rulesets (GitHub Team and Enterprise) | default branches: block deletion and force push, require PR; `v*` tags can't be deleted or moved | `github_organization_ruleset` |
| Members and teams (opt-in) | see below | `github_membership`, `github_team`, `github_team_members`, `github_team_repository` |

The security settings are two code security configurations, `terraform-public` and
`terraform-private`. They are the defaults for *new* repositories, aren't enforced
and aren't attached to existing repositories.

Terraform warns when:

- `subscription` isn't the organization's plan
- the organization still allows deploy keys, and they are about to be turned off
- the organization doesn't require two-factor authentication
- members with admin access to a repository can delete it, or make it public
- the organization has only one owner

If one of the last three is deliberate, hide its warning. This changes nothing on GitHub:
`two_factor_required = false` doesn't turn two-factor authentication off. Warnings you
don't list are still shown.

```hcl
organization = {
  default_repository_permission = "none"

  warn = {
    two_factor_required                = false
    members_can_delete_repositories    = false
    members_can_change_repo_visibility = false
    single_owner                       = false
  }
}
```

Not managed: SSO, IP allow lists, webhooks, secrets, custom roles, runners, nested
teams and team notification settings.

### Rulesets

With `subscription` set to `team` or `enterprise`, two rulesets are on by default. GitHub
Free doesn't have them, so there they are off, and the plan fails if you turn them on.

They cover every repository, including those not managed here, so they don't require
status checks, CodeQL results or signed commits. Before the first apply:

- Look for automation that pushes directly to a default branch, in any repository. It
  will be blocked, because changes need a pull request.
- If the organization already has a default-branch ruleset, set `existing_ruleset_id`
  (`gh api orgs/MY-ORG/rulesets`). Otherwise a second one is created next to it.

If several rulesets cover a branch, GitHub applies the strictest rule of each kind. A
repository can therefore require more than the organization, but not less: with
`required_approving_review_count = 1` in `organization`, every repository needs an
approval, whatever its own settings say. The same goes for `dismiss_stale_reviews_on_push`
and `required_review_thread_resolution`.

To leave repositories out of the default-branch ruleset, for example because a bot pushes
directly, list their names or patterns:

```hcl
organization = {
  default_repository_permission   = "none"
  protect_default_branches_except = ["my-bot-repo", "legacy-*"]
}
```

Their release tags stay protected. A repository that is managed here also has a ruleset of
its own, which you turn off with `protect_default_branch = false` in the repository.

To opt out for every repository, set `protect_default_branches = false` or `protect_release_tags = false` in
`organization`.

### Deploy keys

A deploy key gives access to one repository, doesn't expire and isn't tied to a person.
GitHub turns them off for new organizations, and so do these defaults. This **disables
every existing deploy key** in the organization. If something still uses one, set
`deploy_keys_enabled = true` in `organization` until it has moved to, for example, a
GitHub App.

### Actions policy and repositories

GitHub refuses a list of allowed actions per repository when the organization
restricts actions, which it does by default here. The organization's policy then
applies, and the plan fails if a repository or `repository_overrides` sets
`allowed_actions_patterns` or `restrict_actions_to_verified`. Move those patterns to
`organization`.

If repositories of the organization were already managed before you set
`organization`, take their own policy out of the state first. Otherwise the apply
can fail with a 409 error:

```powershell
terraform state rm 'module.repositories["my-repo"].github_actions_repository_permissions.this[0]'
```

To keep a policy per repository, set `restrict_actions_to_verified = false` in
`organization`.

Workflows can only create and approve pull requests if both the organization and the
repository allow it. Set `allow_actions_to_create_and_approve_prs = true` in `organization`, and
in each repository that needs it. The plan fails if only the repository sets it. Repositories
that aren't managed here can then turn it on themselves.

## Change on GitHub

Terraform can't change these. Check them once, in the organization's settings:

- **Require two-factor authentication.** Members without it lose access until they turn it
  on, so tell them first.
- **Don't let repository admins delete or transfer repositories, or change their
  visibility.**
- **Restrict personal access tokens (classic).** GitHub allows them by default, and they
  don't need to expire. Fine-grained tokens need an owner's approval by default; keep that.
  Make sure that Terraform's own token isn't a classic one before you restrict them.
- **Keep the restrictions on OAuth apps on**, which is the default.

## Members and teams

```hcl
organization = {
  default_repository_permission = "none"

  members = {
    alice = "admin"
    bob   = "member"
  }

  teams = {
    platform = {
      maintainers  = ["alice"]
      members      = ["bob"]
      repositories = { my-repo = "push" }
    }
  }
}
```

> [!WARNING]
> - Deleting someone from `members` **removes them from the organization**.
>   Deleting the whole `members` key removes everyone who was listed.
> - Deleting or renaming a team **deletes that team** on GitHub, with its access to
>   repositories.

- Members who were never listed are left alone. The plan warns and names them.
- If a team lists anyone, everyone else is removed from it. A team that lists
  nobody keeps its members.
- Organization owners are always maintainers of their teams, whatever you list.
- Adding someone to a team who isn't a member invites them to the organization.
  List them under `members` too.
- An existing team is found by its name and adopted. Its description and privacy
  stay as they are unless you set them.

To stop managing a member or team without removing it, change the state first:

```powershell
terraform state rm 'module.organization[0].github_membership.this["bob"]'
```

## Stop managing an organization

Removing `organization` from the owner's file makes the plan **fail** on purpose. Otherwise
Terraform would remove the listed members and teams, and set the billing email to
`email@example.com`. Change the state first:

```powershell
terraform state rm module.organization
```

Then remove `organization`. GitHub keeps all current settings.

For the same reason, `terraform destroy` fails in a workspace that manages an
organization, also for its repositories.

## Known gaps

1. Settings applied with `gh api` (fork pull request approval, deploy keys and the security
   configurations) are re-applied when their inputs change, but drift made in the
   UI is **not detected**. To re-apply, use `-replace`, for example
   `terraform apply -var-file="owners/my-org.tfvars" -replace='module.organization[0].terraform_data.fork_pr_approval'`.
2. The security configurations stay on GitHub when you stop managing the
   organization.
3. Someone who hasn't accepted their invitation doesn't count as a team member yet,
   so the plan keeps showing them as a change until they do.
4. Profile fields can be changed but not cleared. Clear them on GitHub.
5. The state contains the billing email address.
