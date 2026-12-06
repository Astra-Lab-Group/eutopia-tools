# Todo

English | [中文](#中文)

## Scope

This document fixes `eutopia-tool-todo`: a task list the model maintains across a turn. It does
not define the session record it writes into — that is
[Session](https://github.com/Astra-Lab-Group/eutopia/blob/master/docs/session.md) — and it does
not decide whether a task is worth doing.

## A list, replaced whole

**Every call writes the entire list.** There is no add, no remove, no reorder as separate
operations.

| Why whole | Because |
|:--|:--|
| The model holds the plan | A partial update requires it to remember what it did not say |
| Replay is last-write-wins | One snapshot is one event, and a fold over snapshots is trivial |
| A stale item cannot hide | Anything not in the newest list is not on the list |

**A partial update protocol would be a second representation of the same list.** The model's
intention is the whole list; expressing it as a diff means the harness must reconstruct an
intention from a sequence of deltas, and reconstruction can disagree with intent.

## What a todo is not

| Not a todo list | What that is |
|:--|:--|
| Memory | A todo dies with the task; memory is meant to outlive it |
| A plan the harness enforces | It is the model's own bookkeeping |
| A record of what was done | The session record is |
| A source of truth for the user | The interface reads the session, and the list is one entry in it |

**Nothing enforces the list.** A model may write a list, ignore it, and write another. The list
is a tool for the model's own coherence; a harness that enforced it would be inventing a
workflow.

## Where it lives

**A todo write appends a snapshot to the calling agent's session.** The list is not state held by
this tool: it is an event in the record, and the current list is the newest snapshot.

**A caller with no owning agent is rejected.** The list belongs to an agent's task; a call from
outside one has no list to replace.

**That placement is what makes the list survive a restart and appear in a resume.** State held in
the tool would vanish with the process, and the interface would have nothing to render.

## What this tool guarantees

| Guarantee | Consequence |
|:--|:--|
| Every call replaces the list | No partial update to reconstruct |
| The list is session state | It survives a restart and appears on resume |
| Nothing enforces it | The model's bookkeeping is not a harness workflow |
| It is not memory | A task's list does not become a permanent fact |
## 中文

### 待办

#### 范围

本文固定 `eutopia-tool-todo`：模型在一个任务过程中维护的一个清单。它不定义它所写入的会话记录
——那是[会话](https://github.com/Astra-Lab-Group/eutopia/blob/master/docs/session.zh.md)——它也
不判定一个任务是否值得做。

#### 一个清单，整份替换

**每一次调用写入整个清单。** 没有添加、没有移除、没有重排作为独立操作。

| 为什么是整份 | 因为 |
|:--|:--|
| 模型持有计划 | 部分更新要求它记住自己没说过的部分 |
| 重放是最后写入胜出 | 一个快照是一个事件，而对快照的折叠是平凡的 |
| 一条过期项无法藏身 | 最新清单里没有的，就不在清单上 |

**一个部分更新的协议会是同一个清单的第二种表示。** 模型的意图是整份清单；把它表达成一次 diff，
意味着 harness 必须从一串增量中重建一个意图，而重建可能与意图相左。

#### 一个待办不是什么

| 不是清单 | 那是什么 |
|:--|:--|
| 记忆 | 待办随任务而死；记忆是为了活过它 |
| harness 强制的计划 | 它是模型自己的记账 |
| 做过什么的记录 | 会话记录才是 |
| 用户的真相来源 | 界面读会话，而清单是其中一个条目 |

**没有任何东西强制这个清单。** 模型可以写一个清单、忽略它、再写另一个。清单是模型自身连贯性的
工具；强制执行它的 harness 会在发明一套工作流程。

#### 它住在哪里

**一次待办写入向调用它的那个智能体的会话追加一个快照。** 清单不是这个工具持有的状态：它是记录
里的一个事件，而当前清单是最新的快照。

**没有所属智能体的调用者被拒绝。** 清单属于一个智能体的任务；来自它之外的调用没有清单可替换。

**这个位置正是让清单跨越重启、并出现在恢复中的东西。** 持有在工具里的状态会随进程消失，而界面
将没有任何东西可渲染。

#### 这个工具保证什么

| 保证 | 后果 |
|:--|:--|
| 每次调用替换清单 | 没有部分更新需要重建 |
| 清单是会话状态 | 它跨越重启，并出现在恢复中 |
| 没有东西强制它 | 模型的记账不是 harness 的工作流程 |
| 它不是记忆 | 一个任务的清单不会变成一个永久事实 |