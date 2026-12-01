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
`modules/00-hosts/neko7/network.nix` に interface と endpoint を宣言する。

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

    sudo systemctl stop neko7-mcp-build.path neko7-mcp-exec.path
    sudo systemctl stop neko7-mcp-build.service neko7-mcp-exec.service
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
CPUQuota 800%、MemoryHigh 8G、MemoryMax 16G、TasksMax 4096。
Listener の既定上限は 64 sessions、TasksMax 2048、MemoryMax 8G、CPUQuota 400%。
64 sessions は admission ceiling であり、同時稼働の物理受入保証ではない。
Listener と Build Worker と Command Worker が同じ `system-neko7mcp.slice` を共有する。
予算を各サービスに重複付与しない。
Supergateway の stateful session は個別の Desktop Commander 子プロセスを持つ。
アイドル保持期間は 120 秒。HTTP request/stream が閉じた後の idle cleanup であり、
同時 Session 数の上限や、実行ジョブの独立した寿命を保証するものではない。
長時間 Nix build は永続 Nix Worker、非対話コマンドは永続 Command Worker を使う。通常の端末プロセスの寿命は引き続き Session に依存する。
`TasksCurrent` が上限に近い場合は新規操作を止め、実行中のジョブがないことを確認して
Tunnel と MCP を停止し、Tunnel を起動する。永続データは保持される。

    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax

## 実行方式と結果の寿命

| 実行方式 | 所有者 | 結果の寿命 |
| --- | --- | --- |
| 短いコマンド | Desktop Commander | 同一 Session 内、最大100件の完了記録 |
| REPL / 対話端末 | Desktop Commander | 元の Session と子プロセス |
| Cross-call process read | Desktop Commander | 元のインスタンスが生存し記録が残る間 |
| 非対話のテスト・スクリプト | neko7-mcp-exec.service | Job ID と永続ファイル |
| Nix build | neko7-mcp-build.service | Job ID と永続ファイル、私有 Store |

