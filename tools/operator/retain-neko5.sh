# The forced command supplies the root. The client supplies only a store path.
set -euo pipefail
request='^nixfiles-retain-neko5-v1 (/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-nixos-system-neko5-[a-zA-Z0-9._+-]+)$'
[[ $SSH_ORIGINAL_COMMAND =~ $request ]] || exit 2
system=${BASH_REMATCH[1]}
[[ $system != *.drv ]] || exit 2
nix-store --check-validity "$system"
exec nix-store --realise "$system" --add-root "$1" --indirect
