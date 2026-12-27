# DD-Know-How の開発

ここは DD の手法・スキル・テンプレートを配布するリポジトリ。Claude Code は `CLAUDE.md` の `@AGENTS.md` から、この正本を読む。

## 配布元での作業

- このリポジトリ自身の開発では **DD を起票しない**。作業計画と進捗はセッション内で管理する。変更と理由は `CHANGELOG.md` の未リリース欄とコミットに残す。
- 既存の導入先に反映してもらう変更は `doc/UPGRADE-NOTICE.md` に対象・手順・確認方法を書く。導入方法が変わるときは `IMPORT.md` とセットアップスキルも合わせる。
- 正本は `.claude/skills/`。編集後に `bash tools/skills-sync.sh` で `.agents/skills/` を生成し、`bash tools/skills-sync.sh --check` で一致を確かめる。ミラーは直接編集しない。
- 変更した範囲を検証し、`git diff --check` で差分を確認する。コミット時は対象ファイルを指定する。

## 導入先との区別

- `templates/AGENTS.md.snippet` と DD スキルは導入先向け。導入先では各プロジェクトの DD 運用に従う。配布元のこのファイルをコピーしない。
- 導入・更新・動作は一時的なサンプルプロジェクトで確かめる。配布元に `.dd-config`・DD 本体・索引を作らず、実際の導入先にも検証のための変更を加えない。
- 更新レポートは `bash tools/dd-update-core.sh --target <サンプルのパス>` で確認する。差分の報告にとどめ、導入先の独自設定を自動で上書きしない。
