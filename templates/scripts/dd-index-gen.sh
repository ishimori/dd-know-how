#!/usr/bin/env bash
# =============================================================================
# dd-index-gen.sh — DD索引の全量再生成（高速版）と、次の番号の採番
#
# DDフォルダとアーカイブの全DDファイルからメタデータを抽出し、索引を2つ生成する。
# 冪等（何度実行しても同じ結果）。
#   DD-INDEX.md       進行中・保留（DDフォルダにあるもの全部＋アーカイブ済みの保留）
#   DD-INDEX-done.md  アーカイブ済みの完了・見送り
# 2つに分けるのは、完了済みが増え続け、進行中を見るだけでも全件を読むことになるため。
#
# 高速化: ファイルごとのサブプロセス起動を排除し、単一 awk で一括処理。
# 200ファイルでも1秒以内で完了する。
#
# 使い方:
#   bash scripts/dd-index-gen.sh          # どのディレクトリから実行してもよい（CWD非依存）
#   bash scripts/dd-index-gen.sh --dd-dir doc/DD --archive-dir doc/archived/DD
#   bash scripts/dd-index-gen.sh --next       # 次の番号を表示するだけ（例: DD-045。索引は書かない）
#   bash scripts/dd-index-gen.sh --next DDK   # 識別子付き系列の次の番号（例: DDK-012）
#
# パス設定はプロジェクトルート直下の .dd-config（DD_DIR / ARCHIVE_DIR）で行う。
# 本スクリプトは全プロジェクト共通の配布物 — プロジェクト固有の値をここに直接
# 書かないこと（dd-know-how からの上書き更新で消えるため）。
# =============================================================================

set -euo pipefail

# --- プロジェクトルート解決と .dd-config 読み込み（CWD非依存） ---
# スクリプト自身の位置からルートを求める（想定配置: {ルート}/scripts/）。
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
if [ ! -f "$PROJECT_ROOT/.dd-config" ]; then
    # scripts/ がルート直下にない配置向けフォールバック: 上方に .dd-config を探索
    _p="$SCRIPT_DIR"
    while [ -n "$_p" ] && [ "$_p" != "/" ] && [ "$_p" != "." ]; do
        if [ -f "$_p/.dd-config" ]; then PROJECT_ROOT="$_p"; break; fi
        _p="$(dirname "$_p")"
    done
fi
cd "$PROJECT_ROOT"

# .dd-config を安全に読む（source しない = 設定ファイル内の任意コード実行を防止）。
# KEY="value" / KEY=value 形式の行から、パスとして妥当な文字だけを1件抽出する。
dd_config_get() {  # dd_config_get KEY FILE
    [ -f "$2" ] || return 0
    sed -n "s|^[[:space:]]*${1}[[:space:]]*=[[:space:]]*\"\{0,1\}\([A-Za-z0-9 ._:/~-]*\)\"\{0,1\}[[:space:]]*\$|\1|p" "$2" 2>/dev/null | head -1
}
DD_DIR="$(dd_config_get DD_DIR .dd-config)"
ARCHIVE_DIR="$(dd_config_get ARCHIVE_DIR .dd-config)"

# --- Default paths（.dd-config が無い場合の既定値） ---
DD_DIR="${DD_DIR:-doc/DD}"
ARCHIVE_DIR="${ARCHIVE_DIR:-doc/archived/DD}"
DD_DIR="${DD_DIR%/}"; ARCHIVE_DIR="${ARCHIVE_DIR%/}"
# .dd-config なしで既定が外れている場合の救済: docs/ 配置を自動検出
if [ ! -f .dd-config ] && [ ! -d "$DD_DIR" ] && [ -d "docs/DD" ]; then
    DD_DIR="docs/DD"
    [ -d "docs/archived/DD" ] && ARCHIVE_DIR="docs/archived/DD"
fi

