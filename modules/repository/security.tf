resource "github_repository_vulnerability_alerts" "this" {
  repository = github_repository.this.name
  enabled    = true
}

resource "github_repository_dependabot_security_updates" "this" {
  repository = github_repository.this.name
  enabled    = true

  # Security updates require vulnerability alerts to be enabled first.
  depends_on = [github_repository_vulnerability_alerts.this]
}

###############################################################################
# Settings not supported by the integrations/github provider (v6.13).
# Applied with the GitHub CLI, which must be installed and authenticated
# (gh honours GITHUB_TOKEN/GH_TOKEN). Commands are kept shell-neutral so they
# run under both cmd.exe (Windows default) and /bin/sh. Do not use quotes: cmd.exe
# passes them on as literal characters.
# They re-run whenever their inputs change. Drift made in the UI is NOT
# detected; see Known gaps in the README for how to re-apply.
###############################################################################

locals {
  # Secret scanning, CodeQL and private vulnerability reporting are always available for
  # public repositories. Elsewhere GitHub may refuse even to turn them off, so there they
  # are only managed while they are on.
  public = var.visibility == "public"

  repo_api = "repos/${github_repository.this.full_name}"

  codeql_args = var.enable_codeql_default_setup ? join(" ", concat(
    ["-f state=configured", "-f query_suite=${var.codeql_query_suite}"],
    [for l in var.codeql_languages : "-f languages[]=${l}"],
  )) : "-f state=not-configured"
}

resource "terraform_data" "private_vulnerability_reporting" {
  count = local.public || var.enable_private_vulnerability_reporting ? 1 : 0

  triggers_replace = [
    github_repository.this.repo_id,
    var.enable_private_vulnerability_reporting,
  ]

  provisioner "local-exec" {
    command = "gh api --method ${var.enable_private_vulnerability_reporting ? "PUT" : "DELETE"} ${local.repo_api}/private-vulnerability-reporting --silent"
  }
}

resource "terraform_data" "immutable_releases" {
  triggers_replace = [
    github_repository.this.repo_id,
    var.enable_immutable_releases,
  ]

  provisioner "local-exec" {
    command = "gh api --method ${var.enable_immutable_releases ? "PUT" : "DELETE"} ${local.repo_api}/immutable-releases --silent"
  }
}

resource "terraform_data" "codeql_default_setup" {
  count = local.public || var.enable_codeql_default_setup ? 1 : 0

  triggers_replace = [
    github_repository.this.repo_id,
    local.codeql_args,
  ]

  provisioner "local-exec" {
    command = "gh api --method PATCH ${local.repo_api}/code-scanning/default-setup ${local.codeql_args} --silent"
  }

  # Default setup runs on GitHub Actions, so configure Actions first.
  depends_on = [github_actions_repository_permissions.this]
}

# A warning, not an error: a CodeQL workflow in the repository also satisfies
# the rule.
check "code_scanning_results_available" {
  assert {
    condition     = var.enable_codeql_default_setup || !var.require_code_scanning_results || !var.protect_default_branch
    error_message = "${var.name}: require_code_scanning_results is on but CodeQL default setup is off. Unless the repository runs CodeQL from its own workflow, no pull request can be merged. Set require_code_scanning_results to false."
  }
}
