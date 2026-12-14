# Named composition of ordinary Nix values

[Implementation](../../lib/composition.nix) · [Tests](../../tests/framework/shared.nix)

Nix has three forms of composition:
- Pure value transformation: `lib.pipe`.
- Fixed-point overlay extension: `lib.composeManyExtensions` / `lib.extends`.
- NixOS module definitions: `imports`, `lib.mkMerge` and type/priority merge.

These are not equivalent. In particular, Nix attrset `//` is a **shallow
overwrite**, not NixOS option merging. A shallow overwrite cannot preserve the type and priority rules of NixOS option merging.

## Named disjoint layers

The existing `lib.unionOfDisjoint` fails on overlapping *accessed* keys,
but does not record which source supplied each key. `namedDisjoint` checks key ownership and records the source layer.
It fails on overlapping keys when evaluation demands the merged attrset,
without forcing the layer's values.

```nix
let
	result = composition.namedDisjoint {
		label = "home-context";
		layers = [
			{name = "shared"; attrs = {flakePath = "/repo";};}
			{name = "home"; attrs = {homeStateVersion = "26.11";};}
		];
	};
in {
	values = result.merged;
	provenance = result.owners; # {flakePath = "shared"; homeStateVersion = "home";}
}
```

Use this only for ordinary Nix values with independent ownership (for example, Jay shortcut layers). Native NixOS option-definition wrappers such as `lib.mkIf` and `lib.mkMerge` belong in the native module system. The helper validates top-level keys without forcing nested values.