# --- Parse arguments ---
NEXT_SERIES=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dd-dir)      DD_DIR="$2"; shift 2 ;;
        --archive-dir) ARCHIVE_DIR="$2"; shift 2 ;;
        --next)
            NEXT_SERIES="DD"; shift
            if [[ $# -gt 0 && "$1" != --* ]]; then NEXT_SERIES="${1%-}"; shift; fi
            if ! [[ "$NEXT_SERIES" =~ ^DD[A-Z]*$ ]]; then
                echo "ERROR: 系列名は DD・DDK のように大文字で指定してください: $NEXT_SERIES" >&2
                exit 1
            fi
            ;;
        *)             echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

INDEX_FILE="$DD_DIR/DD-INDEX.md"
DONE_FILE="$DD_DIR/DD-INDEX-done.md"

# --- Validate directories ---
if [ ! -d "$DD_DIR" ]; then
    {
        echo "ERROR: DDフォルダが見つかりません: ${DD_DIR}（基準: ${PROJECT_ROOT}）"
        echo "  対処: プロジェクトルート直下に .dd-config を作成し、実パスを設定してください。例:"
        echo '    DD_DIR="doc/DD"'
        echo '    ARCHIVE_DIR="doc/archived/DD"'
        echo "  （一時的な指定は --dd-dir / --archive-dir 引数でも可）"
    } >&2
    exit 1
fi

# --- 次の番号（--next）: 系列内の最大番号 + 1 を表示して終わる ---
# 進行中とアーカイブの両方を数える。本体だけでなく番号フォルダ（添付）も数え、
# 本体が消えて添付だけ残った番号を使い回さない。
if [ -n "$NEXT_SERIES" ]; then
    max=0
    for f in "$DD_DIR/$NEXT_SERIES"-* "$ARCHIVE_DIR/$NEXT_SERIES"-*; do
        [[ "${f##*/}" =~ ^DD[A-Z]*-([0-9]+) ]] || continue
        n=$((10#${BASH_REMATCH[1]}))   # 10# がないと 008・009 を8進数と読んで落ちる
        if [ "$n" -gt "$max" ]; then max=$n; fi
    done
    printf '%s-%03d\n' "$NEXT_SERIES" $((max + 1))
    exit 0
fi

# --- Collect DD files ---
# 識別子付きDD（DDK-001 / DDI-001 等。複数人・並行セッション運用）を拾うため
# glob は `DD-*` ではなく `DD*-*` を使い、dd-health.sh と同じ `^DD[A-Z]*-[0-9]`
# 判定で絞る（DD-INDEX.md や番号を持たないファイルはこの判定で除外される）。
# ソートキー（下方の `^DD[A-Z]*-` 除去）はもともと接頭辞対応済みで、収集だけが未対応だった。
DD_FILES=()
for f in "$DD_DIR"/DD*-*.md; do
    [ -f "$f" ] || continue
    [[ "${f##*/}" =~ ^DD[A-Z]*-[0-9] ]] || continue   # basename は fork するため ${f##*/} を使う
    DD_FILES+=("$f")
done

ARCHIVE_FILES=()
if [ -d "$ARCHIVE_DIR" ]; then
    for f in "$ARCHIVE_DIR"/DD*-*.md; do
        [ -f "$f" ] || continue
        [[ "${f##*/}" =~ ^DD[A-Z]*-[0-9] ]] || continue
        ARCHIVE_FILES+=("$f")
    done
fi

TOTAL=$(( ${#DD_FILES[@]} + ${#ARCHIVE_FILES[@]} ))

# =============================================================================
# 高速メタデータ抽出: 単一 awk で全ファイルを一括処理
#
# 各ファイルの先頭12行だけ読み、以下を抽出:
# NOTE: 6行では足りない。標準テンプレート（templates/dd_template.md）は冒頭に
#       HTMLコメント2行を置くため、メタデータ表の値行は8行目に来る。6行で切ると
#       ステータス・補足が取れず、索引が "N/A" になる（利用先で実際に発生し、
#       配布物をローカルで head -8 に改変して凌いでいた＝更新で消える運用事故）。
#       12行はテンプレート更新で前置きが1〜2行増えても耐える余裕を見た値。
#   - DD番号・タイトル: ファイル名から取得
#   - ステータス・補足: メタデータテーブル行（日付で始まるパイプ区切り行）の
#     4番目・5番目のフィールドから取得（3列の旧ヘッダ表では補足は空）
#
# 出力形式: section\tDD番号\tタイトル\tステータス\tソートキー\t補足
#   section: active（進行中） / hold（保留、アーカイブ前の見送り） … DD-INDEX.md
#            archived（完了済み） / dropped（アーカイブ済みの見送り） … DD-INDEX-done.md
#   補足は空になりうるため必ず最終フィールドに置く（bash の read はタブを IFS 空白
#   として扱い、連続タブ＝中間の空フィールドを潰して列ズレを起こすため）
# =============================================================================

ENTRIES_TMP=$(mktemp)
trap 'rm -f "$ENTRIES_TMP"' EXIT

# head -12 を全ファイルに一括実行し、awk で解析
# head の出力形式: "==> filepath <==" + 内容行
# NOTE: head は1回の呼び出しに複数ファイルを渡したときだけ "==> file <==" ヘッダーを
# 出す。DD側とアーカイブ側を別々に head すると、片側が1件のときヘッダーが出ず
# そのファイルが索引から漏れる（実測: アーカイブ1件が archived=0 になる）。
# 必ず1回の呼び出しにまとめる（合計1件のケースは後段のフォールバックが処理）。
# Bash 3.2 + `set -u` では空配列の `"${array[@]}"` 展開が unbound variable になる。
# アーカイブ0件の場合は空配列をコマンド引数へ展開しない。
{
    if [ "${#DD_FILES[@]}" -gt 0 ] && [ "${#ARCHIVE_FILES[@]}" -gt 0 ]; then
        head -12 "${DD_FILES[@]}" "${ARCHIVE_FILES[@]}" 2>/dev/null
    elif [ "${#DD_FILES[@]}" -gt 0 ]; then
        head -12 "${DD_FILES[@]}" 2>/dev/null
    elif [ "${#ARCHIVE_FILES[@]}" -gt 0 ]; then
        head -12 "${ARCHIVE_FILES[@]}" 2>/dev/null
    fi
} | awk -v ad="$ARCHIVE_DIR" '
# head -12 の出力を解析
# 単一ファイルの場合 "==> ... <==" ヘッダーが出ないため、事前に判定が必要
# → 呼び出し元で head に複数ファイルを渡すか、1ファイルでもヘッダーを出すようにする

BEGIN {
    FS = "|"
    filepath = ""
    status = "N/A"
    hosoku = ""
}

# ファイルヘッダー行
/^==> .* <==/ {
    # 前のファイルを出力
    if (filepath != "") {
        output_entry()
    }
    # 新しいファイルのパスを抽出
    gsub(/^==> /, "")
    gsub(/ <==.*/, "")
    filepath = $0
    status = "N/A"
    hosoku = ""
    next
}

# メタデータテーブル行（日付で始まるパイプ区切り）
/^\| *[0-9]{4}-[0-9]{2}-[0-9]{2}/ {
    if (status == "N/A") {
        # 4番目のフィールド = ステータス、5番目 = 補足（3列の旧ヘッダ表では空）
        s = $4
        gsub(/^ +| +$/, "", s)
        if (s != "") status = s
        h = $5
        gsub(/^ +| +$/, "", h)
        if (h != "") hosoku = h
    }
}

function output_entry() {
    # ファイル名からDD番号とタイトルを抽出
    fname = filepath
    # パスからファイル名部分だけ取得
    n = split(fname, parts, "/")
    basename = parts[n]
    # .md を除去
    sub(/\.md$/, "", basename)

    # DD番号とタイトルを分離
    idx = index(basename, "_")
    if (idx > 0) {
        dd_number = substr(basename, 1, idx - 1)
        title = substr(basename, idx + 1)
    } else {
        dd_number = basename
        title = "(タイトルなし)"
    }

    # ソートキー: DD-NNN → NNN の数値部分
    sort_key = dd_number
    gsub(/^DD[A-Z]*-/, "", sort_key)
    sub(/-.*/, "", sort_key)

    # セクション判定:
    #   archived: ARCHIVE_DIR 配下（前方一致）または archived?/ をパスに含む
    #             （固定正規表現 archived/ だけだと doc/DD/archive/ 等の配置で漏れる）
    #   hold:     ステータスが 保留 で始まる（配置に関わらず優先）、またはアーカイブ前の 見送り
    #   dropped:  アーカイブ済みの 見送り
    section = "active"
    if ((ad != "" && index(filepath, ad "/") == 1) || filepath ~ /archived?\//)
        section = "archived"
    if (index(status, "保留") == 1)
        section = "hold"
    else if (index(status, "見送り") == 1)
        section = (section == "archived") ? "dropped" : "hold"

    printf "%s\t%s\t%s\t%s\t%s\t%s\n", section, dd_number, title, status, sort_key, hosoku
}

END {
    if (filepath != "") {
        output_entry()
    }
}
' > "$ENTRIES_TMP"

# --- 単一ファイルの場合のフォールバック ---
# head -12 が1ファイルだけだとヘッダーを出さないため、結果が空になる
if [ "$TOTAL" -eq 1 ] && [ ! -s "$ENTRIES_TMP" ]; then
    SINGLE_FILE=""
    if [ ${#DD_FILES[@]} -gt 0 ]; then
        SINGLE_FILE="${DD_FILES[0]}"
        LOCATION="active"
    else
        SINGLE_FILE="${ARCHIVE_FILES[0]}"
        LOCATION="archived"
    fi

    BASENAME=$(basename "$SINGLE_FILE" .md)
    if [[ "$BASENAME" == *_* ]]; then
        DD_NUM="${BASENAME%%_*}"
        TITLE="${BASENAME#*_}"
    else
        DD_NUM="$BASENAME"
        TITLE="(タイトルなし)"
    fi

    META_LINE=$(head -12 "$SINGLE_FILE" | grep -E '^\| *[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1 || true)
    STATUS=$(printf '%s' "$META_LINE" | awk -F'|' '{gsub(/^ +| +$/, "", $4); print $4}')
    HOSOKU=$(printf '%s' "$META_LINE" | awk -F'|' '{gsub(/^ +| +$/, "", $5); print $5}')
    [ -z "$STATUS" ] && STATUS="N/A"

    SECTION="$LOCATION"
    case "$STATUS" in
        保留*)   SECTION="hold" ;;
        見送り*) if [ "$LOCATION" = "archived" ]; then SECTION="dropped"; else SECTION="hold"; fi ;;
    esac

    SORT_KEY=$(echo "$DD_NUM" | sed 's/^DD[A-Z]*-//; s/-.*//')
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$SECTION" "$DD_NUM" "$TITLE" "$STATUS" "$SORT_KEY" "$HOSOKU" > "$ENTRIES_TMP"
fi

# --- 並べ替えと件数 ---
# ソートキー降順。節ごとに grep・sort を呼ぶと fork が増えて遅くなる（Windows の Git Bash）ため、
# 外部コマンドは最初の sort 1回だけにし、以後は bash の組み込みだけで振り分ける。
sort -t$'\t' -k5,5nr -o "$ENTRIES_TMP" "$ENTRIES_TMP"
active_count=0; hold_count=0; archived_count=0; dropped_count=0
while IFS=$'\t' read -r section _; do
    case "$section" in
        active)   active_count=$((active_count + 1)) ;;
        hold)     hold_count=$((hold_count + 1)) ;;
        archived) archived_count=$((archived_count + 1)) ;;
        dropped)  dropped_count=$((dropped_count + 1)) ;;
    esac
done < "$ENTRIES_TMP"

print_rows() {  # print_rows 節 — その節の行を表にして出す
    local section dd_number title status hosoku
    while IFS=$'\t' read -r section dd_number title status _ hosoku; do
        [ "$section" = "$1" ] || continue
        case "$1" in
            active|hold|dropped) printf '| %s | %s | %s | %s |\n' "$dd_number" "$title" "$status" "$hosoku" ;;
            # 完了済みは補足欄（4列ヘッダ表の4列目）を優先し、無ければステータス欄を
            # 流用する（旧運用「完了時ステータスに成果要約を書く」の後方互換）
            *) printf '| %s | %s | %s |\n' "$dd_number" "$title" "${hosoku:-$status}" ;;
        esac
    done < "$ENTRIES_TMP"
}

# --- Generate DD-INDEX.md ---
{
    echo "# DD 索引"
    echo ""
    echo "> \`bash scripts/dd-index-gen.sh\` で自動生成。手動編集禁止。"
    echo ">"
    echo "> アーカイブ済みの完了 ${archived_count}件・見送り ${dropped_count}件は [DD-INDEX-done.md](DD-INDEX-done.md)（増え続けるので、全文を読まずに検索して使う）。"
    echo ""
    echo "## 進行中"
    echo ""
    echo "| DD | 件名 | ステータス | 補足 |"
    echo "|----|------|-----------|------|"
    print_rows active
    echo ""
    # 見送りがここに出るのは、まだアーカイブしていないものだけ
    echo "## 保留・見送り"
    echo ""
    echo "| DD | 件名 | ステータス | 理由 |"
    echo "|----|------|-----------|------|"
    print_rows hold
} > "$INDEX_FILE"

# --- Generate DD-INDEX-done.md ---
{
    echo "# DD 索引（アーカイブ済み）"
    echo ""
    echo "> \`bash scripts/dd-index-gen.sh\` で自動生成。手動編集禁止。進行中と保留は [DD-INDEX.md](DD-INDEX.md)。"
    echo ""
    echo "## 完了済み"
    echo ""
    echo "| DD | 件名 | 主な成果 |"
    echo "|----|------|---------|"
    print_rows archived
    echo ""
    # 索引は検索で1行だけ取り出して使うので、完了と見分けられるようステータス列を残す
    echo "## 見送り"
    echo ""
    echo "| DD | 件名 | ステータス | 理由 |"
    echo "|----|------|-----------|------|"
    print_rows dropped
} > "$DONE_FILE"

# --- Report ---
echo "DD-INDEX.md updated: $INDEX_FILE + ${DONE_FILE##*/} ($TOTAL 件: active=$active_count, hold=$hold_count, archived=$archived_count, dropped=$dropped_count)"
