# AGENTS.md

このゲーム（NEON GEOMETRY、ハブでの slug：`neon-geometry`、リポジトリ：`Shohei-Yamashiro/neon-geometry`、旧名 TestGame）は統合AI開発環境で開発しています。Claude Code・Grok Build（旧 Cursor）などの AI は、作業の前に次を読んでください。ハブは GitHub の `Shohei-Yamashiro/ai-hub`（PC では `C:\ai-hub`、クラウドのスレッドでは clone 済みのフォルダ）です。

1. ハブの共通ルール：`AGENTS.md`
2. Godot 開発ルール：`rules/godot.md`
3. このゲームの基本情報：`games/neon-geometry/profile.md`
4. 担当タスク：`ops/tasks/` の該当ファイル

タスクの状態と記録はハブ側に書きます。このリポジトリには、ゲームのコード・素材・テスト・ツール・配布文書だけを置きます。
ルールはこのファイルにまとめます。`.cursor/rules/` に残すのは期日つきの知らせ（`reminders.mdc`）だけです（Claude は読まないため。2026-12-11）。

## コードの地図
- 作業の前に `docs/CODEMAP.md` を読み、触る場所の当たりを付けてから必要なファイルだけ開く
- 構成を変えたら（ファイルの追加・削除・役割の変更、画面や武器・敵の追加）、同じ PR で `docs/CODEMAP.md` も更新する

## このリポジトリでの要点
- Godot 4.7.2、GDScript のみ。体験版はなし（無料配布）。画面の文言は日本語（原文）と英語（`translations/en.po`）。文言を足したら英語も足す（`tests/localization_tests.gd` が抜けを見つける）
- コメントと識別子は英語。ユーザーへの返答は日本語
- テスト：`tests/run_tests.ps1` が正（CI も同じ）。ハブの形の入口 `bash tests/run_tests.sh <Godot>` もこれを呼ぶ（PowerShell 7 が要る）。ヘッドレスは `--fixed-fps 60`
  - `-UpdateBaseline`（ボットの基準値 `tests/bot_baseline.txt` の更新）は、バランスを意図して変えたときだけ使う。`-Quick` はボットを省く（小さな修正の確認用）。`-Perf` はほかのテストやボットと並列にしない
  - ロジックを足す・変えるときは、`tests/unit_tests.gd` に `test_` で始まる関数で回帰テストを足す。ウィンドウで撮る `tests/visual/*.gd` は見た目を変えたときだけ実行する（CI では実行しない）
  - 自分が起動したテストのプロセスとその子プロセス以外の Godot は終了させない（オーナーがエディタを開いていることがある）
- 書き出し〜zip：`tools/export/export_windows.ps1`。`build\` に加えて `dist\releases\<版>\` に zip と案内 PDF を置き、SHA256 を表示する。版は `project.godot` の `config/version`
- GitHub Releases：タグ `v*` の push で `.github/workflows/release.yml` が zip と PDF を公開する。タグの push はオーナーの明示の指示を受けてから
- itch.io へのアップロード：`tools/push-itch.ps1`、自動実行は GitHub Actions の `Release to itch.io`（`.github/workflows/itch.yml`、手動実行）。ページは1つで、公開まで Draft。ページの公開はハブの承認ファイルが approved になってからオーナーが行う
- ストア画像：`tools/store/capture_store_shots.gd`（ウィンドウが要る。`--fixed-fps 60`）
- 手触りの確認：`tools\run.bat`（固定したブランチ、なければ `main` で起動。固定が2件以上なら番号で選ぶ）。確認を頼むスレッドは `tools\play.cmd T-... -Pin -Note "PR #.."` で固定を足すだけで、オーナーのフォルダを切り替えない。撮影や zip はスレッドが `git worktree` の別フォルダで行う（ハブの `rules/godot.md` 8章）。`play.ps1` は実行ポリシーで止まるので必ず `play.cmd` 経由で呼ぶ
- コミット：`[dev] T-YYYYMMDD-NNN 内容`。生成物（`.godot/`・`build/`・`dist/`）は入れない
- アートの決まり（敵は暖色・奇数角、味方は寒色・偶数角）は `tests/unit_tests.gd` が検査する。見た目を変えるときは崩さない
