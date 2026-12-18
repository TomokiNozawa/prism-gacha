#!/usr/bin/env bash
# Prismaera 公開前チェックの入口 (ローカル: Windows Git Bash / CI: GitHub Actions ubuntu-latest 共通)
#
#   bash scripts/check.sh
#
# 走らせるもの (途中で止めず全部走らせ、 最後に失敗の一覧を出す):
#   1. scripts/check_repo_rules.py            exit≠0 → 失敗 (BLOCKER)。 警告は表示だけ
#   2. scripts/check_prompt_rules.py 全件      許可リスト (scripts/check_prompt_rules.baseline.txt) に無い新しい違反 → 失敗
#   3. scripts/check_pool_consistency.py      exit 1 → 失敗 / exit 2 → 警告 (表示だけ)
#
# CI では環境変数 CHECK_BASE_REF (push 前のコミット) を渡す → check_repo_rules.py が commit 時点前提のルールを
# 「CHECK_BASE_REF と HEAD の比較」 に切り替える (詳細は check_repo_rules.py 冒頭の CI モード)。
# ローカルで CHECK_BASE_REF を付けなければ pre-commit と同じ検査になる。
#
# Exit: 0 = 全部合格 (警告のみ含む) / 1 = 1つ以上失敗 (Python が見つからない時も 1。 黙ってスキップしない)

set -u

cd "$(dirname "$0")/.." || { echo "[check] ❌ リポジトリ直下に移動できない"; exit 1; }

export PYTHONIOENCODING=utf-8
export PYTHONUTF8=1

# Python 探索: python3 → python → py。 Windows の WindowsApps スタブ (実体なし) を避けるため、 実際に起動できるかで判定
PY_CMD=""
for cand in python3 python py; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)" >/dev/null 2>&1; then
    PY_CMD="$cand"
    break
  fi
done
if [ -z "$PY_CMD" ]; then
  echo "[check] ❌ Python 3.8+ が見つからない (python3 / python / py を探した)。 検査を実行できないので失敗扱い"
  exit 1
fi
echo "[check] Python: $PY_CMD ($("$PY_CMD" -c 'import sys; print(sys.version.split()[0])'))"
if [ -n "${CHECK_BASE_REF:-}" ]; then
  echo "[check] CI モード: CHECK_BASE_REF=${CHECK_BASE_REF}"
fi

FAILED=()
WARNED=()

section() {
  echo ""
  echo "=================================================================="
  echo "[check] $1"
  echo "=================================================================="
}

# 1. 構造ルール全般 (BLOCKER で exit 1)
section "1/3 check_repo_rules.py"
RC=0
"$PY_CMD" scripts/check_repo_rules.py || RC=$?
if [ $RC -ne 0 ]; then
  FAILED+=("check_repo_rules.py (exit $RC): BLOCKER 違反")
fi

# 2. 画像プロンプト 全件 (許可リストに無い新しい違反だけ失敗)
section "2/3 check_prompt_rules.py (全件 + 許可リスト)"
BASELINE="scripts/check_prompt_rules.baseline.txt"
RC=0
if [ -f "$BASELINE" ]; then
  "$PY_CMD" scripts/check_prompt_rules.py --baseline "$BASELINE" || RC=$?
  if [ $RC -ne 0 ]; then
    FAILED+=("check_prompt_rules.py (exit $RC): 許可リストに無い新しい違反")
  fi
else
  echo "[check] ⚠️ 許可リスト $BASELINE が無いので全件の違反を失敗扱いにする"
  "$PY_CMD" scripts/check_prompt_rules.py || RC=$?
  if [ $RC -ne 0 ]; then
    FAILED+=("check_prompt_rules.py (exit $RC): 違反あり (許可リストなし)")
  fi
fi

# 3. POOL / 章 / version の整合 (1 = 重大 → 失敗、 2 = 警告のみ)
section "3/3 check_pool_consistency.py"
RC=0
"$PY_CMD" scripts/check_pool_consistency.py || RC=$?
if [ $RC -eq 2 ]; then
  WARNED+=("check_pool_consistency.py (exit 2): 警告のみ")
elif [ $RC -ne 0 ]; then
  FAILED+=("check_pool_consistency.py (exit $RC): 重大な不整合")
fi

# まとめ
section "まとめ"
if [ ${#WARNED[@]} -gt 0 ]; then
  for w in "${WARNED[@]}"; do echo "  ⚠️ $w"; done
fi
if [ ${#FAILED[@]} -gt 0 ]; then
  echo "  ❌ 失敗 ${#FAILED[@]}件:"
  for f in "${FAILED[@]}"; do echo "    - $f"; done
  exit 1
fi
echo "  ✅ 全チェック合格 (警告は上の各出力を確認)"
exit 0
