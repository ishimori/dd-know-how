# 運用スクリプト

このディレクトリにはドキュメント運用を機械検証するスクリプトが置かれている。

## ファイル

- `dd-index-gen.sh` — DD索引（`DD-INDEX.md`・`DD-INDEX-done.md`）の全量再生成と、次の番号の採番（`--next`）（Bash 版・技術スタック非依存）
- `dd-health.sh` — DD運用ヘルスチェック（クローズ漏れ・滞留・ログ形骸化・DA雛形残置・ステータス語彙lintの静的分析。`--dd DD-NNN` で単一DDの即時チェック）
- `doc-check.sh` — DOC-MAP.md と doc/ 配下の整合性チェック（孤児ドキュメント・リンク切れ検出）と、ルートの AGENTS.md・CLAUDE.md が 16KB を超えたときの警告（警告だけなら終了コードは 0）
- `dd-check.py` — 既存の試験の計測・前回比較、前提確認と重複実行防止（任意。使い方は下の「試験の時間と重複実行」）
- `codex-review.sh` — Codexレビュー実行（**任意・ユーザー指示時のみ**。サブスク認証のCodex CLI導入時のみ。別モデル視点で実装差分をレビューさせAPI課金なし。`--check` で利用可否判定・トークン消費なし）
- `dd-update.sh` — dd-know-how の配布物との**差分レポート**（読み取り専用。本体は dd-know-how 側の `tools/dd-update-core.sh`）。改行コードの違いを無視して「上流だけ変更／両方変更／ローカルだけ変更／未導入／同一」に仕分け、diff を出す。取り込みはレポートを見て1ファイルずつ手で行う

## パス設定（.dd-config）

全スクリプトは**自己位置からプロジェクトルートを解決**するため、どのディレクトリから実行してもよい（CWD非依存）。DD フォルダ等のパスは**ルート直下の `.dd-config`**（`templates/dd-config.example` 参照）から読む。

**⛔ スクリプト本体にプロジェクト固有のパスを書かないこと** — スクリプトは dd-know-how からの上書き更新で差し替わる配布物であり、設定は `.dd-config` だけが生き残る。

## 試験の時間と重複実行（任意）

`dd-check.py` は Git と Python 3.9 以上の標準ライブラリで動く。Python・Node.js 等の既存コマンドを1回実行し、総時間、前回成功からの変化、目標超過を表示する。既存の仕組みで同じことができればそちらを使う。計測専用のランタイムを必須にしない。

### 普段のコマンドに組み込む

`templates/scripts/dd-check.py` を導入先の `scripts/` にコピーする。以下はプロジェクトのルートでの例。対象を絞る引数や実行環境を既存のものに置き換える。`--` 以降はプログラムと引数をそのまま渡す。複数の処理はプロジェクトのスクリプトにまとめ、途中の失敗を終了コードで返す。

Windows では前提確認（`--before`）と本体のどちらも `npm` と指定できる。`dd-check.py` が実行ファイル（通常は `npm.cmd`）を探す。Windows の `bash` は WSL を指す場合がある。Git Bash 用のスクリプトなら、前提確認・本体の両方でインストール先の実パス（例 `"C:/Program Files/Git/bin/bash.exe"`）を指定する。

```bash
# Python / pytest。{junit} は今回限りの空いているファイル名に置換される
python scripts/dd-check.py target linux-prices -- python -m pytest tests/test_prices.py --junitxml={junit}

# Node.js の標準テストランナー（JUnit 出力対応版）。人向けの出力も維持する
python scripts/dd-check.py target win-orders -- node --test --test-reporter=spec --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination={junit} tests/orders.test.cjs

# 共通検査は統括が合流後に実行。--before は -- の直前に置く
python scripts/dd-check.py full win-all --once wave-03 --before bash scripts/test-ready.sh -- bash scripts/full.sh
python scripts/dd-check.py e2e win-850 --goal save 2 --once wave-03 --before bash scripts/ui-ready.sh -- bash scripts/test-ui.sh
```

