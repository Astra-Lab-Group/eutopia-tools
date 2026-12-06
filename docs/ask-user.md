# Ask user

English | [中文](#中文)

## Scope

This document fixes `eutopia-tool-ask-user`: a question the model asks a human mid-task. It does
not define the surface that renders the question, and it does not define approval — that is
[Approval](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/approval.md).

## A question is not an approval

| | What it asks |
|:--|:--|
| A question | Which of these did you mean |
| An approval | May I do this |

**A question has no notion of permission.** Its answer is information; nothing proceeds or stops
because of it. An approval's answer is a decision; the operation runs or it does not.

**Conflating them produces a component that cannot refuse.** An approval implemented as a question
would let a model ask "shall I?" and continue on any answer.

## What a call does

**The tool pauses the loop until a human answers, then returns the answer as an ordinary tool
result.**

```mermaid
sequenceDiagram
    participant M as model
    participant T as ask-user tool
    participant S as surface
    participant H as human
    M->>T: question, choices?
    T->>S: render
    S->>H: show
    H->>S: answer
    S->>T: answer
    T->>M: the answer, as a tool result
```

**The model receives the answer the way it receives any other result.** There is no special
protocol: a question whose answer arrived by a different path would be a second way for a model to
receive text.

## When nobody answers

**A missing surface fails, and the model is told nobody answered.** It does not block forever.

| Situation | Result |
|:--|:--|
| No surface attached | An error saying no surface is attached |
| The human does not answer in time | An error saying the question timed out |
| The surface disconnects mid-question | An error saying so |

**Fail rather than wait is the only workable default.** A headless run has no human, and a tool
that waited would hang the task rather than let the model proceed on its own judgement.

**The model can act on a failure.** "Nobody answered" is information: it may proceed with a
default, ask differently, or stop and say what it needs.

## Choices

**A question may offer choices, and the answer is one of them or free text.**

| Form | When |
|:--|:--|
| Free text | The answer is not enumerable |
| A list of choices | The model needs one of a known set |
| Choices plus free text | Usually — the list may not cover the answer |

**A choice list that could not be escaped would be a menu the human cannot correct.** The model
proposed the options; it is not authoritative about them.

## What this tool does not do

| Not this tool's | Whose |
|:--|:--|
| Asking permission to act | `eutopia-approval` |
| Rendering anything | The interface |
| Deciding the question is worth asking | The model |
| Remembering an answer across tasks | Nothing — an answer is to one question |

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| A question is not an approval | The component can refuse |
| An answer arrives as a tool result | One path for text, not two |
| No surface means an error, not a hang | A headless run finishes |
| Choices can be escaped | A human can correct the model's framing |
## 中文

### 问用户

#### 范围

本文固定 `eutopia-tool-ask-user`：模型在任务过程中向人提出的一个问题。它不定义渲染问题的界面，
它也不定义审批——那是[审批](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/approval.zh.md)。

#### 一个问题不是一次审批

| | 它问什么 |
|:--|:--|
| 一个问题 | 你指的是这些中的哪一个 |
| 一次审批 | 我可以做这件事吗 |

**一个问题没有许可的概念。** 它的答案是信息；没有任何东西因为它而继续或停止。一次审批的答案是
一个决定；操作运行，或者不运行。

**把两者混为一谈，会产出一个无法拒绝的组件。** 实现成一个问题的审批，会让模型问「我可以吗？」
并对任何答案继续。

#### 一次调用做什么

**工具暂停循环，直到人回答，然后把答案作为一条普通的工具结果返回。**

```mermaid
sequenceDiagram
    participant M as 模型
    participant T as 问用户工具
    participant S as 界面
    participant H as 人
    M->>T: 问题, 选项?
    T->>S: 渲染
    S->>H: 显示
    H->>S: 回答
    S->>T: 回答
    T->>M: 答案，作为工具结果
```

**模型收到答案的方式，与它收到任何别的东西相同。** 没有特殊协议：一条答案经由不同路径抵达的问题，
会是模型收到文本的第二种方式。

#### 当无人回答

**缺失界面会失败，并告诉模型没有人回答。** 它不会永远阻塞。

| 情形 | 结果 |
|:--|:--|
| 没有界面被连接 | 一个说明没有界面被连接的错误 |
| 人没有及时回答 | 一个说明问题超时的错误 |
| 界面在提问中途断开 | 一个如此说明的错误 |

**失败而不是等待，是唯一可行的默认。** 一次无头运行没有人；一个等待的工具会挂住任务，而不是让
模型按自己的判断继续。

**模型可以对一次失败采取行动。** 「没有人回答」是信息：它可以按一个默认继续、换一种问法、或者
停下来说它需要什么。

#### 选项

**一个问题可以提供选项，而答案是其中之一或自由文本。**

| 形式 | 何时 |
|:--|:--|
| 自由文本 | 答案不可枚举 |
| 一个选项列表 | 模型需要已知集合中的一个 |
| 选项加自由文本 | 通常如此——列表可能覆盖不到答案 |

**一个无法逃脱的选项列表，会是一个人无法纠正的菜单。** 是模型提出了那些选项；它对它们并不权威。

#### 这个工具不做什么

| 不属于这个工具 | 属于 |
|:--|:--|
| 请求许可去做一件事 | `eutopia-approval` |
| 渲染任何东西 | 界面 |
| 判定这个问题值得问 | 模型 |
| 跨任务记住一个答案 | 没有谁——一个答案属于一个问题 |

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 一个问题不是一次审批 | 组件可以拒绝 |
| 答案作为工具结果抵达 | 文本只有一条路径，不是两条 |
| 没有界面就是错误，不是挂起 | 无头运行能结束 |
| 选项可逃脱 | 人能纠正模型的框定 |