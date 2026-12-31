{
  lib,
  kernel,
  rom,
  endpoints,
  cacheInputs,
  computeIdentity,
}: let
  kernelRoot = "result";
  kernelOutputs = {
    kernel = "out";
    modules = "modules";
  };
  reserved = ["rom" kernelRoot "monitor"] ++ builtins.attrNames kernelOutputs;
  jobs =
    [(lib.nameValuePair "rom" rom)]
    ++ lib.mapAttrsToList (name: package:
      assert lib.assertMsg (builtins.match "[a-z][a-z0-9-]*" name != null && !(lib.elem name reserved)) "Invalid cache input: ${name}";
        lib.nameValuePair name package)
    cacheInputs
    ++ [(lib.nameValuePair kernelRoot kernel)];
  targets = lib.listToAttrs jobs;
in {
  inherit targets;
  requests =
    map (job: {
      root = job.name;
      seed = lib.optionalString (job.name == kernelRoot) "kcache";
      outputs = lib.optionalString (job.name == kernelRoot) "^${lib.concatStringsSep "," (lib.attrValues kernelOutputs)}";
    })
    jobs;
  plan = assert kernel.isZen && kernel.meta.license.spdxId == "GPL-2.0-only"; {
    producer = {inherit (computeIdentity) host keyName;};
    cachePort = endpoints.nix-cache.port;
    notifyPort = endpoints.kernel-notify.port;
    config = kernel.configfile.outPath;
    outputs =
      lib.mapAttrs (_: package: package.outPath) (removeAttrs targets [kernelRoot])
      // lib.mapAttrs (_: output: kernel.${output}.outPath) kernelOutputs
      // {monitor = rom.monitor.outPath;};
  };
}
