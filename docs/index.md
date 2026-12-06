# eutopia-tools

Eight components: the registry a tool is declared to, and the seven tools a complete agent has.

| Component | Contract |
|:--|:--|
| `eutopia-tools` | [Registry](registry.md) |
| `eutopia-tool-terminal` | [Terminal](terminal.md) |
| `eutopia-tool-fs` | [Files](files.md) |
| `eutopia-tool-search` | [Search](search.md) |
| `eutopia-tool-web` | [Web](web.md) |
| `eutopia-tool-todo` | [Todo](todo.md) |
| `eutopia-tool-ask-user` | [Ask user](ask-user.md) |
| `eutopia-skill` | [Skills](skills.md) |

**A tool orchestrates a capability; it does not implement one.** A terminal tool starts `rg`; a
web tool asks `ctx.web`. That is what keeps one tool from becoming a second source of truth for
something another component already owns.

The design this implements is [Eutopia's architecture](https://github.com/Astra-Lab-Group/eutopia).

## 中文
# eutopia-tools（中文）


八个组件：一张工具被声明进去的登记表，以及一个完整智能体所拥有的七个工具。

| 组件 | 契约 |
|:--|:--|
| `eutopia-tools` | [登记表](registry.md) |
| `eutopia-tool-terminal` | [终端](terminal.md) |
| `eutopia-tool-fs` | [文件](files.md) |
| `eutopia-tool-search` | [搜索](search.md) |
| `eutopia-tool-web` | [网络](web.md) |
| `eutopia-tool-todo` | [待办](todo.md) |
| `eutopia-tool-ask-user` | [问用户](ask-user.md) |
| `eutopia-skill` | [技能](skills.md) |

**一个工具编排一项能力；它不实现一项能力。** 一个终端工具启动 `rg`；一个网络工具向 `ctx.web`
索取。这正是让一个工具不会成为另一组件已经拥有的东西的第二真相来源的原因。

本仓库实现的实现在 [Eutopia 的体系结构](https://github.com/Astra-Lab-Group/eutopia)中。
