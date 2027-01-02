# nixos-configuration

自宅サーバー `orange` とデスクトップPC `citrus`（ともに `x86_64-linux`）の NixOS 設定です。

OS・ハードウェア・システムサービスは **NixOS**、個人のアプリや設定は **Home Manager** で管理します。
作業ルール（検証・コミット・適用の手順）は [AGENTS.md](AGENTS.md) にあります。

## ディレクトリ構成

```text
.
├── flake.nix            入力（依存リポジトリ）、各ホストの構成、開発用シェル
├── hosts/orange/        ハードウェア、GPU、起動、settings.nix、services/ にサーバー機能
├── hosts/citrus/        デスクトップPCのハードウェア、GPU、起動、desktop/ にデスクトップ機能、installer/ にインストーラーISO
├── modules/common/      Nix、ネットワーク、ユーザー、1Password の秘密情報、Home Manager の接続
├── modules/tailnet-web/ nginx と Tailscale Serve の入口、T3 Code の公開経路（orange と citrus で共有）
├── home/keewai/common/  個人設定（シェル、Git、コーディングエージェント、T3 Code）
├── pkgs/                自作・改造パッケージとパッチ
├── skills/              Claude Code・Codex・Pi に配る個人スキル
└── .agents/skills/      このリポジトリの検証手順（配布しない）
```

1つの機能が複数のファイルを使う場合は、ディレクトリにまとめて `default.nix` を入口にします
（例：`home/keewai/common/shell/`、`hosts/orange/services/tv/`）。シェルスクリプトなどの素材も、
使う側の `.nix` と同じ場所に置きます。スクリプトに Nix の値を渡すときは、本文に `@名前@` と書き、
`fillTemplate`（[modules/common/default.nix](modules/common/default.nix)）で置き換えます。テンプレートを直接実行しないでください。

### 読み込みの流れ

```text
flake.nix
├── nixosConfigurations.orange
│   ├── modules/common
│   │   └── home-manager.nix  →  home/keewai/common
│   └── hosts/orange
│       └── services/        default.nix がサーバー機能を明示的に読み込む
├── nixosConfigurations.citrus
│   ├── modules/common
│   └── hosts/citrus
│       ├── desktop/         デスクトップ機能
│       │   ├── shojiwm/                セッション、ログイン画面、バー
│       │   ├── material-3-expressive/  壁紙から作る配色と、各アプリへ渡す paletteHook
│       │   ├── input-method/           キーボード、日本語入力とその配色
│       │   ├── gaming/                 GameMode、Steam、Heroic などのゲーム環境
│       │   └── …                       音声、ブラウザー、Discord、配信、フォントなど
│       └── services/        GPU サービス（STT）、Wake-on-LAN、Web 公開
└── nixosConfigurations.citrus-installer
    └── hosts/citrus/installer/  インストーラーISO（デスクトップ構成＋インストーラー）
```

## やりたいこと別の編集先

| やりたいこと | 編集するファイル |
| --- | --- |
| CLI ツールを追加 | [home/keewai/common/packages.nix](home/keewai/common/packages.nix) |
| シェル・エイリアス・プロンプト | [shell/](home/keewai/common/shell/default.nix)（`starship.toml` も同じ場所） |
| 秘密情報・API キー | 共通は [secrets.nix](modules/common/secrets.nix)、他は使う機能の `.nix`、登録は [onepassword-provision](pkgs/onepassword-provision/provision.sh) |
| Git / GitHub CLI | [git.nix](home/keewai/common/git.nix) |
| Claude Code・Codex・スキル・MCP サーバー | [coding-agents/](home/keewai/common/coding-agents/default.nix)、[skills/](skills/) |
| T3 Code（nightly サーバー） | [t3code.nix](home/keewai/common/t3code.nix)、[pkgs/t3code](pkgs/t3code/)、[公開経路](modules/tailnet-web/t3code.nix) |
| orange のハードウェア・GPU・起動 | [hosts/orange/](hosts/orange/)、[graphics.nix](hosts/orange/graphics.nix) |
| orange のサービス・ポート・保存先 | [hosts/orange/services/](hosts/orange/services/)、[settings.nix](hosts/orange/settings.nix) |
| citrus のハードウェア・GPU・起動 | [hosts/citrus/](hosts/citrus/)、[graphics.nix](hosts/citrus/graphics.nix) |
| citrus のデスクトップ | [desktop/](hosts/citrus/desktop/default.nix) |
| citrus の日本語入力・キーボード | [input-method/](hosts/citrus/desktop/input-method/default.nix) |
| citrus のゲーム環境 | [gaming/](hosts/citrus/desktop/gaming/default.nix) |
| citrus の配色 | [material-3-expressive/](hosts/citrus/desktop/material-3-expressive/default.nix)、アプリごとの色は各アプリの `.py` |
| citrus の 1Password アプリと `op` の連携 | [onepassword.nix](hosts/citrus/desktop/onepassword.nix) |
| citrus のインストーラーISO | [installer/](hosts/citrus/installer/default.nix)、[.github/workflows/citrus-installer.yml](.github/workflows/citrus-installer.yml) |
| orange の USB チューナー・EDCB・KonomiTV | [tv/](hosts/orange/services/tv/)、[pkgs/](pkgs/) |

迷ったときは次の基準で置き場所を決めます。

- **ログイン、ドライバー、udev、PAM、デーモンなど OS との連携** → NixOS（`modules/` か `hosts/`）
- **自分だけが使うアプリや設定ファイル** → Home Manager（`home/keewai/`）
- **特定のマシンのハードウェアに依存するもの** → `hosts/<host>/`

