---
name: setup
description: DD設計書セットアップコマンド
---

# DD設計書セットアップコマンド

外部プロジェクトにDD設計書の仕組みを導入するコマンドです。

## 使い方

```
/setup {対象プロジェクトのパス}
```

**例:**
- `/setup /path/to/my-project`
- `/setup ../my-other-project`
- `/setup` （カレントディレクトリ以外のプロジェクトを対話で指定）

## 前提条件

dd-know-how がセットアップのソース（コピー元）です。実行のしかたは2通り:

- **dd-know-how 内で実行**: `/setup {対象プロジェクトのパス}`
- **導入先のセッションから頼む**: 「{dd-know-how のパス} の setup スキルの手順で、このプロジェクトに DD を導入して」。導入先では `/setup` を呼べないため、AI がこのファイルを手順書として読んで進める。対象プロジェクトは今のプロジェクト（ステップ1の確認は不要）。以下の手順に出てくるコピー元のパス（`templates/`・`.claude/skills/`・`doc/` など）は、dd-know-how のパスを基準に読む

## セットアップ手順

### 1. 対象プロジェクトの確認

引数でパスが指定された場合:
- そのパスが存在し、ディレクトリであることを確認
- 確認できない場合はエラーメッセージを表示

引数がない場合:
- ユーザーに対象プロジェクトのパスを質問

対象の実パスが配布元自身なら停止する。配布元の開発では DD を起票せず、動作確認には一時的な外部プロジェクトを使う。

### 2. 導入レベルの選択

ユーザーに導入レベルを確認:

| レベル | 内容 | 推奨ケース |
|--------|------|------------|
| Level 1（最小） | テンプレート + 基本ルール | まず試したい |
| Level 2（標準） | + /dd コマンド + 方法論文書 | 通常利用 |

### 3. DDフォルダの配置先を決定

対象プロジェクトのフォルダ構造を確認し、以下の優先順位で提案:

1. `doc/` フォルダが存在 → `doc/DD/` を提案
2. `docs/` フォルダが存在 → `docs/DD/` を提案
3. どちらもない → `doc/DD/`（推奨）またはカスタムパスを選択させる

**ユーザーに確認**: 「DDフォルダを {提案パス} に作成します。よろしいですか？」

カスタムパスを指定したい場合はユーザー入力を受け付ける。

### 4. ファイルのコピー

確定した設定に基づき、以下のファイルをコピー:

#### Level 1（最小構成）
```
{対象プロジェクト}/
├── {DDフォルダ}/              # 例: doc/DD/
│   ├── DD-INDEX.md           # ← templates/DD-INDEX.md（検索インデックス。Level 2 ではステップ9のスクリプト実行で、DD-INDEX.md と DD-INDEX-done.md に作り直される）
│   └── (空、またはサンプルDD)
├── {DDフォルダ}/../DOC-MAP.md  # ← templates/DOC-MAP.md（ドキュメントインデックス。実パスに合わせて表内を調整）
├── {DDフォルダ}/../spec/       # 仕様書フォルダ（現在形の正典。最初は空でよい）
├── {DDフォルダ}/../engineering-patterns.md  # ← templates/engineering-patterns.md（gotcha・定石の横断集）
├── {DDフォルダ}/../decisions.md             # ← templates/decisions.md（長寿命の意思決定記録）
├── {DDフォルダ}/../templates/
│   ├── dd_template.md        # ← templates/dd_template.md
│   ├── dd_template_bugfix.md # ← templates/dd_template_bugfix.md（差分テンプレート）
│   ├── dd_template_tdd.md    # ← templates/dd_template_tdd.md（差分テンプレート）
│   ├── dd_template_mock.md   # ← templates/dd_template_mock.md（差分テンプレート）
│   ├── dd_template_best_of_n.md # ← templates/dd_template_best_of_n.md（画面比較時だけ使う補助テンプレート）
│   ├── dd_template_e2e.md    # ← templates/dd_template_e2e.md（差分テンプレート）
│   ├── guides.md             # ← templates/guides.md（アプローチ選択ガイド）
│   ├── screen-spec-template.md # ← templates/screen-spec-template.md（画面仕様書テンプレート）
│   └── coding-standards.md   # ← templates/coding-standards.md（コーディング基準書）
└── {DDフォルダ}/../archived/DD/
    └── (空フォルダ)
```

