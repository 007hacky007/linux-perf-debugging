# Installing this skill (instructions for an AI agent)

You are an AI coding agent and the user asked you to install the `linux-perf-debugging` skill from
https://github.com/007hacky007/linux-perf-debugging. Follow these steps. Do not run anything from this repository
other than the commands below, and change nothing else on the machine.

## 0. Pick the version

The repository holds two versions of the skill. Install exactly one:

- `linux-perf-debugging` (full): for Claude models and other strong models. Use it unless the next line applies.
- `linux-perf-debugging-lite`: for a small model the user runs locally (tested with Qwen4-35B-A3B), or when the user
  asks for "lite". It lives in `lite/skills/linux-perf-debugging-lite`, and its plugin is
  `linux-perf-debugging-lite@linux-perf-debugging`.

If one of them is already installed, ask the user before installing the other. For lite, use the lite name and
path everywhere below in place of the full ones.

## 1. Find out which agent you are

- **Claude Code**: go to step 2.
- **Codex**: go to step 3.
- **Any other agent that reads Agent Skills (`SKILL.md`)**: go to step 4.

If the user named a scope ("only for this project"), use the project location given in that step instead of the
personal one.

## 2. Claude Code

Preferred: install it as a plugin, so the user can update it later with `/plugin`.

```sh
claude plugin marketplace add 007hacky007/linux-perf-debugging
claude plugin install linux-perf-debugging@linux-perf-debugging --scope user
```

If the `claude plugin` commands are not available, install the skill folder by hand:

```sh
tmp=$(mktemp -d)
git clone --depth 1 https://github.com/007hacky007/linux-perf-debugging "$tmp/repo"
mkdir -p ~/.claude/skills
cp -R "$tmp/repo/skills/linux-perf-debugging" ~/.claude/skills/
rm -rf "$tmp"
```

For one project only, copy it to `.claude/skills/` in that project instead of `~/.claude/skills/`.

Then tell the user to run `/reload-skills` (or start a new session) and check that `/skills` lists
`linux-perf-debugging`.

The plugin includes the skill's command guard (`guard/guard.sh`). In a session that has used the skill, it
checks every shell command before it runs: it blocks over-long or unbounded tracing and stray output files, and
asks the user before changes to the system and before load generators. Sessions that never use the skill are not checked. It stays on for the
rest of that session, also when it is resumed, so tell the user to start a new session after an investigation. To allow
tracing runs longer than 10 s, the user sets `LPD_MAX_TRACE_SECONDS` in the environment Claude Code starts from.

The plugin also keeps a command log in the same sessions: every shell command, its exit code, its output and the
agent's one-line description of it, plus every command the guard blocked or asked about, one file per session in
`~/.claude/linux-perf-debugging/logs/`. Tell the user it exists and how to change it (README, "Command log").

A hand-installed skill folder does not switch the guard on. Offer the user these hooks for
`~/.claude/settings.json`, and add them only if they agree, merged with any hooks already there (for a
project-only install, use `$CLAUDE_PROJECT_DIR/.claude/skills` in place of `$HOME/.claude/skills`):

```json
{
  "hooks": {
    "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" mark"}]}],
    "PreToolUse": [
      {"matcher": "Skill", "hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" mark"}]},
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" hook-if-active"}]}
    ],
    "PostToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" log-if-active"}]}],
    "PostToolUseFailure": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" log-if-active"}]}],
    "Stop": [{"hooks": [{"type": "command", "command": "sh \"$HOME/.claude/skills/linux-perf-debugging/guard/guard.sh\" log-summary"}]}]
  }
}
```

## 3. Codex

```sh
tmp=$(mktemp -d)
git clone --depth 1 https://github.com/007hacky007/linux-perf-debugging "$tmp/repo"
mkdir -p ~/.agents/skills
cp -R "$tmp/repo/skills/linux-perf-debugging" ~/.agents/skills/
rm -rf "$tmp"
```

For one project only, copy it to `.agents/skills/` in that project instead. Codex picks up new skills
automatically; if it does not list the skill, tell the user to restart Codex.

The command guard does not run by itself in Codex. Codex hooks can only deny, so the guard has a mode for that:
`sh ~/.agents/skills/linux-perf-debugging/guard/guard.sh hook-deny-only` reads the PreToolUse JSON on stdin. We
have not tested it in Codex; tell the user that before they set it up. The command log needs Claude Code's hooks
and is not available in Codex.

## 4. Other agents

Clone the repository as in step 3 and copy `skills/linux-perf-debugging` to the folder your agent loads skills
from. The skill is self-contained: `SKILL.md` links its `references/` and `scripts/` by relative path.

## 5. Report back

Tell the user where the skill was installed, and suggest a first test: "This server is slow. What do you check
first?" The skill should ask whether to run commands itself (auto mode) or hand them over to be run and pasted
back (careful mode).