- 種別は `target`（作業中）、`precheck`（lint・型・文書）、`dd`（完了時の対象検査）、`full`（全回帰）、`e2e`（全画面）。目標と要改善の秒数は AGENTS.md とそろえ、変更時は `--budget 15 45` のように指定する。総時間は成功時に記録する。同じ条件・予算で目標を2回続けて超えたら警告し、要改善の目安が2回続いたら改善を提案する。同じ段階の通知を繰り返さず、各目安内に戻ればその段階の通知を再開できる。失敗時は成功記録を更新しない。
- 次の引数は環境・試験範囲・データ量を表す固定 ID。条件が変われば別の ID にする。ID は半角英小文字か数字で始め、英小文字・数字・`-`・`_` の64文字以内。比較対象は同じ種別・ID で、本体と前提確認のコマンドも同じ直近の成功。同じ ID でコマンドを変えた場合は比較しない旨を表示し、成功時に記録を置き換える。総時間には前提確認も含む。試験・準備・操作の増加は **0.5秒以上かつ20%以上** の上位10件を表示する。
- `--before` には必要な確認だけをまとめる。試験専用の接続先か、既定の資格で接続できるか、指定のブラウザーで空ページを開いて閉じられるか等を短い制限時間付きで確かめる。失敗時は非ゼロで止め、本体を起動しない。DB の作成・初期化・設定変更はしない。`--once`・`--exclusive`・`--goal`・`--budget` は `--before` より前に置く。前提確認側にも同じ名前の引数がある場合は、前提確認用スクリプトの中で指定する。
- 同じ種別・ID の同時実行を防ぎ、`full`・`e2e`・`--exclusive` を付けた対象検査は互いにも排他する。統括は同じ検証対象に同じ `--once` ID を配る。同じ種別・ID・統合ID で成功後の再実行は「未実行」として非ゼロで止める。ソースの同一性は推測しない。途中で変更があれば影響を確認して統合IDを変える。別のクローン・CI には排他が及ばない。
- 記録先は `git rev-parse --git-common-dir` が示す場所の `dd-check/`。同じ Git 作業元を使う worktree で共有する。残すのは直近の成功値・時間の目安・通知段階、コマンドと項目名のハッシュ、明示した ID による完走印。中断後に `.lock` が残ったら、他の利用者と子プロセスが終了したことを確認して、該当する空のロックディレクトリだけを取り除く。自動でロックを破らない。
- 完走印と成功記録は自動削除しない。どの作業でも使用していないことを確認してから、終了した統合IDの `<種別>.<対象ID>.<統合ID>.ok` や、廃止した対象の `<種別>.<対象ID>.json` だけを取り除ける。完走印を消すと同じ統合IDで再実行でき、成功記録を消すと次回は比較できない。

### 試験別・操作別の値

JUnit XML の `testcase` から成功・失敗・スキップと時間を集計する。JUnit に出ない処理は、普段のテストから `DD_CHECK_EVENTS` で渡された今回限りのファイルに、UTF-8 で1行1件の JSON 配列 `[種類, 固定名, 秒数]` を追記できる。時間は単調時計で計測する。資格情報や実データはコマンド・ID・テスト名・報告に入れない。JUnit と追加イベントに同じ試験を二重に出さない。

試験名・操作名は空欄や空白だけにしない。全角空白はそのまま表示し、改行や制御文字は表示するときだけ半角空白に置き換える。表示が同じでも、元の名前が異なれば別の項目として前回値と比較する。

```python
# Python。準備処理の直後に記録（json, os, time を import 済み）
if path := os.environ.get("DD_CHECK_EVENTS"):
    with open(path, "a", encoding="utf-8") as out:
        print(json.dumps(["setup", "seed", time.perf_counter() - start]), file=out)
```

```js
// Node.js（node:fs の appendFileSync を import 済み）。押下から成功表示と次の操作が可能になるまでを測った後に記録
if (process.env.DD_CHECK_EVENTS) {
  const seconds = (performance.now() - start) / 1000
  appendFileSync(process.env.DD_CHECK_EVENTS, JSON.stringify(["save", "detail", seconds]) + "\n")
}
```

- 種類は `pass`・`fail`・`skip`（試験）、`setup`（準備）、`edit`・`search`・`open`・`save`・`export`（操作）。操作の初期目標は guides.md §8。複数回観測した同じ種類・固定名の所要時間は最大値を採る。並列ワーカーは結果を親でまとめて書く。
- JUnit の指定もイベントファイルもなければ総時間のみ。イベントを送らない場合はファイルを作らない。空のイベントファイルや試験が1件もない JUnit は記録漏れと区別できないため計測不備とする。失敗・全件スキップ・指定した JUnit の欠落・計測形式の不備は非ゼロで返し、前回の成功記録を維持する。本体や前提確認が非ゼロで終了した場合はそのコードを優先し、自動で再実行しない。スキップした項目は成功に含めない。
- 操作の目標超過の通知と、合意した受け入れ基準の合否は分ける。必要な操作が報告されているか、実用件数で基準を満たしたかは担当のシナリオで検証する。

