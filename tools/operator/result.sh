# The result symlink is one mutable resource per working directory.
# Hold the directory inode lock through publication and activation; no lock
# file or environment-supplied bypass. Native Nix/NH still own their stores.
lock_result() {
  exec {result_lock_fd}<. || die 'Cannot open the result directory.'
  flock -n "$result_lock_fd" || die 'Another operator operation owns this checkout result.'
  [[ ! -e result || -L result ]] || die 'Refusing to replace a non-symlink result.'
}

verify_result() {
  local expected=$1
  [[ $(readlink -e result) == "$expected" ]] || die 'Result link differs from build output.'
  nix-store --store daemon --check-validity "$expected"
}
