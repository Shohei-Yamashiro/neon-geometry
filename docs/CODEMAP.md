# CODEMAP（コードの地図）

作業の前にこのファイルを読み、触る場所の当たりを付けてから、必要なファイルだけ開いてください。
構成を変えたら（ファイルの追加・削除・役割の変更、画面・武器・敵の追加）、同じ PR でこのファイルも更新してください。

最終更新：2026-12-30（T-20261230-016）

## 1. 全体像
- Godot 4.7.2、GDScript のみ。サバイバー系アクション（攻撃は自動、移動だけ操作）。4分生き残るとボスが現れ、倒すとクリア
- 画面は 1280×720（stretch：canvas_items、リサイズ不可）。レンダラーは Forward+（Windows は D3D12）、HDR 2D でグロー
- 外部の画像・音声素材はなし。見た目はコード描画、効果音と BGM は `tools/audio/` の自作シンセで WAV を作って `assets/audio/` に置く
- 調整値は `scripts/balance.gd`、色とアートの決まりは `scripts/palette.gd` に集めてある
- 言語：日本語がソース（スクリプトとシーン内の文字列）、英語は `translations/en.po`。シーンの固定の文言は自動で訳され、組み立てる文言と `balance.gd` の名前・説明は表示する所で `tr()`（静的関数では `TranslationServer.translate()`）を通す。初回は OS の言語。タイトル右下とポーズ画面の「Language」で切り替えて `user://settings.cfg` に保存（`scripts/language.gd`）
- BGM・効果音：オン／オフだけ。音は BGM・SFX の2つのバス（`default_bus_layout.tres`。ブラウザは起動後に足したバスの音を鳴らさないので、必ずここに置く）に分けて流し、バスごとにミュートする（`scripts/sound_settings.gd`、保存は言語と同じ `user://settings.cfg`）。切り替えのボタンはタイトルとポーズで共通（`scripts/ui/settings_buttons.gd`）
- セーブは `user://save.cfg`（`%APPDATA%\NEON GEOMETRY`）
- ブラウザ版：書き出しプリセット `Web`（スレッドなし、レンダラーは自動で Compatibility／WebGL 2）。タイトルの「終了」は出さない。セーブと設定はブラウザの中（IndexedDB）に残る