## 使い方

```bash
bash scripts/dd-index-gen.sh
# または明示的にパス指定（引数が .dd-config より優先）:
bash scripts/dd-index-gen.sh --dd-dir doc/DD --archive-dir doc/archived/DD
bash scripts/dd-index-gen.sh --next           # 次の番号を表示するだけ（例: DD-045。索引は書かない）
bash scripts/dd-index-gen.sh --next DDK       # 識別子付き系列の次の番号

bash scripts/doc-check.sh            # 終了コード 0=整合 / 1=ERRORあり
bash scripts/doc-check.sh --doc-dir doc

bash scripts/dd-health.sh                     # 全体レポート（Markdown を stdout に出力）
bash scripts/dd-health.sh --dd DD-042 --new   # 作成直後のセルフチェック（DA雛形は正常扱い）
bash scripts/dd-health.sh --dd DD-042         # アーカイブ前チェック（ログ・DA記入も見る）
bash scripts/dd-health.sh --dd DDK-001        # 識別子付きDD（複数人・並行セッション運用）も指定可
bash scripts/dd-health.sh --strict            # 要対応があれば終了コード1。助言のみなら0

bash scripts/dd-update.sh                     # dd-know-how との差分レポート（ファイルは変更しない）
```

`--dd` では、200行超と検証の記載が見つからないPhaseを助言として表示する。`🔬`、機械検証、机上突合、机上検証が目印。実施や合否を示すものではない。`--new` では受け入れ基準の見出しがない場合も要対応。従来のDDは見出しがなければ参考情報にとどめる。

`dd-index-gen.sh` は `/dd rebuild-index` からも呼び出される。索引はヘッダ表のステータス（固定6種: 検討中/進行中/確認待ち/保留/見送り/完了）と配置から自動分類され、補足列（4列目）が「補足」「理由」「主な成果」に流用される。`DD-INDEX.md` にはDDフォルダにあるもの全部とアーカイブ済みの保留が、`DD-INDEX-done.md` にはアーカイブ済みの完了・見送りが載る。完了済みは増え続けるので、`DD-INDEX-done.md` は全文を読まずに検索して使う。
`doc-check.sh` は precheck（lint・型検査と並ぶDD完了前の集約チェック）への組み込みを推奨。
`codex-review.sh` は Codex CLI が使える環境でのみ有効（任意機能）。**DDタスクには組み込まず、ユーザーが「Codexにレビューさせて」と指示した時のみ実行する**（運用: `templates/guides.md` §10、手順: `/dd` スキルの「レビュー依頼」節）。

---

## パフォーマンスについての気付き

### 先に結論 — 遅いのは shell だからではなく、fork しているから

**Windows + Git Bash では、プロセス fork 1回あたり実測 約0.3秒かかる。** Linux / macOS / WSL の桁違いに高い。したがって「ファイル1件ごとに `grep` や `basename` を呼ぶ」実装は、件数に比例して分〜十分規模まで悪化する。

逆に言うと、**同じ shell のままループ内の fork を消せば解決する**。実測（Windows 11 / Git Bash）:

| スクリプト | 症状 | 原因 | 対処後 |
|---|---|---|---|
| `doc-check.sh` | 87ファイルで **50秒** ／ 1300ファイルで **20分規模** | ファイル1件ごとに `grep -qF` ×2〜3・`dirname`。加えて `find` が `.gitignore` を無視して `node_modules` を1275件走査していた | **2.2秒**（出力は旧版とバイト単位で一致） |
| `dd-index-gen.sh` | 162DDで **24秒** | ファイル1件ごとに `$(basename "$f")` ＝ 162 fork | **1秒未満**（メタデータ抽出は元から単一 `awk` 一括） |
| `dd-health.sh` | アクティブDD数に比例（実測4〜8秒） | アクティブDD 1件ごとに `$(basename)` | 同上 |

対処の中身は3つだけ。