#### Level 2（標準構成）- Level 1 に加えて
```
{対象プロジェクト}/
├── .claude/
│   ├── hooks/
│   │   ├── post-bash-dd-archive-reminder.sh  # ← templates/hooks/（アーカイブ時INDEX更新リマインダー）
│   │   ├── pre-edit-guard.sh                 # ← templates/hooks/（重要ファイル編集ガード）
│   │   └── post-edit-lint.mjs                # ← templates/hooks/（Lint即時フィードバック。ステップ7bで導入を選択した場合のみ）
│   └── skills/
│       └── dd/               # ← .claude/skills/dd/ をフォルダごとコピー（正本。SKILL.md だけでは動かない）
│           ├── SKILL.md      #    入口（操作の振り分けと共通の決まり）
│           └── references/   #    操作ごとの手順書（create / resume / find / archive / review / maintain）
├── .agents/
│   └── skills/
│       └── dd/               # ← 同じ正本をフォルダごとコピー（Codex 用ミラー。内容は .claude 側と同一）
├── doc/
│   ├── da-method.md          # ← doc/da-method.md（参考: DA深掘り手法）
│   └── spec-sync-check.md    # ← doc/spec-sync-check.md（アーカイブ時の仕様書同期チェック手順）
├── scripts/
│   ├── dd-index-gen.sh       # ← templates/scripts/（INDEX全量再生成スクリプト）
│   ├── dd-health.sh          # ← templates/scripts/（DD運用ヘルスチェック: 滞留・クローズ漏れ・形骸化検出）
│   ├── doc-check.sh          # ← templates/scripts/（DOC-MAP整合性チェック: 孤児・リンク切れ検出）
│   └── dd-update.sh          # ← templates/scripts/（dd-know-how との差分レポート。読み取り専用・本体は dd-know-how 側）
├── .dd-config                # ← templates/dd-config.example から生成（ステップ8: 機械向けパス設定の単一ソース）
├── AGENTS.md                 # ← templates/AGENTS.md.snippet をベースに作成（指示ファイルの正本。ステップ6）
└── CLAUDE.md                 # ← templates/CLAUDE.md.snippet（@AGENTS.md ポインタ。ステップ6）
```

### 5. Hooks の設定（Level 2 のみ）

> Hooks は Claude Code 固有の機構（Codex には無い）。Codex のみで使うプロジェクトではこのステップをスキップしてよい。

以下の推奨設定をユーザーに表示する。**設定ファイルの編集はLLMが行ってはならない。人間が手動で設定すること。**

Hooks はLLMの行動を制限するガードレールであり、LLM自身が設定・変更すべきではない。

```
📋 Hooks の設定が必要です。
以下の JSON を .claude/settings.json（チーム共有）または
.claude/settings.local.json（個人設定）の "hooks" キーに追加してください。

既存の PreToolUse / PostToolUse 配列がある場合は末尾に追加してください。
```

