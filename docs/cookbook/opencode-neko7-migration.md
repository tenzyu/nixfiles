---
type: Playbook
title: "opencode-neko7-migration.md"
description: "OpenCode service migration candidate"
status: draft
source_revision: 22191670806242933bc156e4a5e0cd9ad3ea14f1
sources:
  - id: source-1
    resource: https://github.com/tenzyu/nixfiles/blob/22191670806242933bc156e4a5e0cd9ad3ea14f1/modules/50-features/opencode-neko7-service.nix
    title: "modules/50-features/opencode-neko7-service.nix"
  - id: source-2
    resource: https://github.com/tenzyu/nixfiles/blob/22191670806242933bc156e4a5e0cd9ad3ea14f1/modules/00-hosts/neko7/configuration.nix
    title: "modules/00-hosts/neko7/configuration.nix"
---

# neko7 の OpenCode user service を移行する

この手順はレビュー用です。OS の適用、unit の変更、停止、起動の前に、それぞれ承認を得てください。`opencode-neko7-service` は無効のままにしてください。既存の手動管理 unit と候補は同じ名前、ポート、データを使います。両方を同時に起動しないでください。別のポートでも同じ DB に同時書込してはいけません。

## 移行前に確認する

1. 既存の接続を停止できる時間帯を決めてください。切り戻しの担当者も決めてください。移行時に既存セッションが切断されます。
2. 現行 unit ファイルと有効化状態を、秘密値を公開しない安全な場所にバックアップしてください。環境ファイルは表示せず、別途バックアップしてください。
3. 稼働中の実行ファイルと候補のバージョンとストアパスを確認します。候補は実行中の 2.2.1 と同じ nixpkgs revision を `nixpkgs-opencode` input に固定します。feature の assertion は別バージョンを拒否します。将来バージョンを変更する場合は、データ互換性を検証し、承認を受けたうえで assertion を見直します。
4. 現行と候補の `WorkingDirectory`、`EnvironmentFile`、待受アドレス、PATH、必要なコマンドを比較します。候補は `nix develop` を実行しません。PATH の先頭は引き続きユーザープロファイルなので、エージェントが呼ぶコマンドはそのプロファイルに依存します。`EnvironmentFile` に PATH があれば systemd はそちらを優先します。秘密値を出力せずに確認してください。
5. 現行 unit の依存関係、再起動設定、リソース制限、環境と候補を比較します。特にログイン後の user manager と linger の状態を確認します。候補は linger を変更しません。
6. 十分な観測期間と通常のピーク負荷でメモリとタスク数を確認します。2026-11-02 の一時点では `MemoryPeak` は 4,102,746,112 bytes、`TasksCurrent` は 135 でした。候補の `TasksMax=38450` と `LimitNOFILE=524288` はその時点の現行値です。メモリには上限を設定していません。たとえば `MemoryHigh=12G`、`MemoryMax=16G` は計測後の検討候補であり、承認済みの安全値ではありません。子プロセスを含むピーク、ホストの空きメモリ、他サービス、余裕を確認してから決めてください。低すぎる `MemoryMax` は稼働中のセッションを kill します。
7. 候補を有効にした Nix 構成を評価、ビルドし、生成された unit を確認します。ビルドや評価では OpenCode を起動しません。通常の無効構成にも同名 unit が生成されないことを確認します。

## 承認後に移行する

1. 利用者に停止を通知し、新規リクエストを止めます。
2. 既存の手動管理 unit を停止します。unit の停止後も OpenCode の子プロセスや別のサーバーが残っていないこと、ポート 4096 が空いていることを確認します。確認できなければ中止してください。
3. 全 writer が停止した状態で OpenCode の永続データを整合性のある方法でバックアップします。DB と関連する WAL ファイルも対象に含めます。バックアップを復元できることを別の隔離環境で確認します。
4. 手動 unit とその有効化リンクを安全に退避します。既存ファイルが残ったまま Home Manager を適用しないでください。元の状態を復元できるようパスとリンク先を記録します。
5. neko7 の `local.users.tenzyu.features.opencode-neko7-service.enable` を有効にした構成を、承認された手順で適用します。適用時に Home Manager がサービスを起動または再起動する場合があります。
6. 候補 unit が単独で起動し、想定のユーザー、ディレクトリ、アドレス、環境、リソース制限で動くことを確認します。既存クライアントから認証済みで接続し、既存セッションを確認します。秘密値、会話、DB 内容はログや報告に出さないでください。
7. 接続、セッション、必要なツールのいずれかが失敗したら切り戻します。確認中も別の OpenCode サーバーを同じ DB で起動しません。

## 承認後に切り戻す

1. 候補 unit を停止し、他の OpenCode writer が残っていないことを確認します。
2. データ互換性に問題がある場合は、候補の書込後のデータを安全に保全します。そのうえで、移行前の整合性のあるバックアップを復元します。移行後の変更は失われます。
3. feature を無効にした構成を承認された手順で適用し、Home Manager 管理の unit とリンクがなくなったことを確認します。構成全体を旧 generation に戻す場合は、OpenCode 以外の変更も戻るため別途レビューします。
4. バックアップした手動 unit と有効化状態を復元し、user manager に変更を読み込ませます。
5. 手動 unit だけを起動し、クライアント接続とセッションを確認します。復旧できなければ新しいサーバーを追加起動せず、停止した状態で調査します。

## Configuration status

The candidate user service is **not enabled** in neko7's host declaration. The documented version comes from the package assertion. The current running version requires a separate check. See [host declarations](../../modules/00-hosts/) and [roadmap](../../ROADMAP.md).
