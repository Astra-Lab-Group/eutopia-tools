# Web

English | [中文](web.zh.md)

## Scope

This document fixes `eutopia-tool-web`: fetching a page and searching the web. It does not define
a search backend or an HTTP policy — a provider is a module — and it does not decide whether the
network is reachable, which is a sandbox policy. It does carry one provider of its own, the
built-in one, for a document that names none (§The built-in provider).

## Two tools, one provider seam

| Tool | Asks for |
|:--|:--|
| `web_fetch` | The content of one URL, as text |
| `web_search` | A list of results for a query |

**Both reach `ctx.web`, which selects a provider.** The tool owns the schema and the
model-facing contract; the provider owns the protocol.

**A provider is a value of `config`, not a component** — the same arrangement as the model layer.
Which search backend, which HTTP client, which API key: the component reads them and adapts.

**The value a document carries is a name, not a procedure.** A document is read as data, so a
`lambda` written into it comes back as a list and applying it fails; the name is what survives
being written down. The component resolves it through `register-web-provider!`, which a
provider's module calls as it loads — the way the model layer registers a format
(model.md §Providers) — and a deployment loads that module by naming it in its profile.

```scheme
;; in the provider's own module, as it loads
(register-web-provider! 'searxng provider)

;; in the instance document
(component (id tool-web) (config ((provider searxng) (credential "env:SEARCH_KEY"))))
```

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

## The built-in provider

**A document that names no provider gets the built-in one.** It fetches over HTTP and it has no
search backend, so a search answers an empty list with a declared count of zero — the honest
shape for a provider that was asked to search with nowhere to search (§What a search returns).
A deployment that configured nothing therefore has a web that works, rather than two tools that
are registered and always fail.

**A name no module registered refuses, and the refusal names it.** Fetching with the built-in
instead would turn a configuration mistake into a silent wrong answer.

## When a provider is missing

**The tool stays registered and fails with a structured error.** "I cannot search" is
distinguishable from "searching is not something I do".

| Situation | Result |
|:--|:--|
| No provider configured | The built-in provider (§The built-in provider) |
| A name no module registered | An error naming the name |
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
| An unregistered name refuses by name | A configuration mistake is visible as one, not hidden by a working fetch |
| No silent retry of authentication | An expired credential surfaces as itself |
