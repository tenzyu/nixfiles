# Host-local cache policy for enabled SplitCast consumer roles.
# A release tag may differ from the flake rev; verify actual store paths.
let
  cache = (builtins.fromJSON (builtins.readFile ../nix/shared-caches.json)).splitcast;
in {
  extra-substituters = [cache.url];
  extra-trusted-public-keys = [cache.key];
}
