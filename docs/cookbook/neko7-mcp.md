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

    sudo systemctl stop neko7-mcp-build.path
    sudo systemctl stop neko7-mcp-build.service
    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    # Stop only the MCP root bind mount, not the workspace or its volume.
    sudo systemctl stop "$(systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root)"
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
Listener と Build Worker が同じ `system-neko7mcp.slice` を共有する。
予算を各サービスに重複付与しない。
Supergateway の stateful session は個別の Desktop Commander 子プロセスを持つ。
アイドル保持期間は 120 秒。HTTP request/stream が閉じた後の idle cleanup であり、
同時 Session 数の上限や、実行ジョブの独立した寿命を保証するものではない。
長時間 Nix build は次節の永続ジョブを使う。通常の端末プロセスの寿命は引き続き Session に依存する。
`TasksCurrent` が上限に近い場合は新規操作を止め、実行中のジョブがないことを確認して
Tunnel と MCP を停止し、Tunnel を起動する。永続データは保持される。

    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax

## 永続 Nix Build

Desktop Commander の MCP `initialize.instructions` と
`tools/list` の `start_process.description` は、ビルド時に同じ host-specific
Execution Contract を追加する。Agent は Repository の AGENTS.md や個別の
Plugin Skill に依存せず、通常の MCP Capability Discovery から
`neko7-build` の利用方法・状態・再接続時の扱いを発見できる。
元の Tool 名・入力スキーマ・annotations、既存の認証とアクセス制御は変更しない。
これは発見可能な利用契約であって強制的な実行ルーティングではない。
Desktop Commander の更新で metadata の挿入箇所が変わった場合は、
パッケージビルドを失敗させる。適用後は Portal 側で Capability Sync を確認する。

MCP のシェルで対象リポジトリへ移動し、次を実行する。

    neko7-build submit .#checks.x86_64-linux.validation
    neko7-build list
    neko7-build status <job-id>
    neko7-build logs <job-id>
    neko7-build cancel <job-id>

投入は永続ディレクトリへの原子的な request 公開で確定する。
Job ID は MCP Session や PID に依存しない。応答が失われた場合は list で確認する。
状態は queued / running / succeeded / failed / cancelled / interrupted。
ログ、status.json、request.json、成功時の result symlink は
`~/.local/state/neko7-build/jobs/<job-id>/` に残る。
`result` は私有 Nix Store 内の出力への GC root となる。
投入時にソースを snapshot するわけではない。待機中のソース変更を避けるか、
immutable flake reference を指定する。
一回の要求は一つの installable。Worker は一つの要求ずつ実行し、Nix 自体の
並列度は max-jobs=2、cores=4。上限は 2 時間、明示的 cancel は SIGTERM の後
最大 10 秒で SIGKILL へ進む。サービスの停止時は cgroup 全体を終了し、
未完了の running 状態を interrupted として記録する。再試行は新しい job ID。
ホスト再起動後の自動再開は queued のみであり、running を成功扱いしない。

Worker だけに Nix が必要とする User/Mount/PID/Network/IPC/UTS Namespace
の作成を許す。Listener の RestrictNamespaces=true、NoNewPrivileges、
空の CapabilityBoundingSet、PrivateDevices、RootDirectory、nftables 制約は保持。
Nix 2.34 の単一ユーザー sandbox と sandbox-fallback=false を使用する。
Worker に限り ProtectKernelTunables=false とする。systemd の /proc 部分 mount が
Nix の非特権 procfs remount probe を阻害するためである。Listener は true を維持する。
Worker の host capability は付与しないが、この設定は kernel tunable の mount masking
を解除するため、従来と完全に同一の hardening ではない。
2026-12-01 の neko7 実機では同一 derivation が旧設定で失敗し、この変更のみの
runtime override で成功した。Workspace 非可視性、PID=1、出力、失敗状態と cancel を確認。
Listener 停止・再起動中の継続と host reboot 後の再開は別途 acceptance が必要。
通常 derivation は private network namespace を持つが、fixed-output derivation
のネットワーク利用は Nix の仕様どおり許容され、既存の UID ベース firewall が適用される。
直接の nix build / nix develop / nix shell は substitute のない build で失敗し得る。
その場合は必要な installable を Worker で事前 build する。sandbox=false への
自動 fallback はない。

旧 `/var/lib/neko7-mcp-volume/root` は変更・削除しない。
新 `hermetic-root` を同じ 100 GiB image 内に作り、以前の非 sandbox build 出力を
新しい検証に再利用しない。Workspace は既存の home bind mount を保持する。
旧 Store のみを参照する result symlink、profile、direnv cache は再生成が必要な場合がある。
容量は共有されるため、切替前に空き容量を確認する。旧 Store の削除は別途承認が必要。

検証コマンド（ホストを switch せず実行）:

    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build
    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build-vm

後者は KVM が利用できる環境で、実際の RootDirectory、Nix sandbox、旧 Store 保持、
MCP 停止・再起動中の build 継続、cancel、interrupt と共有 slice を試験する。
VM 成功は neko7 実機 acceptance の代替ではない。

実行中の状態確認:

    systemctl status neko7-mcp-build.path neko7-mcp-build.service --no-pager
    sudo journalctl -u neko7-mcp-build.service -n 50 --no-pager
    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax

## 信頼境界

ホストの Nix daemon、HOME、秘密情報や管理ソケットは渡さない。
Supergateway の upstream bearer は Desktop Commander と同じ UID の信頼境界内にある。
独立ストアは同 UID から書き込み可能であり、実行されたコード間の相互隔離は保証しない。
Build sandbox は依存関係の隔離であって、悪意ある MCP 操作者による Store 改変への
耐タンパー性、キャッシュの来歴証明、ビルドの bit-for-bit reproducibility を保証しない。
Tunnel credential は別 UID に分離する。HTTP は Tunnel 内の通信であり、
Origin への独立した end-to-end TLS は提供しない。

停止する場合は以下。Workspace や Image は削除しない。

    sudo systemctl stop neko7-mcp-build.path
    sudo systemctl stop neko7-mcp-build.service
    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    sudo systemctl stop "$(systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root)"

構成のロールバックは上記の停止後に `sudo nixos-rebuild switch --rollback`。
旧 generation は旧 root を再び使う。両 Store と Workspace は保持する。
切替をまたぐ Store path の解決は各 generation の Store に依存する。
Cloudflare route、policy、credential の失効は Cloudflare 側で独立して管理する。
