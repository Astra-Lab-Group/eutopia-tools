# Working agreement

Read this before changing anything in this repository. It states what must stay true, not how to
do a task.

## What this repository is

The tool surface of Eutopia: eight components — the registry a tool is declared to, and the seven
tools a complete agent has. The contracts are the deliverable until `PLAN` says otherwise.

The design this implements is [Eutopia's architecture](https://github.com/Astra-Lab-Group/eutopia).
Where this repository and that document disagree about a boundary, the architecture wins.

## Hard rules

1. **A tool orchestrates a capability; it does not implement one.** A terminal tool starts `rg`; a
   web tool asks `ctx.web`. Reimplementing a capability in a tool is how one tool becomes a second
   source of truth for it.
2. **The registry validates and dispatches; it does not execute.** A registry that also ran the
   work would be a place every tool is written in.
3. **A non-zero exit is output, not an error.** `rg` finding nothing exits 1. Reporting that as a
   failure teaches a model that finding nothing is a bug.
4. **A refusal is distinguishable from a failure.** They lead to different next actions.
5. **Truncation is stated, never silent.** A model must not reason from a part believing it is
   the whole.
6. **A skill grants nothing.** It is text in a context; prose is not a boundary.
7. **These components are necessary, not optional.** What is genuinely optional arrives as an
   ecosystem plugin, never shipped here.
8. **`master` receives nothing but merges.** Work on `feature/<topic>`, merge into `development`,
   reach `master` through a pull request.
9. **No private topology in committed content.**

## Document rules

- Type first: reference states *what*, explanation states *why*, how-to states *steps*.
- Each document has a scope section stating what it fixes and at what granularity.
- Links, never copies. Mermaid for diagrams.

## Commits

- Signed; the identity is in `AGENTS.local.md`.
- The message states what became true, not what was edited.
