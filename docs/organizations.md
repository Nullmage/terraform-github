# Organizations

Optional. Terraform can also manage an organization: its settings, Actions
policy, security defaults for new repositories, rulesets, members and teams.
Nothing of this is looked up or changed until you add an organization file.

- [Set up](#set-up)
- [Adopt an organization](#adopt-an-organization)
- [What is managed](#what-is-managed)
- [Members and teams](#members-and-teams)
- [Stop managing an organization](#stop-managing-an-organization)
- [Known gaps](#known-gaps)

## Set up

The token must belong to an organization owner and have the `admin:org` scope:

```powershell
gh auth refresh -h github.com -s admin:org
$env:GITHUB_TOKEN = gh auth token     # bash: export GITHUB_TOKEN="$(gh auth token)"
```

### One workspace per owner

Each owner has its own Terraform workspace, and so its own state. The workspace
name **is** the owner, which keeps their files and state together. In the `default`
workspace, don't change `owner` once there is state.

| Workspace | Owner | Organization file | Repository files |
|---|---|---|---|
| `default` | `owner` in `terraform.tfvars` | `organization.yml` | `repos/` |
| `my-org` | `my-org` | `owners/my-org/organization.yml` | `owners/my-org/repos/` |

```powershell
terraform workspace new my-org        # later: terraform workspace select my-org
New-Item -ItemType Directory -Force owners/my-org
Copy-Item organization.yml.example owners/my-org/organization.yml   # then edit

terraform plan
terraform apply
```

Check which workspace is selected (`terraform workspace show`) before you apply.

`owners/` and `organization.yml` are ignored by git. Make `owners/my-org/` a
private git repository of its own to keep its history. `organization.yml` in the
root of this project has no history, so prefer a named workspace.

An organization can be managed without any of its repositories. If no repository
files are found, Terraform therefore only warns. Take that warning seriously if you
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
- `web_commit_signoff_required` is turned off unless you set it.
- The profile and billing email keep their current values unless you set them.

## What is managed

| Area | Setting | Resource |
|---|---|---|
| Member privileges | base permission (required, no default), creating repositories ✘ and Pages ✘, forking private repositories ✘ | `github_organization_settings` |
| Projects | organization ✔, repositories ✔ | `github_organization_settings` |
| Actions | only GitHub-owned, verified and explicitly allowed actions, full-length SHA pinning required | `github_actions_organization_permissions` |
| Workflow token | read-only, Actions can't approve PRs | `github_actions_organization_workflow_permissions` |
| Fork pull requests | workflows need approval for all external contributors | `terraform_data` + `gh api` |
| New public repositories | Dependabot alerts and security updates, secret scanning, push protection, private vulnerability reporting | `terraform_data` + `gh api` |
| New private and internal repositories | Dependabot alerts and security updates; secret scanning is opt-in, because it turns on GitHub Advanced Security, which uses paid licences | `terraform_data` + `gh api` |
| Rulesets (opt-in) | default branches: block deletion and force push, require PR; `v*` tags can't be deleted or moved | `github_organization_ruleset` |
| Members and teams (opt-in) | see below | `github_membership`, `github_team`, `github_team_members`, `github_team_repository` |

The security settings are two code security configurations, `terraform-public` and
`terraform-private`. They are the defaults for *new* repositories, aren't enforced
and aren't attached to existing repositories.

The rulesets need GitHub Team or Enterprise. The plan fails on GitHub Free. They
cover every repository, including those not managed here, so they don't require
status checks, CodeQL results or signed commits.

Terraform warns when the organization doesn't require two-factor authentication
(GitHub has no API to change that) and when it has only one owner.

Not managed: SSO, IP allow lists, webhooks, secrets, custom roles, runners, nested
teams and team notification settings.

### Actions policy and repositories

GitHub refuses a list of allowed actions per repository when the organization
restricts actions, which it does by default here. The organization's policy then
applies, and the plan fails if a repository file sets `allowed_actions_patterns` or
`restrict_actions_to_verified`. Move those patterns to the organization file.

If repositories of the organization were already managed before you added the
organization file, take their own policy out of the state first. Otherwise the apply
can fail with a 409 error:

```powershell
terraform state rm 'module.repositories["my-repo"].github_actions_repository_permissions.this[0]'
```

To keep a policy per repository, set `restrict_actions_to_verified: false` in the
organization file.

## Members and teams

```yaml
members:
  alice: admin
  bob: member
teams:
  platform:
    maintainers: [alice]
    members: [bob]
    repositories:
      my-repo: push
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

Deleting the organization file makes the plan **fail** on purpose. Otherwise
Terraform would remove the listed members and teams, and set the billing email to
`email@example.com`. Change the state first:

```powershell
terraform state rm module.organization
```

Then delete the file. GitHub keeps all current settings.

For the same reason, `terraform destroy` fails in a workspace that manages an
organization, also for its repositories.

## Known gaps

1. Settings applied with `gh api` (fork pull request approval and the security
   configurations) are re-applied when their inputs change, but drift made in the
   UI is **not detected**. To re-apply, use `-replace`, for example
   `terraform apply -replace='module.organization[0].terraform_data.fork_pr_approval'`.
2. The security configurations stay on GitHub when you stop managing the
   organization.
3. Someone who hasn't accepted their invitation doesn't count as a team member yet,
   so the plan keeps showing them as a change until they do.
4. Profile fields can be changed but not cleared. Clear them on GitHub.
5. The state contains the billing email address.
