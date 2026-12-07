# eutopia-tools

Eight components: the registry a tool is declared to, and the eight tools a complete agent has.

| Component | Contract |
|:--|:--|
| `eutopia-tools` | [Registry](reference/registry.md) |
| `eutopia-tool-terminal` | [Terminal](reference/terminal.md) |
| `eutopia-tool-fs` | [Files](reference/files.md) |
| `eutopia-tool-search` | [Search](reference/search.md) |
| `eutopia-tool-web` | [Web](reference/web.md) |
| `eutopia-tool-todo` | [Todo](reference/todo.md) |
| `eutopia-tool-ask-user` | [Ask user](reference/ask-user.md) |
| `eutopia-tool-subagent` | [Subagent](reference/subagent.md) |
| `eutopia-skill` | [Skills](reference/skills.md) |

**A tool orchestrates a capability; it does not implement one.** A terminal tool starts `rg`; a
web tool asks `ctx.web`. That is what keeps one tool from becoming a second source of truth for
something another component already owns.

The design this implements is [Eutopia's architecture](https://github.com/Astra-Lab-Group/eutopia).

## 中文
# eutopia-tools（中文）


八个组件：一张工具被声明进去的登记表，以及一个完整智能体所拥有的八个工具。

| 组件 | 契约 |
|:--|:--|
| `eutopia-tools` | [登记表](reference/registry.md) |
| `eutopia-tool-terminal` | [终端](reference/terminal.md) |
| `eutopia-tool-fs` | [文件](reference/files.md) |
| `eutopia-tool-search` | [搜索](reference/search.md) |
| `eutopia-tool-web` | [网络](reference/web.md) |
| `eutopia-tool-todo` | [待办](reference/todo.md) |
| `eutopia-tool-ask-user` | [问用户](reference/ask-user.md) |
| `eutopia-tool-subagent` | [子智能体](reference/subagent.md) |
| `eutopia-skill` | [技能](reference/skills.md) |

**一个工具编排一项能力；它不实现一项能力。** 一个终端工具启动 `rg`；一个网络工具向 `ctx.web`
索取。一个工具不重复实现另一组件已经拥有的能力。

本仓库实现的实现在 [Eutopia 的体系结构](https://github.com/Astra-Lab-Group/eutopia)中。
