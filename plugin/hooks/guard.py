"""PreToolUse hook: keep Claude's own tools out of SOURCE and the word lists.

    guard.py SOURCE ROOT [FOLDER...]  < tool call (JSON)

The documents should reach the model only as the redacted copies the redacter
server makes of SOURCE, in ROOT. This hook denies any tool call but the
server's own that could reach SOURCE, so Read, Grep, Bash and the like can't
open the originals. In ROOT each session has a folder named after its id:
Claude reads and changes the copies in its own session's with any tool, and
the rest of ROOT is denied like SOURCE. To the server's own tools' input it
adds the session's id (`SESSION_ARG`), which the server picks the folder by; where
it can't, it has the model send the id, and checks it (`ask_for_session`). It is
a guard against mistakes, not a sandbox: a script or a variable can still
reach a folder without naming it.

A call is denied when (`blocked`):

- the session's folder is inside SOURCE, for every tool but the
  server's own and a few that never touch files (`NO_FILE_TOOLS`): from there,
  any tool can reach the documents by a relative name;
- any text in its input names a path inside SOURCE: the folder in full,
  as ~/... or $HOME/..., through the link the user configured or the folder it
  points to, or relative to the session's folder. Each argument is read whole
  and split into words as a shell would, so this covers shell commands and
  tools whose names and arguments aren't known here, and prose, where only
  ROOT may be named;
- it names or is in the session's folder of copies, and a relative path in it
  leads from there to another of these folders (`climbs`);
- a path it is given is a folder above SOURCE (~, the home folder,
  ~/Redacter...), since searching or listing it, or a `cd` into it, reaches
  below. For Claude Code's own tools only paths and commands count; for other
  tools every argument but prose;
- it searches or runs commands in the session's folder (`SHELL_TOOLS`, a
  `command` argument, or Glob and Grep without a path) while that folder is
  above SOURCE.

The last two count only the folders that exist here (`present`): in a cloud
session linked to the user's computer this hook runs in the cloud, whose home
holds none of them, and the session starts in that home, where every command
would otherwise be denied. The server's start makes them on the computer.

Every folder given is protected alike; the plugin also passes its word list
folder, since the lists hold the very values to hide, its logs folder, and the
folder of restored documents, which hold the real values again.
Each decision is appended to the file named by REDACTER_GUARD_LOG, if set: the
time, the tool's name, and allowed or blocked with the reason, never the call's
arguments, which can hold names too (`log`).

A call that can't be checked, for any reason, is denied too. Standard library
only, and no import of redacter: it runs before every tool call, so it must
start fast and can't wait for the server's environment.
"""

from __future__ import annotations

import json
import os
import re
import shlex
import sys
import time
from collections.abc import Iterable, Iterator

# The server's own tools, named after the plugin and its server "redacter":
# the redacter plugin on macOS and Linux, redacter-windows on Windows
# (.claude-plugin/marketplace.json). A cloud session linked to the user's
# computer reaches them through its remote-devices server, whose name comes
# first (mcp__remote-devices__plugin_redacter_redacter__read_text_file).
SERVER_TOOLS = re.compile(
    r"mcp__(?:remote-devices__)?plugin_redacter(?:-windows)?_redacter__\w+"
)
# Through that server, a hook may not change a call: it would run in another
# environment than the hook (`ask_for_session`).
REMOTE_TOOLS = "mcp__remote-devices__"
PATH_KEYS = ("file_path", "path", "notebook_path")
COMMAND_KEYS = ("command", "cmd", "script")
SHELL_TOOLS = {"Bash", "PowerShell"}
# Search everything below their path, which is the session's folder if none.
RECURSIVE_TOOLS = {"Glob", "Grep"}
# Claude Code's own tools: for these, only paths and commands are read as paths.
KNOWN_TOOLS = {
    "Read", "Write", "Edit", "MultiEdit", "NotebookEdit", "Glob", "Grep", "LS",
    "Bash", "PowerShell", "WebFetch", "WebSearch", "TodoWrite", "Task", "Agent",
    "Skill", "ToolSearch", "AskUserQuestion",
}  # fmt: skip
# Tools that never read or write files, allowed even in a session inside a folder.
NO_FILE_TOOLS = {
    "WebSearch", "WebFetch", "TodoWrite", "Skill", "ToolSearch",
    "AskUserQuestion", "Task", "Agent",
}  # fmt: skip
# Text, not paths: never split into words to look for a folder above one.
PROSE_KEYS = {
    "content", "new_string", "old_string", "new_source", "description",
    "prompt", "question", "query", "message", "text", "title", "body", "label",
}  # fmt: skip
# Commands that move to another folder, as in a shell or a script.
MOVES = re.compile(r"\b(?i:cd|pushd|chdir|sl|Set-Location|Push-Location)\b|(?<!\S)-C\b")
WORD_SPLIT = re.compile(r"""[\s'"`;&|()<>=]+""")
GLOB_CHARS = re.compile(r"[*?\[{]")
HOME_VARS = ("${HOME}", "$HOME", "$env:USERPROFILE", "%USERPROFILE%")
IGNORE_CASE = sys.platform in ("darwin", "win32")
# A new guard log is started past this size, keeping the one before.
LOG_BYTES = 5_000_000

