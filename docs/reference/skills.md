# Skills

English | [中文](skills.zh.md)

## Scope

This document fixes `eutopia-skill`: how a named skill is resolved, and how it reaches a prompt.
It does not define what a skill file contains — that is a provider's format — and it does not
define prompt assembly, which is `eutopia-system-prompt`.

## A skill is a name and a body

**A skill is resolved by name from whatever providers are registered, and the winner is merged
into what the model can see.**

| Part | Meaning |
|:--|:--|
| Name | How the model asks for it |
| Summary | What the model reads before deciding |
| Body | What is injected once it decides |

**Resolution merges providers; it does not choose one.** A deployment may have a skill on the
filesystem and another supplied by an extension, and the registry sees one catalogue.

**A name resolves to one skill, and a duplicate is an error rather than a last-wins.** With
last-wins, which skill applies depends on registration order.

## Injection

**A skill is not in the prompt until the model asks for it.** The catalogue carries names and
summaries; the body enters the context on demand.

| Stage | What the model sees |
|:--|:--|
| Before asking | The name and the summary |
| After asking | The body, in the context, as a tool result |

**The catalogue carries names and summaries; a body enters the context when the model asks for
it.**

**A body is injected once.** Asking twice does not duplicate it.

## What a skill is not

| Not a skill | What that is |
|:--|:--|
| A tool | A tool is called and returns; a skill is text the model reads |
| A permission | A skill cannot grant what the policy forbids |
| A component | A skill is data; the component is the registry |
| Code | A skill may describe a procedure; running it is a tool's job |

**A skill cannot change what the model may do.** It is text in a context.

## Providers

**Where a skill comes from is a provider's decision.** A filesystem provider reads a directory; an
extension supplies its own. The registry does not know.

**A filesystem provider walks the directory tree.** One skill is a directory holding a
`SKILL.md`; a skills directory may hold them directly or group them into category directories
(`creative/archify/SKILL.md`), and both are read. A directory holding a `SKILL.md` is one skill
and is not walked further; the walk stops at a fixed depth so a symlink loop cannot hang it.

**A provider that cannot be reached degrades to fewer skills, and says so.** A missing directory
is not an error that stops the harness; it is a catalogue that is smaller than expected, and a
deployment that lost its skills should be able to see that.

## What this component guarantees

| Guarantee | Consequence |
|:--|:--|
| Resolution merges providers | A deployment's skills are one catalogue |
| A duplicate name is an error | Which skill applies does not depend on load order |
| A body is injected on demand | The window holds skills the task needs |
| A body is injected once | No context spent on a second copy |
| A skill grants nothing | Prose is not a boundary |
