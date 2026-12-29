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
├── modules/common/      Nix、ネットワーク、ユーザー、agenix の秘密情報、Home Manager の接続
├── modules/tailnet-web/ nginx と Tailscale Serve の入口、T3 Code の公開経路（orange と citrus で共有）
├── home/keewai/common/  個人設定（シェル、Git、コーディングエージェント、T3 Code）
├── pkgs/                自作・改造パッケージとパッチ
├── skills/              Claude Code・Codex に配る個人スキル
└── secrets/             agenix で暗号化した秘密情報
```

1つの機能が複数のファイルを使う場合は、ディレクトリにまとめて `default.nix` を入口にします
（例：`home/keewai/common/shell/`、`hosts/orange/services/tv/`）。シェルスクリプトなどの素材も、
使う側の `.nix` と同じ場所に置きます。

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
│       ├── desktop/         Hyprland・impasto・アプリの配色・日本語入力・フォント・壁紙
│       └── services/        GPU サービス（STT・PLaMo・Qwen4・Immich の機械学習）、Wake-on-LAN、Web 公開
└── nixosConfigurations.citrus-installer
    └── hosts/citrus/installer/  インストーラーISO（デスクトップ構成＋インストーラー）
```

## やりたいこと別の編集先

| やりたいこと | 編集するファイル |
| --- | --- |
| CLI ツールを追加 | [home/keewai/common/packages.nix](home/keewai/common/packages.nix) |
| シェル・エイリアス・プロンプト | [shell/](home/keewai/common/shell/default.nix)（`starship.toml` も同じ場所） |
| Git / GitHub CLI | [git.nix](home/keewai/common/git.nix) |
| Claude Code・Codex・スキル・MCP サーバー | [coding-agents/](home/keewai/common/coding-agents/default.nix)、[skills/](skills/) |
| T3 Code（nightly サーバー） | [t3code.nix](home/keewai/common/t3code.nix)、[pkgs/t3code](pkgs/t3code/)、[公開経路](modules/tailnet-web/t3code.nix) |
| orange のハードウェア・GPU・起動 | [hosts/orange/](hosts/orange/)、[graphics.nix](hosts/orange/graphics.nix) |
| orange のサービス・ポート・保存先 | [hosts/orange/services/](hosts/orange/services/)、[settings.nix](hosts/orange/settings.nix) |
| citrus のハードウェア・GPU・起動 | [hosts/citrus/](hosts/citrus/)、[graphics.nix](hosts/citrus/graphics.nix) |
| citrus のデスクトップ・日本語入力 | [desktop/](hosts/citrus/desktop/) |
| citrus のインストーラーISO | [installer/](hosts/citrus/installer/default.nix)、[.github/workflows/citrus-installer.yml](.github/workflows/citrus-installer.yml) |
| orange の USB チューナー・EDCB・KonomiTV | [tv/](hosts/orange/services/tv/)、[pkgs/](pkgs/) |

迷ったときは次の基準で置き場所を決めます。

- **ログイン、ドライバー、udev、PAM、デーモンなど OS との連携** → NixOS（`modules/` か `hosts/`）
- **自分だけが使うアプリや設定ファイル** → Home Manager（`home/keewai/`）
- **特定のマシンのハードウェアに依存するもの** → `hosts/<host>/`

## よく使うコマンド

```sh
nix flake update                                                  # 入力をまとめて更新（適用の前に毎回実行してコミット）
sudo systemd-run --scope --slice=nix.slice ionice -c 3 nixos-rebuild test --accept-flake-config --flake .#orange    # 一時的に適用して動作確認（再起動で戻る）
sudo systemd-run --scope --slice=nix.slice ionice -c 3 nixos-rebuild switch --accept-flake-config --flake .#orange  # 本適用（起動時の既定にもなる）
nix fmt                                                           # Nix ファイルを整形
nix develop                                                       # 言語サーバーや整形ツール入りのシェル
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

`flake.nix` の `nixConfig` と `modules/common/nix.nix` に、nix-community のキャッシュの URL と
署名鍵を書いています。`nixConfig` には import や計算式が使えないため、両方を手で同じ内容に保ちます。
Claude Code と Codex は `nixpkgs` をこの flake に合わせてビルドするため、上流のキャッシュとは
ストアパスが一致しません。どちらも配布バイナリを取得するだけなので、キャッシュは登録していません。

- 新しい設定を適用する前の最初のビルドでもキャッシュを使えるよう、`nixos-rebuild` と `nix build` には
  `--accept-flake-config` を付けます。初回の適用前に単体ビルドするときは
  `sudo systemd-run --scope --slice=nix.slice ionice -c 3 nix build --accept-flake-config --no-link .#<パッケージ>` を使います
  （信頼されていない利用者は、flake を受け入れても新しいキャッシュや鍵を追加できないため）。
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

