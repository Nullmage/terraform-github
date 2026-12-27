resource "github_repository_ruleset" "protect_main" {
  count = var.protect_default_branch ? 1 : 0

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
      # What the repository allows, because a mismatch could block every PR.
      allowed_merge_methods = compact([
        var.allow_merge_commit ? "merge" : "",
        var.allow_squash_merge ? "squash" : "",
        var.allow_rebase_merge ? "rebase" : "",
      ])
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
          alerts_threshold          = var.code_scanning_alerts_threshold
          security_alerts_threshold = var.code_scanning_security_alerts_threshold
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
