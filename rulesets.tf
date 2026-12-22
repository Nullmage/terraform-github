# Adopt an existing branch ruleset instead of creating a duplicate.
import {
  for_each = var.existing_ruleset_id == null ? toset([]) : toset([tostring(var.existing_ruleset_id)])
  to       = github_repository_ruleset.protect_main
  id       = "${var.repository_name}:${each.value}"
}

resource "github_repository_ruleset" "protect_main" {
  name        = "Protect main"
  repository  = github_repository.this.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion                = true
    non_fast_forward        = true
    required_signatures     = var.require_signed_commits
    required_linear_history = var.require_linear_history

    pull_request {
      allowed_merge_methods             = ["squash"]
      required_approving_review_count   = var.required_approving_review_count
      dismiss_stale_reviews_on_push     = var.dismiss_stale_reviews_on_push
      require_code_owner_review         = var.require_code_owner_review
      require_last_push_approval        = var.require_last_push_approval
      required_review_thread_resolution = var.required_review_thread_resolution
    }

    dynamic "required_status_checks" {
      for_each = length(var.required_status_checks) > 0 ? [1] : []
      content {
        strict_required_status_checks_policy = var.strict_required_status_checks
        do_not_enforce_on_create             = false

        dynamic "required_check" {
          for_each = toset(var.required_status_checks)
          content {
            context        = required_check.value
            integration_id = var.required_status_checks_integration_id
          }
        }
      }
    }

    dynamic "required_code_scanning" {
      for_each = var.require_code_scanning_results ? [1] : []
      content {
        required_code_scanning_tool {
          tool                      = "CodeQL"
          alerts_threshold          = "errors"
          security_alerts_threshold = "high_or_higher"
        }
      }
    }
  }
}

# Release tags can be created but never deleted or moved.
resource "github_repository_ruleset" "release_tags" {
  count = var.protect_release_tags ? 1 : 0

  name        = "Protect release tags"
  repository  = github_repository.this.name
  target      = "tag"
  enforcement = "active"

  conditions {
    ref_name {
      include = var.release_tag_patterns
      exclude = []
    }
  }

  rules {
    deletion         = true
    update           = true
    non_fast_forward = true
  }
}
