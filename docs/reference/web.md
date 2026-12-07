# Web

English | [中文](web.zh.md)

## Scope

This document fixes `eutopia-tool-web`: fetching a page and searching the web. It does not define
any provider — a provider is a module — and it does not decide whether the network is reachable,
which is a sandbox policy.

## Two tools, one provider seam

| Tool | Asks for |
|:--|:--|
| `web_fetch` | The content of one URL, as text |
| `web_search` | A list of results for a query |

**Both reach `ctx.web`, which selects a provider.** The tool owns the schema and the
model-facing contract; the provider owns the protocol.

**A provider is a value of `config`, not a component** — the same arrangement as the model layer.
Which search backend, which HTTP client, which API key: the component reads them and adapts.

## What a fetch returns

| Part | Why |
|:--|:--|
| The content, converted to text | A model reads text, not HTML |
| The final URL, after redirects | A model that followed a redirect must know where it landed |
| The content type | So an unexpected type is visible rather than silently mishandled |

**The final URL is part of the result.** A redirect is visible.

**A conversion to text is lossy, and the loss is the point.** Returning raw HTML spends context on
markup; the model wants what the page says.

## What a search returns

| Part | Why |
|:--|:--|
| Title, URL, snippet | Enough to decide whether to fetch |
| A declared count | So a model knows the list is not everything |

**A snippet is a pointer, not a summary.** It carries enough to choose what to fetch.

## When a provider is missing

**The tool stays registered and fails with a structured error.** "I cannot search" is
distinguishable from "searching is not something I do".

| Situation | Result |
|:--|:--|
| No provider configured | An error naming the missing provider |
| The provider cannot authenticate | An error naming the credential, not its value |
| The credential reference itself does not resolve | An error naming the reference as written — the name the operator configured, never the value it was meant to hold |
| The provider returned an error | The provider's error, as a failure |

**Authentication is reported, not retried silently.** An expired credential is an operator's
problem.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Speaking any provider's protocol | The provider module |
| Deciding whether the network is reachable | The sandbox policy |
| Resolving a credential | `eutopia-credentials` |
| Judging whether a page is true | Nobody |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| Fetch reports the final URL | A model knows where a redirect took it |
| Search reports a declared count | A snippet list is not mistaken for the web |
| A missing provider fails structurally | "Cannot search" is distinguishable from "do not search" |
| No silent retry of authentication | An expired credential surfaces as itself |
