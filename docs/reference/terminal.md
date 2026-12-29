# Terminal

English | [中文](terminal.zh.md)

## Scope

This document fixes `eutopia-tool-terminal`: what a command call carries, what confines it,
and what the model receives. It does not define the sandbox policy — that is
[Confinement](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/confinement.md)
— and it does not state what a permitted command is, which is a permission decision.

## A command is a string, and that is deliberate

**This tool takes a command line, because a shell is what a terminal is for.** It is the one
tool that must accept one, and the reason it is safe is that the string is interpreted *inside*
a confined process, not by the harness.

| Layer | Who interprets |
|:--|:--|
| The harness | No one — the string is passed whole |
| The confined process | `sh -c` |

**This is the inverse of `eutopia-subprocess`, and the difference is the boundary.** The
process primitive refuses a shell string because it is the boundary itself; this tool provides a
shell inside a boundary that is already established.

## What the model receives

| Part | Why |
|:--|:--|
| Standard output | What the command printed |
| Standard error | What it complained about — kept separate, because a model reads them differently |
| Exit status | Whether it succeeded, and finding nothing is a status not an error |
| Working directory | Where it ran, so a relative path in the output is interpretable |

**Streams are kept apart.** A command that printed its result to standard error and a command
that failed while printing nothing to standard output are different situations, and merging the
two streams destroys the distinction.

**A non-zero exit is reported as a status, not as a tool failure.** `rg` exits 1 when it finds
nothing.

## Confinement

**The command runs under the session's resolved sandbox policy, always.** There is no flag that
widens it, and no environment variable that disables it.

| Situation | Result |
|:--|:--|
| The policy permits the working directory | The command runs |
| The command reaches outside | The host refuses that operation; the command sees an error |
| The command exceeds a resource limit | The host terminates it; the model receives the status |

**The third is the policy working, not a tool failure.** A process killed for exceeding its
memory limit is the constraint doing its job.

**The tool reads `eutopia-sandbox` from the context by key.** The sandbox resolves the
session's policy and establishes it; the tool passes the command to `/bin/sh -c` inside the
confined process, so the string is interpreted there and not by the harness.

**A deployment that loaded no sandbox has no confinement, and the tool refuses every command.**
The refusal is a result the model reads (`confinement-unavailable`): "could not be confined"
and "ran anyway" are never the same outcome.

**A mode is the session's own; a call cannot widen it.** `sandbox-mode` is accepted as a
parameter, and any value other than `workspace-write` is refused (`confinement-refused`) —
no call site opts out of the policy.

## Approval

**A deployment that loads `eutopia-approval` gets a gate; one that does not runs the command
unasked.** The gate is the deployment's choice, and the tool reads the service from the
context by key: `eutopia-approval`.

**Any answer other than `allow` refuses the command** (`approval-refused`): a denial, an
abstention, and an incomplete service alike. A missing answerer is a refusal by absence
(approval.md §When nobody answers), and a service whose interface is incomplete is not a
permission to run — reading an absent answer as a yes turns a broken gate into an open one.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Deciding whether the command may run | `eutopia-permission` |
| Establishing the confinement | `eutopia-sandbox` |
| Resolving the policy | `eutopia-sandbox` |
| Deciding which shell | A `config` value — not a component per shell |
| Presenting output | The interface |

**Which shell is a setting, not a component.** One component per shell is one per platform.

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| The string is interpreted inside the boundary | A shell is available without a shell at the boundary |
| Streams stay separate | A model can tell a complaint from a result |
| A non-zero exit is a status | Finding nothing is not treated as a bug |
| Confinement is unconditional | No call site can opt out |
