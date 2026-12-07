# Subagent

English | [中文](subagent.zh.md)

## Scope

This document fixes `eutopia-tool-subagent`: the call a model makes to delegate work, what it
carries, and what comes back. It does not define how a child is started, seeded or reclaimed —
that is [Subagent](https://github.com/Astra-Lab-Group/eutopia-delegation/blob/master/docs/reference/subagent.md)
— and it does not decide whether a call is permitted, which is
[Permission](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/permission.md).

## The call

**A model delegates by naming a provider and stating the task.**

```scheme
(subagent-call
  (provider 'fork)                 ; spawn | fork | acp
  (task "Read the migration and report what is missing")
  (tools '(read_file grep))        ; optional; defaults to the caller's own set
  (cwd "/srv/project"))            ; optional; inherits the caller's otherwise
;; =>
(subagent-result
  (child-id ...)
  (status 'complete)               ; complete | failed | reclaimed
  (answer ...))
```

| Field | Meaning |
|:--|:--|
| `provider` | Which implementation starts the child |
| `task` | What the child is asked to do |
| `tools` | What the child may call; a subset of the caller's, never a widening |
| `cwd` | Where the child starts; a relative path resolves against the caller's directory |

**A tool set may only narrow.** The child's available tools are a subset of the caller's, so
what a child can do is bounded by what the caller could do. A tool set that widened at a
subagent boundary would let a model grant itself capability through a delegation.

**The answer arrives as a result, not as a message in the caller's session.** The child has its
own session; the caller sees the answer and the identifier that leads to the record behind it.

## The child has no identity of its own

**A subagent is a tool of the agent that creates it.** It inherits no identity: the parent
chooses what it may do, and the deployment's identity — name, role, persona — stays the parent's.

**A tool set narrows, it does not describe.** What a subagent may do is a property of the call
that created it: a subset of the parent's tools, the material passed with the task, and nothing
else.

**A subagent may not ask a question.** Asking is a conversation with a person, and a tool does
not hold one. A subagent that needs an answer it cannot derive returns the unresolved question
in its result, and the parent asks.

## Reclamation

**The handle the call returns ends the child.**

| Event | What happens |
|:--|:--|
| The child finishes | Its answer returns; the handle is spent |
| The caller unloads | Every child it started is reclaimed |
| The handle is called early | The child stops; its result is whatever it had produced |

**Reclamation is the revert of the effect that created the child,** not a shutdown the caller
must remember to make.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Starting, seeding or reclaiming a child | `eutopia-subagent` |
| Deciding whether a delegation is permitted | `eutopia-permission` |
| Asking the model's operator a question | `eutopia-tool-ask-user` |
| Keeping a child's record | The session, in its own repository |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| A tool set may only narrow | A child cannot widen what the caller may do |
| The child inherits no identity | One deployment has one identity, however many children it runs |
| A subagent may not ask | A delegation never becomes a conversation with a person |
| The answer arrives as a result | One path for a result, not two |
| The handle ends the child | No orphan survives the caller that started it |
