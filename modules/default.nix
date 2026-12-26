{inputs, ...}: let
  inherit (inputs) import-tree;
  integration = ".*/integrations/.*";
in {
  # Nix merges list options in module order. Load integrations after their features.
  imports = [
    (import-tree [./hosts ./framework ./checks ./workloads])
    (import-tree.matchNot integration ./features)
    (import-tree.match integration ./features)
  ];
}
