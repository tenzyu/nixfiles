{
  lib,
  pkgs,
}: let
  # 0.46.0 in nixos-unstable fails pythonMetadataCheck (headroom-ai).
  # Keep Responses tool output exact unless a large log can be recovered.
  base = pkgs.stable.headroom;
  runtimeDirectory = "headroom";
in {
  inherit runtimeDirectory;
  readyFile = "${runtimeDirectory}/ready";
  probe = "${lib.getExe pkgs.curl} -q -fs --noproxy '*' --max-time 2";
  package = pkgs.symlinkJoin {
    inherit (base) name meta;
    paths = [base];
    nativeBuildInputs = [pkgs.patch];
    postBuild = ''
      site=${pkgs.stable.python3.sitePackages}
      handler=headroom/proxy/handlers/openai.py
      cp --remove-destination "${base}/$site/$handler" "$out/$site/$handler"
      patch -d "$out/$site" -p1 < ${./headroom-responses.patch}
      rm "$out/bin/headroom"
      substitute ${lib.getExe base} "$out/bin/headroom" \
        --replace-fail "${base}/$site" "$out/$site"
      chmod +x "$out/bin/headroom"
    '';
  };
}
