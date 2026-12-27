name: inventory:
map (row: let
  origin = builtins.foldl' (node: key: node.${key} or {}) inventory.origins row.originPath;
in
  row // {effective = origin.files or [];})
(builtins.filter (row: row.feature == name) inventory.features)
