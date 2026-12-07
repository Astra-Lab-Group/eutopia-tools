# Files

English | [中文](files.zh.md)

## Scope

This document fixes `eutopia-tool-fs`: reading a window of a file, writing one, editing part of
one, and patching several. It does not define the file capability's provider — see
`eutopia-workspace` — and it does not decide whether a write is permitted.

## Reading is a window, not a file

**A read names a path and, optionally, a window.** Nothing else.

| Part | Why |
|:--|:--|
| Path | What to read |
| Offset and limit | Which part, when the whole will not fit |
| Total size, and whether this window is all of it | So a model knows whether it is reasoning from a part |

**The window is reported as a window.** The result states the file's true size and whether the
window reached the end.

**Lines are numbered in the result, and the numbering is not part of the content.** The numbers
are how a later edit names a line.

## Writing is not patching

| Operation | What it means |
|:--|:--|
| Write | Replace the file's content entirely |
| Edit | Replace one exact string with another |
| Patch | Apply several replacements in one call |

**A write replaces; it does not merge.** Changing one line is a whole-file write or an edit.

**An edit names an exact string, and refuses if it does not match exactly once.** Two matches
mean the model did not know which one it meant; zero matches mean it was working from a stale
read. Both are errors that name what happened, not a silent first-match replacement.

**A non-unique match is refused, never replaced on first match.**

## Patch

**A patch is several edits validated as one.** Either every replacement matches exactly once and
all are applied, or none is.

**All-or-nothing is the point.** A patch that applied three of five replacements leaves the file
in a state no one wrote, and the model has no way to know which three.

## What is not a file tool's job

| Not this tool's | Whose |
|:--|:--|
| Deciding what "inside the workspace" means | `eutopia-sandbox-policy` |
| Confining a path | The policy, enforced by the sandbox |
| Whether a write is allowed | `eutopia-permission` |
| Finding files | `eutopia-tool-search` |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| A window is reported as a window | A model never reasons from a part believing it is whole |
| Write replaces, never merges | No guessing what the model meant |
| Edit refuses a non-unique match | One intended change does not become fifty |
| Patch is all-or-nothing | A failed patch changes nothing |