## よく使うコマンド

```sh
nix flake update --accept-flake-config                            # 入力をまとめて更新（適用の前に毎回実行してコミット）
sudo systemd-run --scope --slice=nix.slice ionice -c 3 nixos-rebuild test --accept-flake-config --flake .#orange    # 一時的に適用して動作確認（再起動で戻る）
sudo systemd-run --scope --slice=nix.slice ionice -c 3 nixos-rebuild switch --accept-flake-config --flake .#orange  # 本適用（起動時の既定にもなる）
nix fmt --accept-flake-config                                     # Nix ファイルを整形
nix develop --accept-flake-config                                 # 言語サーバーや整形ツール入りのシェル
nix build --accept-flake-config .#<パッケージ名>                   # pkgs/ のパッケージを単体でビルド
```

適用前に `hostnamectl --static` と `/etc/hostname` の一致を確認し、
`nixos-rebuild` には確認した実行中のホスト名を指定します。
`hostnamectl` が使えない場合は `hostname` を代わりに使います。

`nix` は、`gh auth login --hostname github.com` で認証済みなら、実行時に GitHub CLI から
トークンを取得して GitHub 入力と GitHub API への直接アクセスに使います。認証情報がなければ
認証なしで実行します。トークンは Nix ストアやリポジトリに保存せず、API 用の一時認証ファイルは
コマンド終了時に削除します。既存の Nix 設定と他のホスト用の認証情報も引き継ぎます。

## バイナリキャッシュ

キャッシュの URL と署名鍵は `flake.nix` の `nixConfig` にまとめています。nix-community のものだけは
`modules/common/nix.nix` にも書き、flake を使わないときにも有効にします。`nixConfig` には import や計算式が
使えないため、この重複は手で同じ内容に保ちます。
Claude Code と Codex は `nixpkgs` をこの flake に合わせてビルドするため、上流のキャッシュとは
ストアパスが一致しません。どちらも配布バイナリを取得するだけなので、キャッシュは登録していません。

- 新しい設定を適用する前の最初のビルドでもキャッシュを使えるよう、`nixos-rebuild` と `nix build` には
  `--accept-flake-config` を付けます。初回の適用前に単体ビルドするときは
  `sudo systemd-run --scope --slice=nix.slice ionice -c 3 nix build --accept-flake-config --no-link .#<パッケージ>` を使います
  （適用前の `keewai` はまだ信頼されておらず、flake を受け入れても新しいキャッシュや鍵を追加できないため）。
- 適用後は `keewai` を Nix の `trusted-users` に入れ、flake のキャッシュと GitHub の認証設定を警告なしで使えるようにします。
  これは root と同等の権限ですが、`keewai` はすでにパスワードなしで `sudo` を使えるため、実質の権限は変わりません。
- Nix の取得キャッシュ（`~/.cache/nix`）では、[git.nix](home/keewai/common/git.nix) で Git の参照をまとめる処理だけを止めます。
  まとめられると、Nix が `could not update mtime` と警告するためです。
