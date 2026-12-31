# toFile already returns a store path. Re-importing it with builtins.path
# changes its address under Nix and fails under iets.
builtins.toFile
