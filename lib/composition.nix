{lib}: let
  validLabel = s: builtins.isString s && s != "";
in {
  # A collision is detected by key membership, not by forcing attribute
  # values. Unlike unionOfDisjoint, failure is immediate when the merged
  # attrset is demanded and identifies both contributing layers.
  namedDisjoint = {
    label,
    layers,
  }: let
    validLayer = layer:
      builtins.isAttrs layer
      && layer ? name
      && validLabel layer.name
      && layer ? attrs
      && builtins.isAttrs layer.attrs;
    checked =
      assert lib.assertMsg (validLabel label)
      "namedDisjoint: label must be a nonempty string";
      assert lib.assertMsg (builtins.isList layers)
      "namedDisjoint '${label}': layers must be a list";
      assert lib.assertMsg (builtins.all validLayer layers)
      "namedDisjoint '${label}': each layer requires a name and an attrset 'attrs'";
      let
        names = map (layer: layer.name) layers;
      in
        assert lib.assertMsg (builtins.length (lib.unique names) == builtins.length names)
        "namedDisjoint '${label}': duplicate layer names"; layers;
    result =
      lib.foldl'
      (state: layer: let
        keys = builtins.attrNames layer.attrs;
        collisions = lib.filter (key: builtins.hasAttr key state.owners) keys;
        details =
          lib.concatMapStringsSep ", "
          (key: "${key} (${state.owners.${key}} versus ${layer.name})")
          collisions;
      in
        assert lib.assertMsg (collisions == [])
        "namedDisjoint '${label}': collision: ${details}"; {
          # Only shallow *plain data* is composed. Never merge mkIf,
          # mkMerge or other NixOS option-definition sentinels this way.
          merged = state.merged // layer.attrs;
          owners = state.owners // lib.genAttrs keys (_: layer.name);
        })
      {
        merged = {};
        owners = {};
      }
      checked;
  in {
    inherit label;
    layerNames = map (layer: layer.name) checked;
    inherit (result) merged owners;
  };
}
