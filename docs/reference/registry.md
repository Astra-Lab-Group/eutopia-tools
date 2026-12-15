# Registry

English | [中文](registry.zh.md)

What a tool is declared to, how a call reaches it, and the boundary between the registry and
whoever executes.

## Scope

This document fixes `eutopia-tools`: declaration, invocation, results, and the executor
boundary. It does not define any individual tool — each has its own contract — and it does not
decide whether a call is permitted, which is in
[Permission](https://github.com/Astra-Lab-Group/eutopia-execution/blob/master/docs/permission.md).

## A tool is a declaration

**A tool orchestrates a capability; it does not implement one.** A terminal tool does not
reimplement `rg`; it starts `rg`. A file-search tool does not walk the tree itself; it calls a
syscall or a dedicated binary. A tool's reliability is therefore a property of what it calls,
not of the harness's complexity.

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
declaration; the registry validates a call against it and dispatches.

**Registration happens when a component loads, and returns the function that unregisters it.**
Loading adds the declaration and unloading removes it, so a component that is not loaded offers
no tools. There is no separate enable step between the two.

**A name is unique within an instance.** A second registration under the same name is an error,
not an override. Two components offering the same name means one of them is dead and nobody is
told; a deployment that wants a different tool declares a different name.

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

**A call is tagged and its fields are two-element lists** — `(call (name terminal) (arguments
((command . "echo hi"))))`. A result is written the same way, so one reader serves both, and a
call without its tag is read the same: the field is what matters, not how many shapes have
carried it. The loop turns a model's tool-call block into this shape, and that conversion happens
in one place.

**Validation happens before execution.** A call that does not match its schema never reaches the
executor. The violation names the parameter and what was expected: a model that receives
`invalid arguments` cannot correct itself, and a retry is a guess.

**A validation failure is a result, not an error.** The model asked a question and receives
"your arguments were wrong, here is which one"; that is information it can act on, and it travels
the same path as any other tool result.

## Which tools this step admits

**The set a model may call is decided per step, not once per session.**

| Where the set comes from | What it decides |
|:--|:--|
| The deployment's ipsitas | The ceiling: which components and plugins this instance has at all |
| The agent's own composition | Which of those this agent carries |
| A condition the tool declares at registration | Whether it participates in this step |

**A tool declares its own condition.** It receives the agent preparing the step, the model
selection captured for it, and the cancellation signal; it answers whether it participates.
A condition may not change registrations or start work of its own, and it must observe the
signal so that a cancelled preparation does not wait on it.

**What the model is shown is what it may call.** The declarations sent with the prompt and the
definitions a call resolves against are read from the same admitted set, so a tool that appears
in a prompt can be called and one that does not cannot.

**The deployment supplies the selection; the loop supplies the signal.** The selection is the
agent's own composition — which of the instance's tools this agent carries — and a deployment that
draws no distinction passes `'all`. The signal is the run's, because the loop is what knows a run
was cancelled.

**A registry publishes the surface the loop wants.** It takes the selection and answers the three
procedures — admit, schemas, run — so a deployment does not rebuild the adapter and the shape of a
declaration stays inside the component that owns it.

**A tool row joins the registry itself.** An instance document writes a tool as a component, and the
row calls `add!` on the tools component that document holds when it activates — the dependency is
declared with `(inject tools)`, so the tools component activates first. The tool's name is therefore
written once, in the row, rather than a second time in some configuration. A document with no tool
rows produces an empty registry, so the loop has no tools: a deployment with no tools, not an error.

## Several calls in one step

**A step may carry more than one call.** Preparation and settlement run in order; dispatch may
overlap, so independent calls run at once. A call that writes runs on its own: two writes to one
file are ordered, not interleaved.

**Each call settles on its own.** Three that succeed and one that fails are four results, not a
failed batch, and each enters the record as its own entry.

**An error raised while a call settles becomes that call's result.** A worker that dies takes no
call with it: the batch answers for every call it was given, in the order it was given. The error
is reported twice — to the model as a result it can read, and to whoever runs the harness on
standard error — because a failure visible to neither is not a failure anyone can act on.

## Cancellation

**Cancelling a step does not abandon a call that has started.**

| When the call is cancelled | What happens |
|:--|:--|
| Before dispatch | It never runs; the result says it was skipped |
| After the body started | The body runs to quiescence, then the result says it was aborted |

**A started body is allowed to finish.** Same-process code cannot be killed, so waiting for it is
the only way to know the state it was writing is settled. Abandoning it would leave a half-written
file that a later turn reads as complete.

## Two shapes of a result

**A result carries two projections, and only one of them enters the record.**

| Projection | For | In the record |
|:--|:--|:--|
| A canonical value | Whatever calls the tool next, in code | No |
| Content blocks | The model, in the next prompt | Yes |

**The value is execution-local.** It is the shape a caller needs and nothing reads it later, so
recording it would duplicate what the content already says.

**The record entry is the loop's.** A call contributes its content; the loop writes the entry, in
the shape [Session](https://github.com/Astra-Lab-Group/eutopia/blob/master/docs/reference/session.md)
§Record entries fixes — the call's identifier, the tool's name and the text reported. An entry the
registry appended itself is one the projection meets first and cannot attach to its call.

**A result may end the turn.** A tool that answers the question the task was waiting on says so,
and the loop commits the batch instead of asking the model again.

**A tool's body returns its output, not a verdict.** A body that returns a value produces a
succeeded result carrying that value; a body that fails raises, and the raise becomes an error
result. The body does not construct a result to say it succeeded, because a tool that has to
report its own status can report the wrong one.

```scheme
;; a body returns what it produced
(lambda (arguments signal)
  (make-result #:exit-code 1))            ; a status is a field of a result, not a verdict
```

**A status field is not a verdict either.** An exit code, a count of matches, whether a window
reached the end of a file: these are what the call produced, and a non-zero exit is output. A
tool that found nothing and a tool that broke are different, and the exit code is how a caller
tells them apart.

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
finding nothing exits 1.

**A refusal is distinguishable from a failure.** "You may not write there" and "writing failed"
are different results.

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

**The registry is a switchboard.** It validates, it routes, it returns. It does not execute
anything.

## What this component guarantees

| Guarantee | Consequence |
|:--|:--|
| Validation precedes execution | An executor never sees arguments that violate its own schema |
| A violation names the parameter | A model can correct a call rather than guess |
| A non-zero exit is output | Finding nothing is not reported as a failure |
| A refusal is distinguishable from a failure | Callers branch on the difference |
| Truncation is stated | A model never reasons from a part believing it is the whole |
| A refusal is a returned value | The loop continues past a call that never ran |

## Skills

A skill is a description of a reusable procedure. A skill is not code and is not executed; it
is loaded into the prompt.

| Item | Rule |
|:--|:--|
| Source | A directory on the filesystem |
| Loading | On demand, at the model's request or by prompt injection |
| Lifetime | The current session |

**A skill does not change the tool set.** It changes what the model knows, not what the model
can do.
