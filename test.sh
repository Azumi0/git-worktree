#!/usr/bin/env bash
# fzf behaviour is checked through tmux with the real fzf (needs tmux and fzf).
# The create flow is checked with a stand-in fzf on PATH, with no terminal.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'tmux kill-session -t gwt-test 2>/dev/null || true; rm -rf "$tmp"' EXIT

check() { [[ $2 == "$3" ]] && echo "ok   $1" || { echo "FAIL $1: got '$2' want '$3'"; fail=1; }; }
fail=0
mkrepo() { git init -q -b main "$@"; git -C "${@: -1}" commit -q --allow-empty -m init; }

# --- fzf behaviour: real fzf through tmux ------------------------------------
repo=$tmp/repo
mkrepo "$repo"
git -C "$repo" branch existing
git -C "$repo" worktree add -q "$repo/.worktrees/one" -b one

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

check "enter on current picks main"      "$(run Enter)"                    "$repo"
check "down+enter picks second worktree" "$(run Down Enter)"               "$repo/.worktrees/one"
check "cursor starts on current worktree" \
      "$(in=$repo/.worktrees/one run Enter)"                                "$repo/.worktrees/one"
check "esc cancels"                       "$(run Escape)"                   ""
check "up wraps to new row, existing branch" \
      "$(run Up Enter existing Enter)"                                      "$repo/.worktrees/existing"
check "typed text matching nothing becomes the name" \
      "$(run feat/x Enter Enter)"                                           "$repo/.worktrees/feat-x"

# --- create flow: stand-in fzf, one repo per scenario ------------------------
mkdir "$tmp/bin"
cat >"$tmp/bin/fzf" <<'EOF'
#!/usr/bin/env bash
# Stand-in fzf. Each call takes the next line of $FAKE_FZF_ANSWERS:
#   row TEXT    print the first input line containing TEXT
#   query TEXT  print TEXT, as print-query does
#   esc         exit 130 (also when out of answers)
# and appends its arguments to $FAKE_FZF_LOG.
[[ ${1-} == --version ]] && { echo '0.99 (stand-in)'; exit 0; }
in=$(cat)   # read all input first, or the writer gets SIGPIPE under pipefail
printf '%s\n' "$@" >>"$FAKE_FZF_LOG"
IFS= read -r ans <"$FAKE_FZF_ANSWERS" || exit 130
sed -i 1d "$FAKE_FZF_ANSWERS"
case $ans in
  row\ *) grep -m1 -F -- "${ans#row }" <<<"$in" ;;
  query\ *) printf '%s\n' "${ans#query }" ;;
  *) exit 130 ;;
esac
EOF
chmod +x "$tmp/bin/fzf"

log=$tmp/fzf.log
# fake DIR ANSWER...: run the picker in DIR with the stand-in giving ANSWERs; print its output
fake() {
  local dir=$1; shift
  printf '%s\n' "$@" >"$tmp/answers"
  : >"$log"
  (cd "$dir" && PATH=$tmp/bin:$PATH FAKE_FZF_ANSWERS=$tmp/answers FAKE_FZF_LOG=$log \
    "$here/git-worktree" 2>/dev/null) || true
}

r=$tmp/new
mkrepo "$r"
check "new branch is created from the picked base" \
      "$(fake "$r" 'query feat/x' 'row main')"                              "$r/.worktrees/feat-x"
check "new branch has no upstream" \
      "$(git -C "$r" rev-parse --abbrev-ref feat/x@{u} 2>/dev/null || echo none)" none
check "worktrees dir is excluded" "$(git -C "$r" status --porcelain)"      ""

r=$tmp/invalid
mkrepo "$r"
check "invalid name re-prompts, esc backs out" \
      "$(fake "$r" 'query a..b' esc esc; grep -c '✗ invalid branch name: a..b' "$log"; ls -A "$r")" \
      "$(printf '1\n.git')"

r=$tmp/prune
mkrepo "$r"
git -C "$r" worktree add -q "$tmp/gone" -b gone && rm -rf "$tmp/gone"
check "prunable notice shown" \
      "$(fake "$r" esc; grep -cxF '⚠ 1 prunable worktree(s) — run: git worktree prune' "$log")" 1

r=$tmp/solo   # one branch, no remotes, no .git/info
mkrepo --template= "$r"
check "single-branch repo creates from its only branch" \
      "$(fake "$r" 'query feat' 'row main')"                                "$r/.worktrees/feat"
check "excluded even without .git/info" "$(git -C "$r" status --porcelain)" ""

git clone -q --bare "$tmp/solo" "$tmp/proj/.bare"   # project/.bare + .git file layout
echo 'gitdir: ./.bare' >"$tmp/proj/.git"
git -C "$tmp/proj" worktree add -q "$tmp/proj/aaa" -b aaa
check "project/.bare layout creates beside .bare" \
      "$(fake "$tmp/proj" 'query feat' 'row main')"                         "$tmp/proj/feat"
check "bare: cursor starts on current worktree" \
      "$(fake "$tmp/proj/feat" esc; grep -cxF 'load:pos(2)' "$log")"        1

git clone -q --bare "$tmp/solo" "$tmp/plain.git"
check "repo.git layout creates in repo.worktrees" \
      "$(fake "$tmp/plain.git" 'query feat' 'row main')"                    "$tmp/plain.worktrees/feat"
check "bare repo gets no exclude entry" \
      "$(grep -scx '\.worktrees/' "$tmp/plain.git/info/exclude" || :)"     0

exit $fail
