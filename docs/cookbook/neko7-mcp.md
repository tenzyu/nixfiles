# neko7 Remote MCP

Cloudflare MCP Portal から、Private CIDR Route と専用 Cloudflare Tunnel を介して
neko7 の Desktop Commander を利用する。Public Origin、Inbound Port 開放、Reverse Proxy は不要。

| 項目 | 設定 |
| --- | --- |
| Tunnel | `neko7` |
| Portal | `mcp.tenzyu.com` |
| Private route | `10.254.0.1/32` |
| MCP endpoint | `http://10.254.0.1:18788/mcp` |
| Interface | `mcp0` |
| Supergateway / Desktop Commander | 4.3.1 / 0.3.4 |
| Credential directory | `/var/lib/neko7-mcp-credentials` |

CIDR Routing を正式な接続経路とする。
既存の `mcp.neko7.internal` はローカル alias として維持するが、Cloudflare の
名前解決に依存しない。Gateway 側の route と policy は Cloudflare の管理対象で、
NixOS は host-side configuration のみを管理する。
有効化は `local.features.neko7-mcp.enable` のみ。固定アドレスは
`modules/00-hosts/neko7/_internal/network.nix`、ポートは MCP feature が所有する。

## 初回セットアップ

既存 Tunnel と CIDR Route がある場合、再作成・再登録しない。
新規環境で通常ユーザーが実行する場合は以下の通り。

    nix shell nixpkgs#cloudflared
    cloudflared tunnel login
    cloudflared tunnel list
    cloudflared tunnel create neko7
    cloudflared tunnel route ip add 10.254.0.1/32 neko7

Dashboard の Tunnel UUID と同じ JSON を登録する。既存の bearer があれば保持する。
秘密情報を Git や Nix Store に入れない。ディスク上は平文、root:root 0700/0400。
他用途の SOPS 設定は変更しない。

    sudo systemctl stop neko7-mcp-tunnel
    nix shell nixpkgs#jq nixpkgs#openssl -c bash -c 'sudo env PATH="$PATH" bash scripts/provision-neko7-mcp.sh "$1" "$2"' _ "$HOME/.cloudflared/<UUID>.json" "<UUID>"

専用 Storage Image が未作成の場合のみ、空き容量を確認して 100 GiB を確保する。
既存の MCP データはコピーし、旧ディレクトリは残す。
既存の image に対して再実行しない。

    sudo systemctl stop neko7-mcp
    nix shell nixpkgs#e2fsprogs nixpkgs#rsync nixpkgs#util-linux nixpkgs#procps -c bash -c 'sudo env PATH="$PATH" bash scripts/provision-neko7-mcp-storage.sh --allocate-100GiB'

Cloudflare Gateway の Proxy を有効にし、Gateway Network Policy で
`10.254.0.1:18788/TCP` 宛の MCP Portal traffic のみ許可し、他を拒否する。
他の経路や既存の policy を変更しない。MCP Server は Gateway Routing を ON にし、
Custom headers を設定する。Portal にも Gateway Routing と本人のみの Access policy、
Managed OAuth を設定する。

    sudo bash -c 'printf "Bearer %s\n" "$(cat /var/lib/neko7-mcp-credentials/bearer)"'

Header name は Authorization、value は上記の出力全体。秘密情報をログやチャットへ貼らない。

## 運用

初回と構成変更は配信・MCP ジョブを終了してから適用する。

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    sudo nixos-rebuild switch --flake .#neko7
    sudo systemctl start neko7-mcp-tunnel

Tunnel は multi-user.target から起動する。Credential と Image がない場合は
自動起動をスキップする。MCP の実行環境、Storage Mount、Dummy Interface、
nftables は systemd dependency で起動する。Tunnel は Origin の HTTP 401
応答を確認してから接続する。鍵なしで外部受付する fallback はない。
構成変更時の自動再起動は行わないため、必要な場合は上記の停止・再起動を行う。

状態確認:

    systemctl status neko7-mcp neko7-mcp-tunnel --no-pager
    sudo ss -ltnp 'sport = :18788'
    sudo journalctl -u neko7-mcp-tunnel -n 30 --no-pager

正常時は 10.254.0.1:18788 で Listen、Cloudflare Tunnel Healthy、
MCP Server Capability Sync が成功する。Credential 交換時は Tunnel を停止し、
同じ登録コマンドで更新して再起動する。NixOS の再ビルドは不要。
Bearer のローテーション時は Portal 側と MCP の再起動も必要。

## 隔離と復旧

実行 UID 29871、connector UID 29872。nftables は LAN/Tailnet/一般ユーザーからの
直接接続を拒否し、connector 以外の非 root プロセスから private listener に到達させない。
MCP は独立した RootDirectory と 100 GiB の ext4 image、独立 Nix Store を使用する。
CPUQuota 400%、MemoryHigh 4G、MemoryMax 8G、TasksMax 512。
Supergateway の stateful session は個別の Desktop Commander 子プロセスを持つ。
アイドル保持期間は 120 秒。HTTP request/stream が閉じた後の idle cleanup であり、
同時 Session 数の上限や、実行ジョブの独立した寿命を保証するものではない。
長時間ジョブの操作では Session を維持し、切断後の PID 再利用を前提にしない。
`TasksCurrent` が上限に近い場合は新規操作を止め、実行中のジョブがないことを確認して
Tunnel と MCP を停止し、Tunnel を起動する。永続データは保持される。

    systemctl show neko7-mcp -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax

ホストの Nix daemon、HOME、秘密情報や管理ソケットは渡さない。
Supergateway の upstream bearer は Desktop Commander と同じ UID の信頼境界内にある。
独立ストアは同 UID から書き込み可能であり、実行されたコード間の相互隔離は保証しない。
Tunnel credential は別 UID に分離する。HTTP は Tunnel 内の通信であり、
Origin への独立した end-to-end TLS は提供しない。

停止する場合は以下。Workspace や Image は削除しない。

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface

構成のロールバックは `sudo nixos-rebuild switch --rollback`。
Cloudflare route、policy、credential の失効は Cloudflare 側で独立して管理する。
