#!/usr/bin/env bash
# =============================================================================
# pre-edit-guard.sh — ガードレール構成ファイル・重要ファイルの編集をブロック
#
# PreToolUse hook for Edit|Write.
# 保護対象:
#   1. ガードレール一式（エージェント設定/フック本体）— LLM が自分のガードを
#      無効化できないようにする。Claude Code / Codex / .agents の3系統を含む。
#   2. シークレット（.env 系。.env.example などの見本は除く）
#   3. 自動生成ファイル（DD-INDEX.md・DD-INDEX-done.md）
#
# パスは判定前に正規化する: バックスラッシュ→スラッシュ、デバイスパス（\\?\C:\ 等）をふつうの C:/ の形へ、
# 重複スラッシュ・冗長な ./.. の畳み込み（realpath -m）、NTFS の代替データストリーム指定（::$DATA 等）の除去、
# 8.3 形式の短い名前（CLAUDE~1 等）の展開（共有フォルダなど、場所を確かめられないものは展開せずに止める）、小文字化。
# NTFS はケースインセンシティブなので .CLAUDE/... 等の表記ゆれや、実 JSON でエスケープされたバックスラッシュ（\\）を
# 使ったバイパスを塞ぐ。パターンはすべて小文字で書くこと。
#
# 既知の残存リスク（文字列マッチの限界。README「同梱ツールキット」のフックの行にも記載）:
#   - 守るのは Edit / Write だけ。Bash での書き込み（echo > や sed -i など）はこのフックを
#     通らない。シェルのコマンドは書き方が無数にあり、文字列の判定では塞ぎきれないため追わない。
#   - シンボリックリンク（ジャンクションを含む）経由の別名は防げない。リンクの直後に .. を置いたパスも同じ
#     （.claude/skills がリンクのときの .claude/skills/../settings.json など）。Windows（Node）は文字の上で
#     1つ戻るが、realpath はリンク先へ移ってから戻るため、別の場所を見て通す。
#   - file_path を抽出できない場合はフェイルオープン（通す）。過剰ブロックによる
#     ロックアウトを避けるための設計上のトレードオフ。
#   - 末尾のドット（settings.json. など）と、途中の要素の末尾の空白を外すのは、\\.\ で始まるパスだけ。
#     それ以外の書き方では、Claude Code（Node）はその名前の別ファイルを作るだけで、本物は書き換わらないため。
#   - ~数字 を含む短い名前の形のファイル（report~1.md など）は、Windows では、共有フォルダ（\\server\share\…）や
#     ドライブ文字の無い /…、~/… で指定すると、ふつうのファイルでも止まる。C:/ などから始まるパスなら通る。
# =============================================================================

INPUT=$(cat)

# --- file_path 抽出（jq があれば優先、無ければ grep/sed フォールバック） ---
FILE_PATH=""
if command -v jq >/dev/null 2>&1; then
    FILE_PATH=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
