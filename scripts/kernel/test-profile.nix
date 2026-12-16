lib: let
  resolve = profile:
    import ./profile.nix {
      inherit lib profile;
      observed = ["seen"];
      boot = {
        initrd.availableKernelModules = ["autofs" "usb-storage"];
        initrd.kernelModules = ["early"];
        kernelModules = ["late"];
      };
    };
  empty = resolve {};
  added = resolve {
    device = {
      modules = ["usb_storage" "extra"];
      symbols = ["REQUIRED"];
      selectModules = ["SELECTOR"];
      keep = ["drivers/device"];
      probes = [["hash" "test"]];
    };
  };
in
  assert empty.modules == ["seen" "autofs4" "usb_storage" "early" "late"];
  assert empty.symbols == [] && empty.probes == [];
  assert added.modules == empty.modules ++ ["extra"];
  assert added.selectors == ["SELECTOR"] && added.symbols == ["SELECTOR" "REQUIRED"];
  assert added.keepWithout ["device"] == "" && added.keepWithout [] == "drivers/device" && added.probes == [["hash" "test"]];
  assert !(builtins.tryEval (resolve {typo.moduls = ["lost"];})).success;
  assert !(builtins.tryEval (resolve {typo.selectModules = ["BAD NAME"];})).success; true
