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

初期化は systemd が行う。最初はストアのコピーと npm の取得が発生する。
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

## 2. Cloudflare の準備

[Cloudflare Dashboard](https://dash.cloudflare.com/) で既存の DNS zone と
Zero Trust organization を確認する。専用 hostname を選ぶ。
例: mcp-neko7.example.com。既存サイトと同じ hostname を使わない。

neko7 の通常ユーザーで以下を実行する。サービスをインストールするコマンドではない。

    systemctl list-unit-files | rg cloudflared
    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel login
    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel list

login が表示する URL を手元のブラウザで開き、対象 DNS zone を認可する。
既存 Tunnel を確認し、専用 Tunnel がない場合だけ作成する。

    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel create neko7-mcp

表示された UUID と資格情報 JSON のパスを控える。cert.pem と JSON は秘密情報。
ChatGPT や Git に平文を貼らない。DNS route はまだ作成しない。

## 3. Cloudflare Access

Zero Trust > Access controls > Applications で専用 hostname 全体を
保護する Self-hosted application を作成する。本人のメールアドレスのみ
Allow policy に指定する。Bypass / Everyone は使わない。
利用可能な IdP (例: One-time PIN) を設定する。

Advanced settings で Managed OAuth を有効にする。
Allowed redirect URIs は https://chatgpt.com/connector/oauth/* と
https://chatgpt.com/connector_platform_oauth_redirect。
Allow localhost clients と Allow loopback clients はオフ。
Access token lifetime 15分、Grant session duration 14日を初期値とする。
Application AUD と Team name (xxx.cloudflareaccess.com の xxx) を控える。

参考: [Cloudflare Managed OAuth](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/managed-oauth/)
と [OpenAI OAuth](https://developers.openai.com/plugins/build/auth)。

## 4. 宣言的な設定に取り込む

既存の age identity を確認する。

    sudo test -r /var/lib/sops-nix/key.txt

資格情報 JSON の実際のパスを引数に指定する。

    nix shell nixpkgs#sops nixpkgs#age nixpkgs#jq -c bash scripts/provision-neko7-mcp.sh "$HOME/.cloudflared/<UUID>.json"

hostname、Team name、AUD を入力すると、
modules/00-hosts/neko7/mcp-tunnel.json に暗号化済み manifest を生成する。
NixOS はこのファイルを自動的に読む。
スクリプトは復号できることを確認してから Git に stage する。
commit/push/activation は行わない。
公開リポジトリなので hostname、UUID、Team、AUD は公開メタデータになる。
資格情報の値のみ SOPS で暗号化される。公開を望まない場合は commit/push しない。

## 5. 外部接続 (local admission 後のみ)

残課題を解決し、ローカルテスト合格後に暗号化 manifest を含む構成を build する。
既存の DNS レコードと衝突しないこと、Access policy が保存済みであることを確認する。
専用 DNS route の作成は本人の承認操作とする。

    nix shell github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888#cloudflared -c cloudflared tunnel route dns neko7-mcp <hostname>

承認された test activation 後、Tunnel を開始する。

    sudo systemctl start neko7-mcp-tunnel

未認証 POST に 401 と WWW-Authenticate が返ることを確認する。
有効な MCP ツール結果が返る場合は即座に停止する。
ChatGPT の Plugins > Add custom MCP server で HTTPS の /mcp URL を登録し、
OAuth の dynamic registration を選び本人としてログインする。
CIMD はサーバー側の対応確認なしに選択しない。
認証に失敗したら設定を修正する。No Authentication への変更は禁止。

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp

この停止操作は workspace を削除しない。