## コーディングエージェント

Claude Code・Codex・Pi は全ホストで Home Manager が導入し、どのシェルからでも使えます。
Pi は [pi.nix](https://github.com/lukasl-dev/pi.nix) の Home Manager モジュールで入れ、ビルド済みの成果物を
[pi.cachix.org](https://pi.cachix.org) から取得します。
`~/.claude` の設定やログイン情報は基本的に Nix で管理しません。例外として
[coding-agents/](home/keewai/common/coding-agents/default.nix) が次のものを配ります。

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
  リモート MCP サーバーを `tinyfish` として登録します。API キーは [secrets/tinyfish-api-key.age](secrets/tinyfish-api-key.age) を
  [secrets.nix](modules/common/secrets.nix) が `/run/agenix/tinyfish-api-key` に復号し、接続時にヘッダー生成コマンドが読みます。
  シークレットが復号できないときは `tinyfish` をどのエージェントにも登録しないので、起動時に接続エラーが出ません。
  検索は SearXNG、ページの読み取りは TinyFish の `fetch_content`、クリックや入力が必要な操作だけ
  有料の `run_web_automation` を使うよう、[共通指示](home/keewai/common/coding-agents/shared-instructions.md)で振り分けます。
- **Pi のモデル**：既定を OpenCode Go（`opencode-go`）の `deepseek-v4.1-flash` にし、推論レベルを `max` にします。API キーは
  [secrets/opencode-api-key.age](secrets/opencode-api-key.age) を [secrets.nix](modules/common/secrets.nix) が
  orange と citrus で `/run/agenix/opencode-api-key` に復号し、適用時に `~/.pi/agent/auth.json` へ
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
NVIDIA ドライバーは nixpkgs より新しい 620.70.06（オープンカーネルモジュール）を
[graphics.nix](hosts/citrus/graphics.nix) の `nvidiaPackages.mkDriver` でバージョンとハッシュごと固定します。
`nix flake update` では更新されないため、更新するときはこの定義を書き換えます。
このモジュールだけはキャッシュに存在しないためカーネル更新のたびにローカルビルドされます。

デスクトップは Hyprland（UWSM 管理のセッション）と [impasto](https://github.com/andreumassanet/impasto)（Quickshell のシェル）で、
ログイン画面は impasto のテーマを当てた SDDM です。起動時は keewai として自動ログインします。
impasto は自分のフォーク [keewai704/impasto](https://github.com/keewai704/impasto) の `main` ブランチを flake 入力にし、変更はパッチではなくそのコミットとして持ちます（作業用のクローンは `~/impasto`）。
[impasto/](hosts/citrus/desktop/impasto/) がその Quickshell 設定と Hyprland 設定を配り、Nix ストアのパスだけをビルド時に書き換え、
`hypr/` のファイルを impasto の各モジュールの後に読み込ませて、キー操作・スクロール型レイアウト・モニターのモードを上書きします。
impasto のドックは使いません。

配色は impasto が壁紙から作るパレットが元で、背景は純粋な黒（impasto の pure black）にします。
壁紙や配色を impasto の画面で変えると、その場でパレットを作り直して各アプリへ書き込みます。
kitty・btop・cava・GTK・Qt は impasto 自身が書き込み、Steam・Discord・Zen Browser・Heroic・Pi・fcitx5・MangoHud は
`~/.config/impasto/palette-hooks/` のスクリプトが書き直します。bat・fzf・starship は端末の ANSI 色を使うので、kitty の配色に従います。
フォント・カーソル（Bibata）・アイコン（Papirus-Dark）は [theme.nix](hosts/citrus/desktop/theme.nix) が直接指定し、impasto のシェル自体のアイコンもこのテーマを使います。
起動前に効くコンソールと Limine の色、Chromium のテーマ色は実行時に変えられないため、[scheme.py](hosts/citrus/desktop/impasto/scheme.py) がビルド時に
[wallpaper.png](hosts/citrus/desktop/wallpaper.png) から同じ計算で作ったパレットで固定します。このパレットは、各スクリプトが初めて動くときの色にも使います。
Home Manager の適用では、impasto で選んだ壁紙と配色はそのまま残します。
非アクティブなウィンドウは半透明になり、Hyprland のアクリル効果が掛かります。
外部モニターの輝度は ddcutil 経由で impasto から操作し、Alt+[ で下げ、Alt+] で上げます。
Mod+V で impasto のクリップボード履歴を開きます。
バーには impasto の Claude Code の使用量モジュールと、フォークで足した OpenCode Go の使用量モジュールを置きます。
OpenCode Go のモジュールは `/run/agenix/opencode-api-key` のキーで `https://opencode.ai/zen/go/v1/usage` を5分ごとに読み、5時間・週・月の各枠の使用率と次のリセットを表示します。
この2つとネットワーク・Bluetooth は、iPhone Duo のステータスアイコンに倣ったフォークの `DuoGlyph` で描きます。下の開いた円弧と、その切れ目の4つの点が2つの値を表し、中央にロゴを置きます。
使用量は円弧が5時間枠、点が週（4分の1ごとに1つ点灯）です。ネットワークは円弧が Wi-Fi の電波（インターネットに届く有線なら満タン）、点が受信の速さ（10 kB/s から桁ごとに1つ）です。Bluetooth は円弧が接続中の機器の電池、点が接続中の機器の数です。
バーの右側の並びは、impasto の画面でまだ変えていない間だけ設定の適用時に書き込みます。

OpenAI 互換の文字起こし API を `https://citrus.tail1e65cd.ts.net/stt/v1` で提供します（[stt-server/](hosts/citrus/services/stt-server/)）。
RE-USE でノイズ除去してから Whisper large-v3 で文字起こしし、接続元は [settings.nix](hosts/citrus/settings.nix) の端末に限ります。

OpenAI 互換のチャット API を `https://citrus.tail1e65cd.ts.net/qwen4/v1` で提供します（[qwen4/](hosts/citrus/services/qwen4/)）。
Qwen4 35B A3B の GSQ-RCO IQ3_XXS 量子化（3.25 bit、15.5 GB）を、flake 入力の llama.cpp master で最大 1M トークンの文脈（KV キャッシュは q4_0）で動かします。文脈長は起動時の空き VRAM に合わせて llama.cpp の `--fit` が決め、最低 256k を確保できなければ起動しません。
ルーティングされる専門家の 40 層はすべて CPU 側のメモリに置き、VRAM はほぼ KV キャッシュに回します。
20B パラメーターの n-gram 埋め込み表（BF16 で 41 GB）とトークン埋め込みは VRAM に載らず、表はディスクから必要分行だけ読みます。
モデルは初回起動時に Hugging Face から `/var/lib/qwen4-server/models` へ取得します（あわせて約 57 GB）。
最初の要求で起動し、15 分使わなければ止まります。動いている間は VRAM を空けるため PLaMo、STT、Immich の機械学習を止め、止まると PLaMo と STT を起動し直します。

orange の Immich の機械学習は citrus の GPU で実行します。
Immich は orange の [citrus-wake](hosts/orange/services/citrus-wake/) に推論を依頼し、citrus-wake が
[immich-machine-learning.nix](hosts/citrus/services/immich-machine-learning.nix) へ中継します。
citrus が応答しないときは起こさずに 503 を返します。
機械学習のキューは普段は止めておき、[immich-ml-schedule](hosts/orange/services/immich-ml-schedule/) が
平日 17 時 5 分（Lumine 2 が遊び終えた後）に citrus を Wake-on-LAN で起こしてキューを流し、自分で起こした場合は終わったらサスペンドさせます。
キュー操作に使う Immich の API キーは [secrets/immich-api-key.age](secrets/immich-api-key.age) を agenix で復号し、
systemd の資格情報としてサービスに渡します。

[lumine2/](hosts/citrus/desktop/lumine2/) は、ゲームを遊ぶ AI の [Lumine 2](https://github.com/LumineResearch/Lumine2) を独自の省メモリ推論エンジンで動かし、平日 9 時から 17 時まで原神を遊ばせます。
systemd のユーザーユニット `lumine2.target` がサーバー、ゲーム（1920×1080 の窓）、クライアントをまとめて起動・停止し、`lumine2-summary.timer` が 30 分ごとにプレイ内容を DeepSeek で要約して `/mnt/data/lumine2/client/summaries.md` に書き足します。
citrus が眠っていれば 8 時 57 分に RTC で起こします。動いている間は `gpu-workloads.target` を止めます。

日本語入力は fcitx5 と [Meltype](https://github.com/aster-void/nix-meltype) です。
Discord は nixpkgs のパッケージに Equicord を組み込んで（`withEquicord`）導入し、Equicord 本体は nixpkgs のものが古く今の Discord で起動しないため [Nixcord](https://github.com/4evy/nixcord) のパッケージだけを使います。外部テーマは使わず、Discord 標準の Onyx テーマ（`.theme-midnight`）の色の変数だけを、[discord.nix](hosts/citrus/desktop/discord.nix) が impasto のパレットから Quick CSS（`~/.config/Equicord/settings/quickCss.css`）に書いて差し替えます。Discord の外観設定では Onyx を選んでおきます。Equicord の `settings.json` は、以前使っていた system24 のオンラインテーマの URL を外すほかは書き換えず、画面で変えた設定がそのまま残ります。Bitwarden はデスクトップ版に加えて rbw を入れ、impasto の島に Bitwarden のパネル（フォークのコミット）を足して SUPER+B で開きます。パネルは rbw を呼び、一覧と項目の詳細（ログイン、カード、ID、SSH 鍵、ノート、カスタムフィールド、履歴）を公式クライアントの並びで表示します。アカウントのメールアドレスとサーバーの URL はパネルの中で設定し、リポジトリには書きません。
ブラウザーは Zen Browser を [zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake) から入れて既定のブラウザーにし、[zen-browser](hosts/citrus/desktop/zen-browser/default.nix) でポリシーと Sine（mod マネージャー）を設定します。配色は [Pywalfox](https://github.com/Frewacom/pywalfox) 拡張機能をポリシーで入れて付けます。Zen は既定で Firefox のテーマを無視するので `zen.theme.disable-lightweight` を切り、[pywal-zen の CSS](hosts/citrus/desktop/zen-browser/pywal-zen/pywal-zen.css)（上流の selvarn/pywal-zen が削除されたため、MIT ライセンスとともにここに置いています）を userChrome.css に入れて、テーマの色を Zen 独自の配色変数とワークスペースの背景に渡します。impasto のパレットが変わるたびに `~/.config/impasto/palette-hooks/zen` が pywal 形式の `~/.config/impasto/pywalfox/wal/colors.json` を書き直して `pywalfox update` を送り、開いたままの Zen が新しい色になります。ネイティブホストは `~/.mozilla/native-messaging-hosts/pywalfox.json` から、この色ファイルを読むように起動します。
Steam は [Millennium](https://docs.steambrew.app/) 入りで、[steam.nix](hosts/citrus/desktop/steam.nix) がテーマ（[SpaceTheme](https://github.com/SpaceTheme/Steam)）とプラグインを flake 入力から配ります。プラグインは `millennium-plugin-` で始まる入力を足すと導入され、`nix flake update` で更新します。テーマの色（`--st-*` 変数）とフォントは Millennium の Quick CSS（`~/.config/millennium/quick.css`）に書きます。Steam と Discord の Quick CSS は、impasto のパレットが変わるたびに `~/.config/impasto/palette-hooks/` のスクリプトが書き直し、どちらも開いたまま新しい色になります。Proton-CachyOS を互換ツールとして導入し、`ntsync` モジュールと GameMode を有効にします。GameMode を使うゲームには起動オプション `gamemoderun %command%` を設定します。GameMode の間は `gpu-workloads.target` の GPU サービス（Immich の機械学習、Qwen4、PLaMo、STT）を止めて GPU を空け、終了すると起動し直します。Ubisoft Connect や Epic のゲームは [Heroic](https://heroicgameslauncher.com/)（[heroic.nix](hosts/citrus/desktop/heroic.nix)）から Proton で起動します。ゲームと Wine プレフィックスは `/mnt/data/Games/Heroic` に置き、UI は日本語にします。どちらも [heroic.nix](hosts/citrus/desktop/heroic.nix) が Home Manager の activation で `config.json` と `store/config.json` に書き込みます。配色は impasto のパレットから `~/.config/heroic/themes/impasto.css` を作り、Heroic 側でそのテーマを選んでおきます。kitty も入っています。

Moonlight からは [Sunshine](https://github.com/LizardByte/Sunshine) で画面を受け取れます（[sunshine/](hosts/citrus/desktop/sunshine/)）。
アプリは3つで、「拡張ディスプレイ」はメインモニターの中央下に、「このディスプレイのみ」は物理モニターを外したうえで、クライアントが要求した解像度とリフレッシュレートの Hyprland の仮想出力（headless）`sunshine` を作ります。
「ミラー」はメインモニターをそのまま配信し、Sunshine がクライアントの解像度とフレームレートに合わせて変換します。
仮想出力は接続中だけ存在し、セッション終了時や Sunshine の停止時に消して、外したモニターを戻します。
Sunshine は VoidLink の USB 有線接続に対応した [keewai704/Sunshine](https://github.com/keewai704/Sunshine) のフォークで、usbmuxd を通して USB でつないだ iPad や iPhone と通信します。
初回は `https://localhost:47990` で Web UI のログイン情報を作り、Moonlight の PIN でペアリングします。

M.2 は GPT の3パーティション構成です。[hardware-configuration.nix](hosts/citrus/hardware-configuration.nix) が
FAT32 の ESP（4GiB、ラベル `CITRUS-ESP`、`/boot`）、ZFS ルート（残り全部、プール `citrus`、データセット `root`）、
XFS のデータ領域（1TiB、ラベル `Data`、`/mnt/data`）をマウントします。

### インストーラーISO

[installer/default.nix](hosts/citrus/installer/default.nix) は citrus のデスクトップ構成（カーネル・ZFS・NVIDIA・
Hyprland・impasto・fcitx5/Meltype・コーディングエージェント込み）に NixOS インストーラーの基本構成を合わせた
ライブISOです。起動すると keewai として Hyprland セッションに自動ログインし（パスワードは `citrus`）、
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
- 起動の順番は「HDD のマウント → 共有ディレクトリの準備 → アプリ」です（[storage.nix](hosts/orange/services/storage.nix)）。
- [local-backup](hosts/orange/services/local-backup/) がバックアップ、[health-monitor](hosts/orange/services/health-monitor/) が
  15 分ごとに異常を Discord へ通知、[smart-tests](hosts/orange/services/smart-tests.nix) がディスクの診断、
  [maintenance](hosts/orange/services/maintenance.nix) がログの掃除・TRIM・Nix ストアの保守を受け持ちます。
  Vaultwarden の新しい世代を保存できたときだけ、14日以上前の世代を削除します。保存に失敗したときは履歴を保持します。
  一時アーカイブは終了時に削除し、強制終了で残ったものは次回実行時に回収します。
- 各サービスが `orange.healthMonitor.units` と `loopbackPorts` に監視対象を追加します。
  T3 Code は `userUnits` で `keewai` のユーザーサービスとして、PC/SC は `pcscd.socket` の待受として確認します。
  Web 監視は Immich、Vaultwarden、T3 Code、KonomiTV の応答を確認します。
- 長いシェル処理は機能ディレクトリ内の `.sh` テンプレートに書き、`@名前@` を `fillTemplate`（[services/default.nix](hosts/orange/services/default.nix)）で
  置き換えて使います。テンプレートを直接実行しないでください。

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
