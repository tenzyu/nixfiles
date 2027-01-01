# Maintain the neko5 kernel

Follow [boot and recovery](../../human/cookbook/neko5-kernel-profile.md). Review both pins after `just lock update`. Use `just lock update nixpkgs` for apps and modules, `just lock update nixpkgs-stable` for both neko5 kernels and neko7.

## Resolve before compiling

Save the config before editing.

```sh
reference_dir=$(mktemp -d) &&
config=$(nix build --no-link --print-out-paths --no-update-lock-file --no-write-lock-file \
  .#nixosConfigurations.neko5.config.boot.kernelPackages.kernel.configfile) &&
  cp -- "$config" "$reference_dir/neko5.config"
```

| Command | Check |
| --- | --- |
| `just kernel config` | Compare against host-patched Zen. Check observations, initrd, boot modules and [reserves](../../../modules/hosts/neko5/system/_profile.nix) after olddefconfig. |
| `just kernel config --reference "$reference_dir/neko5.config"` | Compare revisions in the same shell. Resolve unknown mappings and lost capabilities before building. |
| `just kernel cost` | Require identical baselines across Perl settings. Compare each omission and all omissions independently. |

Use neko5.modules on every builder. Request missing selectors before olddefconfig. Preserve Comet Lake, HDA, AVS, SoundWire and dynamic crypto including iwd CMAC. Keep AF_ALG probes in host policy. For legacy ipset or IPVS restore `net/netfilter` in `networkAndVM.keep`.

## Experiments on idle neko7

Use the daemon sandbox, stable `/build/source` and `/build/build` paths and SDK rewrites for external modules. Reserve full build space. Never install or publish experimental outputs. Keep Rust prerequisites for generated exports, external modules and docs.

| Command | Acceptance |
| --- | --- |
| `just kernel probe` | Inherit a seed and compare four cold objects bytewise. Optional PREVIOUS_CONFIG takes a realised store path. |
| `just kernel lab sched`, `just kernel lab full` | Scheduler or image and modules without packaging patches. |
| `just kernel lab bench` | Require hits and matching hashes across three empty caches. |
| `just kernel warm` | Replay reference seed alone. Require identical config, bzImage, System.map and installed modules. Time compilation and export separately. Explain misses. |
| `just kernel warm incremental` | Reserve two trees. Save report. Require one config change. Verify affected objects and image change. Match fresh/no-op and incremental/fresh manifests. Repeat under matched load. |

## Seed budget

Allow 2 GiB decoded in `/var/lib/neko5-kernel/shared/raw`, 1 GiB framed per generation plus index, staged import, roots, overhead and scratch. Use a read-only backend and private patch seeds.

Check hits and misses in `nix log .#nixosConfigurations.neko5.config.boot.kernelPackages.kernel`. Run `just kernel seed-report BEFORE AFTER` on verified kcache directories with ccache 4.14. Compare retained results via `ccache --inspect`. Missing keys are inconclusive. Check backend integrity and same-object CCACHE_DEBUG inputs across derivations. Keep traces private outside seeds. Never ignore autoconf.h.
