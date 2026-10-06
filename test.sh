#!/usr/bin/env bash
# Drives git-worktree through tmux against a throwaway repo. Needs tmux and fzf.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'tmux kill-session -t gwt-test 2>/dev/null || true; rm -rf "$tmp"' EXIT

repo=$tmp/repo
git init -q -b main "$repo"
git -C "$repo" commit -q --allow-empty -m init
git -C "$repo" branch existing
git -C "$repo" worktree add -q "$repo/.worktrees/one" -b one
git -C "$repo" worktree add -q "$tmp/gone" -b gone && rm -rf "$tmp/gone"   # prunable

solo=$tmp/solo   # one branch, no remotes, no .git/info
git init -q -b main --template= "$solo"
git -C "$solo" commit -q --allow-empty -m init

git clone -q --bare "$solo" "$tmp/proj/.bare"   # project/.bare + .git file layout
echo 'gitdir: ./.bare' >"$tmp/proj/.git"
git -C "$tmp/proj" worktree add -q "$tmp/proj/aaa" -b aaa   # listed before feat
git clone -q --bare "$solo" "$tmp/plain.git"

out=$tmp/out
# run KEYS...: start the picker in ${in:-$repo}, send keys, return what it printed
run() {
  rm -f "$out"
  tmux new-session -d -s gwt-test -x 120 -y 30 \
    "cd '${in:-$repo}' && '$here/git-worktree' >'$out'"
  sleep 0.6
  for k in "$@"; do tmux send-keys -t gwt-test "$k"; sleep 0.3; done
  sleep 0.5
  tmux kill-session -t gwt-test 2>/dev/null || true
  cat "$out" 2>/dev/null || true
}
check() { [[ $2 == "$3" ]] && echo "ok   $1" || { echo "FAIL $1: got '$2' want '$3'"; fail=1; }; }
fail=0

check "enter on current picks main"      "$(run Enter)"                    "$repo"
check "down+enter picks second worktree" "$(run Down Enter)"               "$repo/.worktrees/one"
check "cursor starts on current worktree" \
      "$(in=$repo/.worktrees/one run Enter)"                                "$repo/.worktrees/one"
check "esc cancels"                       "$(run Escape)"                   ""
check "up wraps to new row, existing branch" \
      "$(run Up Enter existing Enter)"                                      "$repo/.worktrees/existing"
check "typed name creates from base" \
      "$(run feat/x Enter Enter)"                                           "$repo/.worktrees/feat-x"
check "new branch has no upstream" \
      "$(git -C "$repo" rev-parse --abbrev-ref feat/x@{u} 2>/dev/null || echo none)" none
check "invalid name re-prompts, esc backs out" \
      "$(run a..b Enter Escape Escape; ls "$repo/.worktrees")"              "$(printf 'existing\nfeat-x\none')"
tmux new-session -d -s gwt-test -x 120 -y 30 "cd '$repo' && '$here/git-worktree'"
sleep 0.6
check "prunable notice shown" \
      "$(tmux capture-pane -pt gwt-test | grep -o '1 prunable worktree(s) — run: git worktree prune')" \
      "1 prunable worktree(s) — run: git worktree prune"
tmux kill-session -t gwt-test
check "worktrees dir is excluded" \
      "$(git -C "$repo" status --porcelain)"                                ""
check "single-branch repo creates from its only branch" \
      "$(in=$solo run feat Enter Enter)"                                    "$solo/.worktrees/feat"
check "excluded even without .git/info" \
      "$(git -C "$solo" status --porcelain)"                                ""
check "project/.bare layout creates beside .bare" \
      "$(in=$tmp/proj run Up Enter feat Enter Enter)"                         "$tmp/proj/feat"
check "repo.git layout creates in repo.worktrees" \
      "$(in=$tmp/plain.git run feat Enter Enter)"                           "$tmp/plain.worktrees/feat"
check "bare: cursor starts on current worktree" \
      "$(in=$tmp/proj/feat run Enter)"                                      "$tmp/proj/feat"

exit $fail
