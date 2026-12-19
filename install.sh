#!/usr/bin/env bash
# Install git-worktree into ~/.local/bin and (re)write its cd wrapper in ~/.zshrc.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
rc=${ZDOTDIR:-$HOME}/.zshrc
begin='# >>> git-worktree >>>'
end='# <<< git-worktree <<<'

mkdir -p ~/.local/bin
install -m 755 "$here/git-worktree" ~/.local/bin/git-worktree

touch "$rc"
if grep -qxF "$begin" "$rc"; then
  # without the end marker the sed range would eat the rest of the file
  grep -qxF "$end" "$rc" || { echo "$rc has '$begin' but no '$end'; fix it by hand" >&2; exit 1; }
  sed -i --follow-symlinks "/^$begin\$/,/^$end\$/d" "$rc"
fi
[[ -z $(tail -c1 "$rc") ]] || echo >>"$rc"   # else the marker joins the last line
cat >>"$rc" <<EOF
$begin
git-worktree() { local d; d=\$(command git-worktree) && cd "\$d"; }
$end
EOF

echo "Installed ~/.local/bin/git-worktree and updated $rc. Run: source $rc"
