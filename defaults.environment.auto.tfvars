# The hardened defaults for deployment environments: what every environment of a
# repository gets unless its own settings say otherwise. Terraform loads this file by
# itself.
#
# Don't edit it for one owner. Override a setting in owners/<owner>.tfvars instead, in
# the environments of a repository or of repository_overrides (see README).
#
# Every setting is described in modules/environment/variables.tf.
#
# environment_defaults lists every setting. The other block is exceptions, for what
# GitHub only offers for private repositories on Enterprise.

environment_defaults = {
  # --- Which branches and tags may deploy ----------------------------------------
  restrict_deployment_refs   = true # off lets every branch deploy, and use the secrets
  deployment_branch_patterns = ["~DEFAULT_BRANCH"]
  deployment_tag_patterns    = [] # ["v*"] to deploy from release tags

  # --- Approval: one reviewer is enough, at most 6 -------------------------------
  reviewer_users      = []
  reviewer_teams      = []    # organizations only
  prevent_self_review = false # true with 2+ maintainers: nobody approves a deployment they started

  # --- Other ---------------------------------------------------------------------
  can_admins_bypass = false
  wait_timer        = 0  # minutes
  variables         = {} # not for secrets
}

# Private and internal repositories on every plan but Enterprise. The plan fails if one of
# these is changed there.
private_environment_defaults = {
  reviewer_users      = []
  reviewer_teams      = []
  prevent_self_review = false
  can_admins_bypass   = true
  wait_timer          = 0
}
