name: graph: flake: let
  inventory = flake.featureInventory;
  effective = row: let
    origin = builtins.foldl' (node: key: node.${key} or {}) inventory.origins row.originPath;
  in
    row // {effective = origin.files or [];};
in {
  inherit (inventory) claims;
  rows =
    if name == null
    then inventory.features
    else map effective (builtins.filter (row: row.feature == name) inventory.features);
  checkSources =
    if graph
    then {}
    else inventory.checkSources;
  checks =
    if graph
    then []
    else builtins.attrNames flake.checks.x86_64-linux;
}
