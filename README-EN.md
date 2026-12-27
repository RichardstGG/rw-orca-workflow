[繁體中文](README.md)

# rw-orca-workflow

**Version:** 0.7.0

This is the **Orca version**: Orca starts every agent, and each issue has its own workspace in Orca's sidebar.
Choose it if you already work in Orca and want to click into any agent. Note that its issue Claudes run without permission prompts; see [What limits the agents](#what-limits-the-agents).

If you use herdr core (`hc`), choose [rw-herdr-workflow](https://github.com/RichardstGG/rw-herdr-workflow) instead. Both versions come from the former rw-ai-workflow. **Enable only one of them per project**; see [Only one per project](#only-one-per-project).

## What it does

A Claude Code plugin in which three agents share the work on GitHub issues:

- **Claude** plans issues, verifies on the host, commits, pushes and opens draft PRs.
- **Antigravity (agy)** implements ordinary issues and **Codex** the harder ones, each in its own git worktree. The dispatching Claude picks the implementer and model per issue; after agy fails twice in a row, it asks you before moving the issue to Codex.
- **agy** also reviews every PR and posts a comment: APPROVE marks the PR ready for review, anything else leaves it a draft.
- With auto-merge on, a PR that passes every gate is merged and cleaned up; the rest stop and wait for you.
- **Claude Sonnet** and **Claude Opus** (effort high) can implement too, but only when you name them or agree.

Nothing is added to the project's git history. Everything the workflow keeps lives outside the repo:

```
~/projects/<Repo>/                   # main checkout (any path works)
~/worktree/<owner>__<repo>/issue-N/  # one worktree per issue, branch ai/issue-N
~/automation/
├── projects/<owner>__<repo>/        # config.sh, optional verify.sh
├── task-state/<owner>__<repo>/      # issue-N.env: implementer, Orca ids, worktree, PR; issue-N.reviewed, issue-N.verified
├── logs/<owner>__<repo>/issue-N/    # task files, review.diff, review.md, verify.log, ci-failed.log
└── agy-hooks/                       # controls whether agy may search the web
```

The environment variables `RW_HOME` and `RW_WORKTREES` move `~/automation` and `~/worktree`.
In the main checkout it only touches files git does not track: `.git/info/exclude` and `.claude/settings.local.json`. Each worktree also has `.codex/` and `.tmp/`, which stay out of git too.

## Requirements

- `git`, `gh` (logged in), `python3`, `claude`, `codex` (logged in)
- Orca: running, with its `orca` CLI on PATH
- Optional: `agy`, needed for reviews and agy work

## Install

```
/plugin marketplace add RichardstGG/rw-orca-workflow
/plugin install rw-orca-workflow@rw-orca-workflow
```

Then restart Claude. If you have rw-ai-workflow or the herdr version installed, read [Switch from another version](#switch-from-another-version) first.

## First setup: ai-setup

Open Claude in the project's main checkout and ask it to run **ai-setup**. It:

- checks the tools and creates `~/automation/projects/<owner>__<repo>/config.sh` (an existing one is left alone);
- adds permission rules to `.claude/settings.local.json`, without removing your own;
- trusts the project in `~/.codex/config.toml`, after a backup;
- adds the project to Orca and shows its `issue-N` workspaces in the sidebar;
- finds the project's verify script, or drafts one;
- creates the `ai:*` labels, with your OK.

**Rerun ai-setup after every plugin update**, so new permission rules apply. Rerun it after changing `RW_BASE` too, so the protection covers the new branch.

Folder trust:

- Claude asks once per new folder. Open `claude` once in `~/worktree` and trust it; that covers every worktree.
- agy's trust does not cover subfolders, so `agy-launch.sh` adds each issue worktree to `trustedWorkspaces` in `~/.gemini/antigravity-cli/settings.json` (only `~/worktree/<owner>__<repo>/issue-*`), and `cleanup.sh` removes it.

## Daily use

### Open the main conversation

Open the project's main workspace in Orca and start a Claude there: that is the main conversation. **You only need to talk there.** Questions and results come back to it, and you can ask it for progress.

To watch the agents, click into them from Orca's sidebar (`<r>` is the repo name in lower case):

| Workspace | What is in it |
|---|---|
| the project's main workspace | the main conversation, and `<r> #N issue Claude` for each issue (a chat or terminal tab) |
| `issue-N` (one per issue, linked to the GitHub issue) | terminal tabs `<r> #N worker (agy)` (or `codex`, `claude`, `claude-opus`), `<r> #N verify`, `<r> #N reviewer (agy)` |

- Finished chats and tabs stay until cleanup, so you can still read them. Only restarting the same role (a second attempt, another review or verify) replaces its tab.
- You have to click into a tab in one case only: a prompt that only you can answer, such as trusting a folder or signing in. The main conversation names the workspace and the tab.
- Whether an issue Claude opens as a chat or a terminal tab follows Orca's Chat | CLI setting for new Claude tabs. The workflow is the same; a chat is easier to read. For chats, choose Chat for Claude in Orca's settings.
- After you restart the main conversation, the new one takes over an earlier issue when it first messages it. **Do that before dispatching new issues**, because a conversation receives the reports of only one batch (one Orca Run) at a time.
- Do not use the conversation of an Orca worker as the main one: the reports of its issues can also go to the conversation that started it.

### Phrases

| You say | What happens |
|---|---|
| `開跑 #N` | agy or Codex, chosen by difficulty, implements the issue in `~/worktree/<owner>__<repo>/issue-N`; Claude verifies, pushes `ai/issue-N` and opens a draft PR; agy reviews it |
| `開跑 #N agy`, `開跑 #N codex`, `開跑 #N claude` (Sonnet), `開跑 #N opus` or `claude work` (Opus) | The same, with the implementer you name. You can name a model too, for example `開跑 #N agy gemini-4-neon-xhigh` |
| `派工 #N #M` | In the main conversation: one issue Claude per issue, each reporting back in one line. Sonnet by default; it asks before using Opus |
| `PR #X 有 comment` | Claude turns your review comments into a fix list for the same implementer |

### What it asks you first

- **Before a dispatch**: for issues where you did not name the implementer or model, Claude lists its choice and waits for your OK.
- **A stronger implementer or model**: for example agy → Codex, or Codex → Opus.
- **A usage limit**: when agy or Codex hits its limit, Claude stops and lets you choose the other implementer, Claude Sonnet, Claude Opus, or waiting.

### When a worker starts

- `orca-spawn.sh` first runs `preflight.sh`: `codex`/`agy` on PATH, the chosen Codex model available to your account, agy set up and signed in. It lists all problems at once and opens no terminal.
- Codex workers start without the update check and without your hooks. This affects only the workers; starting one does not change `~/.codex/config.toml`.
- agy's web searches are refused without a prompt.
- If a worker still stops at a startup prompt, answer it in its tab; it then starts on its task by itself.

Hooks and web search can be turned on in the [per-project settings](#per-project-settings).

## Auto-merge and its limits

### Conditions

Off by default. With `RW_AUTO_MERGE=true` in `config.sh`, the issue Claude runs `auto-merge.sh` after the review. It merges only when **all** of these hold:

- agy's verdict is APPROVE, and the PR's latest commit is the reviewed one.
- Verification passed:
  - `RW_VERIFY=host`: `verify.sh` passed on exactly the content being merged; if the PR has checks, they must all pass too.
  - `RW_VERIFY=ci`: at least one PR check succeeded, and none failed or is still running. A PR without checks waits for you.
- The PR is not a draft and has no conflict, and the worktree has no uncommitted changes.
- The issue is not labelled `ai:human-review`.
- No changed file matches `RW_HUMAN_REVIEW`; for a rename, both the old and the new name are checked.

Claude also checks that the change stays inside the issue's Scope. If anything fails, it stops, lists the reasons and waits for you. Architecture PRs (labelled `ai:human-review` at planning, or touching a `RW_HUMAN_REVIEW` path) are always yours to merge.

The reviewed commit and the verified content are recorded since 0.5.1. A PR reviewed or verified by an earlier version must be reviewed and verified on the host again before auto-merge.

After a merge, items that need manual verification collect as comments on one issue labelled `ai:verify` (「待人工驗證」).

### When a permission blocks auto-merge

Claude Code's auto mode ignores allow rules that start with a wildcard, so its classifier judges each `auto-merge.sh` call and sometimes blocks it. Claude then reports a blocked permission, not a failed condition.
To always allow it, `setup.sh --allow-auto-merge` allows this one script by its full path; ai-setup asks you first. Running `gh pr merge` directly stays forbidden.

### What limits the agents

**An issue Claude runs without permission prompts.** Orca starts it with `--dangerously-skip-permissions`, so only the deny rules that setup writes to `.claude/settings.local.json` stop it. They block:

- merging with `gh pr merge` or `gh api`; only `auto-merge.sh` can merge, after its checks;
- pushes to the base branch (`RW_BASE`), including a push that names no branch or uses `HEAD`, `--all` or `--mirror`;
- force pushes;
- starting a worker directly, and opening or typing into terminals with `orca`;
- `sudo`, `apt`, `apt-get`.

**A deny rule matches the text of a command; it is not a sandbox.** A form that is not listed simply runs, such as a push through a script or a shell variable, or to a remote not named `origin` after `git -C`.
For a hard stop, add a GitHub ruleset for the base branch that requires pull requests and blocks force pushes, with no bypass for the account the agents use.

The other agents have their own limits:

- Codex: the `workspace-write` sandbox. With `RW_CODEX_NETWORK=true` it has network access, and only its instructions then keep it from using `orca`.
- agy: `--sandbox`, plus a permission list generated at each start.
- Claude workers: auto mode, without `git`, `gh` and `orca`.

Claude can start agents only through `orca-spawn.sh`, which accepts only the workflow's own programs.

## Per-project settings

The settings are in `~/automation/projects/<owner>__<repo>/config.sh`:

| Setting | Default | Purpose |
|---|---|---|
| `RW_BASE` | the repo's default branch | base branch of worktrees and PRs; rerun ai-setup after changing it |
| `RW_VERIFY` | `host` | how to verify, see the next section |
| `RW_AUTO_MERGE` | `false` | turns auto-merge on |
| `RW_HUMAN_REVIEW` | `('.github/*' 'AGENTS.md' 'CLAUDE.md')` | PRs that touch these paths are always yours to merge. Consider adding architecture docs, dependency lists and lockfiles, signing or release settings, and migrations |
| `RW_CODEX_NETWORK` | `false` | set `true` when tests need a local socket or the network |
| `RW_CODEX_HOOKS` | `false` | `true` loads your hooks in Codex workers; trust them in codex first, or the worker stops at a prompt |
| `RW_WRITABLE_ROOTS` | `()` | extra directories a Codex worker may write to |
| `RW_READ_ROOTS` | `()` | extra directories an agy worker may read (not write) |
| `RW_AGY_SEARCH` | `false` | `true` lets agy search the web (`search_web` only) |
| `AGY_WORK_MODEL`, `AGY_MODEL` | `gemini-4-neon-high` | default agy models for implementing and for reviewing |

Codex's model and effort are in `~/.codex/config.toml`. A model named for an issue always takes precedence over these defaults.

Example for a Flutter project whose tests need a local socket:

```bash
RW_BASE=main
RW_CODEX_NETWORK=true
RW_WRITABLE_ROOTS=("$HOME/.pub-cache" "$HOME/.dart-tool" "$HOME/.config/flutter" "$HOME/sdk/flutter")
RW_READ_ROOTS=("$HOME/.pub-cache" "$HOME/sdk/flutter")
```

### How changes are verified

When the worker is done, Claude checks the change according to `RW_VERIFY`:

- **`host` (default)**: the full verify script runs on the host before the PR is opened.
- **`ci`**: the host runs only `quick-check.sh` (`git diff --cached --check`, and `bash -n` on changed `.sh` files); Claude then pushes, opens the draft PR and waits for CI with `ci-wait.sh`. Use it when CI covers what verify does and you want to keep heavy builds off the host.
  - Every check must pass or be skipped.
  - CI failed: the logs of the failed jobs go to the worker to fix.
  - A check was cancelled: Claude stops and asks whether to rerun it.
  - No check appears within 3 minutes (for example because of a workflow's `paths` filter): the review goes ahead, but auto-merge leaves the PR to you.

### The verify script

`scripts/verify.sh` runs `~/automation/projects/<owner>__<repo>/verify.sh` from the repo root, or else the repo's own `scripts/ai/verify.sh`.
The script should mirror the part of CI that runs on Linux and accept `--sandbox`: steps that need sockets, D-Bus or the network then print `ENV_LIMITED: skipped <step>` instead of running.

## Switching versions

Below, `<scripts>` is `~/.claude/plugins/cache/rw-orca-workflow/rw-orca-workflow/<version>/scripts`.

### Only one per project

rw-orca-workflow and rw-herdr-workflow answer to the same phrases and share `~/automation` and `~/worktree`. With both enabled, `開跑 #N` can go to either.
Both can be installed, but enable only one per project. Run this in the project's main checkout, then restart Claude:

```
claude plugin disable rw-herdr-workflow@rw-herdr-workflow --scope local
```

- Finish and clean up an issue with the version that started it. The other one cannot see agents that may still be running, so it refuses to start or clean up that issue.
- `config.sh`, `verify.sh` and logs work with both.
- The permission to run `auto-merge.sh` belongs to the version whose ai-setup ran last.

### Switch from another version

rw-ai-workflow has been split into these two plugins, and its repo has been renamed to rw-herdr-workflow. The plugin name changed, so `claude plugin update` does not get you here; you have to install it. `~/automation` and `~/worktree` stay as they are.

**Do not refresh the marketplace of an installed rw-ai-workflow while it still has issues running.** The old URL now leads to rw-herdr-workflow, and after a refresh rw-ai-workflow can no longer load. If that has already happened, install the new plugin with steps 2 and 3 below.

1. **First finish and clean up the running issues with the old plugin.** An issue Claude that is still running uses the old plugin's files. If you must bring an unfinished issue along, see "Move an unfinished issue" below.
2. Install this version and remove the old one:
   ```
   claude plugin marketplace add RichardstGG/rw-orca-workflow
   claude plugin install rw-orca-workflow@rw-orca-workflow
   claude plugin uninstall rw-ai-workflow@rw-ai-workflow
   claude plugin marketplace remove rw-ai-workflow
   ```
   Coming from rw-herdr-workflow, use its name in the last two lines, or only [disable it for this project](#only-one-per-project).
3. Restart Claude and run **ai-setup** once in each project. It adds the new permission rules, moves an existing `auto-merge.sh` permission to this version and keeps every other rule, so nothing that was denied becomes allowed.
4. Coming from an `hc` version (0.5.x or rw-herdr-workflow), also:
   - Copy the models you chose in `~/.config/herdr-core/templates/rw-agy-*.md` to `AGY_WORK_MODEL` and `AGY_MODEL` in `config.sh`.
   - Once no project uses `hc`, you can move the `rw-*.md` files there to a backup folder; leave the other files alone.

**Move an unfinished issue**

From 0.6.0: an issue whose PR waits for you can stay open, and cleanup works from this version. To continue it, first close its `<r> #N issue Claude` in Orca and run `<scripts>/task-state.sh N DISPATCH=`, then say `PR #X 有 comment`. Otherwise Orca reopens the old conversation, which still uses the old plugin's files.

From an `hc` version:

1. List the terminals that still run: `hc ls --label rw_repo=<owner>__<repo>`.
2. In the worktree, commit what is worth keeping to `ai/issue-N`.
3. End its terminals: `hc kill <name>`, then `hc rm <name>`.
4. Clear the records: `<scripts>/task-state.sh N TERM_ISSUE= TERM_WORK= TERM_VERIFY= TERM_REVIEW=`
5. Continue:
   - With a PR: say `PR #X 有 comment`.
   - Without one: run `git worktree remove ~/worktree/<owner>__<repo>/issue-N` in the main checkout, then say `開跑 #N`; the branch is reused.

**Back to herdr core**: install [rw-herdr-workflow](https://github.com/RichardstGG/rw-herdr-workflow) and follow "Switch from another version" in its README-EN.md.

## Troubleshooting and cleanup

### Common messages

| You see | What to do |
|---|---|
| setup says `Orca is not running` | Open Orca, or run `orca open`, then rerun ai-setup. |
| no `issue-N` in the sidebar | Rerun ai-setup. Orca hides worktrees it did not create until setup shows them for the project. |
| `preflight codex:` or `preflight agy:` | Fix the listed items, then ask Claude to try again. |
| a tab stops at a trust or sign-in prompt | Answer it in the tab the main conversation names; the worker continues by itself. |
| `is still open` | A tab of the same role is still open, so no second one was started. Once you no longer need it, close it with the command in the message. |
| `not started:` | Orca cannot confirm that the old agent has ended, so nothing was started. Check in Orca, then follow the message. |
| `was started by rw-herdr-workflow` | The issue was started with the herdr version; finish and clean it up with that one. |
| `not merged:` | A condition for auto-merge failed. Every reason is listed, and the PR was not touched. |
| `verify passed but was not recorded` | The worktree has unstaged or untracked files. Deal with them and rerun verify; until then auto-merge is not possible. |

### Cleanup

After an auto-merge the main conversation cleans up by itself; after you merge by hand, tell it. It runs `cleanup.sh N`, which:

- closes the issue's issue Claude and all its tabs in Orca, and removes the worktree, the local branch and the task state;
- closes the GitHub issue if it is still open, and removes the `ai:review` label;
- keeps the logs.

So that nothing is lost, it stops and touches nothing when:

- the branch is not merged into the base branch. A squash merge also counts as not merged: close the agents and remove the worktree yourself, then delete the branch with `git branch -D`;
- the worktree or a submodule holds uncommitted or unpushed work;
- the issue was started by the other version.

If Orca cannot confirm that every agent is closed, the worktree is kept too. Fix the cause and run the same command again. After `GitHub did not finish`, the local cleanup is done; run the listed commands to finish the GitHub part.
