# Search

English | [中文](#中文)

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
`eutopia-subprocess`: a harness that reimplemented search would be slower than `rg`, and wrong in
the ways `rg` already got right.

**That makes this component spawn-backed, and it is why it is separate from `eutopia-tool-fs`.**
A file tool reaches a provider that abstracts a filesystem; this one starts a process. They are
different capabilities, not two views of one.

## Results

| Part | Why |
|:--|:--|
| The path | Relative to the workspace root, so a model can pass it to another tool |
| The line number | So an edit can name a location |
| The matching line | What matched, with enough context to judge |

**Paths are relative to the workspace root, and that is not cosmetic.** An absolute path ties a
result to one machine; a model that carried one into a later call would be carrying a fact that
does not survive a redeployment.

**Zero matches is a result, not an error.** The process exits non-zero, and the tool reports
"nothing matched" rather than a failure — see [Terminal](terminal.md) for why that distinction is
the tool's to make.

## Bounds

**A search has a result bound, and it is stated.** A pattern matching ten thousand lines returns
the bound, and says how many were not shown.

**The bound exists because a search result is context.** Returning everything matching a common
word would fill a window with something the model cannot use.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Reading a file's content | `eutopia-tool-fs` |
| Deciding which paths may be searched | The resolved sandbox policy |
| Interpreting a pattern beyond the program's own syntax | The program |
| Ranking results by relevance | Nobody — the order is the program's |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| Name and content search are separate operations | A model filters rather than enumerates |
| Search runs a real search program | Speed and correctness are not reimplemented |
| Paths are workspace-relative | A result survives a redeployment |
| Zero matches is a result | Finding nothing is not a failure |
| The bound is stated | A model knows what it did not see |
## 中文

### 搜索

#### 范围

本文固定 `eutopia-tool-search`：按名字找文件，以及在文件里找内容。它不定义文件能力——那是
`eutopia-tool-fs`——它也不判定哪些路径可以被搜索，那是一个策略决定。

#### 两个问题，两个工具

**「哪些文件存在」与「哪些文件包含这个」是两个不同的问题**，用其中之一去回答另一个，正是
模型把一轮花在枚举一个本可以过滤的目录上的方式。

| 问题 | 操作 |
|:--|:--|
| 哪些文件匹配这个名字模式 | `glob` |
| 哪些文件包含这段文本 | `grep` |

**两者都由一个程序回答，不由这个 harness 回答。** 搜索经由 `eutopia-subprocess` 运行 `rg`：
一个重新实现搜索的 harness 会比 `rg` 慢，并且会在 `rg` 已经做对的那些地方出错。

**这使本组件以进程为后端，也正是它与 `eutopia-tool-fs` 分开的原因。** 一个文件工具抵达的
是一个抽象文件系统的提供者；这个启动一个进程。它们是不同的能力，不是同一个的两面。

#### 结果

| 部分 | 为什么 |
|:--|:--|
| 路径 | 相对工作区根，使模型可以把它传给另一个工具 |
| 行号 | 使一次编辑可以点名一个位置 |
| 匹配的那一行 | 匹配了什么，带足够的上下文以作判断 |

**路径相对工作区根，这不是装饰。** 绝对路径把一个结果系于某一台机器；把它带进之后一次调用的
模型，带的是一个不能跨越重新部署的事实。

**零匹配是一个结果，不是错误。** 进程以非零退出，而工具报告「什么都没匹配」而不是失败——为什么
这个区分是该工具来做出的，见[终端](terminal.md)。

#### 上界

**一次搜索有一个结果上界，而它是被陈述的。** 匹配一万行的模式返回上界，并说明有多少未被显示。

**上界存在，因为搜索结果就是上下文。** 返回匹配一个常见词的一切，会用一个模型无法使用的
东西填满一个窗口。

#### 这个工具不做什么

| 不属于这个工具 | 属于 |
|:--|:--|
| 读取一个文件的内容 | `eutopia-tool-fs` |
| 判定哪些路径可以被搜索 | 已解析的沙箱策略 |
| 超出程序自身语法的模式解释 | 那个程序 |
| 按相关度排序结果 | 没有谁——顺序是程序的 |

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 按名搜索与按内容搜索是分开的操作 | 模型过滤而不是枚举 |
| 搜索运行一个真实的搜索程序 | 速度与正确性不被重新实现 |
| 路径相对工作区 | 结果能跨越重新部署 |
| 零匹配是一个结果 | 「什么都没找到」不是失败 |
| 上界被陈述 | 模型知道自己没看到什么 |