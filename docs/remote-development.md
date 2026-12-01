# Remote development on neko7


## neko7 Remote MCP

Cloudflare MCP Portal → private CIDR route → cloudflared → Supergateway → Desktop Commander。neko7 の public origin や inbound port は開けない。

- [NixOS module](../modules/50-features/development/neko7-mcp.nix): systemd、隔離、容量制限。
- [Network declaration](../modules/00-hosts/neko7/network.nix): private interface と endpoint。
- [Package lock](../modules/50-features/development/_internal/neko7-mcp-package-lock.json): upstream のバージョン。
- [Discovery contract](../modules/50-features/development/_internal/neko7-mcp-discovery.mjs): MCP の利用契約。

Cloudflare の Portal は `mcp.tenzyu.com`。Cloudflare が route、Access policy、Managed OAuth を管理する。NixOS の有効化は `local.features.neko7-mcp.enable`。稼働中の設定は別途確認する。

日常の利用は [コマンドの選択](#コマンドの選択)、構成変更は [運用](#運用) を参照。

### 初回セットアップ（管理者の承認が必要）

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

### 運用

初回・構成変更時は承認を得て、配信とジョブを終了してから適用する。別の SSH セッションを確保する。

    sudo systemctl stop neko7-mcp-build.path neko7-mcp-exec.path
    sudo systemctl stop neko7-mcp-build.service neko7-mcp-exec.service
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

### 隔離と容量

| 予算 | 共有 slice | Listener の既定上限 |
| --- | --- | --- |
| CPUQuota | 800% | 400% |
| MemoryMax | 16 GiB | 8 GiB |
| TasksMax | 4096 | 2048 |
| Logical sessions | — | 64 |

共有 slice の MemoryHigh は 8 GiB。64 は admission ceiling であり物理的な同時稼働保証ではない。idle timeout 120 秒は HTTP stream/request 終了後の cleanup であり、永続 job の寿命とは独立する。

Listener と2種類の Worker は同じ slice と100 GiB volumeを共有する。Worker はそれぞれ1件ずつ処理する。MCP UID 29871 と tunnel UID 29872 を分離する。nftables は private listener への直接アクセスを connector/root に限定する。host HOME、Nix daemon、管理ソケットは渡さない。

同 UID の実行コード間の隔離や store の耐タンパー性は保証しない。MCP bearer は同 UID の信頼境界内にあり、Tunnel credential は別 UID。origin までの独立した end-to-end TLS はない。資格情報は root-only の host file（directory 0700、files 0400）で管理する。

    systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax
    systemctl status neko7-mcp-build.path neko7-mcp-build.service neko7-mcp-exec.path neko7-mcp-exec.service --no-pager

上限に近づいた場合は新規操作を止める。稼働中のジョブを終了し、必要なら承認を得て MCP と Tunnel を停止・再起動する。永続データは削除しない。

### コマンドの選択

| 用途 | 実行方式 | 結果の寿命 |
| --- | --- | --- |
| 短いコマンド・対話端末 | Desktop Commander | 元の論理 session、完了記録は最大100件 |
| 非対話テスト・スクリプト | `neko7-exec` | 永続 Job ID |
| Nix build | `neko7-build` | 永続 Job ID、私有 store の result |

PID は元の Desktop Commander instance 内だけで有効。Timeout や registry miss は結果不明であり、実行失敗ではない。PID を推測して kill しない。HTTP connection と MCP logical session は別物。

#### 永続コマンド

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

### 検証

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

Portal 経由の session affinity、cgroup/pipe cleanup、PID reuse、ホスト再起動は別の受入条件。

### 永続 Nix build

MCP metadata が利用契約を広告する。upstream 更新で挿入箇所が変わればパッケージ build は失敗する。これは実行ルーティングの強制ではない。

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

#### Nix sandbox

Build Worker だけが Nix に必要な User/Mount/PID/Network/IPC/UTS namespace を作成できる。sandbox=true、sandbox-fallback=false。ProtectKernelTunables=false は非特権 procfs remount のための Build Worker 限定例外であり、kernel tunable の mount masking を解除する。host capability は付与しない。fixed-output derivation の通信には UID firewall が適用される。

直接の nix build/develop/shell で build が必要なら先に Worker で installable を構築する。sandbox=false に切り替えない。

旧 `/var/lib/neko7-mcp-volume/root` は保存する。新しい hermetic-root は旧非 sandbox store の出力を再利用しない。workspace は同じ home mount を使う。旧 store の result、profile、direnv cache は再生成が必要な場合がある。削除は別途承認が必要。

### ロールバックと検証コマンド

停止・ロールバック時は上記の停止手順を使い、別途承認を得る。構成を戻すには `sudo nixos-rebuild switch --rollback` を実行する。両 store、workspace、volume は保持する。Cloudflare route/policy/credential の失効は Cloudflare 側で管理する。

    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build
    nix build -L --no-link .#checks.x86_64-linux.neko7-mcp-build-vm

VM は実際の root、Nix sandbox、旧 store の保持、Listener 再起動中の build、cancel、interrupt、共有 slice を検証する。KVM が必要。実機の acceptance とは別の証拠。

[過去の実験・障害観測](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/archive/README.md) は現行手順と分離する。

## Run and recover T3 Code and Codex on neko7

### Ownership and scope

For the independent runtime deployment and first cutover, follow the [workload migration procedure](compute.md#migrate-existing-neko7-workloads). The earlier observations below are historical, not proof of profile activation.

The neko7 Home Manager feature `t3code-neko7` enables a dedicated
`t3code-neko7.service` user unit (loopback 127.0.0.1:3773) and exposes the T3 CLI through its independent native Nix runtime profile. The existing `codex` feature installs the Codex CLI from the
`llm-agents.nix` revision pinned by `flake.lock`. T3 comes from the
`nixpkgs-unstable` input pinned by the same lockfile. The configuration does not update flake inputs.

This is a *new* server with its own T3 state, not a migration of existing
OpenCode sessions. Do not run T3's own `t3 service install` for this server.
The declarative unit already manages it. The old OpenCode service and
`opencode-direnv` feature are not modified.

### Preconditions for activation

- If you install T3 for the first time, check that port 3773 is free. Otherwise, identify the process that owns the port:
  `ss -lntp | grep ':3773' || true`
- Confirm Codex and T3 are available from the pinned lock:
  `nix eval --raw .#nixosConfigurations.neko7.pkgs.unstable.t3code.version`
- Inspect pending NixOS changes with `nh os build` (or
  `nix build .#nixosConfigurations.neko7.config.system.build.toplevel`).
- **Do not automatically switch or reboot.** The user must approve OS
  activation separately. If there is a build error, keep the existing system.

### After explicitly approved activation on neko7

```sh
systemctl --user status t3code-neko7.service
journalctl --user -u t3code-neko7.service -n 60 --no-pager
ss -lntp | grep ':3773'
curl --fail --silent --show-error http://127.0.0.1:3773/ >/dev/null
command -v codex
codex --version
```

A valid `codex --version` only verifies the binary. To authenticate, use
`codex login` as the normal `tenzyu` user (never root); T3 can use the
existing CLI login via Settings, then Providers, Codex and Configure manually.
For headless login, use the login method supported by the installed Codex CLI.
Do not copy credentials into Nix sources or journal logs.

### Remote access

The Home Manager service binds to `127.0.0.1:3773`. The neko7 system feature
`t3code-tailnet` declares the existing tailnet-only HTTPS route on port 8445.
Tailscale persists node routes. The NixOS oneshot has no boot target. Restoring
one missing route uses the native CLI and preserves the other Serve ports.
T3 client pairing and provider approvals remain separate.

The pinned Tailscale named-Service configuration does not restore the incumbent node-level Serve route. Use the existing node CLI and preserve other routes. [Prior evaluation and rationale](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/cookbook/t3code-serve-design.md).

To check the route without changing it, run `tailscale serve status --json` locally. Compare port 8445 with the feature declaration. Keep the raw inventory private. From the intended
tailnet client, GET the node's HTTPS root on 8445 with TLS verification enabled.

If a restore is needed after approved activation, confirm the intended client
ACLs, certificate, target and other route owners. Save a private copy of the Serve configuration before you change it. With a single writer during the restore window, use
`sudo systemctl start t3code-tailnet.service` **only with route-change approval**.
Matching state exits successfully. A conflicting or Funnel-enabled endpoint
fails for inspection. Review the before/after snapshots and repeat the client GET.
For a daemon-free rehearsal run `bash scripts/test-t3code-tailnet.sh` from the
nixfiles root.

### Run a development request

Inspect the repository and existing worktrees. Select a clean local checkout, review its `.envrc`, and use `direnv exec . <command>` for approved project environments. Keep the base revision, replay command and observed result in the work record. For nixfiles, follow [AGENTS.md](../AGENTS.md) and the [validation guide](operations.md#validation). Do not create a remote branch or PR solely to run checks.

### Troubleshoot provider probes

If a Codex sign-in or provider probe fails, inspect the local provider status
before modifying authentication state. If `Codex app-server` probes time out
despite valid credentials, official T3 documentation describes
`T3CODE_CODEX_PROBE_TIMEOUT_MS=60000` as a targeted diagnostic setting.

### Rollback

Revert the configuration and activate it only after approval to remove the restore unit. Tailscale owns the route independently.
Preserve the incumbent 8445 route. If a later
approved restore added a previously absent route, compare the saved snapshot
and obtain approval before removing just its root with
`tailscale serve --https=8445 off`. Leave every other route in place.

To roll back the T3 application, disable `t3code-neko7` and `codex.enable` in
`modules/00-hosts/neko7/configuration.nix`. Obtain approval before you rebuild and activate the prior configuration. Alternatively stop only this unit
temporarily:

```sh
systemctl --user stop t3code-neko7.service
```

Stop/disable the new unit before configuring any different T3 service on the
same port or state directory. Do not delete `~/.t3` or Codex credentials;
their state is not owned by NixOS and may be needed for recovery.

### Evidence and limits

- [T3 remote access](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md)
- [T3 background service](https://github.com/pingdotgg/t3code/blob/main/docs/user/background-service.md)
- [T3 Codex provider](https://github.com/pingdotgg/t3code/blob/main/docs/user/providers-codex.md)
- [nixpkgs T3 wrapper](https://github.com/NixOS/nixpkgs/blob/nixpkgs-unstable/pkgs/by-name/t3/t3code/package.nix)
- [Existing OpenCode/direnv](#enable-per-command-development-environments-in-opencode)

## Enable per-command development environments in OpenCode

[Module](../modules/50-features/development/opencode-direnv.nix) · [Plugin](../assets/opencode/direnv.ts)

The `opencode-direnv` Home Manager feature loads an approved direnv environment into each OpenCode shell invocation. It does not start the shared server inside a project's devShell or change `process.env`.

### Execution path

See the [OpenCode direnv execution path](#execution-path).

### Cache and garbage collection

See the [cache and garbage collection behavior](#cache-and-garbage-collection).

### Enable a repository

If the flake defines `devShells.<system>.default`, create `.envrc`:

```sh
nix_direnv_disallow_fallback
watch_file nix/*.nix
use flake . --no-write-lock-file
```

Omit the `watch_file` line if the project has no `nix/` directory. Add watches for any other files that determine the devShell. Add `.direnv/` to `.gitignore`. Track `.envrc` in Git.

Review `.envrc` before running `direnv allow` in its directory. Do not configure blanket approval for the home directory or automatically approve files from plugins. Approval permits `.envrc` to execute as your user. `use flake` permits the repository's shell hook to execute.

After Home Manager activation, OpenCode discovers `~/.config/opencode/plugins/direnv.ts` globally. Config reload does not require a server restart. Check `/api/plugin` for `nixfiles.direnv` at the target location.

Run commands normally with the shell tool's `workdir` set to the repository or a subdirectory. This also works for other repositories with approved `.envrc` files. Select named shells explicitly. Use `nix develop .#browser-verification -c ...` when a task needs a different shell from the repository's default.

### Limits

Read the [direnv integration limits](#limits).

### Verify

```sh
nix build .#checks.x86_64-linux.opencode-direnv
nix build .#checks.x86_64-linux.home-migration
nix build .#checks.x86_64-linux.rtk-rewrites
```

The direnv tests use real subprocesses and isolated temporary homes. They cover concurrent repositories, unset values, subdirectories, edited scripts, denied scripts, and failed scripts. To verify the actual child environment, test the installed plugin through OpenCode's shell API.

RTK is enabled separately. Its 1.2.0 rewrite registry maps `biome` to the ESLint-only `rtk lint` command. The `rtk` feature excludes Biome invocation forms and project lint scripts from rewriting. Its check proves that these commands remain native while `git status` still uses RTK. See [the upstream correctness report](https://github.com/rtk-ai/rtk/issues/3117).

To disable the integration, set `local.users.tenzyu.features.opencode-direnv.enable = false` and switch the NixOS configuration. Project `.envrc` files and nix-direnv caches remain on disk.

### Sources

See the [integration source references](#sources).

## OpenCode direnv integration design

### Execution path

```text
shell tool: command + workdir
  -> OpenCode Shell.create: session environment or server environment
  -> shell.create.before: direnv status --json, then direnv export json
  -> invocation.env receives the exported delta
  -> child shell executes the original command
```

OpenCode 2.2.1 exposes `cwd` and a mutable `env` in the shell hook. Its implementation constructs a fresh environment for each invocation. The plugin consumes that environment, including any session-specific values, without adding variables from the server's environment. Concurrent repositories therefore do not share exported variables.

Direnv finds the nearest `.envrc` from the invocation's working directory. The plugin requires its status to be `Allowed`. An explicitly denied file also blocks the invocation because direnv's export command treats `Denied` as a successful no-op. JSON `null` values become unset variables. If the environment fails to load, the plugin rejects the shell invocation instead of running the command with missing tools.

### Cache and garbage collection

`nix develop -c` reconstructs the development shell for each command. Nix reuses an unchanged environment already in the store rather than downloading every package on each invocation. Repeated copy messages require another cause, such as a changed store path or garbage collection. A cold run and an immediate repeat on neko7 confirmed downloads on the first run and none on the repeat.

Nix-direnv caches the output of `nix print-dev-env --profile` under `.direnv/`. It registers GC roots for the environment and flake inputs. Subsequent exports load the cached shell environment instead of entering `nix develop` again. The plugin does not cache JSON exports. This preserves direnv's file watching, environment-dependent exports and approval revocation.

Tenzyudotcom's `.envrc` watches `nix/*.nix` in addition to nix-direnv's automatic watches for `.envrc`, `flake.nix`, and `flake.lock`. It disables fallback to a previously working devShell, so a broken flake cannot silently select old tools. It also prohibits automatic lock-file writes.

The first load and a changed devShell can still download packages. Cache logs are captured by the plugin's subprocess rather than appended to every tool result. To inspect an environment failure, run `direnv export json` directly in that repository. Do not publish its JSON: it can contain secrets.

### Limits

- The hook applies to OpenCode shell processes. It does not inject environments into MCP servers, LSP processes, or the OpenCode server itself.
- The plugin selects the environment when it creates the process. A command that changes directories into another repository keeps the initial environment. Set `workdir` on a separate shell invocation or use `direnv exec /other/repository command`.
- Direnv exports environment variables, not Bash aliases or shell functions. Project hooks must export what non-interactive commands need.
- `.envrc` changes require renewed approval. Watches rebuild the Nix environment, but do not independently require approval for each watched file.
- Removing `.direnv/` or explicitly cleaning its GC roots requires a cold rebuild. Keep active direnv roots when using `nh clean`.

### Sources

- [OpenCode V2 shell hook contract](https://opencode.ai/v2/docs/build/plugins/server#shell)
- [OpenCode 2.2.1 shell implementation](https://github.com/anomalyco/opencode/blob/v2.2.1/packages/core/src/shell.ts#L264-L317)
- [OpenCode 2.2.1 session environment](https://github.com/anomalyco/opencode/blob/v2.2.1/packages/core/src/session/environment.ts)
- [Direnv execution and approval model](https://direnv.net/man/direnv.1.html)
- [Direnv 2.37.1 approval states](https://github.com/direnv/direnv/blob/v2.37.1/internal/cmd/rc.go)
- [Nix-direnv 3.1.2 cache, watches, and GC roots](https://github.com/nix-community/nix-direnv/blob/3.1.2/direnvrc)
- [Rejected session-start plugin: global process.env mutation](https://github.com/simonwjackson/opencode-direnv/blob/main/src/index.ts)

See the [repository setup and verification procedure](#enable-per-command-development-environments-in-opencode).

## neko7 の OpenCode user service を移行する

[Module](../modules/50-features/development/opencode-neko7-service.nix) · [Host selection](../modules/00-hosts/neko7/configuration.nix)

この手順はレビュー用です。OS の適用、unit の変更、停止、起動の前に、それぞれ承認を得てください。`opencode-neko7-service` は無効のままにしてください。既存の手動管理 unit と候補は同じ名前、ポート、データを使います。両方を同時に起動しないでください。別のポートでも同じ DB に同時書込してはいけません。

### 移行前に確認する

1. 既存の接続を停止できる時間帯を決めてください。切り戻しの担当者も決めてください。移行時に既存セッションが切断されます。
2. 現行 unit ファイルと有効化状態を、秘密値を公開しない安全な場所にバックアップしてください。環境ファイルは表示せず、別途バックアップしてください。
3. 稼働中の実行ファイルと候補のバージョンとストアパスを確認します。候補は 2.2.1 の nixpkgs revision を `nixpkgs-opencode` input に固定します。feature の assertion は別バージョンを拒否します。将来バージョンを変更する場合は、データ互換性を検証し、承認を受けたうえで assertion を見直します。
4. 現行と候補の `WorkingDirectory`、`EnvironmentFile`、待受アドレス、PATH、必要なコマンドを比較します。候補は `nix develop` を実行しません。PATH の先頭は引き続きユーザープロファイルなので、エージェントが呼ぶコマンドはそのプロファイルに依存します。`EnvironmentFile` に PATH があれば systemd はそちらを優先します。秘密値を出力せずに確認してください。
5. 現行 unit の依存関係、再起動設定、リソース制限、環境と候補を比較します。特にログイン後の user manager と linger の状態を確認します。候補は linger を変更しません。
6. 通常のピーク負荷で子プロセスを含むメモリ、タスク数、ホストの余力を測定し、候補 unit の制限と比較してください。上限に達するとセッションが終了するため、観測値を根拠に設定します。
7. 候補を有効にした Nix 構成を評価、ビルドし、生成された unit を確認します。ビルドや評価では OpenCode を起動しません。通常の無効構成にも同名 unit が生成されないことを確認します。

### 承認後に移行する

1. 利用者に停止を通知し、新規リクエストを止めます。
2. 既存の手動管理 unit を停止します。unit の停止後も OpenCode の子プロセスや別のサーバーが残っていないこと、ポート 4096 が空いていることを確認します。確認できなければ中止してください。
3. 全 writer が停止した状態で OpenCode の永続データを整合性のある方法でバックアップします。DB と関連する WAL ファイルも対象に含めます。バックアップを復元できることを別の隔離環境で確認します。
4. 手動 unit とその有効化リンクを安全に退避します。既存ファイルが残ったまま Home Manager を適用しないでください。元の状態を復元できるようパスとリンク先を記録します。
5. neko7 の `local.users.tenzyu.features.opencode-neko7-service.enable` を有効にした構成を、承認された手順で適用します。適用時に Home Manager がサービスを起動または再起動する場合があります。
6. 候補 unit が単独で起動し、想定のユーザー、ディレクトリ、アドレス、環境、リソース制限で動くことを確認します。既存クライアントから認証済みで接続し、既存セッションを確認します。秘密値、会話、DB 内容はログや報告に出さないでください。
7. 接続、セッション、必要なツールのいずれかが失敗したら切り戻します。確認中も別の OpenCode サーバーを同じ DB で起動しません。

### 承認後に切り戻す

1. 候補 unit を停止し、他の OpenCode writer が残っていないことを確認します。
2. データ互換性に問題がある場合は、候補の書込後のデータを安全に保全します。そのうえで、移行前の整合性のあるバックアップを復元します。移行後の変更は失われます。
3. feature を無効にした構成を承認された手順で適用し、Home Manager 管理の unit とリンクがなくなったことを確認します。構成全体を旧 generation に戻す場合は、OpenCode 以外の変更も戻るため別途レビューします。
4. バックアップした手動 unit と有効化状態を復元し、user manager に変更を読み込ませます。
5. 手動 unit だけを起動し、クライアント接続とセッションを確認します。復旧できなければ新しいサーバーを追加起動せず、停止した状態で調査します。

候補はホスト宣言で無効です。実行中のバージョンは別途確認してください。[未完了の受入条件](../ROADMAP.md)。