## 2. フォルダ
| 場所 | 中身 |
|---|---|
| `scenes/main.tscn` | メインシーン。ルートに `scripts/game.gd` |
| `scenes/ui/*.tscn` | UI 画面（タイトル・HUD・レベルアップ・リザルト・ポーズ・ライブラリ・ライセンス）と共通テーマ `ui_theme.tres` |
| `scripts/game.gd` | 進行の中心：開始・ポーズ・終了、敵の押し合い、経験値と回復（低HPほど回復が出やすい）、レベルアップの候補、UI の切り替え。レベルアップで選んだあとは `Engine.time_scale` を 0.1 から 0.4 秒で 1 に戻し（`_ease_back`、値は `balance.gd` の `LEVEL_UP_EASE_*`。経過時間とボスのタイムはゲーム内の時間で数えるので増えない）、砕ける演出などの粒は選んでいる間止めて続きを見せ、止まっていた電撃などの残像は消し（グループ `afterimages` の `clear_afterimages`）、暗い幕は 0.2 秒で薄くする（`level_up.gd` の `close`）。`elapsed` は TIME_LIMIT で止まり、そこでボスを出して `boss_time` を数える（`run_time()` が合計）。`query_enemies` はボスの部位（グリッドに入れない）を毎回足す |
| `scripts/boss.gd`・`boss_part.gd` | ボス（第1形態は板5枚の殻（板の3本線が滑走路で雑魚が出撃）、第2形態は後ろに畳んだ翼。第1形態は重く遅く（750 より離されたら 300 まで寄るあいだだけ速い）、雑魚を出撃させて自機の反対側へ回り込ませる（`enemy.gd` の `sortie`）。第2形態は速く回り込み、残像を出す）。部位5つ（`boss_part.gd`）が守る核：部位を全部壊すと核が変形して第2形態（弾の輪・予告つきの突進）。部位は敵と同じ呼び出しに答える（ノックバック・引き寄せ・減速・スタンは効かない、燃焼は効く）。守られた核は弾を止めて接触で痛いが、ダメージは受けず「enemies」に入らない。HUD の帯の下にボスの体力の帯、ボスが画面の端より外にいるときは端に向きを示す三角（`scripts/ui/hud.gd`） |
| `scripts/balance.gd` | 武器・パッシブ・敵・出現・スコア・ボスの調整値の表。パッシブの追加の効果（成長＝撃破スコア、移動速度＝移動中の回避、再生＝低HPで速い、最大HP＝体当たりへの反撃）の値もここ。成長で増えたスコアは出現の強さに数えず、ボス戦中の撃破（得点は0）は数える（`game.pressure_score()`）。出現の量は `spawn_density`、敵の種類と強さは `spawn_pressure` で決まる（どちらも時間の下限＋スコア分、上限あり。量のほうが時間の下限が高い）。1:30と3:00から30秒は敵の波（`WAVES`） |
| `scripts/palette.gd` | 色定義とアートの決まり（味方は寒色・偶数角、敵は暖色・奇数角） |
| `scripts/soft_draw.gd` | 帯・光線を端の辺が見えない形で描く部品（`beam`・`glow`）。演出で矩形を使うときはこれを通す（突進の予告線は例外） |
| `scripts/shapes.gd` | 形の変わらない図形（敵・自機・ジェム・HUD 以外の輪郭や塗り）を一度だけメッシュにして使い回す部品。`draw_polyline`・`draw_colored_polygon`・`draw_circle`・`draw_arc` は描き直すたびに GPU へ頂点を送り直して重いので、毎フレーム描き直すものはこれを通す（色は `draw_mesh` の modulate、位置と回転は transform。ずらして描くときは `Shapes.reach` で描く範囲を伝える。線の太さを保ったまま大きさが変わる形には使えない） |
| `scripts/spawner.gd` | 敵の出現（画面端の群れ・包囲リング）と、離れすぎた敵の呼び戻し（ボスの部位は呼び戻さない）。ボス戦中は群れだけを薄く出し、数に上限（`BOSS_ENEMY_CAP`） |
| `scripts/player.gd` | 自機（移動・HP・再生）。移動はキー優先、押していないときはタッチの `touch_dir` |
| `scripts/keys.gd` | ポーズとメニューのキーの割り当て（1か所。変えるときは画面の文言と `translations/en.po`・README も直す） |
| `scripts/touch_steer.gd` | タッチの移動の決まり（ノードなし）：指を置いた所を中心に、滑らせた方へ進む（見えないスティック。画面のどこでも、どちらの手でも。T-20261209-003） |
| `scripts/enemy.gd`・`enemy_shot.gd` | 敵（追跡・突進・砲台）と敵弾（周回シールドで反射） |
| `scripts/gem.gd`・`heal_pickup.gd` | 経験値（段階表示と合体）・回復アイテム |
| `scripts/dodge_flash.gd` | 移動速度のパッシブで攻撃をかわしたときの演出（残像とスピード線） |
| `scripts/bullet.gd` | 自機の弾 |
| `scripts/weapons/` | 武器。`weapon.gd` が基底。blaster（ブラスター）・homing＋missile（誘導弾）・orbit（周回シールド）・nova（衝撃波）・wings（光の翼）・laser（レーザー）・chain（連鎖電撃）・tesseract（テセラクト）・mine（設置機雷）・drain（ドレインリンク）・gravity（重力井戸）・prism（プリズム）・shuttle（シャトルキャノン）・strike（サテライトレイ）・burst（チャージバースト）。`weapon.gd` の `densest_spot` は敵の密集地を探す（重力井戸・サテライトレイが使う） |
| `scripts/camera_rig.gd` | カメラ（進行方向への先回り・揺れ）。上の帯の半分（44px）だけ狙いを上げ、自機を帯の下の範囲の真ん中に置く。敵の出現位置は自機中心の枠（`spawn_center`・`spawn_rect`）で決め、難しさを変えない |
| `scripts/score_store.gd` | ハイスコア TOP10 の記録と保存（旧 TestGame の保存先からの引き継ぎも） |
| `scripts/audio.gd` | 効果音と BGM の再生 |
| `scripts/background.gd`・`fx.gd`・`fx_particles.gdshader` | 背景とパーティクル |
| `scripts/item_icon.gd` | 武器・パッシブのアイコン描画（暗い台座に光る線画。コードで描く） |
| `scripts/title_deco.gd` | タイトルのネオンロゴ |
| `scripts/licenses.gd` | ゲーム内のライセンス表示の中身 |
| `scripts/language.gd` | 表示言語（OS 判定・保存・切り替え） |
| `scripts/sound_settings.gd` | BGM・効果音のオン／オフ（バスのミュートと保存） |
| `translations/en.po` | 英語の翻訳（日本語の文言が msgid） |
| `scripts/ui/touch_controls.gd` | タッチの端末だけに出す層：指を置いた所の輪と指の位置、ポーズのボタン（HUD 右上）、タイトルと HUD の操作説明のタッチ向けの文言 |
| `scripts/ui/` | UI 画面ごとのスクリプト（シーンと同名。`status_panel.gd` は HUD 左上、`ui_text.gd` は共通の文字列処理、`settings_buttons.gd` はタイトルとポーズの「言語・BGM・効果音」のボタン、`transition.gd` は画面遷移（覆う→下で画面を入れ替える→開く。その間のキーとクリックは止める。シーンの読み直しは `carry_over` でまたぐ）、`button_cursor.gd` はタイトル・レベルアップ・ポーズ・リザルトのボタンをキーで選ぶ部品（最後の場所の記憶も）） |
| `assets/fonts/` | M PLUS 1・Noto Sans Symbols 2（OFL） |
| `assets/audio/` | 生成した効果音と BGM（`tools/audio/generate_audio.gd` の出力） |
| `docs/distribution/` | zip に入れる README.txt（日本語・英語）・LICENSE.txt（日本語） |
| `docs/portfolio/` | 案内 PDF の原稿 `guide.html` と、PDF の日本語ファイル名 |

