# Search

English | [中文](search.zh.md)

## Scope

This document fixes `eutopia-tool-search`: finding files by name, and finding content inside
them. It does not define the file capability — that is `eutopia-tool-fs` — and it does not decide
which paths may be searched, which is a policy decision.

## Two questions, two tools

**"Which files exist" and "which files contain this" are different questions**, and answering one
with the other is how a model spends a turn enumerating a directory it could have filtered.

| Question | Operation |
|:--|:--|
| Which files match this name pattern | `glob` |
| Which files contain this text | `grep` |

**Both are answered by a program, not by this harness.** The search runs `rg` through
`eutopia-subprocess`.

**This component is spawn-backed, and that is why it is separate from `eutopia-tool-fs`.** A file
tool reaches a provider that abstracts a filesystem; this one starts a process.

## Results

| Part | Why |
|:--|:--|
| The path | Relative to the workspace root, so a model can pass it to another tool |
| The line number | So an edit can name a location |
| The matching line | What matched, with enough context to judge |

**Paths are relative to the workspace root.** An absolute path ties a result to one machine.

**Zero matches is a result, not an error.** A non-zero exit is output here, and the tool reports
"nothing matched" rather than a failure — see [Terminal](terminal.md) for why that distinction is
the tool's to make.

## Bounds

**A search has a result bound, and it is stated.** A pattern matching ten thousand lines returns
the bound, and says how many were not shown.

**A result bound exists because a search result is context.**

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Reading a file's content | `eutopia-tool-fs` |
| Deciding which paths may be searched | The resolved sandbox policy |
| Interpreting a pattern beyond the program's own syntax | The program |
| Ranking results by relevance | The program's own order |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| Name and content search are separate operations | A model filters rather than enumerates |
| Search runs a real search program | Speed and correctness are not reimplemented |
| Paths are workspace-relative | A result survives a redeployment |
| Zero matches is a result | Finding nothing is not a failure |
| The bound is stated | A model knows what it did not see |
