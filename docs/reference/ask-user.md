# Ask user

English | [中文](ask-user.zh.md)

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

**A question and an approval are separate components, and an approval is not expressed as a
question.**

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

**The model receives the answer as a tool result.**

**An answer names the call it answers.** A call that asked three questions produces three
entries, and each entry names the call so a reader can tie it back. The name is the call's id,
not the question's text: two calls may ask the same question, and the text would not tell them
apart.

## Four answers

A question returns one of four things, and they are not interchangeable.

| Answer | Shape | What it means |
|:--|:--|:--|
| Answer | One entry per question, with what was selected | The human answered |
| Skip | An entry with nothing selected and no custom text | This question was not answered: continue without it, do not ask again |
| Wait | The call is still answerable, carrying the id of the call and the questions | No answer arrived before the deadline, and one may still arrive |
| Failure | An error | There is nobody to ask |

**A skip is not permission.** The human declining to answer is not the human agreeing, and a
question that was skipped must not be read as consent to whatever it asked.

**A wait is not a skip.** A skipped question is finished with; a waited one is open. Reporting
both as "unanswered" would tell the model to stop asking about something it may still get an
answer to.

**A wait is a result, not an absence.** It enters the record like any other result, and the later
answer arrives as another call that names the call it answers. Nothing in the record is left open,
so a session is never resumed into a state it forgot to write.

## Two kinds of timeout

| Timeout | Produced by | Outcome |
|:--|:--|:--|
| Execution | The tool itself ran too long | Final; the call ends with whatever it had |
| Wait | A question got no answer before its deadline | Not final; the call ends waiting, and the question stays answerable |

**They are not the same event.** An execution timeout ends a call that will produce nothing more; a
wait ends a call whose answer may still arrive. Reporting both as "timed out" would tell the model
that a question still open is closed.

## When nobody answers at all

**A missing surface fails rather than waits.** A headless run has no human, and a question that
cannot be delivered has no answer coming.

| Situation | Result |
|:--|:--|
| No surface attached | An error saying no surface is attached |
| The surface disconnects mid-question | An error saying so |

**The model can act on a failure.** "Nobody answered" is information: it may proceed with a
default, ask differently, or stop and say what it needs.

## Choices

**A question may offer choices, and the answer is one of them or free text.**

| Form | When |
|:--|:--|
| Free text | The answer is not enumerable |
| A list of choices | The model needs one of a known set |
| Choices plus free text | Usually — the list may not cover the answer |

**Free text is always accepted alongside a choice list.** The model proposes the options; the
human is not bound by them.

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