1. **ファイル列挙は `git ls-files --cached --others --exclude-standard`**。`find` と違って `.gitignore` を尊重するので、`node_modules` などの依存物が構造的に入らない（git 管理外のリポでは `find` へ退避する）
2. **参照先のファイルはループの外で一度だけ読み、以後は bash の文字列マッチ**（`[[ "$content" == *"$x"* ]]` は builtin ＝ fork なし）
3. **`basename` / `dirname` を使わずパラメータ展開**（`${f##*/}` / `${f%/*}`）

> ⚠️ 改修時は「ループの中で外部コマンドを呼ばない」を守ること。1つ足すだけで桁が変わる。

### それでも足りない場合 — 別言語への移植は「拡張」であって「置き換え」ではない

上記の対処後、実測で **doc-check 2.2秒 / dd-index-gen 1秒未満** まで下がる。ここから先の高速化（Node 実装で約2倍）は、体感にも生産性にもほとんど効かない。**まず fork を消すこと。移植はその後に検討する。**

配布物（`templates/scripts/`）を **bash 以外にしない**方針をとっている。理由は2つ:

- **床は低いほどよい。** DD運用の前提は git ＋ POSIX シェルだけ。ここに Node や Python を足すと、その言語を使わないプロジェクト（Python / Go / Terraform / 文書のみのリポ）にまで実行環境を要求することになる
- **二重正本を作らない。** bash 版と別言語版を両方配ると検査ロジックの正本が2つになり、片方だけ直った状態が**静かに**発生する。検査スクリプトのバグは「✓ OK」という顔で出るため気づけない

そのうえで、**実行環境があるプロジェクトが自分の言語で拡張を書くのは推奨する**。配布物を置き換えるのではなく、**隣に置く**（配布物の `doc-check.sh` はいつでも呼べる状態で残し、`docs:check:legacy` のような退避口を用意する）。こうすれば上流版の取り込みと衝突せず、拡張が壊れても床に戻れる。

### 拡張として効く検査（言語非依存の設計知）

利用先プロジェクトで実際に効果があったもの。実装言語は問わない。

| 検査 | 何を防ぐか |
|---|---|
| **インラインパス検査**（本文中の `doc/...` `src/...` が実在するか） | DOC-MAPだけ見ていると、本文に書かれた参照の腐りに気づけない |
| ↳ 対象は**除外リスト方式**にする | 許可リスト方式だと、正本を1本足したときに検査対象へ入れ忘れて素通りする（実際に4件切れていた事例あり） |
| **スキルミラーの byte-identical 検査**（`.claude/skills` と `.agents/skills`） | 片側だけの改善が静かに失われる |
| **検査スクリプト自身のユニットテスト** | checker のバグは「✓ OK」の顔で出るため、人間のレビューでは気づけない |
| **AGENTS.md のバイト予算**（配布物の `doc-check.sh` は 16KB 超を警告するだけ。超えたら失敗させたい場合に足す） | ルーターが肥大して読まれなくなる。超過時は上限引き上げではなく縮約へ誘導する |
| 除外した件数と理由を毎回出力する | 「検査した」と「飛ばした」の区別がつく |

> これらは**参考であり配布物ではない。dd-know-how は同期を保証しない。** 読んで、自分のプロジェクトに要るかどうかを判断するためのカタログとして扱うこと。

ただし **Windows + Git Bash の組み合わせ** では、DD 件数が増えるとプロセス fork コストが累積して急激に遅くなる実例がある。

### 実例（移植で解決した事例 — 現在は fork 除去で足りる）

ある社内プロジェクト（TypeScript ベース）では:

- DD 件数: **357 件**
- 環境: Windows 11 / Git Bash
- 実行時間: **約 27 秒**

当時は実用に耐えないと判断し、Node.js (TypeScript) に移植して解決した。**ただしこの症状の原因は、後に判明したファイル1件ごとの `$(basename)` fork とみられる**（162DDで24秒＝1件あたり約0.15秒という別プロジェクトの実測と比例する）。現行の `.sh` 版は fork を除去済みのため、**同じ件数でも移植なしで収まる可能性が高い。まず現行版で測り直すこと。**

### 別言語版に移植すべきか判断する目安

**前提: 先に現行の `.sh` 版（fork 除去済み）で実測すること。** そのうえで、以下が **すべて当てはまる** なら移植を検討する価値がある:

1. プロジェクトがその言語を既に使っている（Node なら `tsx` 等が導入済み。使っていない言語を持ち込まない）
2. 開発者の多くが **Windows + Git Bash** で作業している
3. fork 除去後の実測でもなお体感で遅い、**または** 配布物にない検査（前節「拡張として効く検査」）を足したい

