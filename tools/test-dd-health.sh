#!/usr/bin/env bash
# Health checks for a disposable sample. Run with bash tools/test-dd-health.sh.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sample="$(mktemp -d)"
file="$sample/DD-001_sample.md"
trap 'rm -f -- "$file"; rmdir -- "$sample"' EXIT
health() {
    bash "$root/templates/scripts/dd-health.sh" --dd-dir "$sample" --archive-dir "$sample/archived" --dd 1 "$@"
}
fixture() {
    printf '%s\n' '# DD-001' '| 2026-01-01 | 2026-01-01 | 進行中 | |' "$@" > "$file"
}
criteria='## 受け入れ基準
| 1 | 保存した値が再表示される | 再読込 |'
tasks='## タスク一覧
### Phase 1'

fixture "$criteria" "$tasks" '- [ ] 🔬 save.test → 値が一致'
result=$(health --new --strict)
[[ $result != *'検証の記載を確認'* && $result != *'200行'* ]]

# Form and size are hints, not a reason to reject a combined test.
fixture "$criteria" "$tasks" '- [x] 保存' '### Phase 2' '- [ ] 機械検証 保存後に再読込'
n=$(wc -l < "$file")
for ((i=n; i<200; i++)); do echo; done >> "$file"
result=$(health --strict)
[[ $result == *'検証の記載を確認: Phase 1。'* && $result != *'本文 200行'* ]]
echo >> "$file"
result=$(health --strict)
[[ $result == *'本文 201行'* ]]

fixture "$criteria" "$tasks" '- [x] 実装' '### 完了前チェック' '- [ ] 🔬 対象テスト'
result=$(health --strict)
[[ $result == *'検証の記載を確認: Phase 1。'* ]]
: > "$file"
if health --new --strict >/dev/null 2>&1; then exit 1; fi

# Missing criteria in new DDs and empty examples still need attention.
fixture "$tasks"
result=$(health --new)
[[ $result == *'⚠️'* ]]
if health --new --strict >/dev/null; then exit 1; fi
health --strict >/dev/null
fixture '## 受け入れ基準' '| 1 | （例: 保存） | 再読込 |'
if health --strict >/dev/null; then exit 1; fi
printf '%s\n' 'dd-health sample OK'