`No session found for PID` は Registry miss であり、Linux process failure ではない。
MCP timeout も同様に結果不明。別のインスタンスの PID を使って kill してはならない。
HTTP connection の再生成と Logical Session の再生成を区別する。
Supergateway 4.3.1 は Session ごとに upstream を作成する。
Desktop Commander 0.3.4 は active / completed Map をインスタンス内に保持し、
完了済みの記録は100件で eviction する。
[Gateway source](https://github.com/supercorp-ai/supergateway/blob/v4.3.1/src/gateways/statefulSessions.ts)、
[Terminal manager](https://github.com/wonderwhy-er/DesktopCommanderMCP/blob/v0.3.4/src/terminal-manager.ts)、
[Process tools](https://github.com/wonderwhy-er/DesktopCommanderMCP/blob/v0.3.4/src/tools/improved-process-tools.ts)。

### 永続 Command Worker

    neko7-exec capabilities
    neko7-exec submit -- node --test
    neko7-exec list
    neko7-exec status <job-id>
    neko7-exec logs <job-id>
    neko7-exec logs <job-id> --stream stderr
    neko7-exec cancel <job-id>

CLI は cwd と argv を永続化する。stdin は閉じ、shell expansion は暗黙には行わない。
shell 構文が必要なら明示的に `bash -c '...'` を使う。
対話端末、daemon、background service は対象外。
Job ID は PID / Session ID と独立。受理応答の喪失に備える場合は、呼出側で
32桁の小文字 hexadecimal ID を先に生成し `submit --id <id> -- ...` を使う。
同じ ID で異なる cwd / argv を受理しない。
再接続後は status を確認し、unpublished / unknown の場合のみ同一 ID・同一要求で再投入する。
異なる ID への自動再投入は不可。実行された副作用の exactly-once を保証しない。

状態の契約:

| 状態 | 意味 |
| --- | --- |
| unpublished | 要求を保存したが queue marker を観測できない |
| queued | 永続 queue に公開済み、未実行 |
| running | Worker が要求を claim した。spawn の成否はまだ未確定 |
| finishing | foreground process の結果を記録済み、unit cleanup 未完 |
| succeeded | cleanup 後に exitCode=0 を確定 |
| failed | 非ゼロ exit / signal / spawn failure。spawn failure は exitCode=null |
| cancelled | queued cancel または実行中 cancel を Worker が観測 |
| interrupted | Worker stop / crash により終了結果が確定しなかった |
| unknown | ID 不明または観測不能。成功・失敗に変換しない |

`status.json` は exitCode と、signal 終了時の数値 signal を別に記録する。
Worker は stdout.log / stderr.log を別ファイルに書く。結果は
`~/.local/state/neko7-exec/jobs/<job-id>/` に保持する。自動 eviction / TTL は設けない。
結果の永続性は共有100 GiB volume と正常な filesystem に依存する。容量監視が必要。
大きなログは read_file の pagination または tail で回収し、MCP の出力上限に注意する。
状態は filesystem 上で atomic replace、再起動時 running を interrupted とし、queued のみ再開。
finishing は systemd の ExecStopPost で残存 cgroup を停止した後に terminal state へ遷移する。
電源断に対する完全な永続性、外部副作用の exactly-once、利用者同士の相互隔離は保証しない。

Command Worker は既存の queue engine を共用するが、別の path/service/state directory を持つ。
一つずつ処理し、Build Worker とは独立する。同一 slice の CPU/Memory/PID 制限を維持。
Command Worker は RestrictNamespaces=true、ProtectKernelTunables=true、NoNewPrivileges、
private root、UID と network policy を維持する。Nix の namespace 例外は Build Worker のみ。
Nix build を普通の Command Worker で実行しない。Runtime availability は
`neko7-exec capabilities` の JSON で確認する。null は PATH に存在しないことを示す。
Python は既存 closure の実行 PATH に追加するが Bun は追加しない。
Repository の dev environment が build を必要とする場合は Nix Worker を使う。

### Lifecycle acceptance

Host を停止せず、管理者が private origin へ直接接続する。Bearer を引数やログに展開しない。

    sudo nix shell nixpkgs#python3 -c python3 scripts/test-neko7-mcp-lifecycle.py \
      --endpoint http://10.254.0.1:18788/mcp \
      --bearer-file /var/lib/neko7-mcp-credentials/bearer \
      --count 100 --parallel 4 --output /tmp/neko7-origin-baseline.json

同一論理 Session 上の独立した HTTP connection で出力・exit code を検証する。
1/10/60秒、短い実行、遅延 read、pagination、Unicode、異なる Session での registry miss を記録。
この試験は Portal の Session Affinity を証明しない。Portal での比較は別途行う。
本番で故意に restart、TTL expiry、PID reuse を起こさない。既存 NixOS VM fixture で
Command Worker の restart independence、cancel、interruption、unit cleanup を検証する。

現時点の観測 (2026-12-01): Portal の capability metadata は取得できたが、
実際の start_process (2回) と get_config (1回) は Timeout。原因は未確定。
固定バージョンの実装は完了直後の即時削除説を支持しない。
実機の100回試験、Portal の Session Affinity、cgroup/pipe cleanup、PID reuse、
host reboot の acceptance はまだ未実施。Candidate を本番に適用する前に確認する。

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
Job ID は MCP Session や PID に依存しない。応答喪失に備えて呼出側で
32桁の小文字 hexadecimal ID を生成し、`neko7-build submit --id <id> <installable>` を使う。
再接続後は status を確認し、unpublished / unknown の場合のみ同一 ID・同一 cwd・
同一 installable で再投入する。異なる要求には新しい ID が必要。
状態は unpublished / queued / running / succeeded / failed / cancelled / interrupted。
ログ、status.json、request.json、成功時の result symlink は
`~/.local/state/neko7-build/jobs/<job-id>/` に残る。
`result` は私有 Nix Store 内の出力への GC root となる。
投入時にソースを snapshot するわけではない。待機中のソース変更を避けるか、
immutable flake reference を指定する。
一回の要求は一つの installable。Worker は一つの要求ずつ実行し、Nix 自体の
並列度は max-jobs=2、cores=4。上限は 2 時間、明示的 cancel は SIGTERM の後
最大 10 秒で SIGKILL へ進む。サービスの停止時は cgroup 全体を終了し、
未完了の running 状態を interrupted として記録する。確定した失敗・中断後の再実行は新しい job ID。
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

    sudo systemctl stop neko7-mcp-build.path neko7-mcp-exec.path
    sudo systemctl stop neko7-mcp-build.service neko7-mcp-exec.service
    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    sudo systemctl stop "$(systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root)"

構成のロールバックは上記の停止後に `sudo nixos-rebuild switch --rollback`。
旧 generation は旧 root を再び使う。両 Store と Workspace は保持する。
切替をまたぐ Store path の解決は各 generation の Store に依存する。
Cloudflare route、policy、credential の失効は Cloudflare 側で独立して管理する。
