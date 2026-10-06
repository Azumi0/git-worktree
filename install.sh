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
sed -i "/^$begin\$/,/^$end\$/d" "$rc"
cat >>"$rc" <<EOF
$begin
git-worktree() { local d; d=\$(command git-worktree) && cd "\$d"; }
$end
EOF

echo "Installed ~/.local/bin/git-worktree and updated $rc. Run: source $rc"