推奨設定:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/pre-edit-guard.sh\" || exit 2",
            "timeout": 5
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/post-bash-dd-archive-reminder.sh\"",
            "timeout": 5
          }
        ]
      },
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "node \"$CLAUDE_PROJECT_DIR/.claude/hooks/post-edit-lint.mjs\"",
            "timeout": 15
          }
        ]
      }
    ]
  }
}
```

> `PostToolUse` の `Edit|Write` エントリは、Lintヒント基盤（ステップ7b）の導入を選択した場合のみ追加する。

> パスは `$CLAUDE_PROJECT_DIR` を基準に書く。相対パスだと、作業フォルダがルート以外のときにフックが見つからず、編集ガードが効かないまま編集が通る。編集ガードの `|| exit 2` は、起動に失敗したときも編集を止めるためのもの（外さない）。

**⛔ LLMによる settings.json / settings.local.json の編集は禁止。** ユーザーが設定完了を報告するまで待つこと。

### 6. AGENTS.md（正本）と CLAUDE.md（ポインタ）の作成・更新

指示ファイルは **AGENTS.md が正本**（Codex は直接、Claude Code は CLAUDE.md の `@AGENTS.md` インポート経由で読む）。**同じ内容を2ファイルに書かないこと。**

**AGENTS.md** — `templates/AGENTS.md.snippet` をベースに作成する。**全体を50行程度に収めること**（全セッションのコンテキストに常駐するため、コマンド表には日常の開発で使うものだけを載せ、詳細は doc/ 配下に置き、AGENTS.md はポインタ集に徹する）。

- **存在しない場合**: スニペットをコピーし、`{...}` プレースホルダ（プロジェクト説明・技術スタック・コマンド）を対象プロジェクトの実体（package.json / pyproject.toml 等）から埋める。実体から判断できない項目はユーザーに確認する
- **存在する場合**: スニペットのうち「DD設定」「コーディング規約」「ドキュメント更新義務」セクションのみ末尾に追記（重複チェック）。既存内容の削除・要約はユーザーの合意なしに行わない
- どちらの場合も、「DD設定」の「全件の見張り」は、CI の設定（`.github/workflows/` など）を見て、全件のテストを push ごとに流していれば CI、定時に流していれば日次、どちらも無ければ「なし」と書く
- **試験の入口を実態に合わせる**: 既存のテスト設定・スクリプト・CI を読み、対象1件、完了時の対象範囲、lint・型・文書、全回帰、全画面のうち存在するものを区別する。例として Python は pytest のパス指定や unittest のモジュール指定、Node.js は既存のテストランナーの絞り込みを確かめる。`precheck` などの内側で全件を呼んでいないかも見る。試験がない段階で架空のコマンドや空の DB・画面試験を設けない
- **計測と重複防止**: 下の「試験の計測」を適用し、「DD設定」の試験時間・分担・応答時間を実態に合わせる。既存の独自規約・計測・排他は維持し、矛盾があれば差分を示す。業務アプリで件数が未定なら該当機能の仕様確認時に実用件数を決める（guides.md §8）
- 50行を大きく超える内容（コマンドの詳細説明・運用手順など）は doc/ 配下のドキュメントに移し、AGENTS.md からはパスで参照する。既存の AGENTS.md が 16KB を超えている場合（`doc-check.sh` が警告する）は、移す候補をユーザーに示して確認する

**CLAUDE.md** —

- **存在しない場合**: `templates/CLAUDE.md.snippet` をそのままコピー（中身は `@AGENTS.md` ポインタのみ。プレースホルダなし・編集不要）
- **存在する場合（既存プロジェクトに内容入りの CLAUDE.md がある）**: 冒頭に `@AGENTS.md` の1行を追加する（既にあればスキップ）。DD関連セクションは CLAUDE.md ではなく AGENTS.md 側へ追記する。既存の汎用的な内容（技術スタック・コマンド等）の AGENTS.md への移動は提案にとどめ、実施はユーザーの合意を得てから

#### 試験の計測

1. 試験がなければ計測は最初の試験を作るときに組み込む。試験があれば既存の実行経路を優先し、通常の実行1回から所要時間・前回成功比・増加項目を取る。DB・ブラウザーが必要な検査にだけ事前確認を組み込み、同じ資源を使う重い検査の同時実行と同じ統合対象の重複実行を防ぐ。
2. 試験があり既存の仕組みで足りず、Level 2 で Git と Python 3.9 以上を使えるなら、`templates/scripts/README.md` の「試験の時間と重複実行」に沿って `templates/scripts/dd-check.py` を `scripts/` に配置する。同名ファイルは比較してから取り込む。対応する実コマンドに一度だけ組み込み、通常の試験結果を JUnit またはイベントで接続する。時間の設定と AGENTS.md をそろえる。タイムアウト・既存の失敗条件を弱めない。
3. Python がない場合は既存ランナーの時間レポートと CI の排他機能などで対応する。計測用に新たな依存を強制しない。未対応・利用できない項目と理由は完了報告に残す。DB・画面がない場合は導入時に追加する。
4. 既存プロジェクトのコマンド表は該当行だけを調整し、重い検査の条件と実行担当を明記する。詳細は導入先の手順書に置く。既存の試験やスクリプトを置き換える必要があるときは差分を示し、合意を得てから行う。

### 7. オプション導入の提案

レベル・技術スタックに応じて以下を提案する。**いずれも任意 — ユーザーの合意を得てから実施する。**

#### 7a. Playwright MCP（推奨 — Claudeに「目」を与える）

画面検証の手段が必要なら、既存のブラウザー試験や手動操作も使える（guides.md §9）。Playwright MCP を選び、まだ導入していない場合の手順は以下の通り。

1. `templates/mcp/mcp.json` を対象プロジェクト直下に `.mcp.json` としてコピー（既存の `.mcp.json` がある場合は `mcpServers.playwright` エントリをマージ）
2. ユーザーに伝える: **Claude Code の再起動後に有効**になること、初回利用時にブラウザバイナリのダウンロードが走ること
3. 再起動後の動作確認: `browser_navigate` で任意のページが開ければOK

#### 7b. Lintヒント基盤（TypeScript / Python プロジェクト向け）

Lintエラーを「P規約ID + 修正方針」付きでLLMに返し、自己修正ループを作る仕組み。詳細手順は `templates/lint/README.md` に従う:

1. `templates/lint/` 一式を `{テンプレートフォルダ}/lint/` にコピー
2. ヒント辞書を `tools/lint-fix-hints.json` にコピー
3. ESLint（TS）/ ruff（Python）の設定にスニペットをマージ
4. `templates/hooks/post-edit-lint.mjs` を `.claude/hooks/` にコピー。**settings.json への hook 登録はステップ5と同様、人間が行う**

#### 7c. 業務アプリ試作プロファイル（業務アプリの試作の場合）

業務アプリを試作する（MVP を作る）プロジェクトなら提案する。依頼に「MVP」「試作」とあれば、確認せずに入れてよい。画面の既定値・MVP の品質・L1/L2 の文書・スキーマから生成するER図の方針を、AGENTS.md と doc/ に入れる。手順は `templates/prototype/README.md` に従う（既存の規約と食い違うものは、差分を示して確認する）。

### 8. パス設定の調整

**機械向け（スクリプト・フックの単一ソース）**: `templates/dd-config.example` をプロジェクトルート直下に `.dd-config` としてコピーし、`DD_DIR` / `ARCHIVE_DIR` / `DOC_DIR` を確定した実パスに設定する（Level 2）。

**⛔ scripts/・hooks/ 内のパス書き換えは禁止** — 全プロジェクト共通の配布物であり、パスは実行時に `.dd-config` から読む。直接書き換えると次回アップグレード（上書きコピー）で設定が消える。

**人間・LLM向けドキュメント**: コピーしたファイル内のパス参照を実配置に合わせて更新:

- `doc/DD/` → 実際のDDフォルダパス（AGENTS.md・DDスキル〔SKILL.md と references/〕・DOC-MAP.md）
- `doc/templates/` → 実際のテンプレートフォルダパス（同上）
- `doc/archived/DD/` → 実際のアーカイブフォルダパス

> `.dd-config` と AGENTS.md「DD設定」は同じ値を指すこと（食い違うと機械とLLMの挙動が割れる）。

### 9. パス整合性チェック（必須・スキップ禁止）

セットアップ完了前に、以下のパス参照が実際のファイル配置と一致しているか検証する。**不一致がある場合はセットアップを完了せず、修正してから再検証する。**

| # | 検証対象 | 確認内容 |
|---|---------|---------|
| 1 | AGENTS.md の `テンプレート` 行 | 記載パスに `dd_template.md` が存在するか |
| 2 | DDスキル（SKILL.md・`references/create.md`）の `templates/guides.md` 参照 | 記載パスに `guides.md` が存在するか |
| 3 | SKILL.md の `doc/da-method.md` 参照 | 記載パスに `da-method.md` が存在するか |
| 4 | テンプレートフォルダ | `coding-standards.md` と、モック先行用の `dd_template_mock.md`・`dd_template_best_of_n.md` が存在するか |
| 5 | DDフォルダ | `DD-INDEX.md` が存在するか |
| 6 | `.claude/hooks/` | `pre-edit-guard.sh` と `post-bash-dd-archive-reminder.sh` が存在するか（Level 2） |
| 7 | `scripts/` | `dd-index-gen.sh` と `dd-health.sh` が存在するか（Level 2） |
| 8 | doc/ 直下 | `DOC-MAP.md` が存在し、表内のパスが実配置と一致しているか |
| 9 | AGENTS.md | 50行程度に収まっているか、`doc/DOC-MAP.md` への参照があるか |
| 10 | CLAUDE.md | 冒頭に `@AGENTS.md` インポート行があるか |
| 11 | `.claude/skills/dd/` と `.agents/skills/dd/` | `SKILL.md` と `references/` の6ファイルが揃い、両方が同一内容か（Level 2。`diff -r .claude/skills/dd .agents/skills/dd` で確認） |
| 12 | `.dd-config`（ルート直下） | 存在し、`DD_DIR` / `ARCHIVE_DIR` の指す実フォルダが存在するか（Level 2） |

**検証手順:**
1. 対象プロジェクトの AGENTS.md からテンプレートパスを読み取る
2. DDスキル（SKILL.md と `references/`）内のパス参照を全て抽出する
3. 各パスに対して `ls` でファイルの存在を確認する（Level 2 なら `bash scripts/doc-check.sh` で DOC-MAP の検証を自動化できる）
4. 不一致があればファイル内のパスを修正し、再度確認する
5. Level 2 なら `bash scripts/dd-index-gen.sh` を一度実行し、エラーなく完走して DD-INDEX.md と DD-INDEX-done.md が生成されることを確認する（`.dd-config` の実効テスト）
6. 計測を導入したら軽い対象1件で、対象外が走らず所要時間が出ることを確認する。事前確認の失敗と重複防止は無害な代役で試す。全回帰や全画面試験をセットアップ確認のために流さない

```
✓ パス整合性チェック:
  AGENTS.md テンプレート → doc/templates/dd_template.md  ✓ 存在確認
  CLAUDE.md             → @AGENTS.md インポート行あり     ✓ 確認
  DDスキル guides.md    → doc/templates/guides.md        ✓ 存在確認
  SKILL.md da-method.md → doc/da-method.md               ✓ 存在確認
  coding-standards.md   → doc/templates/coding-standards.md ✓ 存在確認
  モック先行・画面比較  → doc/templates/ に dd_template_mock.md と dd_template_best_of_n.md ✓ 存在確認
  DD-INDEX.md           → doc/DD/DD-INDEX.md                ✓ 存在確認
  pre-edit-guard.sh     → .claude/hooks/pre-edit-guard.sh   ✓ 存在確認 (Level 2)
  dd-index-gen.sh       → scripts/dd-index-gen.sh           ✓ 存在確認 (Level 2)
  dd-health.sh          → scripts/dd-health.sh              ✓ 存在確認 (Level 2)
  .agents/skills/dd     → .claude/skills/dd と同一内容      ✓ diff確認 (Level 2)
  .dd-config            → DD_DIR="doc/DD" / ARCHIVE_DIR="doc/archived/DD" ✓ 実在確認 (Level 2)
  DOC-MAP.md            → doc/DOC-MAP.md                    ✓ 存在確認
