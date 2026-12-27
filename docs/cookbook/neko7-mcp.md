# neko7 Remote MCP

Cloudflare MCP Portal → private CIDR route → cloudflared → Stateless MCP HTTP listener → 単一 Desktop Commander backend。neko7 の public origin や inbound port は開けない。

- [NixOS module](../../modules/features/development/neko7-mcp.nix): systemd、隔離、backend lifecycle。
- [Network declaration](../../modules/hosts/neko7/network/endpoints.nix): private interface と endpoint。
- [Package lock](../../modules/features/development/_neko7-mcp/neko7-mcp-package-lock.json): Desktop Commander と HTTP relay が直接使用する SDK のバージョン。
- [Discovery contract](../../modules/features/development/_neko7-mcp/neko7-mcp-discovery.mjs): MCP の利用契約。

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
    nix shell nixpkgs#jq nixpkgs#openssl -c bash -c 'sudo env PATH="$PATH" bash modules/features/development/_neko7-mcp/provision.sh "$1" "$2"' _ "$HOME/.cloudflared/<UUID>.json" "<UUID>"

専用 Storage Image が未作成の場合のみ、空き容量を確認して 100 GiB を確保する。
既存の MCP データはコピーし、旧ディレクトリは残す。
既存の image に対して再実行しない。

    sudo systemctl stop neko7-mcp
    nix shell nixpkgs#e2fsprogs nixpkgs#rsync nixpkgs#util-linux nixpkgs#procps -c bash -c 'sudo env PATH="$PATH" bash modules/features/development/_neko7-mcp/provision-storage.sh --allocate-100GiB'

Cloudflare Gateway の Proxy を有効にし、Gateway Network Policy で
`10.254.0.1:18788/TCP` 宛の MCP Portal traffic のみ許可し、他を拒否する。
他の経路や既存の policy を変更しない。MCP Server は Gateway Routing を ON にし、
Custom headers を設定する。Portal にも Gateway Routing と本人のみの Access policy、
Managed OAuth を設定する。

    sudo bash -c 'printf "Bearer %s\n" "$(cat /var/lib/neko7-mcp-credentials/bearer)"'

管理者のローカル端末でのみ実行し、Authorization header に出力を設定する。ログやチャットへ転記しない。

## 運用

初回・構成変更時は承認を得て、配信とジョブを終了してから適用する。別の SSH セッションを確保する。

旧構成から移行するときは、先に旧キューの処理が完了したことを確認する。旧 listener の依存に含まれる監視 unit と対応する service を停止してから mount を停止する。旧データは削除しない。

    (
      set -euo pipefail
      requires=$(systemctl show neko7-mcp.service -p Requires --value)
      sudo systemctl stop neko7-mcp-tunnel neko7-mcp
      for unit in $requires; do
        [[ $unit == neko7-mcp-*.path ]] || continue
        sudo systemctl stop "$unit" "${unit%.path}.service"
      done
      sudo systemctl stop neko7-mcp-private-interface
      sudo systemctl stop "$(systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root)"
      sudo nixos-rebuild switch --flake .#neko7
      sudo systemctl start neko7-mcp-tunnel
    )

systemd が mount、private interface、nftables、MCP を順に準備する。資格情報または image がなければ自動起動をスキップする。Tunnel は origin の HTTP 401 を確認してから接続する。構成変更で自動再起動しない。

状態確認:

    systemctl status neko7-mcp neko7-mcp-tunnel --no-pager
    sudo ss -ltnp 'sport = :18788'
    sudo journalctl -u neko7-mcp-tunnel -n 30 --no-pager

private endpoint の listen、Tunnel Healthy、Portal Capability Sync を確認する。Tunnel credential の交換は停止・再登録・再起動で行う。NixOS の再ビルドは不要。Bearer を交換する場合は Portal header と MCP も更新・再起動する。

## 隔離とライフサイクル