## 3. テスト（`tests/`）
| ファイル | 役割 |
|---|---|
| `run_tests.ps1` | 一括実行（CI も使う）。`-Quick`・`-UpdateBaseline`・`-Perf` |
| `run_tests.sh` | ハブの形の入口。`run_tests.ps1` を呼ぶだけ |
| `check_scripts.gd` | 全スクリプト・シーンが読み込めるか |
| `unit_tests.gd` | 回帰テスト（表の整合性・アートの決まり・出現・ランキング・経験値合体、武器15種の動作、進行（ポーズ・レベルアップ・時間切れ・ゲームオーバー）、敵の状態と行動（減速・スタン・突進・砲台）、レベルアップとライブラリの文言が日英とも枠に収まるか、同梱フォントで全文字が描けるか など） |
| `localization_tests.gd` | 英訳の抜け・使われていない訳・`%d` などの一致、OS による初期言語、タイトルとポーズの言語・BGM・効果音のボタンと保存 |
| `smoke.gd` | 全武器スペシャルで 60 秒 |
| `bot.gd`・`bot_baseline.txt` | 固定シードのボット。基準値との差は警告のみ。ボス戦まで遊び、最後に `BOSS` 行（登場時のレベル・部位を壊した時刻・戦闘時間）を出す |
| `balance_study.gd`・`weapon_power.gd` | バランス調整用（CI では実行しない）。`balance_study.gd` は武器とパッシブの構成を固定して1回遊ぶ。`weapon_power.gd` は武器1つだけ・無敵・時間だけで決まる出現で、撃破数とボス戦を測る（生存の影響を外した火力の物差し。同じシードなら結果は同じ） |
| `passive_study.*`・`bot_summary.ps1` | バランス調整用（CI では実行しない）。`passive_study.gd` は4番目の引数で武器の組を替えられる（例：`blaster,gravity` で武器1つの価値を測る） |
| `visual/` | ウィンドウを開いて撮る確認用（CI では実行しない）。`new_weapons.gd` は武器1つを指定して連番の画像を撮る（GIF 用） |。`perf_render.gd` はボットに遊ばせて1秒ごとのフレーム時間・描画数を CSV に出す（重さの実測。PC で実行）。`draw_bench.gd` は描画命令1つあたりの重さを測る。`boss.gd` はボス戦の各段階（登場・装甲・変形・第2形態・突進の予告・リザルト）を撮る（引数の3番目に `ja`／`en`）。`boss_looks.gd` はボスを近くで撮る（ボスと出撃した雑魚だけを残す。引数は出力先、2番目に `mark` で画面外の印）。`frame_dump.gd` は決まったシードの決まった時刻の画面を PNG に出す（描画を変える前後で1ピクセル単位の比較に使う）。`shape_compare.gd` は `shapes.gd` のメッシュとエンジンの線・塗りの画素の差を出す。`transition.gd` はスタート→倒される→結果→もう一度を同じ操作で通す（画面遷移を録画して見る用）。`wings_turn.gd` は光の翼の薙ぎ払いのあとに急に向きを変える6場面の全フレームと、向き・薙ぎ払いの状態のログを出す（スロー映像用。引数の2番目に武器の Lv）

