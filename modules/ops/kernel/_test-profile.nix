lib: let
  resolve = profile:
    import ./_profile.nix {
      inherit lib profile;
      observed = ["seen"];
      boot = {
        initrd.availableKernelModules = ["autofs" "usb-storage"];
        initrd.kernelModules = ["early"];
        kernelModules = ["late"];
      };
    };
  empty = resolve {};
  rejects = group: !(builtins.tryEval (resolve {invalid = group;})).success;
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
  assert empty.modules == ["seen" "autofs4" "usb_storage" "early"];
  assert empty.runtimeModules == ["late"];
  assert empty.symbols == [] && empty.probes == [];
  assert added.modules == ["seen" "autofs4" "usb_storage" "early" "extra"];
  assert added.selectors == ["SELECTOR"] && added.symbols == ["SELECTOR" "REQUIRED"];
  assert added.keepWithout ["device"] == "" && added.keepWithout [] == "drivers/device" && added.probes == [["hash" "test"]];
  assert rejects {moduls = ["lost"];};
  assert rejects {selectModules = ["BAD NAME"];};
  assert rejects {keep = ["net/.*"];};
  assert rejects {keep = ["crypto:net"];};
  assert rejects {modules = ["../bad"];};
  assert rejects {probes = [["hash"]];}; true
