# neko7 MCP 初期設定

NixOS のサービス、実行 UID、独立ストア、Tunnel の設定はリポジトリが管理する。
Cloudflare のアカウント認証、DNS、Access policy は本人が初回だけ設定する。
外部 API トークンを常設しない。新しいドメインを購入したり、
既存ドメインのネームサーバーを切り替えたりする必要はない。
既に Cloudflare DNS で管理しているドメインがなければ、外部設定はここで止める。

## 1. ローカルで確認

候補ブランチで実行する。OBS 配信中ではないこと、既存 workload profile が
seed 済みであること、UID/GID 29871 と 29872 および TCP 18787 が空いていることを確認する。

    git pull --ff-only
    nix build --no-link .#nixosConfigurations.neko7.config.system.build.toplevel

承認後、再起動時の既定構成を変更しない test activation を行う。

    sudo nixos-rebuild test --flake .#neko7
    sudo systemctl start neko7-mcp
    sudo systemctl status neko7-mcp neko7-mcp-seed --no-pager

初期化は systemd が行う。固定済み npm runtime closure を独立ストアへコピーする。
失敗時は外部公開せず、次のログを確認する。

    sudo journalctl -u neko7-mcp-seed -u neko7-mcp -n 100 --no-pager

ローカル HTTP 検証:

    python=$(nix build --no-link --print-out-paths nixpkgs#python3)
    sudo "$python/bin/python3" scripts/test-neko7-mcp.py

再起動、Rust、隔離、容量については [検証契約](neko7-remote-mcp.md) を参照。
外部公開はそれらの合格と、依存関係固定・容量制限の残課題の解決まで行わない。

## 固定 Runtime と専用ストレージへの移行

Lockfile は検証済みの原本を Git に登録済み。起動時の npx 依存解決は廃止した。
既存 ext4 ルートパーティションの feature や mount option は変更しない。
100 GiB の固定長イメージを新規確保し、既存の MCP データをコピーする。
この容量予約は本人の承認操作。配信・MCP 作業を終了して実行する。

    sudo systemctl stop neko7-mcp
    nix shell nixpkgs#e2fsprogs nixpkgs#rsync nixpkgs#util-linux nixpkgs#procps -c bash -c 'sudo env PATH="$PATH" bash scripts/provision-neko7-mcp-storage.sh --allocate-100GiB'

既存ディレクトリは元の位置に残る。新構成の bind mount によって隠れる。
mount が成立しない場合は MCP の seed が失敗し、旧ディレクトリへ fallback しない。
移行後に生成された新しいデータを旧ディレクトリに自動で上書きしない。
ロールバック時は MCP を停止し、mount を逆順で停止し、旧構成に戻す。
切り替え後のデータは専用イメージにも保持される。

    nix build --no-link .#nixosConfigurations.neko7.config.system.build.toplevel
    sudo nixos-rebuild test --flake .#neko7
    sudo systemctl start neko7-mcp
    findmnt -T /var/lib/neko7-mcp
    findmnt -T /var/lib/neko7-mcp-root/nix/store
    df -h /var/lib/neko7-mcp /var/lib/neko7-mcp-root/nix/store

両パスが同じ loop device の ext4 であることと、既存 Rust の成果物が利用できることを確認する。
容量上限を検証するため実際に 100 GiB を書き尽くす必要はない。
新 Runtime の再ビルド・Smoke Test・Tailnet peer negative test は必須。

## 2. Cloudflare Private Routing (Option A)

Private hostname: `mcp.neko7.internal`、IP: `10.254.0.1/32`、port: `18788`。
NixOS は mcp0 dummy interface、NetworkManager unmanaged rule、hosts entry、
UID firewall、systemd LoadCredential、cloudflared private-only service を宣言する。
neko7 では Private Routing を明示的に有効化し、Supergateway が直接 10.254.0.1:18788 に bind する。Credential 未配置時は起動失敗する。
Supergateway 4.3.1 の --apiKeyFile で認証し、Caddy は使用しない。Public ingress は全件 404。
Public DNS record、Published Application、Access AUD は不要。
Portal の public hostname は mcp.tenzyu.com (既存 Cloudflare zone 必須)。
Cloudflare 側の private hostname route と policy はアカウント権限を持つ本人が設定する。

Cloudflare 側の Tunnel 名はホスト名と同じ `neko7` に統一する。
既に作成済みなら再作成しない。NixOS の MCP 専用 unit 名 `neko7-mcp-tunnel` は維持し、接続先は credential JSON の TunnelID (UUID) で指定する。
通常ユーザーで、locally-managed tunnel がなければ作成する。

    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel login
    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel list
    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel create neko7

UUID と credential JSON のパスのみ控える。cert.pem と JSON は秘密情報。
Public DNS route を作成しない。

## 3. Host-local credential enrollment と local admission

Dashboard の neko7 Tunnel UUID を確認し、同じ UUID の credential JSON を指定する。
既存 Tunnel の再作成は不要。

    sudo systemctl stop neko7-mcp-tunnel
    nix shell nixpkgs#jq nixpkgs#openssl -c bash -c 'sudo env PATH="$PATH" bash scripts/provision-neko7-mcp.sh "$1" "$2"' _ "$HOME/.cloudflared/<UUID>.json" "<UUID>"

root 専用の /var/lib/neko7-mcp-credentials (0700) に credential (0400) を配置。
既存 bearer は維持し、旧 SOPS secret が利用可能なら移行する。
Git / Nix Store に秘密情報を登録しない。SOPS は他用途のため維持する。
Tunnel UUID は起動時に JSON から取得する。以後の credential 更新は再ビルド不要。

    nix build --no-link .#nixosConfigurations.neko7.config.system.build.toplevel
    sudo systemctl stop neko7-mcp-tunnel neko7-mcp
    sudo nixos-rebuild test --flake .#neko7
    sudo systemctl start neko7-mcp
    ip -br -4 address show dev mcp0
    getent ahostsv4 mcp.neko7.internal
    sudo ss -ltnp 'sport = :18788 or sport = :18787'
    python=$(nix build --no-link --print-out-paths nixpkgs#python3)
    sudo "$python/bin/python3" scripts/test-neko7-mcp.py --private

Supergateway は missing/invalid bearer を POST/GET/DELETE の全てで 401 拒否する。
正しい bearer では MCP initialize, tools/list, shell, filesystem isolation,
session persistence が成功する。一般ユーザーと Tailnet peer から直接接続できないことを確認。
未合格の間、tunnel を開始しない。

## 4. Cloudflare dashboard

Networking > Tunnels > neko7 > Routes に Private hostname route
`mcp.neko7.internal` を追加する。CIDR route や public CNAME は追加しない。
既存の route / virtual network と競合しないことを確認。
Gateway Network policy で当該 hostname (または対応 initial resolved IP) と port
への通信を MCP Portal traffic に限定し、それ以外を block。
UI で Traffic Source = MCP Portal が選べることと policy precedence を確認する。
Private routing の JWT validation は published application と異なるため、
origin の独立 bearer を必須とする。

Local admission と policy 設定後に本人が明示的に開始する。

    sudo systemctl start neko7-mcp-tunnel

Zero Trust > Access controls > AI controls に MCP server を登録する。
HTTP URL = http://mcp.neko7.internal:18788/mcp
Route traffic through Cloudflare Gateway = ON
Authentication = Bearer token (static), Code Mode = OFF
Bearer の取得は次のコマンドを本人の端末でのみ実行し、Cloudflare UI に貼り付ける。
ログ・チャット・Git には貼り付けない。

    sudo cat /var/lib/neko7-mcp-credentials/bearer

Portal mcp.tenzyu.com を作成し、本人の identity のみ許可、neko7 server を追加。
Portal UI の実際の HTTPS MCP URL を ChatGPT に OAuth で登録。
Capability sync, initialize, tools/list, remote execution, reconnect を確認。
他 identity、非 Portal Gateway client、missing/wrong bearer、Tailnet peer を拒否する。
HTTP URL の登録や private hostname resolution が失敗した場合は停止して調査する。
TLS が必要なら private trust model を設計し、公開経路への fallback はしない。

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface

この停止操作は Workspace を削除しない。

参考: https://developers.cloudflare.com/cloudflare-one/access-controls/ai-controls/mcp-portals/
https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/cloudflared/connect-private-hostname/