## 4. ツール（`tools/`、書き出しに含めない）
| ファイル | 役割 |
|---|---|
| `run.bat`・`run.ps1` | 手触り確認の起動（固定したブランチ、なければ main）。体験版はなし |
| `play.cmd`・`play.ps1` | 手触り確認の固定の管理（`-Pin -Note`・`-List`・`-Unpin`） |
| `push-itch.ps1` | itch.io への butler push（ページは `neon-geometry` の1つ。公開までは Draft。テスト用ページは置かない） |
| `store/capture_store_shots.gd` | ストアの画面写真（タイトル・戦闘・レベルアップ・リザルト・ボス2形態）を撮る。ウィンドウが要る。武器・時刻・スコア・ボスの場面はスクリプトで用意する。出力は `dist/store-images/<版>/` |
| `store/render_key_art.gd` | ストアのカバー画像（BOOTH 1000×1000、itch.io カバー 630×500・バナー 960×300）をコードで描く。`--resolution` で2倍の大きさを渡し、`-- square`／`cover`／`banner` を選ぶ。出力は `dist/store-images/<版>/keyart/` |
| `export/export_windows.ps1` | 書き出し〜zip。`build\` と `dist\releases\<版>\` に出し、SHA256 を表示 |
| `export/export_web.cmd`・`export_web.ps1` | ブラウザ版の書き出し〜zip（プリセット `Web`、スレッドなし）。`build\web\` と `dist\releases\<版>\NEON_GEOMETRY-<版>-html5.zip`（itch.io の HTML5 用に index.html が zip の直下）に出す |
| `serve-web.cmd`・`serve-web.ps1` | `build\web` を http://localhost:8060/ で開く（ブラウザ版は file:// では動かない）。閉じると止まる |
| `docs/build-docs.ps1`・`pdf2png.ps1` | 案内 PDF の印刷（Edge）と確認用の画像化 |
| `licenses/generate_notices.gd` | `THIRD-PARTY-NOTICES.txt` の生成 |
| `audio/generate_audio.gd`・`synth.gd` | 効果音と BGM の合成 |
| `store/capture_store_shots.gd` | ストア画像の撮影（ウィンドウが要る）。`dist/store-images/<版>/` の `ja/`（載せる画像を番号順）・`square/`・`cover/`（itch.io 630×500 の候補）・`candidates/` |

## 5. CI（`.github/workflows/`）
- `ci.yml`：push・PR で `tests/run_tests.ps1`（Linux、Godot 4.7.2）
- `release.yml`：タグ `v*` で Windows 書き出し → GitHub Releases に zip と PDF
- `itch.yml`：手動実行の「Release to itch.io」。書き出し→`push-itch.ps1`（push のオン・オフ）。Secrets の `BUTLER_API_KEY` が要る
- `reminders.yml`：期日つきの確認（issue #5 の Ubuntu 26 移行）
