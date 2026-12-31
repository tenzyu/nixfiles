# Local packages

## Run a configured application

Run these commands from the checkout. They need Nix with flakes enabled.
They do not activate a user profile or switch the system.

```sh
nix run .#fastfetch
nix run .#starship -- print-config
nix shell .#yazi .#neovim -c yazi
nix build .#btop
```

Use `nix eval --json .#packages.x86_64-linux --apply builtins.attrNames`
to list the outputs for that system. The default btop, Starship and Yazi
packages use Catppuccin Mocha. Select the `-plain` variant to omit the theme.
Run only one variant of a program in a given profile.

Applications still have access to the files and credentials of the calling
user. Use a disposable account for an isolated test. A graphical client also
needs a compatible display session. A package cannot grant PAM access,
install a login shell or register a system service on a foreign machine.

Yazi uses packaged defaults for files missing from the user configuration.
Keep plugins and `init.lua` in the directory managed by `ya`. A user
`yazi.toml` or `theme.toml` replaces the corresponding packaged file.
The temporary view of both directories lasts for one Yazi process.

The direnv package loads nix-direnv before user libraries. It keeps
`DIRENV_CONFIG`, project approvals and strict mode under user control.
Test changes in a disposable home with `just check opencode-direnv`.

## Reuse a package

Add `inputs.nixfiles.url = "github:tenzyu/nixfiles";` to your flake and
pin the revision you intend to use. For unpublished changes use a local
`path:` input. With `inputs`, `pkgs` and `system` in scope, the same output
works in a development shell, a NixOS module or a native user profile.

```nix
devShells.${system}.default = pkgs.mkShell {
  packages = [inputs.nixfiles.packages.${system}.neovim];
};
```

```nix
# NixOS
environment.systemPackages = [inputs.nixfiles.packages.${system}.fastfetch];
```

```nix
# Inside a native user profile
home.packages = [inputs.nixfiles.packages.${system}.btop];
```

For repository changes, see [package maintenance](../../agent/playbooks/local-packages.md).