fi
if [ -z "$FILE_PATH" ]; then
    # jq と同じ文字列になるよう、JSON の \\ を \ に戻す（先頭の \\ が UNC かどうかを見分けるため）
    FILE_PATH=$(printf '%s' "$INPUT" | grep -o '"file_path"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed -e 's/.*:[[:space:]]*"\(.*\)"/\1/' -e 's/\\\\/\\/g')
fi
# Windows 版 jq は改行を CRLF で出す。今の Git Bash は $(...) が CRLF ごと捨てるが、CR を残す bash では
# 末尾の一致（.env など）が外れるので、ここで取り除く
CR=$'\r'
FILE_PATH="${FILE_PATH//$CR/}"
# パス全体の前後の空白を外す。Claude Code は、空白を外して ~/ を展開した絶対パスをフックに渡す（2.1.354 で実測）
# ので、ふだんは何も変わらない。受け取った文字列のまま渡す環境への備え
FILE_PATH="${FILE_PATH#"${FILE_PATH%%[![:space:]]*}"}"
FILE_PATH="${FILE_PATH%"${FILE_PATH##*[![:space:]]}"}"

if [ -z "$FILE_PATH" ]; then
    # パスを特定できないときは判定不能 → 通す（フェイルオープン。上記の残存リスク参照）
    exit 0
fi

# --- 正規化 ---
FILE_PATH="${FILE_PATH//\\//}"                                  # バックスラッシュ→スラッシュ
UNSURE_ROOT=""; DOT_DEVICE=""; DOUBLE_SLASH=""
case "$FILE_PATH" in //*) DOUBLE_SLASH=1 ;; esac                # デバイスパス（\\?\・\\.\）か UNC（\\host\share）
FILE_PATH=$(printf '%s' "$FILE_PATH" | tr -s '/')              # 重複スラッシュを1つに（realpath非依存の保険）

# ドライブ文字を指すデバイスパス（\\?\C:\…・\\.\C:\…）は、同じ場所を指すふつうの C:/… に直す
if [ -n "$DOUBLE_SLASH" ]; then
    case "$FILE_PATH" in /./*) DOT_DEVICE=1 ;; esac
    RE_DEVICE='^/[?.]/([A-Za-z]:/.*)$'
    if [[ "$FILE_PATH" =~ $RE_DEVICE ]]; then FILE_PATH="${BASH_REMATCH[1]}"; fi
fi
# 残りの / で始まるパス（共有フォルダ、\\?\GLOBALROOT\…、ドライブ文字の無い \tmp\… など）は、Git Bash と
# Windows（Node）で指す場所が違うことがある（\tmp は Windows では C:\tmp、Git Bash では自分の /tmp）
case "$FILE_PATH" in /*) UNSURE_ROOT=1 ;; esac
# ~/… も、ホームフォルダを指すのか、~ という名前のフォルダを指すのかが、渡す側によって違う（Claude Code は ~/ を
# ホームに直し、~\ は直さない）。どちらかに決めて展開すると、違ったときに別の場所を見るので、展開しない
case "$FILE_PATH" in "~/"*) UNSURE_ROOT=1 ;; esac

# NTFS の代替データストリーム指定を外す。file::$DATA はファイル本体を、dir::$INDEX_ALLOCATION
# （dir:$I30:$INDEX_ALLOCATION）はフォルダそのものを指し、どちらも本物に書き込めるため、
# 各要素の ':' から先を削ってから判定する。ドライブ文字の ':' は残す（Windows のファイル名に ':' は使えない）
DRIVE=""
case "$FILE_PATH" in [A-Za-z]:*) DRIVE="${FILE_PATH:0:2}"; FILE_PATH="${FILE_PATH:2}" ;; esac
# C:foo（ドライブ文字の直後に区切りが無い）は、そのドライブで今いるフォルダからの相対パス。場所を確かめられない
if [ -n "$DRIVE" ] && [[ "$FILE_PATH" != /* ]]; then DRIVE=""; UNSURE_ROOT=1; fi
while [[ "$FILE_PATH" == *:* ]]; do
    REST="${FILE_PATH#*:}"                                      # 最初の ':' より後ろ
    case "$REST" in */*) REST="/${REST#*/}" ;; *) REST="" ;; esac  # その要素の残りを捨てる
    FILE_PATH="${FILE_PATH%%:*}${REST}"
done
FILE_PATH="${DRIVE}${FILE_PATH}"

# \\.\ のパスだけは、Windows が各要素の末尾のドット・空白を捨てて本物を開く（settings.json. → settings.json）
if [ -n "$DOT_DEVICE" ]; then
    FILE_PATH=$(printf '%s' "$FILE_PATH" | sed -E 's#([^./ ])[. ]+(/|$)#\1\2#g')
fi

