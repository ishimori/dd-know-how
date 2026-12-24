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
# パスは判定前に正規化する: バックスラッシュ→スラッシュ、デバイスパス（\\?\C:\ 等）と管理共有
# （\\localhost\C$\ 等）をふつうの C:/ の形へ、重複スラッシュ・冗長な ./.. の畳み込み（realpath -m）、
# NTFS の代替データストリーム指定（::$DATA 等）の除去、8.3 形式の短い名前（CLAUDE~1 等）の展開
# （C:/ などで始まらず、展開もできないものは止める）、小文字化。NTFS はケースインセンシティブなので
# .CLAUDE/... 等の表記ゆれや、実 JSON でエスケープされたバックスラッシュ（\\）を
# 使ったバイパスを塞ぐ。パターンはすべて小文字で書くこと。
#
# 既知の残存リスク（文字列マッチの限界。README「同梱ツールキット」のフックの行にも記載）:
#   - 守るのは Edit / Write だけ。Bash での書き込み（echo > や sed -i など）はこのフックを
#     通らない。シェルのコマンドは書き方が無数にあり、文字列の判定では塞ぎきれないため追わない。
#   - シンボリックリンク経由の別名は防げない。
#   - file_path を抽出できない場合はフェイルオープン（通す）。過剰ブロックによる
#     ロックアウトを避けるための設計上のトレードオフ。
#   - 末尾のドット・空白（settings.json. など）を外すのは、\\.\ で始まるパスだけ。それ以外の書き方では、
#     Claude Code（Node）はその名前の別ファイルを作るだけで、本物は書き換わらないため。
#   - ~数字 を含む短い名前の形のファイル（report~1.md など）は、Windows では、共有フォルダ（\\server\share\…）・
#     デバイスパス・ドライブ文字の無い /… で指定すると、ふつうのファイルでも止まる。C:/ などから始まるパスなら通る。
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

if [ -z "$FILE_PATH" ]; then
    # パスを特定できないときは判定不能 → 通す（フェイルオープン。上記の残存リスク参照）
    exit 0
fi

# --- 正規化 ---
FILE_PATH="${FILE_PATH//\\//}"                                  # バックスラッシュ→スラッシュ
SPECIAL_HEAD=""; DOT_DEVICE=""
case "$FILE_PATH" in //*) SPECIAL_HEAD=1 ;; esac                # デバイスパス（\\?\・\\.\）か UNC（\\host\share）
FILE_PATH=$(printf '%s' "$FILE_PATH" | tr -s '/')              # 重複スラッシュを1つに（realpath非依存の保険）

# デバイスパスと管理共有は、ふつうの X:/ の形に直す。先頭の形が違うままだと、下の短い名前の展開が
# 実在するフォルダを見つけられない（ここから先、先頭のスラッシュは1つ）
if [ -n "$SPECIAL_HEAD" ]; then
    case "$FILE_PATH" in /./*) DOT_DEVICE=1 ;; esac
    RE_UNC='^/[?.]/[Uu][Nn][Cc](/.*)$'                          # \\?\UNC\host\share → \\host\share
    RE_DEVICE='^/[?.]/([A-Za-z]):(/.*)$'                        # \\?\C:\…・\\.\C:\…
    RE_ADMIN='^/[^/]+/([A-Za-z])[$](/.*)$'                      # \\localhost\C$\…
    if [[ "$FILE_PATH" =~ $RE_UNC ]]; then FILE_PATH="${BASH_REMATCH[1]}"; fi
    if [[ "$FILE_PATH" =~ $RE_DEVICE ]] || [[ "$FILE_PATH" =~ $RE_ADMIN ]]; then
        FILE_PATH="${BASH_REMATCH[1]}:${BASH_REMATCH[2]}"
    fi
fi
# ドライブ文字の無い \tmp\… も特別扱いにする。Windows では今のドライブの直下を指すが、Git Bash は自分の
# /tmp や /dev と読み、cygpath が別の場所の C:/… に変えてしまう。変換後の形では見分けられない
case "$FILE_PATH" in /*) SPECIAL_HEAD=1 ;; esac

# NTFS の代替データストリーム指定を外す。file::$DATA はファイル本体を、dir::$INDEX_ALLOCATION
# （dir:$I30:$INDEX_ALLOCATION）はフォルダそのものを指し、どちらも本物に書き込めるため、
# 各要素の ':' から先を削ってから判定する。ドライブ文字の ':' は残す（Windows のファイル名に ':' は使えない）
DRIVE=""
case "$FILE_PATH" in [A-Za-z]:*) DRIVE="${FILE_PATH:0:2}"; FILE_PATH="${FILE_PATH:2}" ;; esac
# C:foo（ドライブ文字の直後に区切りが無い）は、今いるフォルダからの相対パス
if [ -n "$DRIVE" ] && [[ "$FILE_PATH" != /* ]]; then DRIVE=""; SPECIAL_HEAD=1; fi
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
    # 展開しても短い名前の形（CLAUDE~1・SETTIN~1.JSO）が残り、ふつうの X:/ のパスでもなければ、
    # 本当の名前が分からず判定できないので止める（共有フォルダ、\\?\GLOBALROOT\…、ドライブ文字の無い \repo\… など）。
    # ふつうの X:/ のパスに残るのは、もともと ~数字 を含む名前か、まだ無いファイルなので通す
    RE_SHORT='(^|/)[^/.]*~[0-9]+([.][^/.]{0,3})?(/|$)'
    if [[ "$FILE_PATH" =~ $RE_SHORT ]] && { [ -n "$SPECIAL_HEAD" ] || [[ "$FILE_PATH" != [A-Za-z]:/* ]]; }; then
        echo "BLOCKED: 短い名前（CLAUDE~1 など）を元の名前に戻せないパス ($FILE_PATH) の編集は禁止されています。" >&2
        echo "  理由: 保護対象のファイルかどうかを判定できないため" >&2
        echo "  対処: C:/ のようにドライブ文字から始まる、省略しない名前のパスで指定し直してください" >&2
        exit 2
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
