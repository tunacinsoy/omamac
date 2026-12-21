# shellcheck shell=bash
# The vm-skip workflow and test/vm_skip.bats source this file. A PR whose
# changed files are all docs, Markdown at the top level or bats files can't
# change what the one-liner installs, so it gets the `vm` status without a VM
# run. Every other file still needs test/vm.sh.

VM_SKIP_SAFE='^(docs/.+|[^/]+\.md|test/[^/]+\.bats)$'

# vm_skip_safe <files>: <files> is one changed path per line. Returns 0 only
# when there is at least one path and every path matches VM_SKIP_SAFE.
vm_skip_safe() {
  local path n=0
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    [[ $path =~ $VM_SKIP_SAFE ]] || return 1
    n=$((n + 1))
  done <<< "$1"
  [ "$n" -gt 0 ]
}