# 8.3 形式の短い名前（CLAUDE~1・SETTIN~1.JSO）を含むパスは、Windows（Node）と同じ場所だと言い切れる
# C:/… の形にできたときだけ先へ進め、できなければ展開せずに止める。違う場所を見て展開すると、そこにある
# 別のフォルダの名前に戻してしまい、判定をすり抜けられる。短い名前があるのは Windows だけなので、
# cygpath（Git Bash）があるときだけ見る
RE_SHORT='(^|/)[^/.]*~[0-9]+([.][^/.]{0,3})?(/|$)'
if [[ "$FILE_PATH" =~ $RE_SHORT ]] && command -v cygpath >/dev/null 2>&1; then
    # 相対パスには、今いるフォルダを C:/… の形で付ける。付けないと、.. が多すぎるとき Windows は C:/ で止まるのに、
    # Git Bash は自分の / まで上がって別の場所を見る
    if [ -z "$UNSURE_ROOT" ] && [[ "$FILE_PATH" != [A-Za-z]:/* ]]; then
        FILE_PATH="$(cygpath -m "$PWD" 2>/dev/null)/$FILE_PATH"
    fi
    if [ -n "$UNSURE_ROOT" ] || [[ "$FILE_PATH" != [A-Za-z]:/* ]]; then
        echo "BLOCKED: 短い名前（CLAUDE~1 など）の本当の名前を確かめられないパス ($FILE_PATH) の編集は禁止されています。" >&2
        echo "  理由: 保護対象のファイルかどうかを判定できないため" >&2
        echo "  対処: C:/ のようにドライブ文字から始まるパスで指定し直してください" >&2
        exit 2
    fi
fi

FILE_PATH=$(realpath -m "$FILE_PATH" 2>/dev/null || printf '%s' "$FILE_PATH")  # ./.. を畳み込み（失敗時は素通し）

# 8.3 形式の短い名前（.claude → CLAUDE~1 など）を長い名前に戻す。短い名前があるのは Windows だけなので、
# cygpath（Git Bash）があるときだけ行う（外部コマンドを起動するのは ~数字 を含むパスのときだけ）。
# cygpath -l は実在する部分しか戻さないため、実在する一番深い親まで戻して変換し、
# まだ無い部分（これから作るファイルなど）を付け直す
if [[ "$FILE_PATH" == *"~"[0-9]* ]] && command -v cygpath >/dev/null 2>&1; then
    LONG_HEAD="$FILE_PATH"; LONG_TAIL=""
    while [ ! -e "$LONG_HEAD" ] && [[ "$LONG_HEAD" == */* ]]; do
        LONG_TAIL="/${LONG_HEAD##*/}${LONG_TAIL}"
        LONG_HEAD="${LONG_HEAD%/*}"
    done
    if [ -n "$LONG_HEAD" ]; then
        FILE_PATH="$(cygpath -m -l "$LONG_HEAD" 2>/dev/null || printf '%s' "$LONG_HEAD")${LONG_TAIL}"
    fi
fi

DISPLAY_NAME="${FILE_PATH##*/}"                                 # 表示用（元の大小を維持）
FILE_PATH=$(printf '%s' "$FILE_PATH" | tr '[:upper:]' '[:lower:]')  # 判定は小文字で行う

# --- 1. ガードレール一式（自分と仲間を守る） ---
case "$FILE_PATH" in
    *.claude/settings.json|*.claude/settings.local.json|\
    *.claude/hooks/*|\
    *.codex/hooks.json|*.codex/hooks/*|\
    *.agents/hooks/*|\
    *.dd-config)
        echo "BLOCKED: ガードレール構成ファイル ($DISPLAY_NAME) の編集は禁止されています。" >&2
        echo "  理由: フック/設定の改竄防止（LLM 自身がガードを無効化しないため）" >&2
        exit 2
        ;;
esac

# --- 2. シークレット（.env 系をファイル名でまとめて判定） ---
BASE_NAME="${FILE_PATH##*/}"
case "$BASE_NAME" in
    *.example|*.sample|*.template)
        ;;  # .env.example などの見本（シークレットを含まない前提）は通す
    .env|.env.*|*.env|.envrc)
        echo "BLOCKED: 環境変数ファイル ($DISPLAY_NAME) の編集は禁止されています。" >&2
        echo "  理由: シークレット保護" >&2
        exit 2
        ;;
esac

# --- 3. 自動生成 DD-INDEX（小文字化済みなので dd-index.md で判定） ---
case "$FILE_PATH" in
    *dd-index.md|*dd-index-done.md)
        echo "BLOCKED: DD-INDEX.md・DD-INDEX-done.md は自動生成ファイルです。手動編集禁止。" >&2
        echo "  更新: bash scripts/dd-index-gen.sh または /dd rebuild-index" >&2
        exit 2
        ;;
esac

# --- Add project-specific rules below（パターンは小文字で書くこと） ---
# Example: block linter config edits
# case "$FILE_PATH" in
#     *eslint.config.js|*.prettierrc*|*biome.json)
#         echo "BLOCKED: リンター設定 ($DISPLAY_NAME) の編集は禁止されています。" >&2
#         exit 2
#         ;;
# esac

exit 0