- `accept-flake-config` を全体で有効にはしません。中身を確かめた flake のキャッシュ設定だけを受け入れます。
- `cache.nixos.org` はそのまま使います。
- citrus の CachyOS カーネル・ZFS は [nix-cachyos-kernel](https://github.com/xddxdd/nix-cachyos-kernel) のキャッシュ
  （`https://cache.lantian.pub/lantian`）、Proton-CachyOS は [Chaotic-Nyx](https://www.nyx.chaotic.cx/) のキャッシュ
  （`https://nyx-cache.chaotic.cx`）から取得します。URL と鍵は [flake.nix](flake.nix) の `nixConfig` にだけ書き、
  NixOS モジュールの側には書きません（pi.cachix.org と同じ扱いです）。
- キャッシュに載るのは、まったく同じストアパスのものだけです。自前のパッチを当てたパッケージなどは
  手元でビルドされます。署名の検証は無効にしません。

Nix デーモンと上記の適用コマンドは `nix.slice` にまとめ、CPU の競合時の優先度を下げ、メモリに2 GiBのソフト上限を設けています。
I/O はデーモン設定と `ionice -c 3` で idle クラスにし、読み取りと同期・直接書き込みの優先度を下げます。
バッファー経由の非同期書き戻しは、この優先度設定の対象外です（[Linux の仕様](https://man7.org/linux/man-pages/man2/ioprio_set.2.html)）。
Nix ストアの GC も同じ制御で動かします。
root のビルドはデーモンを経由しない場合があるため、`systemd-run` と `ionice` で同じ制御を適用します。
他の重い root のビルドにも `sudo systemd-run --scope --slice=nix.slice ionice -c 3 nix build …` を使います。

## 秘密情報（1Password）

API キーなどは 1Password の `NixOS` 保管庫に標準カテゴリの API Credential として置き、値は標準フィールドの「認証情報」（ID は `credential`）に入れます。
項目名は「サービス名＋1Password の標準の資格情報名（`API Key`、`Secret Key` など）」にします。
[OpNix](https://github.com/brizzbuzz/opnix) が起動時と適用時に読み取り専用のサービスアカウントで取得し、
`/var/lib/opnix/secrets/` に保存します。再起動後に 1Password へ接続できなくても、前回取得した値で動きます。
このファイルは暗号化されないため、root と所有者だけが読める権限にしています。

| 項目 | 使うホスト |
| --- | --- |
| `OpenCode Go API Key`、`TinyFish API Key` | orange、citrus |
| `Discord Webhook Credential`、`Penpot Secret Key` | orange |
| `Browser Control MCP Secret Key` | citrus |

新しいホストや、agenix から移行する前のホストでは、適用の前に一度だけ、そのホストの自分のユーザーで次を実行します。
トークンがないホストでは `nixos-rebuild` の `test` と `switch` が適用前に止まります。

```sh
nix run --accept-flake-config .#onepassword-provision
```

1Password にログインすると、足りない項目を登録し、そのホスト専用のサービスアカウントを作って
トークンを `/etc/opnix-token` に保存します。アカウントの情報は `~/.config/op/config` に残るので、次回からはパスワードだけで `eval "$(op signin)"` できます。
手動ログインは30分使わないと切れます。無人で動く処理にはサービスアカウントを使います。
citrus では 1Password アプリの「設定 → セキュリティ」でシステム認証によるロック解除、「設定 → デベロッパー」で CLI との連携を有効にすると、
`op` がアプリのログイン状態を使います。このアプリはログイン時に自動で起動します。
初回の適用から MCP サーバーを登録できるよう、TinyFish のキーも先に配置します。

1Password で値を変えたら `sudo systemctl restart opnix-secrets` で取り込みます。
OpNix は1つでも項目が見つからないと、そのホストの値をどれも更新しません。

## コーディングエージェント

Claude Code・Codex・Pi は全ホストで Home Manager が導入し、どのシェルからでも使えます。
Pi は [pi.nix](https://github.com/lukasl-dev/pi.nix) の Home Manager モジュールで入れ、ビルド済みの成果物を
[pi.cachix.org](https://pi.cachix.org) から取得します。
`~/.claude` の設定やログイン情報は基本的に Nix で管理しません。例外として
[coding-agents/](home/keewai/common/coding-agents/default.nix) が次のものを配ります。

| ファイル | 担当 |
| --- | --- |
| [claude-code.nix](home/keewai/common/coding-agents/claude-code.nix)、[codex.nix](home/keewai/common/coding-agents/codex.nix)、[pi.nix](home/keewai/common/coding-agents/pi.nix) | エージェントごとのパッケージと設定 |
| [skills.nix](home/keewai/common/coding-agents/skills.nix) | 共通スキルの配布 |
| [mcp-servers.nix](home/keewai/common/coding-agents/mcp-servers.nix) | 共通 MCP サーバーの登録と、適用時の設定の書き込み（`sync-config.py`） |

- **スキル**：[skills/](skills/) のディレクトリを `~/.claude/skills/` と `~/.agents/skills/` にリンクします。
  `faster-whisper` だけは citrus の [faster-whisper.nix](hosts/citrus/faster-whisper.nix) が追加します。
  上流のスキル `yomiyasu`（[nanaism/yomiyasu](https://github.com/nanaism/yomiyasu)）と `imozuru`（[MaryCache/imozuru](https://github.com/MaryCache/imozuru)）は
  同名の flake 入力から同じ場所にリンクし、`nix flake update` で更新します。
  Pi は `~/.agents/skills/` を標準で読むため、同じスキルが使えます。
- **MCP サーバー**：`codingAgents.mcpServers.<名前>` に stdio の `{ command; args; env; }` か HTTP の `{ url; headersHelper; }` を書くと、
  適用時に `~/.claude.json`・`~/.codex/config.toml`・`~/.pi/agent/mcp.json` へ書き込みます。
  Pi の HTTP サーバーには、`headersHelper` が出力する `Authorization` ヘッダーだけを渡します。`headersHelper` は HTTP ヘッダーの JSON を出力するコマンドです。
  `headersHelper` が失敗する HTTP サーバーは Pi と Claude Code の設定から外し、Codex の `~/.codex/config.toml` からも削除するので、認証情報がないまま接続エラーになることはありません。
  `~/.claude.json` と `~/.pi/agent/mcp.json` では Nix から外したサーバーだけを消し、手で追加したサーバーはそのまま残します。
- **Web 検索**：[searxng.nix](home/keewai/common/searxng.nix) が nixpkgs の [SearXNG](https://github.com/searxng/searxng) を
  `127.0.0.1:8888` のユーザーサービスとして動かし、nixpkgs の `mcp-searxng` を `searxng` MCP サーバーとして登録します。
  Claude Code の `WebSearch` と Codex の組み込み `web_search` は無効にします。
  この回線で常にブロックまたはタイムアウトする DuckDuckGo・Google・Qwant は無効にしてあります。
- **ブラウザー操作**：[tinyfish/](home/keewai/common/tinyfish/default.nix) が [TinyFish](https://docs.tinyfish.ai/) の
  リモート MCP サーバーを `tinyfish` として登録します。API キーは 1Password の `TinyFish API Key` から
  [secrets.nix](modules/common/secrets.nix) が取得し、接続時にヘッダー生成コマンドが読みます。
  シークレットを読めないときは `tinyfish` をどのエージェントにも登録しないので、起動時に接続エラーが出ません。
  検索は SearXNG、ページの読み取りは TinyFish の `fetch_content`、クリックや入力が必要な操作だけ
  有料の `run_web_automation` を使うよう、[共通指示](home/keewai/common/coding-agents/shared-instructions.md)で振り分けます。
- **Pi のモデル**：既定を OpenCode Go（`opencode-go`）の `deepseek-v4.1-flash` にし、推論レベルを `max` にします。API キーは
  1Password の `OpenCode Go API Key` から [secrets.nix](modules/common/secrets.nix) が取得し、適用時に `~/.pi/agent/auth.json` へ
  そのファイルを読むコマンドを `opencode-go` 専用の認証として書き込みます。`OPENCODE_API_KEY` を使わないので、
  同じキーを読む従量課金の OpenCode Zen（`opencode`）はモデル一覧に出ません。
  `defaultProjectTrust = "always"` で、どのワークスペースの `.pi/` 設定も確認なしで読み込みます。
- **Pi の拡張機能**：[pi-blackhole](https://github.com/k0valik/pi-blackhole)（決定的なコンパクションと観察記憶）を
  同名の flake 入力のソースから `--extension` で読み込み、`nix flake update` で更新します。
  観察・要約・選別の各ワーカーは `~/.pi/agent/pi-blackhole/pi-blackhole-config.json` の `model`・`observerModel`・`reflectorModel`・`dropperModel` を
  Pi と同じ `opencode-go/deepseek-v4.1-flash`（thinking `low`）に固定します。適用時にこの4つのキーだけを上書きし、他の設定はそのまま残します。
  [cc-safety-net](https://github.com/kenryu42/cc-safety-net) も同名の flake 入力に含まれるビルド済みの `dist/pi/index.js` を `--extension` で読み込みます。
  Pi は承認なしでツールを実行するため、`git reset --hard`・`git push --force`・危険な対象への `rm -rf`・`curl … | bash` などの破壊的なコマンドと、
  SSH 鍵・`.env`・各 CLI の認証情報の読み取りを、codemode のスクリプトからの呼び出しも含めて実行前に止めます。
- **Claude Code の共通指示**：[共通の UI・開発方針](home/keewai/common/coding-agents/shared-instructions.md)を
  `~/.claude/CLAUDE.md` に置きます。
- **サブエージェント**：[共通指示](home/keewai/common/coding-agents/shared-instructions.md)で、Claude Code と Codex に
  T3 Code の `delegate_task` から Pi の `opencode-go/deepseek-v4.1-flash`（thinking `max`）を使わせます。
- **Claude Code の共通設定**：`autoCompactWindow = 400000` と `env.CLAUDE_CODE_SIMPLE_SYSTEM_PROMPT = "1"` を適用時に設定します。
- **Codex の共通指示**：[codex-instructions.md](home/keewai/common/coding-agents/codex-instructions.md) と共通の UI・開発方針を
  `~/.codex/config.toml` の `developer_instructions` に設定します。
  [OpenCode の方針](https://github.com/anomalyco/opencode/blob/dev/AGENTS.md)を参考にした実装・検証の指示が、
  全プロジェクトの新しい Codex セッションで組み込み指示に追加されます。
  プロジェクト固有の `AGENTS.md` の規約を尊重し、手動の設定やログイン情報は保持します。

| スキル | 用途 |
| --- | --- |
| `ponytail` | 実装を単純に保つ（KISS / YAGNI） |
| `superpowers` | 設計・計画・デバッグ・レビューなど大きめの作業の進め方 |
| `add-nix-skill` | このリポジトリでスキルを追加・修正するとき |
| `faster-whisper` | 音声・動画を RE-USE でノイズ除去してから GPU で文字起こし（citrus のみ） |
| `yomiyasu` | 成果物の日本語文書を推敲（共通指示で文書出力時に使用、通常の応答では不使用） |
| `imozuru` | 知らない分野を原文まで芋づる式に調べて保存 |
| `magicpath` | MagicPath のデザインを MCP サーバー経由で扱う |
| `penpot` | orange の Penpot の操作と保守 |

リポジトリ専用の検証手順は [.agents/skills/nixos-validation](.agents/skills/nixos-validation/SKILL.md) にあります。

### T3 Code nightly

[T3 Code](https://github.com/pingdotgg/t3code) は、orange と citrus で Home Manager の常駐サーバーとして動きます。
公開経路と接続先は両ホスト共通の [modules/tailnet-web/t3code.nix](modules/tailnet-web/t3code.nix)、
ユーザーサービスは [t3code.nix](home/keewai/common/t3code.nix) が管理します。
公式の nightly AppImage に含まれる CLI を `t3 serve` で実行し、グラフィカルセッションには依存しません。
リリース情報は、上流が更新する AUR の `.SRCINFO` を `t3code-nightly` 入力で固定します。
バージョンと AppImage の SHA256 を読み取り、更新は `nix flake update` と通常の適用手順で行います。
GitHub のダウンロード数は更新判定に含めません。
アプリ内の自動更新は無効です。

- Web 画面は orange では `https://orange.tail1e65cd.ts.net/t3/`、citrus では `https://citrus.tail1e65cd.ts.net/t3/` です。
  Tailscale Serve HTTPS 443 → `127.0.0.1:8000` の nginx → `127.0.0.1:3773` のサーバーで配信し、管理画面用の API と WebSocket も同じ HTTPS 入口を通ります。
  `/t3/` 用に Web 画面のルーター、ペアリング成功後の遷移、静的ファイル参照、PWA manifest をパッケージ内で補正します。
  HTTP MCP が返すスレッドリンクも、orange の HTTPS URL では `/t3/` を使います。
  公開元の URL は [settings.nix](hosts/orange/settings.nix) の `tailnetOrigin` から `services.t3code.webOrigin` を通じてパッケージへ渡します。
  ルートは Immich です。
  ゲスト共有リンクは、上流の T3 Connect の専用ホストを使います。
- 起動時にサービスが始まり、既存の `~/.t3` のペアリング、プロジェクト、会話履歴を使います。
  同じ `~/.t3` に対してデスクトップ版や別の `t3 serve` を同時起動しないでください。
- 端末のペアリングは **Settings → Sharing & access** または
  `t3 auth pairing create --base-url https://orange.tail1e65cd.ts.net` を使います。
  `t3 pair --tailscale` は共通の Serve 設定を変更するため使いません。
  ペアリングのリンクは認証情報なので、ほかの人に見せないでください。
- Claude は Home Manager の実行ファイルと通常の `~/.claude` のログインを使います。必要なら
  `claude auth login` のあと、T3 Code でプロバイダーを再検出します。
- GitHub は既存の `gh` のログインを使います。`gh auth status` で確かめ、必要なら `gh auth login` のあと
  **Settings → Source Control → Rescan** を選びます。トークンを Nix にコピーすることはありません。
- T3 Code は利用者の権限でコマンドを実行できます。
  tailnet 内だけの公開でも、隔離された環境になるわけではありません。

## citrus（デスクトップ）

AMD Ryzen 7 9800X3D・GeForce RTX 5070 Ti・M.2 2TB のデスクトップPCです。
カーネルは [nix-cachyos-kernel](https://github.com/xddxdd/nix-cachyos-kernel) が上流 CachyOS のパッチと設定でビルドした
`linuxPackages-cachyos-latest`（EEVDF・GCC・非LTO）と、CachyOS パッチ適用済みの ZFS を使います。
カーネルと ZFS は同 flake のバイナリキャッシュから全出力（out・dev・modules）ごと取得できるため、
NVIDIA モジュールのビルドや initrd の生成でカーネルを再ビルドしません。
NVIDIA ドライバーは 580 番台の `nvidiaPackages.legacy_580`（オープンカーネルモジュール）を
[graphics.nix](hosts/citrus/graphics.nix) で選びます。580 番台の中の更新は `nix flake update` で入ります。
このモジュールだけはキャッシュに存在しないためカーネル更新のたびにローカルビルドされます。

### デスクトップと配色

デスクトップは [ShojiWM](https://github.com/bea4dev/ShojiWM)（UWSM 管理のセッション）と [shoji-bar-4](https://github.com/bea4dev/shoji-bar-4)（バー・ドック・ランチャー・通知・ロック画面）で、
どちらも上流の `main` を flake 入力にしています。ログイン画面は SDDM で、起動時は keewai として自動ログインします。
[shojiwm/](hosts/citrus/desktop/shojiwm/) が上流の標準設定の末尾に [citrus.tsx](hosts/citrus/desktop/shojiwm/citrus.tsx) を足して `~/.config/shojiwm` に配り、
モニターのモード・入力・キー操作・ウィンドウの規則を上書きします。同じ ID のキー割り当ては後から書いた方が有効になります。
`citrus.tsx` は `citrus.*` という IPC も足し、Sunshine は `shojiwm-ipc` からこれを呼んで仮想出力を操作します。
shoji-bar-4 の設定は `~/.local/state/shoji-bar-4/settings.json` にあり、初回だけ既定値を書き込んで、画面で変えた内容はそのまま残します。壁紙は `~/Pictures/wallpapers` から選びます。
画面の一部は Super+Shift+S、画面全体は Print、ウィンドウは Alt+Print で撮り、satty で開きます。外部モニターの輝度は ddcutil 経由で Alt+[ で下げ、Alt+] で上げます。

見た目は [material-3-expressive-kde](https://github.com/Agriendos/material-3-expressive-kde) です（[material-3-expressive/](hosts/citrus/desktop/material-3-expressive/)）。
Qt アプリには Union の `m3e` スタイル、GTK アプリには Breeze に重ねる CSS、フォントには Google Sans Flex（日本語は Noto Sans CJK JP）を使います。
上流の Plasma テーマ、KWin のアニメーション、plasmashell のメニュー修正は、Plasma と KWin を使わないため入れていません。

配色は shoji-bar-4 で選んだ壁紙（または色）・明暗・配色の種類が元です。`material-3-expressive-follow` が設定の変更を見て
kde-material-you-colors の設定を書き直し、kde-material-you-colors が Qt の配色を作り直してから、上流の `m3e-roles` と
`~/.config/desktop-palette/hooks/` のスクリプトを呼びます。スクリプトは kitty・GTK・Steam・Discord・Zen Browser・Heroic・Pi・fcitx5・MangoHud の配色を書き直します。
btop・cava・bat・fzf・starship は端末の ANSI 色を使うので、kitty の配色に従います。
カーソル（Bibata）・アイコン（Papirus-Dark）は [theme.nix](hosts/citrus/desktop/theme.nix) が直接指定します。
起動前に効くコンソールと Limine の色、Chromium のテーマ色は実行時に変えられないため、[palette.py](hosts/citrus/desktop/material-3-expressive/palette.py) がビルド時に
[wallpaper.png](hosts/citrus/desktop/wallpaper.png) から作ったパレットで固定します。このパレットは、各スクリプトが初めて動くときの色にも使います。

### 文字起こし

OpenAI 互換の文字起こし API を `https://citrus.tail1e65cd.ts.net/stt/v1` で提供します（[stt-server/](hosts/citrus/services/stt-server/)）。
RE-USE でノイズ除去してから Whisper large-v3 で文字起こしし、接続元は [settings.nix](hosts/citrus/settings.nix) の端末に限ります。

### アプリと入力

- **日本語入力**：fcitx5 と [Meltype](https://github.com/aster-void/nix-meltype) です（[input-method/](hosts/citrus/desktop/input-method/default.nix)）。
- **端末**：kitty です。
- **Bitwarden**：デスクトップ版を Super+Shift+B で開きます。

**Discord**（[discord/](hosts/citrus/desktop/discord/default.nix)）

- nixpkgs のパッケージに Equicord を組み込んで（`withEquicord`）導入します。nixpkgs の Equicord は古く今の Discord で起動しないため、
  Equicord 本体だけ [Nixcord](https://github.com/4evy/nixcord) のパッケージを使います。
- 外部テーマは使いません。Discord 標準の Onyx テーマ（`.theme-midnight`）の色の変数だけを、壁紙から作ったパレットで
  Quick CSS（`~/.config/Equicord/settings/quickCss.css`）に書いて差し替えます。Discord の外観設定では Onyx を選んでおきます。
- Equicord の `settings.json` からは、以前使っていた system24 のオンラインテーマの URL だけを外します。画面で変えた設定はそのまま残ります。

**Zen Browser**（[zen-browser/](hosts/citrus/desktop/zen-browser/default.nix)）

- [zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake) から入れて既定のブラウザーにし、ポリシーと Sine（mod マネージャー）を設定します。
- 配色は、ポリシーで入れる [Pywalfox](https://github.com/Frewacom/pywalfox) 拡張機能で付けます。Zen は既定で Firefox のテーマを無視するので
  `zen.theme.disable-lightweight` を切ります。
- [pywal-zen の CSS](hosts/citrus/desktop/zen-browser/pywal-zen/pywal-zen.css) を userChrome.css に入れて、テーマの色を Zen 独自の配色変数と
  ワークスペースの背景に渡します。上流の selvarn/pywal-zen が削除されたため、MIT ライセンスとともにここに置いています。
- パレットが変わるたびに `~/.config/desktop-palette/hooks/zen` が pywal 形式の `~/.config/desktop-palette/pywalfox/wal/colors.json` を書き直して
  `pywalfox update` を送り、開いたままの Zen が新しい色になります。ネイティブホストは `~/.mozilla/native-messaging-hosts/pywalfox.json` から、
  この色ファイルを読むように起動します。

### ゲーム

共通の設定は [gaming/](hosts/citrus/desktop/gaming/default.nix) にあります。`ntsync` モジュールと GameMode を有効にし、GameMode を使うゲームには
起動オプション `gamemoderun %command%` を設定します。GameMode の間は `gpu-workloads.target` の GPU サービス（STT）を止めて GPU を空け、
終了すると起動し直します（[gpu-workloads.nix](hosts/citrus/services/gpu-workloads.nix)）。

**Steam**（[steam/](hosts/citrus/desktop/gaming/steam/default.nix)）

- nixpkgs の `steamWithMillennium` で [Millennium](https://docs.steambrew.app/) を組み込み、テーマ（[SpaceTheme](https://github.com/SpaceTheme/Steam)）と
  プラグインを flake 入力から配ります。互換ツールとして Proton-CachyOS を導入します。
- プラグインは `millennium-plugin-` で始まる入力を足すと導入され、`nix flake update` で更新します。配布物が zip なら `tarball+https`、
  単一ファイル（`.star`）なら `file+https` の入力にし、`.star` では入力名の残りをプラグイン名に合わせます。
- テーマの色（`--st-*` 変数）とフォントは Millennium の Quick CSS（`~/.config/millennium/quick.css`）に書きます。
  Steam と Discord の Quick CSS は、パレットが変わると開いたまま新しい色になります。

**Heroic**（[heroic/](hosts/citrus/desktop/gaming/heroic/default.nix)）

- Ubisoft Connect や Epic のゲームを Proton で起動します。ゲームと Wine プレフィックスは `/mnt/data/Games/Heroic` に置き、UI は日本語にします。
- 保存先・言語・テーマは、Home Manager の activation で `config.json` と `store/config.json` に書き込みます。
  配色はパレットから `~/.config/heroic/themes/material-you.css` を作ります。

### 画面の配信

Moonlight からは [Sunshine](https://github.com/LizardByte/Sunshine) で画面を受け取れます（[sunshine/](hosts/citrus/desktop/sunshine/)）。
アプリは3つで、「拡張ディスプレイ」はメインモニターの中央下に、「このディスプレイのみ」は物理モニターを外したうえで、クライアントが要求した解像度の ShojiWM の仮想出力（headless）`sunshine` を作ります。ShojiWM の仮想出力は最大 60 Hz です。
「ミラー」はメインモニターをそのまま配信し、Sunshine がクライアントの解像度とフレームレートに合わせて変換します。
仮想出力は接続中だけ存在し、セッション終了時や Sunshine の停止時に消して、外したモニターを戻します。
Sunshine は VoidLink の USB 有線接続に対応した [keewai704/Sunshine](https://github.com/keewai704/Sunshine) のフォークで、usbmuxd を通して USB でつないだ iPad や iPhone と通信します。
初回は `https://localhost:47990` で Web UI のログイン情報を作り、Moonlight の PIN でペアリングします。

### ディスク

M.2 は GPT の3パーティション構成です。[hardware-configuration.nix](hosts/citrus/hardware-configuration.nix) が
FAT32 の ESP（4GiB、ラベル `CITRUS-ESP`、`/boot`）、ZFS ルート（残り全部、プール `citrus`、データセット `root`）、
XFS のデータ領域（1TiB、ラベル `Data`、`/mnt/data`）をマウントします。

### インストーラーISO

[installer/default.nix](hosts/citrus/installer/default.nix) は citrus のデスクトップ構成（カーネル・ZFS・NVIDIA・
ShojiWM・shoji-bar-4・fcitx5/Meltype・コーディングエージェント込み）に NixOS インストーラーの基本構成を合わせた
ライブISOです。起動すると keewai として ShojiWM セッションに自動ログインし（パスワードは `citrus`）、
kitty から Claude Code・Codex・Pi がそのまま使えます。インストール作業はこのライブ環境から
`nixos-install --flake` で行えます。Steam と同梱チャンネルだけは容量削減のため無効化しています。

ビルドは [GitHub Actions](.github/workflows/citrus-installer.yml)（手動実行）で行い、完成したISOは
artifact から取得します。カーネル・ZFS は lantian キャッシュから、NVIDIA モジュールは
runner 上でビルドされます。

## orange（サーバー）

外部からの Web アクセスは **Tailscale Serve（HTTPS 443）→ nginx（127.0.0.1:8000）→ 各アプリ（ループバック）** の一本道です。
アプリを LAN やすべてのアドレスに向けて公開しません。詳しい規則は [AGENTS.md](AGENTS.md#orange-web-exposure) にあります。

| サービス | URL・用途 | 設定 |
| --- | --- | --- |
| Immich | `https://orange.tail1e65cd.ts.net/` | [immich.nix](hosts/orange/services/immich.nix) |
| Vaultwarden | `https://orange.tail1e65cd.ts.net/vault/` | [vaultwarden.nix](hosts/orange/services/vaultwarden.nix) |
| T3 Code | `https://orange.tail1e65cd.ts.net/t3/` | [t3code.nix](hosts/orange/services/t3code.nix) |
| Penpot | `https://orange.tail1e65cd.ts.net/penpot/` | [penpot/](hosts/orange/services/penpot/default.nix) |
| KonomiTV | `https://orange.tail1e65cd.ts.net/tv/` | [tv/](hosts/orange/services/tv/) |
| citrus の起動 | `https://orange.tail1e65cd.ts.net/wake/citrus`（muse からのみ） | [citrus-wake/](hosts/orange/services/citrus-wake/) |
| Samba | HDD の共有 | [samba.nix](hosts/orange/services/samba.nix) |
| Tailscale 出口ノード | 出口ノード | [tailscale-exit-node.nix](hosts/orange/services/tailscale-exit-node.nix) |
| 公開の経路 | nginx と Tailscale Serve | [modules/tailnet-web/](modules/tailnet-web/) |

- 複数の機能で共有するポート・パス・URL は [settings.nix](hosts/orange/settings.nix) にまとめています。
  テレビ内部の接続先と保存先は [tv/settings.nix](hosts/orange/services/tv/settings.nix) で管理します。
- サービスの追加は [services/default.nix](hosts/orange/services/default.nix) に明示し、公開ルートは各サービスの設定に置きます。
  プロキシは [tailnet-web](modules/tailnet-web/default.nix) が渡す `mkProxyLocation`（[proxy.nix](modules/tailnet-web/proxy.nix)）を使い、
  ホスト・HTTPS・クライアントIPの転送を揃えます。接続元を限るルートは `mkClientAllowlist`（[allowlist.nix](modules/tailnet-web/allowlist.nix)）を使います（citrus も同じ）。
- Intel GPU と QSV のドライバーは [graphics.nix](hosts/orange/graphics.nix) が管理し、Immich とテレビから利用します。
- Immich の機械学習（スマート検索・顔認識・OCR・重複検出）は両ホストとも使いません。
- 起動の順番は「HDD のマウント → 共有ディレクトリの準備 → アプリ」です（[storage.nix](hosts/orange/services/storage.nix)）。
- [local-backup](hosts/orange/services/local-backup/) がバックアップ、[health-monitor](hosts/orange/services/health-monitor/) が
  15 分ごとに異常を Discord へ通知、[smart-tests](hosts/orange/services/smart-tests.nix) がディスクの診断、
  [maintenance](hosts/orange/services/maintenance.nix) がログの掃除・TRIM・Nix ストアの保守を受け持ちます。
  Vaultwarden の新しい世代を保存できたときだけ、14日以上前の世代を削除します。保存に失敗したときは履歴を保持します。
  一時アーカイブは終了時に削除し、強制終了で残ったものは次回実行時に回収します。
- 各サービスが `orange.healthMonitor.units` と `loopbackPorts` に監視対象を追加します。
  T3 Code は `userUnits` で `keewai` のユーザーサービスとして、PC/SC は `pcscd.socket` の待受として確認します。
  Web 監視は Immich、Vaultwarden、T3 Code、KonomiTV の応答を確認します。

### テレビ

構成の入口は [tv/default.nix](hosts/orange/services/tv/default.nix) です。
[edcb.nix](hosts/orange/services/tv/edcb.nix) が番組表と録画予約、
[recording/](hosts/orange/services/tv/recording/default.nix) が録画後の変換、
[konomitv.nix](hosts/orange/services/tv/konomitv.nix) が視聴画面と公開経路を管理します。

Sony CECH-ZD1 J 2台を、機器ごとの `torne-receiver` → mirakc の順に接続し、KonomiTV のライブ受信と
BonDriver_LinuxMirakurun → xtne6f 版 EDCB（Linux ネイティブ）の録画で共有します。
KonomiTV は EDCB バックエンドの `always_receive_tv_from_mirakurun` を有効にし、番組情報・録画予約は EDCB、放送波は mirakc から取得します。
Twitter 連携は利用せず、そのためのサーバー側ブラウザは導入していません。
mirakc は [settings.nix](hosts/orange/services/tv/settings.nix) で指定したループバックポートの内部接続だけで利用します。同じ放送波は共有し、異なる2つの放送波を同時受信できます。チューナー不足の場合は EDCB の録画を優先します。
内蔵 B-CAS スロットは専用 IFD と標準 pcscd で公開し、ライブは aribb25、EDCB は B25Decoder で復号します。映像は Intel QSV で変換します。
8TB HDD 上の録画専用ディレクトリは `/srv/storage/KonomiTV/Recordings`、キャプチャは `/srv/storage/KonomiTV/Captures`、設定・番組表は
`/var/lib/edcb` と `/var/lib/konomitv` に保存します。

再視聴を速くするため、視聴終了後も配信を最大120秒保持します。
画面で240pを選ぶと、ライブ視聴・録画再生とも H.264 で配信し、端末との互換性を確保します。
携帯回線の低遅延モードは初回適用時に有効化し、その後の手動変更は維持します。
専用ドライバーは libusb で直接制御し、初期化と校正を機器ごとの常駐プロセスで保持します。機器とUSB接続位置の対応は [tuners.nix](hosts/orange/services/tv/tuners.nix)、放送局は [channels.nix](hosts/orange/services/tv/channels.nix) で管理します。レジスター書き込みは USB コマンドへまとめ、受信に成功した周波数の TMCC を再利用します。フルセグと TMCC のロックに失敗した場合は自動探索へ戻し、放送局IDを指定した受信では、PAT の整合性とIDを確認してから配信します。受信要求は機器ごとに排他制御し、切断済みの要求は選局せず破棄します。切断時にはUSB転送と待機を解除します。
[px4_drv本家](https://github.com/nns779/px4_drv) の転送・バッファ設計を参考に、8本の非同期USB転送と受信バッファでUSB受信とアプリへの送信を分離しています。
自動録画では `BonDriver_LinuxMirakurun.so` の2枠を利用し、KonomiTVとの共有を維持します。
NHK総合の京都・神戸とサンテレビ2は、EDCB の表示・EPG取得・検索を無効にし、KonomiTV の一覧にも反映します。

今後の録画は EDCB の `PostRecEnd.lua` からキューへ登録し、[録画処理](hosts/orange/services/tv/recording/default.nix)が AmatsukazeCLI と QSVEncC で映像を H.265 に変換し、tsreplace で元 TS の映像だけを置換します。
音声・字幕・番組情報・データ放送などの非映像パケットを PID ごとの件数と SHA256 で比較し、PMT の非映像情報、映像の全体デコードとフレーム時刻も検証します。
インターレース映像は CPU 版 KFM で24p・30p・60pの区間を判別し、逆テレシネとインターレース解除を切り替えた可変フレームレートで出力します。プログレッシブ映像はインターレース解除を省きます。変換後の各フレームの時刻が TS への置換で変わっていないことも確認します。
Amatsukaze の入力解析では末尾 PES の境界で数フレームの差が出るため、末尾3入力フレーム分の区間は PES 解析差を許容し、終了時刻の差を完了 JSON の `source_tail_difference_ms` に記録します。それより前の時刻欠落と、変換済み映像の TS 置換時のフレーム欠落は拒否します。
初回に局ロゴを自動検出・生成し、サービスIDと解像度ごとに `/var/lib/tv-recording/logos` へ保存します。以後はそのロゴを利用して CM解析とロゴ消しを行います。ロゴを生成できない初回録画は元 TS を残して失敗扱いにします。登録済みロゴの自動再検出は行わず、ロゴが表示されない区間はロゴを消さずに処理を続けます。
ロゴは作業ディレクトリ内で生成し、完成ファイルをキャッシュ側の一時ファイルへコピーしてから公開します。
CM は残し、解析結果を録画と同じ場所の `<録画名>.chapter.txt` に保存します。解析で区切りが見つからない場合も、先頭に「本編」チャプターを作成します。映像や音声の形式変更により複数ファイルへ分割される場合は、元 TS を残します。変換とロゴ生成の作業データは `/var/cache/tv-recording/work` に置きます。
変換は数時間かかるため、設定の反映では録画処理を再起動しません。更新した録画処理は、変換の終了後に `sudo systemctl restart tv-recording-encode.service` を実行するか、次回の起動で有効になります。
中断で残った変換用の作業ディレクトリは、ワーカーの次回起動時に回収します。
映像の符号化方式を示す PMT と、必要な場合の PCR 配置は更新します。検証成功後に同じファイル名へ置換し、元 TS を削除します。
失敗時は元 TS を残し、ジョブを `/var/lib/tv-recording/failed`、ログを `/var/log/tv-recording` に保存します。既存録画の一括変換は行いません。

torne_drv・mirakc・mirakc-arib・BonDriver・EDCB・B25Decoder・tsreplace・Amatsukaze・KonomiTV と配布バイナリは [flake.nix](flake.nix) の入力で管理します。
mirakc は上流の `release` ブランチを追います。
KonomiTV は `master`、対応するバイナリは上流の nightly 配布を追います。
Amatsukaze は公式 CI の master ビルドを `amatsukaze-artifacts` 入力から選びます。
配布物の情報と取得したアーカイブはシステム世代で保持し、GC や CI の保存期限後の再評価に備えます。
更新は `nix flake update` と通常の Orange への適用で行い、ソースの revision と配布物の hash は `flake.lock` に残します。
Rust と Python の依存は取得元のロックから構築します。受信デーモンと PC/SC ドライバーは GPL-2.0 の torne_drv のソースからビルドし、coax の実行・ビルド依存はありません。

## パッケージと入力の方針

- [pkgs/default.nix](pkgs/default.nix) に並べたパッケージは、設定から `pkgs.local.<名前>` で参照でき、
  `nix build .#<名前>` で単体ビルドもできます。パッチは対象パッケージのディレクトリに置きます。
- 更新の入口は `nix flake update` にそろえます。再現性のための revision と hash は `flake.lock` に残します。
- 非自由パッケージは全体で許可しています（`allowUnfree = true`）。
- `system.stateVersion` と `home.stateVersion` は互換性の基準なので、アップデートに合わせて変えません。
