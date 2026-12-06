# Terminal

English | [中文](#中文)

## Scope

This document fixes `eutopia-tool-terminal`: what a command call carries, what confines it,
and what the model receives. It does not define the sandbox policy — that is
[Confinement](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/confinement.md)
— and it does not state what a permitted command is, which is a permission decision.

## A command is a string, and that is deliberate

**This tool takes a command line, because a shell is what a terminal is for.** It is the one
tool that must accept one, and the reason it is safe is that the string is interpreted *inside*
a confined process, not by the harness.

| Layer | Who interprets |
|:--|:--|
| The harness | Nobody — the string is passed whole |
| The confined process | `sh -c` |

**This is the inverse of `eutopia-subprocess`, and the difference is the boundary.** The
process primitive refuses a shell string because it is the boundary itself; this tool provides a
shell inside a boundary that is already established.

## What the model receives

| Part | Why |
|:--|:--|
| Standard output | What the command printed |
| Standard error | What it complained about — kept separate, because a model reads them differently |
| Exit status | Whether it succeeded, and finding nothing is a status not an error |
| Working directory | Where it ran, so a relative path in the output is interpretable |

**Streams are kept apart.** A command that printed its result to standard error and a command
that failed while printing nothing to standard output are different situations, and merging the
two streams destroys the distinction.

**A non-zero exit is reported as a status, not as a tool failure.** `rg` exits 1 when it finds
nothing; a model that received an error would go looking for a bug.

## Confinement

**The command runs under the session's resolved sandbox policy, always.** There is no flag that
widens it, and no environment variable that disables it.

| Situation | Result |
|:--|:--|
| The policy permits the working directory | The command runs |
| The command reaches outside | The host refuses that operation; the command sees an error |
| The command exceeds a resource limit | The host terminates it; the model receives the status |

**The third is the policy working, not a tool failure.** A process killed for exceeding its
memory limit is the constraint doing its job; a model that read it as a harness error would
retry, and retry the same way.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Deciding whether the command may run | `eutopia-permission` |
| Establishing the confinement | `eutopia-sandbox` |
| Resolving the policy | `eutopia-sandbox-policy` |
| Deciding which shell | A `config` value — not a component per shell |
| Presenting output | The interface |

**Which shell is a setting, not a component.** A component per shell would mean a component per
platform, and the platform this release does not target is a platform rather than a gap.

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| The string is interpreted inside the boundary | A shell is available without a shell at the boundary |
| Streams stay separate | A model can tell a complaint from a result |
| A non-zero exit is a status | Finding nothing is not treated as a bug |
| Confinement is unconditional | No call site can opt out |

## 中文

### 一条命令、它的约束，以及模型收到什么

#### 范围

本文固定 `eutopia-tool-terminal`：一次命令调用携带什么、什么约束它、以及模型收到什么。它
不定义沙箱策略——那在[约束](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/confinement.zh.md)
——它也不陈述什么是被允许的命令，那是一次权限判定。

#### 一条命令是一个字符串，这是刻意的

**这个工具接受一条命令行，因为终端就是用来跑 shell 的。** 它是唯一必须接受字符串的工具，而
它之所以安全，是因为那个字符串是被*一个受约束的进程*解释的，不是被 harness 解释的。

| 层 | 谁来解释 |
|:--|:--|
| harness | 没有人——字符串整体传递 |
| 受约束的进程 | `sh -c` |

**这与 `eutopia-subprocess` 相反，而区别在于边界。** 进程原语拒绝 shell 字符串，因为它本身
就是那条边界；这个工具提供的是一个已经建立好的边界之内的一个 shell。

#### 模型收到什么

| 部分 | 为什么 |
|:--|:--|
| 标准输出 | 命令打印的东西 |
| 标准错误 | 它抱怨的东西——分开保留，因为模型对两者的读法不同 |
| 退出状态 | 它是否成功，而「什么都没找到」是一个状态不是错误 |
| 工作目录 | 它在哪里运行，使输出里的相对路径可解释 |

**两条流分开。** 一条把结果打印到标准错误的命令，与一条失败了却什么也没往标准输出打印的命令，
是两种不同的情况，把两条流合并会毁掉这个区分。

**非零退出被报告为状态，不是工具失败。** `rg` 什么都没找到时退出 1；收到错误的模型会去找一个 bug。

#### 约束

**命令永远在会话已解析的沙箱策略下运行。** 没有一个放宽它的开关，也没有一个禁用它环境变量。

| 情形 | 结果 |
|:--|:--|
| 策略允许这个工作目录 | 命令运行 |
| 命令触达外面 | 宿主拒绝该操作；命令看到一个错误 |
| 命令超出资源上限 | 宿主终止它；模型收到状态 |

**第三种是策略在起作用，不是工具失败。** 一个因超出内存上限被杀掉的进程，是约束在做它的工作；
把它读成 harness 错误的模型会重试，而且同样地重试。

#### 这个工具不做什么

| 不属于这个工具 | 属于 |
|:--|:--|
| 判定这条命令能否运行 | `eutopia-permission` |
| 建立约束 | `eutopia-sandbox` |
| 解析策略 | `eutopia-sandbox-policy` |
| 决定用哪个 shell | 一个 `config` 值——不是每个 shell 一个组件 |
| 呈现输出 | 界面 |

**用哪个 shell 是一个设置，不是一个组件。** 每个 shell 一个组件，会意味着每个平台一个组件；而
本版本不针对的平台是一个平台，不是一个缺口。

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 字符串在边界之内被解释 | shell 可用，而边界处没有 shell |
| 两条流保持分离 | 模型能区分抱怨与结果 |
| 非零退出是一个状态 | 「什么都没找到」不被当作 bug |
| 约束是无条件的 | 没有调用点可以选择退出 |