裏返すと、Linux/macOS/WSL 中心のチームや、fork 除去後に1〜2秒で収まるプロジェクトでは .sh 版のままで何の問題もない。**早すぎる移植は不要**で、移植する場合も配布物は置き換えず隣に置く。

### 移植する場合の参考実装

下記の TypeScript 版は、.sh 版と**出力フォーマット・終了コード・コマンドライン引数・.dd-config の解釈を同一**に保つよう作られている。`/dd rebuild-index` 側の呼び出しコマンドを `bash scripts/dd-index-gen.sh` から `npx tsx scripts/dd-index-gen.ts` に差し替えるだけで置き換え可能。

`templates/scripts/dd-index-gen.ts` として保存し、`package.json` に `tsx` がない場合は `npm i -D tsx` で導入する。

> 旧版のTS移植をお使いの場合は下記で全面差し替えを推奨（旧版には「4列ヘッダ表で補足をステータスと誤読する」「完了済みの主な成果列が常に空になる」問題がある）。

```typescript
// dd-index-gen.ts — DD索引の全量再生成と、次の番号の採番（Node 版）
//
// DDフォルダとアーカイブの全DDファイルからメタデータを抽出し、索引を2つ生成する。
// 冪等（何度実行しても同じ結果）。
//   DD-INDEX.md       進行中・保留（DDフォルダにあるもの全部＋アーカイブ済みの保留）
//   DD-INDEX-done.md  アーカイブ済みの完了・見送り
//
// .sh 版で Windows + Git Bash + 数百件で遅くなる問題への対応。
// 出力フォーマット・終了コード・コマンドライン引数・.dd-config の解釈は .sh 版を忠実に踏襲。
//
// 使い方（どのディレクトリから実行してもよい・CWD非依存）:
//   npx tsx scripts/dd-index-gen.ts
//   npx tsx scripts/dd-index-gen.ts --dd-dir doc/DD --archive-dir doc/archived/DD
//   npx tsx scripts/dd-index-gen.ts --next [DDK]   # 次の番号を表示するだけ

import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, basename, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

// --- プロジェクトルート解決と .dd-config 読み込み（CWD非依存） ---
// スクリプト自身の位置からルートを求める（想定配置: {ルート}/scripts/）。
const scriptDir = dirname(fileURLToPath(import.meta.url))
let projectRoot = dirname(scriptDir)
if (!existsSync(join(projectRoot, '.dd-config'))) {
  // scripts/ がルート直下にない配置向けフォールバック: 上方に .dd-config を探索
  let p = scriptDir
  for (;;) {
    if (existsSync(join(p, '.dd-config'))) {
      projectRoot = p
      break
    }
    const parent = dirname(p)
    if (parent === p) break
    p = parent
  }
}
process.chdir(projectRoot)

// .dd-config はシェル変数定義（KEY="value"）。必要な3キーだけ素朴にパースする
const config: Record<string, string> = {}
if (existsSync('.dd-config')) {
  for (const line of readFileSync('.dd-config', 'utf-8').split(/\r?\n/)) {
    const m = line.match(/^\s*(DD_DIR|ARCHIVE_DIR|DOC_DIR)\s*=\s*"?([^"#]*?)"?\s*(#.*)?$/)
    if (m && m[2].trim() !== '') config[m[1]] = m[2].trim()
  }
}

// --- Default paths（.dd-config が無い場合の既定値） ---
let ddDir = (config.DD_DIR ?? 'doc/DD').replace(/\/+$/, '')
let archiveDir = (config.ARCHIVE_DIR ?? 'doc/archived/DD').replace(/\/+$/, '')
// .dd-config なしで既定が外れている場合の救済: docs/ 配置を自動検出
if (!existsSync('.dd-config') && !existsSync(ddDir) && existsSync('docs/DD')) {
  ddDir = 'docs/DD'
  if (existsSync('docs/archived/DD')) archiveDir = 'docs/archived/DD'
}

// --- Parse arguments（引数が .dd-config より優先） ---
let nextSeries = ''
const argv = process.argv.slice(2)
for (let i = 0; i < argv.length; i++) {
  const a = argv[i]
  if (a === '--dd-dir') {
    ddDir = argv[++i]
  } else if (a === '--archive-dir') {
    archiveDir = argv[++i]
  } else if (a === '--next') {
    nextSeries = 'DD'
    if (argv[i + 1] !== undefined && !argv[i + 1].startsWith('--')) nextSeries = argv[++i].replace(/-$/, '')
    if (!/^DD[A-Z]*$/.test(nextSeries)) {
      console.error(`ERROR: 系列名は DD・DDK のように大文字で指定してください: ${nextSeries}`)
      process.exit(1)
    }
  } else {
    console.error(`Unknown option: ${a}`)
    process.exit(1)
  }
}

const indexFile = join(ddDir, 'DD-INDEX.md')
const doneFile = join(ddDir, 'DD-INDEX-done.md')

// --- Validate directories ---
if (!existsSync(ddDir)) {
  console.error(`ERROR: DDフォルダが見つかりません: ${ddDir}（基準: ${projectRoot}）`)
  console.error('  対処: プロジェクトルート直下に .dd-config を作成し、実パスを設定してください。例:')
  console.error('    DD_DIR="doc/DD"')
  console.error('    ARCHIVE_DIR="doc/archived/DD"')
  console.error('  （一時的な指定は --dd-dir / --archive-dir 引数でも可）')
  process.exit(1)
}

// --- 次の番号（--next）: 系列内の最大番号 + 1 を表示して終わる ---
// 進行中とアーカイブの両方を、本体と番号フォルダ（添付）の両方で数える
if (nextSeries !== '') {
  const re = new RegExp(`^${nextSeries}-([0-9]+)`)
  let max = 0
  for (const dir of [ddDir, archiveDir]) {
    if (!existsSync(dir)) continue
    for (const name of readdirSync(dir)) {
      const m = name.match(re)
      if (m) max = Math.max(max, Number(m[1]))
    }
  }
  console.log(`${nextSeries}-${String(max + 1).padStart(3, '0')}`)
  process.exit(0)
}

// --- Collect DD files ---
// 識別子付きDD（DDK-001 等）も拾う。.sh 版の glob `DD*-*.md` + `^DD[A-Z]*-[0-9]` 判定と
// 同一条件（DD-INDEX.md や番号を持たないファイルはこの判定で除外される）
const collectDdFiles = (dir: string): string[] => {
  if (!existsSync(dir)) return []
  return readdirSync(dir)
    .filter((f) => /^DD[A-Z]*-[0-9]/.test(f) && f.endsWith('.md'))
    .map((f) => join(dir, f))
}

const ddFiles = collectDdFiles(ddDir)
const archiveFiles = collectDdFiles(archiveDir)
const total = ddFiles.length + archiveFiles.length

// --- Extract metadata from each file ---
// active・hold … DD-INDEX.md ／ archived・dropped … DD-INDEX-done.md
type Section = 'active' | 'hold' | 'archived' | 'dropped'
type Entry = {
  section: Section
  ddNumber: string
  title: string
  status: string
  hosoku: string
  sortKey: number
}

const META_ROW = /^\| *(\d{4}-\d{2}-\d{2})[^\n]*$/m

const extractEntry = (filepath: string, location: 'active' | 'archived'): Entry => {
  const fname = basename(filepath, '.md')
  const sepIdx = fname.indexOf('_')
  const ddNumber = sepIdx > 0 ? fname.slice(0, sepIdx) : fname
  const title = sepIdx > 0 ? fname.slice(sepIdx + 1) : '(タイトルなし)'

  // ステータス・補足抽出: 先頭 12 行のメタデータテーブル行（| YYYY-MM-DD ... |）から
  // .sh 版の awk は FS='|' の $4 / $5 に相当（先頭の '|' により fields[0] が空になるため
  // fields[3] = ステータス、fields[4] = 補足。3列の旧ヘッダ表では補足は空）
  let status = 'N/A'
  let hosoku = ''
  try {
    const content = readFileSync(filepath, 'utf-8')
    const lines = content.split(/\r?\n/).slice(0, 12)
    for (const line of lines) {
      if (META_ROW.test(line)) {
        const fields = line.split('|').map((s) => s.trim())
        if (fields[3]) status = fields[3]
        if (fields[4]) hosoku = fields[4]
        break
      }
    }
  } catch {
    // ファイル読み込み失敗時は status = 'N/A' のまま
  }

  // セクション判定: 保留は配置に関わらず hold。見送りは、アーカイブ前なら hold、アーカイブ済みなら dropped
  let section: Section = location
  if (status.startsWith('保留')) section = 'hold'
  else if (status.startsWith('見送り')) section = location === 'archived' ? 'dropped' : 'hold'

  // ソートキー: DD番号から先頭のアルファベットプレフィックス（DD-、DD○-）を除去し、最初の数値部分
  // 例: 'DD-139-2' → '139', 'DD-099-10' → '099'
  const numericPart = ddNumber.replace(/^DD[A-Z]*-/, '').split('-')[0]
  const sortKey = Number(numericPart) || 0

  return { section, ddNumber, title, status, hosoku, sortKey }
}

const entries: Entry[] = [
  ...ddFiles.map((f) => extractEntry(f, 'active')),
  ...archiveFiles.map((f) => extractEntry(f, 'archived')),
]

// --- Build output ---
// ソート: sortKey 降順、同 sortKey 内では ddNumber の ASCII 昇順
// （ASCII では `-` (0x2D) < `_` (0x5F) なので、'DD-118-1' < 'DD-118' となり、
// 子 DD（DD-118-1）が親 DD（DD-118）より先に来る）
const sortFn = (a: Entry, b: Entry): number => {
  if (b.sortKey !== a.sortKey) return b.sortKey - a.sortKey
  return a.ddNumber < b.ddNumber ? -1 : a.ddNumber > b.ddNumber ? 1 : 0
}
const activeEntries = entries.filter((e) => e.section === 'active').sort(sortFn)
const holdEntries = entries.filter((e) => e.section === 'hold').sort(sortFn)
const archivedEntries = entries.filter((e) => e.section === 'archived').sort(sortFn)
const droppedEntries = entries.filter((e) => e.section === 'dropped').sort(sortFn)

const lines: string[] = []
lines.push('# DD 索引')
lines.push('')
lines.push('> `npx tsx scripts/dd-index-gen.ts` で自動生成。手動編集禁止。')
lines.push('>')
lines.push(
  `> アーカイブ済みの完了 ${archivedEntries.length}件・見送り ${droppedEntries.length}件は [DD-INDEX-done.md](DD-INDEX-done.md)（増え続けるので、全文を読まずに検索して使う）。`
)
lines.push('')

// 進行中
lines.push('## 進行中')
lines.push('')
lines.push('| DD | 件名 | ステータス | 補足 |')
lines.push('|----|------|-----------|------|')
for (const e of activeEntries) {
  lines.push(`| ${e.ddNumber} | ${e.title} | ${e.status} | ${e.hosoku} |`)
}
lines.push('')

// 保留・見送り（見送りがここに出るのは、まだアーカイブしていないものだけ）
lines.push('## 保留・見送り')
lines.push('')
lines.push('| DD | 件名 | ステータス | 理由 |')
lines.push('|----|------|-----------|------|')
for (const e of holdEntries) {
  lines.push(`| ${e.ddNumber} | ${e.title} | ${e.status} | ${e.hosoku} |`)
}
writeFileSync(indexFile, lines.join('\n') + '\n')

const done: string[] = []
done.push('# DD 索引（アーカイブ済み）')
done.push('')
done.push('> `npx tsx scripts/dd-index-gen.ts` で自動生成。手動編集禁止。進行中と保留は [DD-INDEX.md](DD-INDEX.md)。')
done.push('')

// 完了済み（「主な成果」は補足を優先し、無ければステータスを流用 = 旧運用の後方互換）
done.push('## 完了済み')
done.push('')
done.push('| DD | 件名 | 主な成果 |')
done.push('|----|------|---------|')
for (const e of archivedEntries) {
  done.push(`| ${e.ddNumber} | ${e.title} | ${e.hosoku || e.status} |`)
}
done.push('')

// 見送り（アーカイブ済み）
done.push('## 見送り')
done.push('')
done.push('| DD | 件名 | ステータス | 理由 |')
done.push('|----|------|-----------|------|')
for (const e of droppedEntries) {
  done.push(`| ${e.ddNumber} | ${e.title} | ${e.status} | ${e.hosoku} |`)
}
writeFileSync(doneFile, done.join('\n') + '\n')

console.log(
  `DD-INDEX.md updated: ${indexFile} + ${basename(doneFile)} (${total} 件: active=${activeEntries.length}, hold=${holdEntries.length}, archived=${archivedEntries.length}, dropped=${droppedEntries.length})`
)
```
