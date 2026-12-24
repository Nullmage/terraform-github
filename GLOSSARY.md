# terraform-github

Applies secure, consistent settings to GitHub repositories, whether they are new
or already exist.

## Language

**Adopt**:
To bring a repository that already exists on GitHub under management.
_Avoid_: Import, take over

**Descriptive setting**:
A setting that describes one repository (its description, homepage or topics)
and is left alone unless stated.
_Avoid_: Metadata, identity setting

**Hardened default**:
A setting applied to every managed repository, including one that is
**adopted**, unless that repository opts out.
_Avoid_: Baseline, best practice
