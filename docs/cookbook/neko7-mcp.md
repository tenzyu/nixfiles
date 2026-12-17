# neko7 Remote MCP

Cloudflare MCP Portal → private CIDR route → cloudflared → Stateless MCP HTTP listener → 単一 Desktop Commander backend。neko7 の public origin や inbound port は開けない。

- [NixOS module](../../modules/50-features/development/neko7-mcp.nix): systemd、隔離、backend lifecycle。
- [Network declaration](../../modules/00-hosts/neko7/network.nix): private interface と endpoint。
- [Package lock](../../modules/50-features/development/_internal/neko7-mcp-package-lock.json): Desktop Commander と HTTP relay が直接使用する SDK のバージョン。
- [Discovery contract](../../modules/50-features/development/_internal/neko7-mcp-discovery.mjs): MCP の利用契約。

Cloudflare の Portal は `mcp.tenzyu.com`。Cloudflare が route、Access policy、Managed OAuth を管理する。NixOS の有効化は `local.features.neko7-mcp.enable`。稼働中の設定は別途確認する。

日常の利用は [コマンドの選択](#コマンドの選択)、構成変更は [運用](#運用) を参照。

## 初回セットアップ（管理者の承認が必要）

既存 Tunnel と CIDR Route がある場合、再作成・再登録しない。
新規環境で通常ユーザーが実行する。

    nix shell nixpkgs#cloudflared
    cloudflared tunnel login
    cloudflared tunnel list
    cloudflared tunnel create neko7
    cloudflared tunnel route ip add 10.254.0.1/32 neko7

Dashboard の Tunnel UUID に対応する JSON を登録する。既存の bearer は保持する。資格情報は Git や Nix store に入れない。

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

管理者のローカル端末でのみ実行し、Authorization header に出力を設定する。ログやチャットへ転記しない。

## 運用

初回・構成変更時は承認を得て、配信とジョブを終了してから適用する。別の SSH セッションを確保する。

    # Stop the loaded worker topology, not a hardcoded profile list.
    (
      set -euo pipefail
      requires=$(systemctl show neko7-mcp.service -p Requires --value)
      read -r -a required <<< "$requires"
      paths=() services=()
      for unit in "${required[@]}"; do
        [[ $unit == neko7-mcp-*.path ]] || continue
        trigger=$(systemctl show "$unit" -p Triggers --value)
        [[ $trigger == "${unit%.path}.service" ]] || exit 1
        paths+=("$unit")
        services+=("$trigger")
      done
      (("${#paths[@]}")) || exit 1
      sudo systemctl stop "${paths[@]}"
      sudo systemctl stop "${services[@]}"
    )
    # Continue only after the worker shutdown above succeeds.
    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    # Stop only the MCP root bind mount, not the workspace or its volume.
    sudo systemctl stop "$(systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root)"
    sudo nixos-rebuild switch --flake .#neko7
    sudo systemctl start neko7-mcp-tunnel

systemd が mount、private interface、nftables、MCP を順に準備する。資格情報または image がなければ自動起動をスキップする。Tunnel は origin の HTTP 401 を確認してから接続する。構成変更で自動再起動しない。

状態確認:

    systemctl status neko7-mcp neko7-mcp-tunnel --no-pager
    sudo ss -ltnp 'sport = :18788'
    sudo journalctl -u neko7-mcp-tunnel -n 30 --no-pager

private endpoint の listen、Tunnel Healthy、Portal Capability Sync を確認する。Tunnel credential の交換は停止・再登録・再起動で行う。NixOS の再ビルドは不要。Bearer を交換する場合は Portal header と MCP も更新・再起動する。

## 隔離とライフサイクル

MCP HTTP は stateless / JSON response。各 request は SDK の独立した protocol/transport で処理し、単一 principal 専用の Desktop Commander stdio backend へ中継する。Initialize は子プロセスを生成せず、GET SSE / DELETE は 405、旧 session ID は 404。HTTP 再接続で backend の process/search registry が消えない。backend が停止した場合は listener も失敗終了し systemd が cgroup 全体を再起動する。自動再送はしない。進捗通知・server initiated requests・SSE resumability は提供しない。非対話の長時間処理には永続 Job ID を使用する。

Listener と Worker（[worker plan](../../modules/50-features/development/_internal/neko7-workers.nix) 参照）は同じ accounting slice と既存100 GiB volumeを共有する。旧 session 数制限、idle timeout、SSE lease、独自 CPUQuota、MemoryHigh/Max、TasksMax を削除した。物理資源や親 cgroup の制約は残る。Volume はデータ保持のため今回は移行しない。Worker は各 profile で1件ずつ処理する。Benchmark は他の永続 Worker の実行および cleanup と排他になる。

専用 UID、chroot、Nix sandbox、nftables、private endpoint、root-only credential の境界は従来通り。単一 bearer / 単一信頼 principal を前提とする。異なる principal 間で process registry を共有する設計ではない。新規クライアントは同一 backend lifetime 内で既存 handle を使用できるが、サービス restart 後の PID は無効。HTTP Timeout は実行失敗とは限らない。旧 backend の PID を推測して kill しない。

Seed は storage mount の寿命に従う oneshot であり、正常終了後は active (exited) を保持する。Listener/Worker の起動ごとには再実行しない。Mount の消失は readiness を失効させる。Seed の変更を伴う構成の適用は独立した運用変更として扱い、実行中ジョブがないことを確認する。

    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax
    systemctl show neko7-mcp.service -p MainPID,ControlGroup,NRestarts
    sudo cat /sys/fs/cgroup/system.slice/system-neko7mcp.slice/neko7-mcp.service/{memory.events,pids.events,cpu.stat,io.pressure,memory.pressure}

障害時は host 側で cgroup counters とプロセス数を採取する。Sampler は backend lifecycle、実際の listener closure と宣言 closure、systemd の再起動回数を観測する。旧 Session Timeout や SSE lease は測定対象ではない。実行中の永続 Job を不用意に停止・削除しない。Portal 経由の stateless 互換性は本番適用前に別途検証する。

## コマンドの選択

| 用途 | 実行方式 | 結果の寿命 |
| --- | --- | --- |
| 短いコマンド・対話端末 | Desktop Commander | 単一 backend lifetime、完了記録は最大100件 |
| 非対話テスト・スクリプト | `neko7-exec` | 永続 Job ID |
| ローカル TCP/UDP 結合試験 | `neko7-exec --profile loopback` | 永続 Job ID、独立した network namespace |
| CPU benchmark | `neko7-exec --profile benchmark` | 永続 Job ID、排他 admission・CPU affinity |
| Nix build | `neko7-build` | 永続 Job ID、私有 store の result |

PID は元の Desktop Commander backend lifetime 内だけで有効。Timeout や registry miss は結果不明であり、実行失敗ではない。PID を推測して kill しない。HTTP connection と job lifetime は別物。

### 永続コマンド

対象リポジトリで実行する。

    neko7-exec capabilities
    neko7-exec submit -- node --test
    neko7-exec list
    neko7-exec status <job-id>
    neko7-exec logs <job-id>
    neko7-exec logs <job-id> --stream stderr
    neko7-exec cancel <job-id>

cwd と argv を保存する。stdin は閉じる。シェル構文には明示的な `bash -c` を使う。対話端末や daemon の起動には使わない。capabilities の null は PATH に存在しないことを表す。

応答喪失に備え、32桁の小文字 hexadecimal ID を事前生成して `neko7-exec submit --id <id> -- ...` を使う。同一 ID の異なる cwd/argv は拒否する。再接続後は status を確認し、unknown または unpublished の場合のみ同じ ID・要求で再送する。外部副作用の exactly-once は保証しない。

| 状態 | 意味 |
| --- | --- |
| unpublished | 要求の queue 公開が未確認 |
| queued | queue 公開済み |
| running | worker が claim 済み。spawn の成否は未確定 |
| finishing | foreground 結果を記録済み、unit cleanup 未完了 |
| succeeded | cleanup 後に exitCode=0 |
| failed | 非ゼロ exit、signal、spawn failure |
| cancelled | worker が cancel を観測 |
| interrupted | stop/crash により結果が未確定 |
| unknown | ID 不明または観測不能（status の結果としてはエラー） |

spawn failure は exitCode=null、signal は独立した数値。finishing は systemd の ExecStopPost 後に確定する。結果は `~/.local/state/neko7-exec/jobs/<job-id>/` の status.json、stdout.log、stderr.log に残る。自動 eviction はない。大きなログは pagination や tail で読む。

### Execution profiles

各 profile の queue は独立する。default の既存 ID、保存先、コマンドは
変更しない。profile の submit/status/logs/cancel では同じ profile を指定する。

    neko7-exec --profile loopback submit -- python3 integration_test.py
    neko7-exec --profile loopback status <job-id>
    neko7-exec --profile loopback logs <job-id>
    neko7-exec --profile benchmark submit -- hyperfine --warmup 3 ./bench
    neko7-exec --profile benchmark status <job-id>

Loopback と Benchmark の unit は PrivateNetwork=true、PrivateDevices=true、
RestrictNamespaces=true、空の CapabilityBoundingSet、既存の private root と
共有 slice を使用する。SocketBindDeny の TCP 制約を解除するのはこの2 unit のみ。
namespace は systemd が unit ごとに作成し、lo のみを持つ。Host の loopback、
LAN、Tailnet、Internet、DNS へは接続しない。2つの別 job の間にも通信経路はない。
TCP/UDP の両端（ICE や FFmpeg NUT の sender/receiver 等）は同じ foreground
test job 内で起動・終了する。依存パッケージは事前に通常の Build Worker
で realize しておく。外部の STUN/TURN や Remote OBS の実機通信は別ゲート。

Benchmark の admission は他の永続 Worker の active marker と排他である。
foreground 終了後も ExecStopPost の recover が cleanup を確定するまで
marker を保持する。停止・中断時の回収も同じ経路を使う。待機中の cancel は
process を spawn せずに確定する。Benchmark は許可された CPU の最小番号に
worker を pin し、子へ継承する。選択値は affinity.json に記録する。
これは shared UID 内の協調的スケジューリングであり、敵対的コードの隔離や
CPU core の予約ではない。Listener の対話操作、直接 build、他の host workload、
SMT sibling、周波数変動の影響を排除しない。厳密な性能比較には別途 idle/CPU
測定と繰返し試験が必要。手動で active marker を消して排他を迂回しない。
worker の cleanup が完了しない場合は管理者が unit の状態を確認する。

`neko7-exec capabilities` は profile、利用可能な PATH と batch contract を返す。
`iets` is available as an explicit evaluation client. The isolated store is
local and has no daemon socket; use `iets eval --readonly-mode` for locked
local flakes, and keep `neko7-build` for all builds. See [iets](iets.md).
基底 PATH には jq、taskset、time、hyperfine、strace、file、ip、および
固定 nixpkgs の tlc/tlasany/pcal を追加する。perf、FFmpeg、Rust toolchain 等は
必要に応じてプロジェクトの DevShell で用意する。capabilities は PATH 検出であり、
ptrace、perf event、GPU、KVM へのアクセス可否を証明しない。

TLC は例えば以下のように実行する。

    neko7-exec --profile loopback submit -- env JAVA_TOOL_OPTIONS=-Xmx1g tlc -workers 2 -config Model.cfg Model.tla

[Admission.tla](../../modules/50-features/development/_internal/Admission.tla)
は抽象的な admission の safety invariant を検査する小さなモデル。
実 Python engine と systemd の refinement proof ではない。固定版 TLC 1.7.4 は
単一 worker でも RMI 用 TCP bind を行うため、通常の Worker の禁止設定では
実行できない。通常の Nix Check は SANY の解析まで、完全な TLC 実行は
Loopback Profile を使う VM Test で検証する。

## 検証

Host を停止せず、管理者が private origin へ直接接続する。Bearer を引数やログに展開しない。

    sudo nix shell nixpkgs#python3 -c python3 scripts/test-neko7-mcp-lifecycle.py \
      --endpoint http://10.254.0.1:18788/mcp \
      --bearer-file /var/lib/neko7-mcp-credentials/bearer \
      --count 100 --parallel 4 --output /tmp/neko7-origin-baseline.json

独立した HTTP connection と再初期化を跨ぐ出力・exit code を検証する。
1/10/60秒、遅延 read、pagination、Unicode、128回の abandoned initialize、旧 session ID の拒否、異なる接続での registry continuity を記録。
VM は backend PID が一定であることと backend crash 後の cgroup restart を検証する。この試験は Portal の stateless 互換性を証明しない。
本番で故意に restart、TTL expiry、PID reuse を起こさない。既存 NixOS VM fixture で
Command Worker の restart independence、cancel、interruption、unit cleanup を検証する。

実際の Portal 経由の stateless transport、cgroup/pipe cleanup、PID reuse、ホスト再起動は別の受入条件。

## 永続 Nix build

MCP metadata が利用契約を広告する。upstream 更新で挿入箇所が変わればパッケージ build は失敗する。これは実行ルーティングの強制ではない。

MCP のシェルで対象リポジトリへ移動し、次を実行する。

    neko7-build submit .#checks.x86_64-linux.validation
    neko7-build list
    neko7-build status <job-id>
    neko7-build logs <job-id>
    neko7-build cancel <job-id>
    neko7-build submit-batch --id <batch-id> .#checks.x86_64-linux.framework .#checks.x86_64-linux.host-policy
    neko7-build batch-status <batch-id>
    neko7-build status <job-id-1> <job-id-2>

投入は永続ディレクトリへの原子的な request 公開で確定する。
Job ID は MCP Session や PID に依存しない。応答喪失に備えて呼出側で
32桁の小文字 hexadecimal ID を生成し、`neko7-build submit --id <id> <installable>` を使う。
再接続後は status を確認し、unpublished / unknown の場合のみ同一 ID・同一 cwd・
同一 installable で再投入する。異なる要求には新しい ID が必要。
状態は unpublished / queued / running / finishing / succeeded / failed / cancelled / interrupted。finishing は foreground 結果が記録済みだが unit cleanup 未完了。
ログ、status.json、request.json、成功時の result symlink は
`~/.local/state/neko7-build/jobs/<job-id>/` に残る。
`result` は私有 Nix Store 内の出力への GC root となる。
投入時にソースを snapshot するわけではない。待機中のソース変更を避けるか、
immutable flake reference を指定する。
単一 submit は一つの installable。submit-batch は最大64件の独立 job を
順序付き manifest にまとめる。32桁小文字 hexadecimal の batch ID と同一 cwd・
同一 installable 列で再送すれば、不完全な公開を修復する。子 ID は batch ID と
index から決定する。異なる要求での ID 再利用は拒否する。Batch は原子的な
Nix transaction ではなく、一部成功・一部失敗を個別に報告する。
batch-status は manifest の全 child status を返す（未公開も含む）。
複数 ID の status は配列を返し、単一 ID の既存 JSON 形式を維持する。
ログと cancel は child ID 単位。Worker は一つの要求ずつ実行し、Nix 自体の
並列度は max-jobs=2、cores=4。上限は 2 時間、明示的 cancel は SIGTERM の後
最大 10 秒で SIGKILL へ進む。サービスの停止時は cgroup 全体を終了し、
未完了の running 状態を interrupted として記録する。確定した失敗・中断後の再実行は新しい job ID。
ホスト再起動後の自動再開は queued のみであり、running を成功扱いしない。

### Nix sandbox

Build Worker だけが Nix に必要な User/Mount/PID/Network/IPC/UTS namespace を作成できる。sandbox=true、sandbox-fallback=false。ProtectKernelTunables=false は非特権 procfs remount のための Build Worker 限定例外であり、kernel tunable の mount masking を解除する。host capability は付与しない。fixed-output derivation の通信には UID firewall が適用される。

直接の nix build/develop/shell で build が必要なら先に Worker で installable を構築する。sandbox=false に切り替えない。

旧 `/var/lib/neko7-mcp-volume/root` は保存する。新しい hermetic-root は旧非 sandbox store の出力を再利用しない。workspace は同じ home mount を使う。旧 store の result、profile、direnv cache は再生成が必要な場合がある。削除は別途承認が必要。

## ロールバックと検証コマンド

停止・ロールバック時は上記の停止手順を使い、別途承認を得る。構成を戻すには `sudo nixos-rebuild switch --rollback` を実行する。両 store、workspace、volume は保持する。Cloudflare route/policy/credential の失効は Cloudflare 側で管理する。

    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build
    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-ordering
    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-admission-syntax
    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build-vm

VM は実際の root、Nix sandbox、旧 store の保持、Listener 再起動中の build、cancel、interrupt、共有 slice に加え、IPv4/IPv6 TCP/UDP loopback、host loopback の遮断、TLC の実行、benchmark の排他と affinity、batch recovery を検証する。KVM が必要。実機の acceptance とは別の証拠。

## Private file handoff

[AgentTransfer](../../modules/50-features/development/_internal/drive/service.nix) runs as a separate user. Only put files suitable for every participant on this drive. Service activation requires a separate filesystem mounted at `/var/lib/neko-drive`. Check `findmnt --mountpoint /var/lib/neko-drive` and free space first. Reserve room for SQLite, temporary uploads and backups. Do not reuse MCP storage.

1. Prepare root-owned mode 0600 `/etc/neko-drive.env` outside Git and the store. Set `ADMIN_TOKEN` to a random secret, `PUBLIC_URL=https://<neko7-tailnet-fqdn>:8446`, and `STORAGE_QUOTA` to a measured budget. Set `MAX_FILE_SIZE` within that budget. Leave both drive keys unset at first. Activate the reviewed configuration and check `systemctl status neko-drive`. If the mount is missing, the unit skips startup.
2. From a root shell, create one account using `POST /v1/admin/accounts` over `/run/neko-drive/admin.sock` with the admin bearer and a JSON body containing email, handle and password. Keep credentials in protected files. For example, prepare a curl header file containing the Authorization header and a separate JSON file, then run `curl -fsS --unix-socket /run/neko-drive/admin.sock -H @/run/drive.header -H 'Content-Type: application/json' --data-binary @/run/drive.json http://localhost/v1/admin/accounts -o /dev/null`. Remove temporary credentials after provisioning.
3. After checking Tailnet ACLs and Serve state, explicitly restore the private route with `sudo systemctl start neko-drive-tailnet`. It refuses a conflicting port. Open `/account` via HTTPS and sign in by password. Create separate keys for sandbox, ChatGPT, neko5 and T3. Install only `DRIVE_SANDBOX_KEY` and `DRIVE_CHAT_KEY` in the service env file. Restart neko-drive and restart neko7-mcp during a maintenance window to pick up the bind mount. Check the existing T3 route on 8445 separately.
4. In Desktop Commander use `neko-drive list`, `neko-drive put FILE` or `neko-drive get SHA256 NEW_PATH`. Downloads require a matching digest and never replace an existing path. Direct Web uploads restart from byte zero on interruption. For CLI clients use authenticated GET /v1/files, PUT /v1/files/NAME and GET /v1/files/SHA/content. Give T3 its own workspace and key. Validate its stdio client against this restricted REST subset before enabling it.
5. The ChatGPT listener is local only. The trusted connector must authenticate the caller before forwarding POST /mcp to `/run/neko-drive/chat.sock`. The socket supplies its own key and advertises noauth to that trusted peer. Never expose it directly. No Cloudflare route is installed. Check fileParams and auth after forwarding. Only files.oaiusercontent.com over HTTPS is admitted initially. Validate the host with a small real attachment before expanding this allowlist. Do not log signed URLs.
6. Build the derivation referenced by the service ExecStart. In an isolated UID 29871 loopback job run `bash modules/50-features/development/_internal/drive/smoke.sh /nix/store/.../bin/agenttransfer`. This creates disposable credentials and checks Web login, socket access, hash verification, duplicate destination refusal, tool filtering and persistence. Test production ACLs, key revocation and storage exhaustion separately.

For rollback remove the connector, disconnect its agents on the account page, remove only the matching Serve route with `tailscale serve --https=8446 off`, disable `services.neko-drive.enable`, reactivate and restart MCP. Preserve the mounted data and verify Desktop Commander and T3.
