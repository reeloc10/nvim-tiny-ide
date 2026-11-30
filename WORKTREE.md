<!--
SPDX-License-Identifier: Apache-2.0
Copyright 2026 reeloc10
-->

# Git Worktree Guide

A practical guide for choosing between a normal Git branch and a linked Git worktree.

## When a Branch Is Enough

A branch is sufficient when you only need one checkout at a time.

Use a branch when:

- You can pause or finish one task before starting another.
- Switching between branches is acceptable.
- Your editor, build artifacts, and environment belong to the same working directory.
- Temporary changes can be committed or stored in the stash.
- You do not need two versions of the repository open concurrently.

```bash
git switch -c feature/my-change
# Work, commit, and push
git switch main
```

Stashing and switching branches remain the simplest workflow for short interruptions:

```bash
git stash push -u -m "work in progress"
git switch main
git switch feature/my-change
git stash pop
```

## When to Use a Git Worktree

A worktree is useful when two or more checked-out branches must exist at the same time.

Use a worktree when:

- Testing `main` while continuing work on a feature branch.
- Reviewing or running another branch without stopping the current build.
- Keeping long-running tasks in separate directories.
- Running tests against separate branches concurrently.
- Comparing behavior between two revisions side by side.

> [!CAUTION]
> Git normally allows the same branch to be checked out in only one worktree at a time.
> Do not create a second worktree for a branch that is already checked out elsewhere.
> Instead, create a worktree from a new branch or attach it to a different branch.

## Create a Worktree

Create a worktree with a new branch:

```bash
git worktree add -b feature/second-task ../second-task main
```

Create a worktree for an existing branch:

```bash
git worktree add ../existing-task existing-task
```

The first argument is the path to the new checkout. The final argument is the source branch or revision.

Recommended layout:

```text
nvim-tiny-ide/
nvim-tiny-ide-feature/
nvim-tiny-ide-review/
```

Run commands for that checkout from its worktree directory:

```bash
cd ../second-task
git status
git branch --show-current
```

## List Worktrees

```bash
git worktree list
```

This shows each worktree path, checked-out commit, branch, and whether it is a bare or detached checkout.

## Remove a Worktree

Remove a worktree after its work has been committed and pushed:

```bash
git worktree remove ../second-task
```

If the worktree contains uncommitted changes, Git refuses to remove it by default:

```bash
git worktree remove --force ../second-task
```

> [!WARNING]
> `git worktree remove --force` can discard uncommitted changes and untracked files in the worktree.
> Review the worktree with `git status` and preserve anything that must be kept before forcing removal.

## Prune Stale Entries

If a worktree directory was deleted manually, prune its metadata:

```bash
git worktree prune
```

## Branch vs. Worktree Decision

| Situation | Branch switch | Git worktree |
| :--- | :---: | :---: |
| One task at a time | Recommended | Not needed |
| Switch between tasks occasionally | Recommended | Optional |
| Keep two tasks running concurrently | Not practical | Recommended |
| Compare a feature against `main` live | Stash or switch repeatedly | Recommended |
| Preserve separate build or editor state | Difficult | Recommended |
| Keep a clean `main` checkout for reviews | Switch and restore later | Recommended |
| Same branch in two directories | Not applicable | Not normally possible |

> [!TIP]
> Examples use `main` as the default branch. Substitute your repository's actual default branch if it uses another name.

## Common Mistakes

- Creating another worktree for the same branch.
- Leaving worktrees behind after merging or deleting a feature.
- Running cleanup commands from the wrong worktree.
- Deleting a worktree directory before removing its Git registration.
- Treating worktrees as disposable copies of the repository. They share the repository objects and branch metadata.

## Quick Reference

| Task | Command |
| :--- | :--- |
| Create a new branch and worktree | `git worktree add -b <branch> <path> <base>` |
| Create a worktree for an existing branch | `git worktree add <path> <branch>` |
| List worktrees | `git worktree list` |
| Remove a worktree | `git worktree remove <path>` |
| Force-remove a worktree | `git worktree remove --force <path>` |
| Prune stale worktree metadata | `git worktree prune` |
| Switch branches in the current worktree | `git switch <branch>` |
| Show the current branch | `git branch --show-current` |
