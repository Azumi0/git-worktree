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
  [[ -s $tmp/answers ]] && echo "unused answers: $(paste -sd' ' "$tmp/answers")"   # took another path
  return 0
}

mkrepo "$tmp/seed"   # pristine source for clones: only main

r=$tmp/new
mkrepo "$r"
git -C "$r" commit -q --allow-empty -m other && git -C "$r" branch other && git -C "$r" reset -q --hard HEAD~
check "new branch is created from the picked base" \
      "$(fake "$r" 'query feat/x' 'row other'; [[ $(git -C "$r" rev-parse feat/x) == $(git -C "$r" rev-parse other) ]] && echo same)" \
      "$(printf '%s\nsame' "$r/.worktrees/feat-x")"
check "worktrees dir is excluded" "$(git -C "$r" status --porcelain)"      ""

r=$tmp/clone
git clone -q "$tmp/seed" "$r"
fake "$r" 'query feat/y' 'row origin/main' >/dev/null
check "new branch from a remote base has no upstream" \
      "$(git -C "$r" rev-parse --abbrev-ref feat/y@{u} 2>/dev/null || echo none)" none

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

git clone -q --bare "$tmp/seed" "$tmp/proj/.bare"   # project/.bare + .git file layout
echo 'gitdir: ./.bare' >"$tmp/proj/.git"
git -C "$tmp/proj" worktree add -q "$tmp/proj/aaa" -b aaa
check "project/.bare layout creates beside .bare" \
      "$(fake "$tmp/proj" 'query feat' 'row main')"                         "$tmp/proj/feat"

git clone -q --bare "$tmp/seed" "$tmp/proj2/.bare"
echo 'gitdir: ./.bare' >"$tmp/proj2/.git"
git -C "$tmp/proj2" worktree add -q "$tmp/proj2/aaa" -b aaa
git -C "$tmp/proj2" worktree add -q "$tmp/proj2/bbb" -b bbb
check "bare: cursor starts on current worktree" \
      "$(fake "$tmp/proj2/bbb" esc; grep -cxF 'load:pos(2)' "$log")"        1

git clone -q --bare "$tmp/seed" "$tmp/plain.git"
check "repo.git layout creates in repo.worktrees" \
      "$(fake "$tmp/plain.git" 'query feat' 'row main')"                    "$tmp/plain.worktrees/feat"
check "bare repo gets no exclude entry" \
      "$(cat "$tmp/plain.git/info/exclude" 2>/dev/null | grep -cx '\.worktrees/' || :)" 0

# --- install.sh: temp HOME, never the real one -------------------------------
begin='# >>> git-worktree >>>'
# inst HOME [VAR=VALUE...]: run install.sh with that HOME and no inherited ZDOTDIR
inst() { local h=$1; shift; env -u ZDOTDIR HOME="$h" "$@" "$here/install.sh" >/dev/null 2>&1; }
blocks() { grep -cxF "$begin" "$1" || :; }

h=$tmp/home1
mkdir "$h"
inst "$h" || :
check "install copies the script" \
      "$([[ -x $h/.local/bin/git-worktree ]] && cmp -s "$h/.local/bin/git-worktree" "$here/git-worktree" && echo yes)" yes
check "install writes one block" "$(blocks "$h/.zshrc")"                  1
cp "$h/.zshrc" "$tmp/block" || :

printf 'before\n' >"$h/.zshrc.new"; { cat "$h/.zshrc" || :; } >>"$h/.zshrc.new"; printf 'after\n' >>"$h/.zshrc.new"
mv "$h/.zshrc.new" "$h/.zshrc"
inst "$h" || :
check "reinstall replaces the whole block, keeps other lines" \
      "$(cat "$h/.zshrc")"                                                  "$(printf 'before\nafter\n'; cat "$tmp/block")"

h=$tmp/home2
mkdir -p "$h/dotfiles"
printf 'mine\n' >"$h/dotfiles/zshrc"
ln -s dotfiles/zshrc "$h/.zshrc"
inst "$h" || :
inst "$h" || :   # the second run edits the block in place, which is what could replace the link
check "symlinked .zshrc stays a symlink on reinstall" \
      "$([[ -L $h/.zshrc ]] && echo link; blocks "$h/dotfiles/zshrc")"      "$(printf 'link\n1')"

h=$tmp/home3
mkdir "$h"
printf '%s\nkeep me\n' "$begin" >"$h/.zshrc"
cp "$h/.zshrc" "$tmp/zshrc.orig"
check "start marker without end: exit 1, file untouched" \
      "$(inst "$h" || echo "exit $?"; cmp -s "$h/.zshrc" "$tmp/zshrc.orig" && echo same)" \
      "$(printf 'exit 1\nsame')"

h=$tmp/home4
mkdir -p "$h/zdot"
inst "$h" ZDOTDIR="$h/zdot" || :
check "ZDOTDIR is respected" \
      "$(blocks "$h/zdot/.zshrc"; [[ -e $h/.zshrc ]] || echo 'no ~/.zshrc')" "$(printf '1\nno ~/.zshrc')"

h=$tmp/home5
mkdir "$h"
printf 'export FOO=1' >"$h/.zshrc"   # no final newline
inst "$h" || :
inst "$h" || :
check "no final newline: last line kept, one block after reinstall" \
      "$(cat "$h/.zshrc")"                                                  "$(printf 'export FOO=1\n'; cat "$tmp/block")"

exit $fail
