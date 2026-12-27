# Each operation keeps its own indirect GC root until its last consumer exits.
begin_result() {
  [[ ! -e result || -L result ]] || die 'Refusing to replace a non-symlink result.'
  result_dir=$(mktemp -d)
  trap 'rm -rf -- "$result_dir"' EXIT
}

verify_result() {
  [[ $(readlink -e "$result_dir/result") == "$1" ]] || die 'Result link differs from build output.'
  nix-store --store daemon --check-validity "$1"
}

# Only publication of the latest verified result is checkout-wide.
publish_result() (
  exec {checkout_fd}<.
  flock "$checkout_fd"
  [[ ! -e result || -L result ]] || die 'Refusing to replace a non-symlink result.'
  nix-store --store daemon --realise "$1" --add-root "$PWD/result" --indirect >/dev/null
)
