# Files

English | [中文](#中文)

## Scope

This document fixes `eutopia-tool-fs`: reading a window of a file, writing one, editing part of
one, and patching several. It does not define the file capability's provider — see
`eutopia-workspace` — and it does not decide whether a write is permitted.

## Reading is a window, not a file

**A read names a path and, optionally, a window.** Nothing else.

| Part | Why |
|:--|:--|
| Path | What to read |
| Offset and limit | Which part, when the whole will not fit |
| Total size, and whether this window is all of it | So a model knows whether it is reasoning from a part |

**The window is reported as a window.** A model that received a 2000-line window of a 40000-line
file and was not told would reason from 5% as though it were the whole. The result says the true
size and whether the window reached the end.

**Lines are numbered in the result, and the numbering is not part of the content.** It is there
so a later edit can name a line; a model that had to count lines itself would be off by one
eventually.

## Writing is not patching

| Operation | What it means |
|:--|:--|
| Write | Replace the file's content entirely |
| Edit | Replace one exact string with another |
| Patch | Apply several replacements in one call |

**A write replaces; it does not merge.** A model that wants to change one line writes the whole
file or uses edit. A write that merged would need a diff algorithm, and a diff algorithm would
have to guess what the model meant.

**An edit names an exact string, and refuses if it does not match exactly once.** Two matches
mean the model did not know which one it meant; zero matches mean it was working from a stale
read. Both are errors that name what happened, not a silent first-match replacement.

**That refusal is the whole safety of edit.** A first-match replacement of a common string turns
one intended change into fifty unintended ones, and the model would not see it.

## Patch

**A patch is several edits validated as one.** Either every replacement matches exactly once and
all are applied, or none is.

**All-or-nothing is the point.** A patch that applied three of five replacements leaves the file
in a state no one wrote, and the model has no way to know which three.

## What is not a file tool's job

| Not this tool's | Whose |
|:--|:--|
| Deciding what "inside the workspace" means | `eutopia-sandbox-policy` |
| Confining a path | The policy, enforced by the sandbox |
| Whether a write is allowed | `eutopia-permission` |
| Finding files | `eutopia-tool-search` |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| A window is reported as a window | A model never reasons from a part believing it is whole |
| Write replaces, never merges | No guessing what the model meant |
| Edit refuses a non-unique match | One intended change does not become fifty |
| Patch is all-or-nothing | A file is never left in a state nobody wrote |
## 中文

### 文件

#### 范围

本文固定 `eutopia-tool-fs`：读取一个文件的窗口、写入一个文件、编辑其中一部分、以及一次给多个
位置打补丁。它不定义文件能力的提供者——见 `eutopia-workspace`——它也不判定一次写入是否被允许。

#### 读取是一个窗口，不是一个文件

**一次读取点名一个路径，以及可选的窗口。** 仅此而已。

| 部分 | 为什么 |
|:--|:--|
| 路径 | 读什么 |
| 偏移与上限 | 整体装不下时，读哪一部分 |
| 总大小，以及这个窗口是否是全部 | 使模型知道它是否正在从一个局部推理 |

**窗口被报告为一个窗口。** 一个拿到四万行文件的两千行窗口、却没有被告知的模型，会从 5% 推理，
把它当作整体。结果说明真实大小、以及窗口是否抵达末尾。

**结果中的行是带编号的，而编号不是内容的一部分。** 它在那里，是为了让之后的一次编辑能点名某
一行；一个必须自己数行的模型，迟早会差一。

#### 写入不是打补丁

| 操作 | 它意味着什么 |
|:--|:--|
| 写入 | 完全替换文件的内容 |
| 编辑 | 把一个精确字符串替换成另一个 |
| 补丁 | 在一次调用中应用若干替换 |

**写入是替换；它不合并。** 想改动一行的模型写整个文件，或者用编辑。会合并的写入需要一个 diff
算法，而一个 diff 算法将不得不猜测模型的意思。

**编辑点名一个精确字符串，并在它不精确匹配一次时拒绝。** 两处匹配意味着模型不知道它指的是哪
一个；零处匹配意味着它在依据一次过期的读取工作。两者都是点名了所发生之事的错误，而不是一次
静默的首次匹配替换。

**那个拒绝正是编辑的全部安全性。** 对一个常见字符串做首次匹配替换，会把一处有意的改动变成
五十处无意的改动，而模型看不见。

#### 补丁

**一个补丁是作为一个整体被校验的若干编辑。** 要么每一个替换都精确匹配一次、全部应用，要么
一个都不应用。

**全有或全无正是要点。** 应用了五处中的三处的补丁，把文件留在一个没人写过的状态，而模型无从
知道是哪三处。

#### 不属于文件工具的事

| 不属于这个工具 | 属于 |
|:--|:--|
| 判定「工作区之内」意味着什么 | `eutopia-sandbox-policy` |
| 约束一条路径 | 该策略，由沙箱执行 |
| 一次写入是否被允许 | `eutopia-permission` |
| 找到文件 | `eutopia-tool-search` |

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 窗口被报告为窗口 | 模型永远不会从局部推理却以为那是整体 |
| 写入是替换，从不合并 | 不需要猜测模型的意思 |
| 编辑拒绝非唯一匹配 | 一处有意的改动不会变成五十处 |
| 补丁是全有或全无 | 文件永远不会留在没人写过的状态 |