MCP HTTP は stateless / JSON response。各 request は SDK の独立した protocol/transport で処理し、単一 principal 専用の Desktop Commander stdio backend へ中継する。Initialize は子プロセスを生成せず、GET SSE / DELETE は 405、旧 session ID は 404。HTTP 再接続で backend の process/search registry が消えない。backend が停止した場合は listener も失敗終了し systemd が cgroup 全体を再起動する。自動再送はしない。進捗通知・server initiated requests・SSE resumability は提供しない。

100 GiB の専用 volume と accounting slice はホストの物理資源と親 cgroup の制約を受ける。

専用 UID、chroot、Nix sandbox、nftables、private endpoint、root-only credential で隔離する。Bearer と process registry は単一の信頼 principal 専用。新規クライアントは同一 backend lifetime 内で既存 handle を使用できるが、サービス restart 後の PID は無効。HTTP Timeout は実行失敗とは限らない。旧 backend の PID を推測して kill しない。

Seed は storage mount の寿命に従う oneshot であり、正常終了後は active (exited) を保持する。Listener の起動ごとには再実行しない。Mount の消失は readiness を失効させる。Seed の変更を伴う構成の適用は独立した運用変更として扱い、実行中ジョブがないことを確認する。

    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax
    systemctl show neko7-mcp.service -p MainPID,ControlGroup,NRestarts
    sudo cat /sys/fs/cgroup/system.slice/system-neko7mcp.slice/neko7-mcp.service/{memory.events,pids.events,cpu.stat,io.pressure,memory.pressure}

障害時は host 側で cgroup counters とプロセス数を採取する。Sampler は backend lifecycle、実際の listener closure と宣言 closure、systemd の再起動回数を観測する。`closure_matches` が null の場合は比較不能。Journal が取得できない場合は `available=false` となる。Portal 経由の stateless 互換性は本番適用前に別途検証する。

## コマンドの選択

Desktop Commander の `start_process` で開始する。長い処理は短い待機時間を指定し、返された PID で `read_process_output` を呼ぶ。接続が切れたら出力と終了状態を確認する。結果不明の操作を自動で再送しない。サービス再起動後の結果復元や重複実行の防止は保証しない。

MCP 内では読み取り専用の評価を行う。ビルド、独立したネットワークが必要な試験、CPU を占有する計測は別途許可されたホスト環境で実行する。MCP からホストの Nix daemon に接続しない。sandbox は無効化しない。

旧 `/var/lib/neko7-mcp-volume/root` は保存する。hermetic-root は旧 store の出力を再利用しない。workspace は同じ home mount を使う。旧 result、profile、direnv cache は再生成が必要な場合がある。削除は別途承認が必要。

## 検証

Host を停止せず、管理者が private origin へ直接接続する。Bearer を引数やログに展開しない。

    sudo nix shell nixpkgs#python3 -c python3 modules/features/development/_neko7-mcp/test-neko7-mcp-lifecycle.py \
      --endpoint http://10.254.0.1:18788/mcp \
      --bearer-file /var/lib/neko7-mcp-credentials/bearer \
      --count 100 --parallel 4 --output /tmp/neko7-origin-baseline.json

独立した HTTP connection と再初期化を跨ぐ出力・exit code を検証する。
1/10/60秒、遅延 read、pagination、Unicode、128回の abandoned initialize、旧 session ID の拒否、異なる接続での registry continuity を記録。
VM は backend PID が一定であることと backend crash 後の cgroup restart を検証する。この試験は Portal の stateless 互換性を証明しない。
本番で故意に restart、TTL expiry、PID reuse を起こさない。

## ロールバックと検証コマンド

停止・ロールバック時は上記の停止手順を使い、別途承認を得る。構成を戻すには `sudo nixos-rebuild switch --rollback` を実行する。両 store、workspace、volume は保持する。Cloudflare route/policy/credential の失効は Cloudflare 側で管理する。

    just check neko7-mcp-measurement
    just check neko7-mcp-vm

VM は KVM 上で再接続、backend 障害時の再起動、旧 store の保持、mount 再作成時の seed を検証する。Portal 経由の接続は別途確認する。
