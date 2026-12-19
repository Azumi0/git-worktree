# git-worktree

Interactive switcher for git worktrees. Run `git-worktree` in any repository and
you get an fzf list of all of its worktrees. Pick one and your shell moves into it.
You can also create a new worktree from the same list.

```
╭──────────────────────────────────────────────────────────╮
│ Worktree:                                            3/3 │
│ ──────────────────────────────────────────────────────── │
│   ⚠ 1 prunable worktree(s) — run: git worktree prune     │
│ ▌ * master    .                                          │
│ ▌   EP-52323  .worktrees/EP-52323                        │
│ ▌ + New worktree…                                        │
╰──────────────────────────────────────────────────────────╯
```

## Install

```sh
./install.sh
source ~/.zshrc
```

The script does two things:

- It copies `git-worktree` to `~/.local/bin`, replacing any old copy. That directory must be on your `PATH`.
- It writes a small `git-worktree` shell function into `~/.zshrc`, between
  `# >>> git-worktree >>>` and `# <<< git-worktree <<<`. Running `install.sh` again replaces that
  block instead of adding a second one. A symlinked `~/.zshrc` stays a symlink. If the start
  marker is there without the end marker, the script stops and leaves the file alone.

The shell function is needed because a script runs as a child process and can't change your
shell's directory. The script prints the chosen path and the function runs `cd` into it.

It needs fzf 0.45 or newer. If neither the `fzf` on your `PATH` nor `~/.fzf/bin/fzf` is new
enough, the first run asks to install it. It runs
`git clone --depth 1 https://github.com/junegunn/fzf.git ~/.fzf` and then `~/.fzf/install`. The
fzf installer asks its own questions and may edit your shell config.

## Usage

| Key | Action |
| --- | --- |
| ↑ / ↓ | Move through the list. It wraps, so ↑ on the first row goes to **+ New worktree…** |
| Enter | Go to the root of the selected worktree |
| Esc / Ctrl-C | Cancel and stay where you are |
| typing | Filter the list |

The worktree you are in is marked `*` and starts selected. The list includes every worktree git
knows about, wherever it lives (`.worktrees/`, `.claude/worktrees/`, `/tmp/...`, another tool's
folder). Paths inside the repository are shown relative to it. Paths outside it are shown in full,
with your home directory written as `~`. A detached worktree shows its short commit SHA instead of
a branch.

Worktrees whose directories no longer exist are hidden. When there are any, the header shows how
many and the command to clean them up.

### Creating a worktree

You can start in two ways:

- Choose **+ New worktree…** and type a name. Esc goes back to the list.
- Type a name in the search box. If it matches no worktree, Enter uses it as the name directly.

What happens next:

- The worktree is created in `<main-repo>/.worktrees/<name>`. Slashes in the name become dashes,
  so `feat/login` goes to `.worktrees/feat-login`. `.worktrees/` is added to
  `.git/info/exclude` if nothing already ignores it.
- Bare repositories have no working tree to put `.worktrees/` in, so new worktrees go next to the
  bare directory instead:

  | Bare layout | New worktree |
  | --- | --- |
  | `project/.bare` (with `project/.git` containing `gitdir: ./.bare`) | `project/<name>` |
  | anything else, such as `repo.git` | `repo.worktrees/<name>` |
- **If the branch already exists**, locally or on a remote, it is checked out. A branch that only
  exists on a remote gets a local branch that tracks it.
- **If the branch is new**, you pick its base from a list of local and remote branches. The branch
  you are on is listed first, so pressing Enter right away uses it. The new branch is created with
  `--no-track`, so it has no upstream until your first `git push -u`. Esc goes back to the name
  prompt.
- If the name is invalid, already has a worktree directory, or is checked out elsewhere, the name
  prompt shows an error and asks again.

The script never runs `git fetch`, so the remote branches are only as current as your last fetch.

## Known limitations

These are deliberate. They are kept to keep the script small.

- **Typed names that resemble the New row.** A typed name only becomes the new name when it
  matches no row. fzf matches loosely, so text like `newtree` or `work` also matches
  **+ New worktree…**. Enter then selects that row and the name prompt opens empty. Retype the
  name there.
- **Short names can select an existing worktree.** For the same reason, `api` matches `api-v2`, so
  Enter switches to that worktree. Use **+ New worktree…** to create `api`.
- **Ctrl-C in the name or base prompt goes back one step.** It doesn't quit, because fzf reports
  Ctrl-C and Esc the same way. Press Esc or Ctrl-C again in the list to quit.
- **No delete or prune.** Use `git worktree remove <path>` and `git worktree prune`.

## Tests

```sh
./test.sh
```

The tests run against throwaway repositories. The fzf behaviour checks (cursor, keys, wrapping)
drive the real fzf UI through tmux, so they need `tmux` and `fzf` on your `PATH`. The create-flow
checks put a scripted stand-in `fzf` first on `PATH` and need no terminal. The `install.sh` checks
run it with a temporary `HOME`, so your own `~/.zshrc` is never touched.
