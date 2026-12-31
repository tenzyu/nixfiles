{
  outputs = {nixpkgs, ...}: {
    ciPlaceholder = true;
    # Host policy inspects the system derivation. Fail if any build needs the CLI.
    packages.x86_64-linux.default = nixpkgs.legacyPackages.x86_64-linux.runCommand "unavailable-agent-harness" {} ''
      echo "agent-harness requires the local Git checkout" >&2
      exit 1
    '';
  };
}
