###############################################################################
# Code security configurations: the security settings a new repository starts
# with. They are not enforced, so a repository can still differ, and existing
# repositories are left alone.
#
# Not supported by the integrations/github provider (v6.13), so applied with the
# GitHub CLI. The rules in modules/repository/security.tf apply here too: no
# quotes, and therefore no spaces, in commands. Drift made in the UI is NOT
# detected; see Known gaps in docs/organizations.md.
###############################################################################

locals {
  configurations_api = "orgs/${local.login}/code-security/configurations"

  private_secret_scanning = var.enable_private_secret_scanning ? "enabled" : "disabled"

  security_configurations = {
    public = {
      name        = "terraform-public"
      default_for = "public"
      settings = {
        advanced_security               = "enabled" # GitHub refuses secret scanning without it; free for public repositories
        dependency_graph                = "enabled"
        dependabot_alerts               = "enabled"
        dependabot_security_updates     = "enabled"
        secret_scanning                 = "enabled"
        secret_scanning_push_protection = "enabled"
        private_vulnerability_reporting = "enabled"
      }
    }
    private = {
      name        = "terraform-private"
      default_for = "private_and_internal"
      settings = {
        advanced_security               = local.private_secret_scanning
        dependency_graph                = "enabled"
        dependabot_alerts               = "enabled"
        dependabot_security_updates     = "enabled"
        secret_scanning                 = local.private_secret_scanning
        secret_scanning_push_protection = local.private_secret_scanning
      }
    }
  }

  security_configuration_args = {
    for key, configuration in local.security_configurations : key => join(" ", concat(
      ["-f name=${configuration.name}", "-f description=Managed-by-Terraform", "-f enforcement=unenforced"],
      [for setting, value in configuration.settings : "-f ${setting}=${value}"],
    ))
  }

  existing_configuration_ids = {
    for configuration in jsondecode(data.github_rest_api.security_configurations.body) : configuration.name => configuration.id
  }
  configuration_ids = {
    for configuration in jsondecode(data.github_rest_api.applied_security_configurations.body) : configuration.name => configuration.id
  }
}

data "github_rest_api" "security_configurations" {
  endpoint = "${local.configurations_api}?per_page=100"
}

# Names are unique, so an existing configuration is updated. That difference is
# left out of triggers_replace: it changes once the configuration is created.
resource "terraform_data" "security_configuration" {
  for_each = local.security_configurations

  triggers_replace = [
    var.existing.id,
    local.security_configuration_args[each.key],
  ]

  provisioner "local-exec" {
    command = join(" ", [
      "gh api --silent",
      contains(keys(local.existing_configuration_ids), each.value.name) ? "--method PATCH ${local.configurations_api}/${local.existing_configuration_ids[each.value.name]}" : "--method POST ${local.configurations_api}",
      local.security_configuration_args[each.key],
    ])
  }
}

# Read again, to get the ID of a configuration that was just created.
data "github_rest_api" "applied_security_configurations" {
  endpoint = "${local.configurations_api}?per_page=100"

  depends_on = [terraform_data.security_configuration]
}

resource "terraform_data" "default_security_configuration" {
  for_each = local.security_configurations

  triggers_replace = [
    lookup(local.configuration_ids, each.value.name, null),
    each.value.default_for,
  ]

  provisioner "local-exec" {
    command = "gh api --silent --method PUT ${local.configurations_api}/${local.configuration_ids[each.value.name]}/defaults -f default_for_new_repos=${each.value.default_for}"
  }

  lifecycle {
    precondition {
      condition     = contains(keys(local.configuration_ids), each.value.name)
      error_message = "${local.login}: the security configuration ${each.value.name} was deleted or renamed on GitHub. Create it again with -replace='module.organization[0].terraform_data.security_configuration[\"${each.key}\"]'."
    }
  }
}