# The argument that tells the server the session, and what its id may be: the
# same as in src/redacter/mcp_server/sessions.py. A session with no id gets
# the folder NO_SESSION there.
SESSION_ARG = "redacter_session"
SESSION_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]{0,99}")
NO_SESSION = "shared"

TAIL = (
    " Don't read, search, list or change that folder with this or any other "
    "tool. Use the redacted copies of the documents instead, with the personal "
    "data replaced by alias tokens: the redacter server's tools list and read "
    "them (list_directory, search_files, read_text_file), and your own tools may "
    "read and change them in this session's folder, whose path "
    "list_allowed_directories gives."
)
REASONS = {
    "inside": "this call names a path in one of the user's private Redacter folders.",
    "other": "this call reaches the redacted copies outside this session's "
    "folder, which belong to other sessions. The user can add a document to "
    "this session too, with add_documents.",
    "above": "this call reaches a folder that holds the user's private "
    "documents. A lone / or ~ in a command counts as "
    "such a folder, so a script that only makes or changes your own files "
    "(a division, Path.home()) is blocked inline: write it to a file in your "
    "working folder and run that file.",
    "session_above": "this session's folder holds the user's private "
    "documents, so commands and searches from it can reach them. "
    "Your own files can still be read and written by their full path. Ask the "
    "user to start the session in another folder to run commands.",
    "session": "this session's folder is inside one of the user's private "
    "Redacter folders, so any tool can reach what it holds. "
    "Ask the user to start the session in another folder.",
    "error": "this call couldn't be checked, so it might reach the user's "
    "private documents.",
}


def home() -> str:
    return os.path.expanduser("~")


def variants(value: str) -> list[str]:
    """A configured folder as written (expanded) and as it really is."""
    value = value.strip()
    if not value:
        return []
    given = os.path.abspath(os.path.expanduser(value))
    real = os.path.realpath(given)
    return [given] if norm(given) == norm(real) else [given, real]


def norm(path: str) -> str:
    path = os.path.normpath(path)
    return path.lower() if IGNORE_CASE else path


def inside(path: str, top: str) -> bool:
    path, top = norm(path), norm(top)
    return path == top or path.startswith(top.rstrip(os.sep) + os.sep)


def above(path: str, top: str) -> bool:
    return inside(top, path) and norm(top) != norm(path)


def spellings(top: str, cwd: str) -> set[str]:
    """Ways a command or pattern might name the folder `top` in full."""
    forms = {top}
    for base in {home(), os.path.realpath(home())}:
        if above(base, top):
            rel = os.path.relpath(top, base)
            forms |= {f"~/{rel}", f"$HOME/{rel}", f"${{HOME}}/{rel}"}
            # Under any home: a cloud session linked to the user's computer
            # names the folder in full there, under a home that isn't this
            # one. A whole folder name only, not ~/xRedacter/...
            forms.add(f"/{rel}")
            if os.sep == "\\":
                forms |= {
                    f"~\\{rel}",
                    f"$env:USERPROFILE\\{rel}",
                    f"%USERPROFILE%\\{rel}",
                }
    if above(cwd, top):
        forms.add(os.path.relpath(top, cwd))
    if os.sep == "\\":
        forms |= {form.replace("\\", "/") for form in forms}
    return {form.lower() if IGNORE_CASE else form for form in forms}


def strings(value: object) -> list[tuple[str | None, str]]:
    """Every string in a tool's input with the key it is under, however nested."""
    out, stack = [], [(None, value)]
    while stack:
        key, item = stack.pop()
        if isinstance(item, str):
            out.append((key, item))
        elif isinstance(item, dict):
            stack.extend((str(k), v) for k, v in item.items())
        elif isinstance(item, list):
            stack.extend((key, v) for v in item)
    return out


