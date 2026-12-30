# Shared by the *.test.sh files, which source it and end with: exit "$failed"
# shellcheck shell=bash disable=SC2034 # the test files use $failed
failed=0

expect() { # name, expected, actual
  if [[ $2 == "$3" ]]; then
    echo "ok    $1"
  else
    echo "FAIL  $1: expected '$2', got '$3'"
    failed=1
  fi
}

expect_contains() { # name, needle, haystack
  if grep -Fq -- "$2" <<< "$3"; then
    echo "ok    $1"
  else
    echo "FAIL  $1: expected output to contain '$2'"
    failed=1
  fi
}

# Runs a command silently, and prints yes if it succeeds or no if it fails.
succeeds() {
  if "$@" > /dev/null 2>&1; then echo yes; else echo no; fi
}
