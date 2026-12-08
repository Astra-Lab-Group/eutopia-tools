# Credential

Finds a credential for a model: an agent asks this rather than searching its memory or
guessing at a value.

`eutopia-tool-credential` is the component this document is the contract for.

## Scope

This document fixes the credential tool: what it offers the model, where its values come
from, and what it deliberately does not do. It does not fix the store behind it, which is
the credential seam's, nor the harness's own credentials, which
`eutopia-keyring` holds and no model-facing component reads.

## What the model gets

A way to ask for a credential by name and receive the value, or learn that none is
configured.

**The model asks; it does not search.** A tool that offered search over secrets would
invite the model to read values it has no business seeing. The model names what it needs,
and the component either has it or does not.

**A credential the model did not ask for is never presented.** There is no ambient
disclosure: nothing arrives in a context because it happened to be configured.

## Where the values come from

From the credential store, resolved per operation. A rotated value reaches the next
operation without a restart and without an edit to configuration.

**The tool reads the agent domain, and appends to the user domain.** A harness credential
is not reachable here — `eutopia-keyring` holds it, and no component running on behalf of a
model reads it. A user-domain entry's standard fields belong to the user; this tool may
append to such an entry, because a token for an account the user already holds belongs on
that account's entry, but it does not write the fields the user owns.

## What this tool does not do

It does not decide what a model may ask for. Whether an agent can reach a credential is a
composition question; the tool answers what it was asked.

It does not decide what a credential unlocks. A credential authenticates; what it
authorises is the receiving system's question.

It does not store a credential of its own. It reads and appends through the store; the
store owns the values.

## Composition

`tool-credential` is named in the composition alongside the tools the model may call, so a
deployment whose model never needs a credential registers no such tool.

## The obligation it carries

The layer this belongs to is necessary: a complete agent reaches systems that require it to
prove who it is. `tool-credential` ships with the harness, and it has no "disabled"
configuration — a deployment whose model never needs a credential registers no such tool,
rather than switching the component off.
