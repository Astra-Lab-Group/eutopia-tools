# Registry

English | [中文](#中文)

What a tool is declared to, how a call reaches it, and the boundary between the registry and
whoever executes.

## Scope

This document fixes `eutopia-tools`: declaration, invocation, results, and the executor
boundary. It does not define any individual tool — each has its own contract — and it does not
decide whether a call is permitted, which is in
[Permission](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/permission.md).

## A tool is a declaration

**A tool is a name, a schema, and a reference to something that executes.**

```scheme
(define-tool
  (name "read_file")
  (description "Read a file, or a window of one.")
  (parameters (object (path string) (offset integer) (limit integer)))
  (result (string))
  (execute (lambda (arguments) ...)))
```

| Field | Why it is there |
|:--|:--|
| `name` | How a model refers to it, and how a call names it |
| `description` | What the model reads when deciding whether to call it |
| `parameters` | A schema, validated before execution |
| `result` | What a caller may expect, in the same schema language |
| `execute` | The function that runs it |

**The registry holds declarations; it does not hold implementations.** An executor registers a
declaration; the registry validates a call against it and dispatches. A registry that also ran
the work would be a place every tool is written in, and the tools would then share a fate.

**A name is unique within an instance.** A second registration under the same name replaces the
first, which is how a deployment overrides a tool without patching the repository that ships it.

## The call

```mermaid
sequenceDiagram
    participant M as model
    participant R as registry
    participant E as executor
    M->>R: call(name, arguments)
    R->>R: validate against the schema
    alt invalid
        R-->>M: a result describing the violation
    else valid
        R->>E: execute(arguments)
        E-->>R: a result
        R-->>M: the result
    end
```

**Validation happens before execution.** A call that does not match its schema never reaches the
executor. The violation names the parameter and what was expected: a model that receives
`invalid arguments` cannot correct itself, and a retry is a guess.

**A validation failure is a result, not an error.** The model asked a question and receives
"your arguments were wrong, here is which one"; that is information it can act on, and it travels
the same path as any other tool result.

## Results

**A tool result is content, and the model reads it as it reads anything else.** There is no
envelope the model must unwrap and no success flag it must check before reading.

| Outcome | What the model receives |
|:--|:--|
| The tool did what was asked | Its output |
| The tool could not | An error message that says what and why |
| The tool was refused before running | The refusal and its reason |
| The tool exceeded its output bound | The output, truncated, with the truncation stated |

**"The command exited non-zero" is output, not an error.** `rg` finding nothing exits 1; `grep`
finding nothing exits 1. A tool that reported every non-zero exit as an error would teach a
model that finding nothing is a failure.

**A refusal is distinguishable from a failure.** "You may not write there" and "writing failed"
lead to different next actions, and a model that could not tell them apart would retry the one
that will never succeed.

## Output bounds

**A tool's output is bounded, and the bound is declared.**

| Bound | What happens |
|:--|:--|
| Within the bound | The output, unchanged |
| Exceeds it | Truncated, with the truncation and the true size reported |
| Far exceeds it | Spilled — see [Spill](https://github.com/Astra-Lab-Group/eutopia-storage/blob/master/docs/spill.md) |

**The executor decides which, because it holds the value.** The registry has no opinion about
size; a result arrives already shaped.

**A truncation is stated, never silent.** Silent truncation gives a model a partial file and no
way to know it is partial, and it will reason from the part as though it were the whole.

## What the registry does not do

| Not the registry's | Whose |
|:--|:--|
| Deciding whether a call is permitted | `eutopia-permission` |
| Confining what a tool starts | `eutopia-sandbox` |
| Executing a tool's work | The executor that declared it |
| Assembling tool schemas into a prompt | `eutopia-system-prompt` |
| Deciding what a tool means | The tool's own contract |

**The registry is a switchboard, and the word is exact.** It validates, it routes, it
returns. It does not execute anything.
Anything else it did would be something every tool inherited and no tool could change.

## What this component guarantees

| Guarantee | Consequence |
|:--|:--|
| Validation precedes execution | An executor never sees arguments that violate its own schema |
| A violation names the parameter | A model can correct a call rather than guess |
| A non-zero exit is output | Finding nothing is not reported as a failure |
| A refusal is not a failure | A model retries the right thing |
| Truncation is stated | A model never reasons from a part believing it is the whole |

## 中文

### 一个工具被声明进什么、一次调用如何抵达它，以及登记表与执行者之间的边界

#### 范围

本文固定 `eutopia-tools`：声明、调用、结果，以及执行者边界。它不定义任何单个工具——每一个
有自己的契约——它也不判定一次调用是否被允许，那在
[权限](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/permission.zh.md)中。

#### 一个工具是一个声明

**一个工具是一个名字、一个 schema、以及一个指向「执行它的东西」的引用。**

```scheme
(define-tool
  (name "read_file")
  (description "Read a file, or a window of one.")
  (parameters (object (path string) (offset integer) (limit integer)))
  (result (string))
  (execute (lambda (arguments) ...)))
```

| 字段 | 它为什么在那里 |
|:--|:--|
| `name` | 模型如何指称它，以及一次调用如何命名它 |
| `description` | 模型在决定是否调用时读到的东西 |
| `parameters` | 一个 schema，在执行之前被校验 |
| `result` | 调用者可以期待什么，用同一套 schema 语言 |
| `execute` | 运行它的那个函数 |

**登记表持有声明；它不持有实现。** 执行者登记一个声明；登记表按它校验一次调用并分发。一个
同时干活的登记表，会成为一个「每个工具都在其中书写」的地方，而工具们于是共享同一个命运。

**名字在一个实例之内唯一。** 同名登记会替换前一个——这就是部署在没有修补交付它的那个仓库的
情况下覆盖一个工具的方式。

#### 调用

```mermaid
sequenceDiagram
    participant M as 模型
    participant R as 登记表
    participant E as 执行者
    M->>R: call(name, arguments)
    R->>R: 按 schema 校验
    alt 不合法
        R-->>M: 一个描述违例的结果
    else 合法
        R->>E: execute(arguments)
        E-->>R: 一个结果
        R-->>M: 该结果
    end
```

**校验发生在执行之前。** 不匹配其 schema 的调用永远不会抵达执行者。违例点名参数与期待的东西：
收到 `invalid arguments` 的模型无法自我纠正，而重试是一次猜测。

**校验失败是一个结果，不是一个错误。** 模型问了一个问题，并收到「你的参数错了，错的是这一个」；
那是它可以据以行动的信息，它走与其他任何工具结果相同的路径。

#### 结果

**一个工具结果就是内容，模型读它如同读任何别的东西。** 没有一个模型必须拆开的信封，也没有一个
它在阅读之前必须检查的成功标志。

| 结果 | 模型收到什么 |
|:--|:--|
| 工具做了被要求的事 | 它的输出 |
| 工具做不到 | 一条说明是什么、为什么的错误消息 |
| 工具在运行之前被拒绝 | 拒绝，以及它的理由 |
| 工具超出其输出上界 | 输出，被截断，并说明截断 |

**「命令以非零退出」是输出，不是错误。** `rg` 什么也没找到时退出 1；`grep` 同样。一个把每
一次非零退出都报告为错误的工具，会教给模型「什么都没找到是一种失败」。

**拒绝与失败可区分。** 「你不可以写那里」与「写入失败了」导致不同的下一步；一个分不清两者的
模型会去重试那永远不会成功的那个。

#### 输出上界

**一个工具的输出有界，而上界是被声明的。**

| 上界 | 发生什么 |
|:--|:--|
| 在上界之内 | 输出，原样 |
| 超出 | 被截断，并报告截断与真实大小 |
| 远超 | 被溢出——见[溢出](https://github.com/Astra-Lab-Group/eutopia-storage/blob/master/docs/spill.md) |

**由执行者决定是哪种，因为它持有那个值。** 登记表对大小没有意见；一个结果抵达时已经是成型
的形状。

**截断被陈述，永不静默。** 静默的截断给模型一个残缺的文件、以及无从知道它是残缺的；它会从
残片推理，把它当作整体。

#### 登记表不做什么

| 不属于登记表 | 属于 |
|:--|:--|
| 判定一次调用是否被允许 | `eutopia-permission` |
| 约束一个工具启动的东西 | `eutopia-sandbox` |
| 执行一个工具的工作 | 声明它的那个执行者 |
| 把工具 schema 组装进提示 | `eutopia-system-prompt` |
| 决定一个工具意味着什么 | 该工具自己的契约 |

**登记表是一个交换机，这个词是精确的。** 它校验、它路由、它返回。它做的任何别的事，都会成为
每个工具继承、且没有工具能改变的东西。

#### 本组件保证什么

| 保证 | 后果 |
|:--|:--|
| 校验先于执行 | 执行者永远不会看到违反它自己 schema 的参数 |
| 违例点名参数 | 模型可以纠正一次调用，而不是猜测 |
| 非零退出是输出 | 「什么都没找到」不被报告为失败 |
| 拒绝不是失败 | 模型重试正确的东西 |
| 截断被陈述 | 模型永远不会从残片推理却以为那是整体 |