```

**全パスの存在が確認できるまで次のステップに進まないこと。**

### 10. 完了報告

セットアップ完了後、以下を表示:

```
✓ DD設計書のセットアップが完了しました

【配置されたファイル】
- DDフォルダ: {DDフォルダパス}
- ドキュメントインデックス: doc/DOC-MAP.md
- テンプレート: {テンプレートパス}
- アーカイブ: {アーカイブパス}
- パス設定: .dd-config（Level 2）
- スキル: .claude/skills/dd/ + .agents/skills/dd/（同一内容。Level 2以上）
- AGENTS.md: {作成 or 追記}（指示ファイルの正本・50行程度）
- CLAUDE.md: {作成 or @AGENTS.md 追記}（ポインタ）
- 試験: {使えるコマンド・時間の記録と比較・前提確認・重複防止・確認結果・未対応}

【次のステップ】
1. `.claude/settings.json` にHooks設定を追加（ステップ5参照、Level 2の場合）
2. Playwright MCP を導入した場合: Claude Code を再起動して有効化
3. `/dd new 最初のDD` で新規DDを作成
4. {テンプレートパス}/guides.md で DD の進め方を確認
5. フロントエンド実装を含む場合: Modern Web Guidance の利用を検討
   （coding-standards.md「補完ツール」セクション参照。npx で直接利用可能）
6. dd-know-how の更新を取り込むときは、`bash scripts/dd-update.sh` で差分を確認し、必要なファイルだけを1つずつ取り込みます（スクリプトはファイルを変更しない）
```

## パス規約（推奨）

| 項目 | 推奨パス | 代替パス |
|------|----------|----------|
| DDフォルダ | `doc/DD/` | `docs/DD/` |
| テンプレート | `doc/templates/` | `docs/templates/` |
| アーカイブ | `doc/archived/DD/` | `docs/archived/DD/` |
| スキル | `.claude/skills/`（Claude Code）+ `.agents/skills/`（Codex・同一内容） | （固定） |
| フック | `.claude/hooks/` | （固定・Claude Code 専用） |
| スクリプト | `scripts/` | （任意） |
| パス設定 | `.dd-config`（ルート直下） | （固定） |

## 注意事項

- 既存ファイルがある場合は上書き前に確認
- AGENTS.md / CLAUDE.md への追記は重複チェックを行う
- Git管理下の場合、変更をコミットするか確認