def words(text: str) -> set[str]:
    """The argument whole, and split into words, as a shell might."""
    out = {text.strip()}
    out.update(word for word in WORD_SPLIT.split(text) if word)
    try:
        lexer = shlex.shlex(text, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        out.update(lexer)
    except ValueError:
        pass
    return out


def as_path(word: str, cwd: str) -> str:
    """Where `word` points if it is a path: ~ and $HOME expanded, relative to
    the session's folder, a glob cut back to the folder it starts from."""
    for var in HOME_VARS:
        if word.startswith(var):
            word = home() + word[len(var) :]
            break
    word = os.path.expanduser(word)
    match = GLOB_CHARS.search(word)
    if match:
        word = word[: match.start()]
        cut = max(word.rfind("/"), word.rfind(os.sep))
        word = word[: cut + 1]
    return os.path.realpath(os.path.join(cwd, word or "."))


def is_prose(tool: str, key: str | None) -> bool:
    """Whether an argument is text rather than a path or a command: a prose
    key, or any argument of Claude Code's tools that never touch files."""
    return key in PROSE_KEYS or tool in NO_FILE_TOOLS


def climbs(
    tool: str, texts: list[str], cwd: str, folders: list[str], own: list[str]
) -> Iterator[str]:
    """Where the relative paths in a command lead once it has moved into the
    session's folder (`cd ~/Redacter/redacted/ID && cat ../../originals/x`):
    from that folder and each one in it that the command names, and to the
    private folders from any depth, as it may have made or entered others."""
    every = {word for text in texts for word in words(text)}
    climbing = [w for w in every if ".." in re.split(r"[/\\]", w)]
    if not climbing:
        return
    home_dirs = [os.path.realpath(top) for top in own]

    def in_own(path: str) -> bool:
        return any(inside(path, top) for top in home_dirs)

    moves = tool not in KNOWN_TOOLS or any(MOVES.search(text) for text in texts)
    bases = {cwd} if in_own(cwd) else set()
    if moves:
        named = {as_path(word, cwd) for word in every}
        bases |= {p for p in named if in_own(p) and not os.path.isfile(p)}
    if not bases:
        return
    for word in every:  # and the folders in those: cd ID && cd letters
        for base in list(bases) if len(bases) < 20 else ():
            path = as_path(word, base)
            if in_own(path) and os.path.isdir(path):
                bases.add(path)
    for word in climbing:
        for base in bases:
            yield as_path(word, base)
        parts = os.path.normpath(word).split(os.sep)
        while parts and parts[0] == os.pardir:
            for top in home_dirs:
                path = as_path(os.path.join(*parts), top)
                if any(inside(path, private) for private in folders):
                    yield path
            parts = parts[1:]


def blocked(
    tool: str,
    tool_input: dict,
    cwd: str,
    folders: list[str],
    root: list[str] = (),
    own: list[str] = (),
) -> str | None:
    """Why the call is denied (a key of REASONS), or None to allow it. In
    `root`, only `own`, the session's folder, is open."""

    def reached(path: str) -> str | None:
        if any(inside(path, top) for top in folders):
            return "inside"
        if any(inside(path, top) for top in root):
            return None if any(inside(path, top) for top in own) else "other"
        return None

    if tool not in NO_FILE_TOOLS and reached(cwd):
        return "session"
    remote = tool.startswith(REMOTE_TOOLS)

    def fold(text: str) -> str:
        """Text as it is compared with the folders' names. The user's computer
        may be a Windows one, whatever this is: C:\\Users\\... names the same
        folder there, in any case."""
        if remote:
            text = re.sub(r"[\\/]+", "/", text)
        return text.lower() if remote or IGNORE_CASE else text

    def names(tops: Iterable[str]) -> set[str]:
        return {fold(form) for top in tops for form in spellings(top, cwd)}

    forms, root_forms = names(folders), names(root)
    # The session's folder by any of its names, whole: not one that only
    # starts like it.
    own_forms = sorted(names(own), key=len)
    own_rx = re.compile(
        "(?:" + "|".join(map(re.escape, reversed(own_forms))) + r")(?![\w-])"
    )
    known = tool in KNOWN_TOOLS
    # Only a folder that exists here can be reached from above.
    present = [top for top in [*folders, *root] if os.path.exists(top)]
    for key, text in strings(tool_input):
        folded = fold(text)
        if any(form in folded for form in forms):
            return "inside"
        if is_prose(tool, key):
            continue
        rest = own_rx.sub("", folded) if own_forms else folded
        if any(form in rest for form in root_forms):
            return "other"
        # A path given above a folder reaches into it. For Claude Code's own
        # tools only paths and commands are read so; Glob's pattern is a path.
        check_above = not known or key in PATH_KEYS or key in COMMAND_KEYS
        check_above |= tool == "Glob" and key == "pattern"
        for word in words(text):
            path = as_path(word, cwd)
            if why := reached(path):
                return why
            if check_above and any(above(path, top) for top in present):
                return "above"
    commands = [text for key, text in strings(tool_input) if not is_prose(tool, key)]
    for path in climbs(tool, commands, cwd, folders, list(own)):
        if why := reached(path):
            return why
        if any(above(path, top) for top in present):
            return "above"
    if any(above(cwd, top) for top in present):
        shell = tool in SHELL_TOOLS or any(key in tool_input for key in COMMAND_KEYS)
        has_path = any(tool_input.get(key) for key in PATH_KEYS)
        if shell or (tool in RECURSIVE_TOOLS and not has_path):
            return "session_above"
    return None


def session_of(event: dict) -> str | None:
    """The session's id, or None if there is none that can name a folder."""
    session = event.get("session_id")
    if isinstance(session, str) and SESSION_ID.fullmatch(session):
        return session
    return None


def with_session(event: dict) -> dict | None:
    """The input of a call to the server's own tools with the session's id,
    in place of any the call had; None for any other call. It carries no
    decision, so the user is asked as for any tool."""
    tool_input = event.get("tool_input") or {}
    tool = event["tool_name"]
    if not SERVER_TOOLS.fullmatch(tool) or type(tool_input) is not dict:
        return None
    if tool.startswith(REMOTE_TOOLS):
        return None
    changed = {k: v for k, v in tool_input.items() if k != SESSION_ARG}
    if session := session_of(event):
        changed[SESSION_ARG] = session
    return changed if changed != tool_input else None


def ask_for_session(event: dict) -> str | None:
    """What to tell the model when its call to the server on the user's
    computer, from a linked cloud session, lacks the session's id or has
    another; None if the call is right, or is any other call. The hook can't
    add the id there, so the model sends it, and only this session's passes."""
    tool = event["tool_name"]
    if not SERVER_TOOLS.fullmatch(tool) or not tool.startswith(REMOTE_TOOLS):
        return None
    tool_input = event.get("tool_input") or {}
    given = tool_input.get(SESSION_ARG) if isinstance(tool_input, dict) else None
    session = session_of(event) or NO_SESSION
    if given == session:
        return None
    return (
        "Not blocked: the redacter plugin needs this session's id with each call "
        "to the redacter server, and can't add it by itself in a session linked "
        "to the user's computer. Make the same call again, and every later one, "
        f'with the argument {SESSION_ARG} set to "{session}".'
    )


def deny(why: str) -> int:
    return refuse("Blocked by the redacter plugin: " + REASONS[why] + TAIL)


def refuse(reason: str) -> int:
    decision = {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": reason,
    }
    print(json.dumps({"hookSpecificOutput": decision}))
    return 0


def check(argv: list[str], event: dict) -> str | None:
    folders = [v for value in [*argv[1:2], *argv[3:]] for v in variants(value)]
    root = variants(argv[2]) if len(argv) > 2 else []
    own = [os.path.join(top, session_of(event) or NO_SESSION) for top in root]
    tool = event.get("tool_name")
    tool_input = event.get("tool_input")
    # The hook runs in the session's folder, should an event leave it out.
    cwd = event.get("cwd") or os.getcwd()
    if not isinstance(tool, str) or not isinstance(cwd, str):
        return "error"
    if not folders or SERVER_TOOLS.fullmatch(tool):
        return None
    if tool_input is None:
        tool_input = {}
    elif not isinstance(tool_input, dict):
        tool_input = {"input": tool_input}
    return blocked(tool, tool_input, os.path.realpath(cwd), folders, root, own)


def log(tool: object, why: str | None) -> None:
    """One line in REDACTER_GUARD_LOG: when, which tool, and the decision.
    A log that can't be written never changes the decision. Only into a
    folder that exists: the server's start makes it, and one made here would
    count as a folder to guard (`present`), as in a cloud session's home."""
    path = os.environ.get("REDACTER_GUARD_LOG")
    if not path or not os.path.isdir(os.path.dirname(path)):
        return
    try:
        name = tool if isinstance(tool, str) and tool else "?"
        name = re.sub(r"\s", "_", name)[:120]
        decision = f"blocked: {why}" if why else "allowed"
        if os.path.exists(path) and os.path.getsize(path) > LOG_BYTES:
            os.replace(path, path + ".1")
        with open(path, "a", encoding="utf-8") as out:
            out.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {name} {decision}\n")
    except OSError:
        pass


def main(argv: list[str]) -> int:
    tool = None
    try:
        # The event is UTF-8 JSON; stdin's own encoding is the code page on Windows.
        event = json.loads(sys.stdin.buffer.read().decode("utf-8"))
        tool = event.get("tool_name")
        why = check(argv, event)
        ask = None if why else ask_for_session(event)
        changed = None if why else with_session(event)
    except Exception:  # noqa: BLE001 - a guard that fails must not let the call through
        why, ask, changed = "error", None, None
    log(tool, why or ("no session id" if ask else None))
    if why:
        return deny(why)
    if ask:
        return refuse(ask)
    if changed is not None:
        output = {"hookEventName": "PreToolUse", "updatedInput": changed}
        print(json.dumps({"hookSpecificOutput": output}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
