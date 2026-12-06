# Web

English | [中文](#中文)

## Scope

This document fixes `eutopia-tool-web`: fetching a page and searching the web. It does not define
any provider — a provider is a module — and it does not decide whether the network is reachable,
which is a sandbox policy.

## Two tools, one provider seam

| Tool | Asks for |
|:--|:--|
| `web_fetch` | The content of one URL, as text |
| `web_search` | A list of results for a query |

**Both reach `ctx.web`, which selects a provider.** A tool that spoke a search API directly would
be coupled to it; the tool owns the schema and the model-facing contract, and the provider owns
the protocol.

**A provider is a value of `config`, not a component** — the same arrangement as the model layer.
Which search backend, which HTTP client, which API key: the component reads them and adapts.

## What a fetch returns

| Part | Why |
|:--|:--|
| The content, converted to text | A model reads text, not HTML |
| The final URL, after redirects | A model that followed a redirect must know where it landed |
| The content type | So an unexpected type is visible rather than silently mishandled |

**The final URL is not cosmetic.** A fetch that answered a redirect to a login page and reported
only the requested URL would leave a model believing it had read the page it asked for.

**A conversion to text is lossy, and the loss is the point.** Returning raw HTML spends context on
markup; the model wants what the page says.

## What a search returns

| Part | Why |
|:--|:--|
| Title, URL, snippet | Enough to decide whether to fetch |
| A declared count | So a model knows the list is not everything |

**A snippet is a pointer, not a summary.** It exists so a model can choose what to fetch; a model
that answered from snippets alone would be answering from something nobody claimed was complete.

## When a provider is missing

**The tool stays registered and fails with a structured error.** A tool that vanished from the
schema when its provider was unavailable would leave a model unable to tell "I cannot search" from
"searching is not something I do".

| Situation | Result |
|:--|:--|
| No provider configured | An error naming the missing provider |
| The provider cannot authenticate | An error naming the credential, not its value |
| The provider returned an error | The provider's error, as a failure |

**Authentication is reported, not retried silently.** A credential that expired is an operator's
problem; a tool that retried would turn it into a slow failure with no signal.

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
## 中文

### 网络

#### 范围

本文固定 `eutopia-tool-web`：抓取一个页面、搜索网络。它不定义任何提供者——提供者是一个模块
——它也不判定网络是否可达，那是一条沙箱策略。

#### 两个工具，一个提供者接缝

| 工具 | 索取什么 |
|:--|:--|
| `web_fetch` | 一个 URL 的内容，作为文本 |
| `web_search` | 一个查询的结果列表 |

**两者都抵达 `ctx.web`，由它选择一个提供者。** 一个直接说某个搜索 API 的工具会被耦合到它；
工具拥有 schema 与面向模型的契约，提供者拥有协议。

**提供者是 `config` 的一个值，不是组件**——与模型层相同的安排。哪个搜索后端、哪个 HTTP 客户端、
哪个 API 密钥：组件读取它们并作出适配。

#### 一次抓取返回什么

| 部分 | 为什么 |
|:--|:--|
| 内容，已转换为文本 | 模型读文本，不读 HTML |
| 最终 URL，重定向之后 | 跟随了重定向的模型必须知道它落在了哪里 |
| 内容类型 | 使一个意外的类型可见，而不是被静默地错误处理 |

**最终 URL 不是装饰。** 一次抓取被重定向到一个登录页、却只报告被请求的 URL，会让模型相信它读
了它索要的那个页面。

**到文本的转换是有损的，而损失正是要点。** 返回原始 HTML 会把上下文花在标记上；模型要的是页面
说了什么。

#### 一次搜索返回什么

| 部分 | 为什么 |
|:--|:--|
| 标题、URL、摘要 | 足以决定是否去抓取 |
| 一个声明的数量 | 使模型知道这个列表不是全部 |

**摘要是一个指针，不是一个总结。** 它存在，是为了让模型选择抓取什么；一个仅凭摘要作答的模型，
是在依据没人声称完整的东西作答。

#### 当提供者缺失

**工具留在登记表里，并带一个结构化的错误失败。** 一个在提供者不可用时从 schema 里消失的工具，
会让模型无法区分「我不能搜索」与「搜索不是我做的事」。

| 情形 | 结果 |
|:--|:--|
| 未配置提供者 | 一个点名缺失提供者的错误 |
| 提供者无法认证 | 一个点名凭证的错误，而不是它的值 |
| 提供者返回了一个错误 | 提供者的错误，作为一次失败 |

**认证问题被报告，不被静默重试。** 一个过期的凭证是运营者的问题；重试的工具会把它变成一次没有
信号的缓慢失败。

#### 这个工具不做什么

| 不属于这个工具 | 属于 |
|:--|:--|
| 说任何提供者的协议 | 提供者模块 |
| 判定网络是否可达 | 沙箱策略 |
| 解析一个凭证 | `eutopia-credentials` |
| 判断一个页面是否真实 | 没有谁 |

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 抓取报告最终 URL | 模型知道重定向把它带到哪 |
| 搜索报告一个声明的数量 | 一个摘要列表不会被误认为整个网络 |
| 缺失的提供者结构化地失败 | 「不能搜索」与「不搜索」可区分 |
| 认证不被静默重试 | 过期的凭证以它自身浮现 |