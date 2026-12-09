# eutopia-tools

English | [中文](#中文)

What a model can call, and how a call reaches a capability.

## What this repository is

Eight components: the registry a tool is declared to, and the eight tools a complete agent has.

| Component | Responsibility |
|:--|:--|
| `eutopia-tools` | The registry, the call protocol, and dispatch to whoever executes |
| `eutopia-tool-terminal` | Runs a command in a confined process |
| `eutopia-tool-fs` | Reads, writes, edits and patches files |
| `eutopia-tool-search` | Finds files and searches their contents |
| `eutopia-tool-web` | Fetches a page and searches the web |
| `eutopia-tool-todo` | Tracks a task list across a turn |
| `eutopia-tool-ask-user` | Asks the user a question and waits for an answer |
| `eutopia-tool-subagent` | Offers delegation: start a subordinate agent and read its answer |
| `eutopia-skill` | Resolves a named skill from whatever provider supplies it |
| `eutopia-tool-credential` | Finds a credential for a model: an agent asks this rather than searching its memory |

**A tool orchestrates a capability; it does not implement one.** A terminal tool does not
reimplement `rg`; it starts `rg`. A web tool does not speak a search provider's protocol; it
asks `ctx.web` for a result.

## Read in this order

| Document | States |
|:--|:--|
| [Registry](docs/reference/registry.md) | Declaration, invocation, and the boundary between the registry and an executor |
| [Terminal](docs/reference/terminal.md) | A command, its confinement, and what the model receives |
| [Files](docs/reference/files.md) | Read windows, edits, and why a write is not a patch |
| [Search](docs/reference/search.md) | Finding names versus finding content, and why one is not the other |
| [Web](docs/reference/web.md) | Fetch and search, and where a provider sits |
| [Todo](docs/reference/todo.md) | A list that survives a turn, and why it is not memory |
| [Ask user](docs/reference/ask-user.md) | A question the model cannot answer itself |
| [Skills](docs/reference/skills.md) | Resolution, injection, and what a skill is not |

## Ground

The design this repository implements is in
[Eutopia's architecture](https://github.com/Astra-Lab-Group/eutopia), at the layer and boundary
level. This repository states the components' contracts; where the two disagree, the
architecture is what the components are written against.

**These components are necessary, not optional.** What is genuinely optional arrives as a
plugin the ecosystem publishes, never shipped here.

## Build and check

```
guix shell -D -f guix.scm -- make check
```

## Licence

AGPL-3.0-or-later. See [LICENSE](LICENSE).

## 中文


# eutopia-tools（中文）

## 这是什么

八个组件：一张工具被声明进去的登记表，以及一个完整智能体所拥有的八个工具。

| 组件 | 职责 |
|:--|:--|
| `eutopia-tools` | 登记表、调用协议，以及向实际执行者的分发 |
| `eutopia-tool-terminal` | 在一个受约束的进程里运行一条命令 |
| `eutopia-tool-fs` | 读取、写入、编辑与打补丁 |
| `eutopia-tool-search` | 找到文件、搜索其内容 |
| `eutopia-tool-web` | 抓取一个页面、搜索网络 |
| `eutopia-tool-todo` | 跨轮次跟踪一个任务清单 |
| `eutopia-tool-ask-user` | 向用户提问并等待回答 |
| `eutopia-skill` | 从提供它的那个来源解析一个具名技能 |

**一个工具编排一项能力；它不实现一项能力。** 一个终端工具不重新实现 `rg`；它启动 `rg`。
一个网络工具不说某个搜索提供者的协议；它向 `ctx.web` 要一个结果。

## 按这个顺序读

| 文档 | 陈述什么 |
|:--|:--|
| [登记表](docs/reference/registry.md) | 声明、调用，以及登记表与执行者之间的边界 |
| [终端](docs/reference/terminal.md) | 一条命令、它的约束，以及模型收到什么 |
| [文件](docs/reference/files.md) | 读取窗口、编辑，以及为什么一次写入不是一个补丁 |
| [搜索](docs/reference/search.md) | 找名字与找内容，以及为什么两者不是一回事 |
| [网络](docs/reference/web.md) | 抓取与搜索，以及提供者在哪一层 |
| [待办](docs/reference/todo.md) | 一个跨轮次存活的清单，以及为什么它不是记忆 |
| [问用户](docs/reference/ask-user.md) | 一个模型自己无法回答的问题 |
| [技能](docs/reference/skills.md) | 解析、注入，以及一个技能不是什么 |

## 依据

本仓库实现的实现在 [Eutopia 的体系结构](https://github.com/Astra-Lab-Group/eutopia)中。
本仓库陈述组件的契约；两者不一致时，以体系结构为准。

**这些组件是必要的，不是可选的。** 真正可选的东西以生态插件的形式到来，从不在此交付。

## 构建与检查

```
guix shell -D -f guix.scm -- make check
```

## 许可证

AGPL-3.0-or-later，见 [LICENSE](LICENSE)。
