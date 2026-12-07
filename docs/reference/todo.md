# Todo

English | [中文](todo.zh.md)

## Scope

This document fixes `eutopia-tool-todo`: a task list the model maintains across a turn. It does
not define the session record it writes into — that is
[Session](https://github.com/Astra-Lab-Group/eutopia/blob/master/docs/session.md) — and it does
not decide whether a task is worth doing.

## A list, replaced whole

**Every call writes the entire list.** There is no add, no remove, no reorder as separate
operations.

| Why whole | Because |
|:--|:--|
| The model holds the plan | A partial update requires it to remember what it did not say |
| Replay is last-write-wins | One snapshot is one event, and a fold over snapshots is trivial |
| A stale item cannot hide | Anything not in the newest list is not on the list |

**A partial update is not an operation.** The model's intention is the whole list; the list it
writes is the list.

## How many may be in progress

**Whether several items may be in progress at once is declared when the tool is composed, with no
default.** A composition that omits it fails at load; a value that is not a boolean is rejected.

| Value | What the list allows |
|:--|:--|
| `true` | Several items marked in progress — for an agent running work in parallel |
| `false` | One at a time — the single-active discipline |

**There is no default because the two are not interchangeable.** An agent that runs a subagent and
a command at once needs `true`; an agent that works one thing at a time is lied to by a list showing
three things started. Picking one silently would put the wrong discipline under whichever agent
got the other's value.

## What a todo is not

| Not a todo list | What that is |
|:--|:--|
| Memory | A todo dies with the task; memory is meant to outlive it |
| A plan the harness enforces | It is the model's own bookkeeping |
| A record of what was done | The session record is |
| A source of truth for the user | The interface reads the session, and the list is one entry in it |

**Nothing enforces the list.** A model may write a list, ignore it, and write another. The list
is the model's own bookkeeping.

## Where it lives

**A todo write appends a snapshot to the calling agent's session.** The list is not state held by
this tool: it is an event in the record, and the current list is the newest snapshot.

**A caller with no owning agent is rejected.** The list belongs to an agent's task; a call from
outside one has no list to replace.

**The list survives a restart and appears on resume, because it is an event in the record.**

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| Every call replaces the list | No partial update to reconstruct |
| The list is session state | It survives a restart and appears on resume |
| Nothing enforces it | The model's bookkeeping is not a harness workflow |
| It is not memory | A task's list does not become a permanent fact |
