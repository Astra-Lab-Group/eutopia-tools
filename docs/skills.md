# Skills

English | [中文](#中文)

## Scope

This document fixes `eutopia-skill`: how a named skill is resolved, and how it reaches a prompt.
It does not define what a skill file contains — that is a provider's format — and it does not
define prompt assembly, which is `eutopia-system-prompt`.

## A skill is a name and a body

**A skill is resolved by name from whatever providers are registered, and the winner is merged
into what the model can see.**

| Part | Meaning |
|:--|:--|
| Name | How the model asks for it |
| Summary | What the model reads before deciding |
| Body | What is injected once it decides |

**Resolution merges providers; it does not choose one.** A deployment may have a skill on the
filesystem and another supplied by an extension, and the registry sees one catalogue.

**A name resolves to one skill, and a duplicate is an error rather than a last-wins.** Two skills
with one name is a deployment mistake, and last-wins would make which one applies depend on
registration order.

## Injection

**A skill is not in the prompt until the model asks for it.** The catalogue carries names and
summaries; the body enters the context on demand.

| Stage | What the model sees |
|:--|:--|
| Before asking | The name and the summary |
| After asking | The body, in the context, as a tool result |

**That two-stage arrangement is the whole point of a skill.** Putting every body in the prompt
would spend the window on skills nobody needs for this task.

**A body is injected once.** Asking twice does not duplicate it; the model already has it, and a
second copy would be context spent on repetition.

## What a skill is not

| Not a skill | What that is |
|:--|:--|
| A tool | A tool is called and returns; a skill is text the model reads |
| A permission | A skill cannot grant what the policy forbids |
| A component | A skill is data; the component is the registry |
| Code | A skill may describe a procedure; running it is a tool's job |

**A skill cannot change what the model may do.** It is text in a context. A skill that appeared to
grant capability would be a permission system implemented in prose, and prose is not a boundary.

## Providers

**Where a skill comes from is a provider's decision.** A filesystem provider reads a directory; an
extension supplies its own. The registry does not know.

**A provider that cannot be reached degrades to fewer skills, and says so.** A missing directory
is not an error that stops the harness; it is a catalogue that is smaller than expected, and a
deployment that lost its skills should be able to see that.

## What this component guarantees

| Guarantee | Consequence |
|:--|:--|
| Resolution merges providers | A deployment's skills are one catalogue |
| A duplicate name is an error | Which skill applies does not depend on load order |
| A body is injected on demand | The window holds skills the task needs |
| A body is injected once | No context spent on a second copy |
| A skill grants nothing | Prose is not a boundary |
## 中文

### 技能

#### 范围

本文固定 `eutopia-skill`：一个具名技能如何被解析，以及它如何抵达提示。它不定义一个技能文件
包含什么——那是提供者的格式——它也不定义提示组装，那是 `eutopia-system-prompt`。

#### 一个技能是一个名字与一段正文

**一个技能按名字从已登记的提供者中解析出来，胜出者被合并进模型能看到的东西。**

| 部分 | 含义 |
|:--|:--|
| 名字 | 模型如何索取它 |
| 摘要 | 模型在决定之前读到的东西 |
| 正文 | 它决定之后被注入的东西 |

**解析合并提供者；它不选择一个。** 一个部署可能有一个文件系统上的技能、以及另一个由扩展提供的
技能，而登记表看到的是一个目录。

**一个名字解析出一个技能，而重名是一个错误而不是最后写入胜出。** 两个技能同名是一个部署失误，
而最后写入胜出会让哪一个生效取决于登记顺序。

#### 注入

**在模型索取之前，一个技能不在提示里。** 目录携带名字与摘要；正文本按需进入上下文。

| 阶段 | 模型看到什么 |
|:--|:--|
| 索取之前 | 名字与摘要 |
| 索取之后 | 正文，在上下文里，作为一条工具结果 |

**这个两阶段的安排正是技能的全部意义。** 把每一段正文都放进提示，会把窗口花在没人需要用于这个
任务的技能上。

**正文只被注入一次。** 索要两次不会重复它；模型已经有了，第二份会是花在重复上的上下文。

#### 一个技能不是什么

| 不是技能 | 那是什么 |
|:--|:--|
| 一个工具 | 工具被调用并返回；技能是模型阅读的文本 |
| 一个许可 | 技能不能授予策略所禁止的 |
| 一个组件 | 技能是数据；组件是那张登记表 |
| 代码 | 技能可以描述一个过程；运行它是工具的职责 |

**一个技能不能改变模型可以做什么。** 它是上下文里的一段文本。一个看起来授予了能力的技能，会是
一个用散文实现的权限系统，而散文不是一条边界。

#### 提供者

**一个技能来自哪里，是提供者的决定。** 一个文件系统提供者读一个目录；一个扩展提供它自己的。
登记表不知道。

**无法抵达的提供者退化为更少的技能，并说明这一点。** 一个缺失的目录不是让 harness 停下的错误；
它是一个比预期更小的目录，而一个失去了技能的部署应当能够看到这一点。

#### 本组件保证什么

| 保证 | 后果 |
|:--|:--|
| 解析合并提供者 | 一个部署的技能是一个目录 |
| 重名是一个错误 | 哪个技能生效不取决于加载顺序 |
| 正文按需注入 | 窗口只装这个任务所需的技能 |
| 正文只注入一次 | 没有上下文花在第二份上 |
| 技能不授予任何东西 | 散文不是一条边界 |