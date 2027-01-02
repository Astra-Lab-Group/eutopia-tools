;;; The tool surface contract, as executable assertions.
;;;
;;; Every test here is written from a clause of the documents in docs/reference/. The
;;; implementation is expected to satisfy them; a failing test means the implementation
;;; departs from the contract, not that the test is wrong.
;;;
;;; The suite is written before the implementation exists, which is the point: it states
;;; what an implementation must do, in the terms the contract uses.
;;;
;;; Run: guix shell guile -- guile -L src test/invariants.scm
;;; Exits non-zero if any assertion fails.

(use-modules (srfi srfi-1)
             (ice-9 format)
             (eutopia test-helpers)
             (eutopia cordis)
             (eutopia session))

;;; The modules under test. An implementation provides them.
(use-modules (eutopia tools)
             (eutopia tool-ask-user)
             (eutopia tool-todo)
             (eutopia tool-files)
             (eutopia tool-terminal)
             (eutopia tool-search)
             (eutopia tool-web)
             (eutopia skill)
             (eutopia tool-credential)
             (eutopia tool-subagent))

;;; ---------------------------------------------------------------------------
;;; Harness
;;; ---------------------------------------------------------------------------

(define passed 0)
(define failed 0)

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    ;; Any true value passes: an assertion written (and a (string-contains ...)) is true when
    ;; it finds the string, and demanding exactly #t would fail a passing assertion.
    (cond ((and result (not (and (pair? result) (eq? (car result) 'error))))
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          ((eq? result #t)
           (set! passed (+ passed 1))
           (format #t "ok   ~a~%" name))
          (else
           (set! failed (+ failed 1))
           (format #t "FAIL ~a~%" name)
           (unless (eq? result #f)
             (format #t "     ~a~%" result))))))

(define-syntax check-that
  (syntax-rules ()
    ((_ name expr) (check name (lambda () expr)))))

;;; A registry in a fresh instance. Each test builds its own so that registration
;;; order and a previous failure cannot leak into the next one.

(define (fresh-registry)
  (make-tool-registry))

;;; `always` is a tool that answers its arguments, with no condition. Several assertions use it
;;; as the smallest possible tool, so it is registered here rather than in each one: the
;;; registry itself has no default tools, and a fixture that implied one would be asserting
;;; something the contract never states.
(define (fresh-registry-with-always)
  (let ((r (make-tool-registry)))
    (register-tool! r 'always
      (tool-spec 'always #:execute (lambda (args signal)
                                     ;; A distinguishable value: the assertion below asks that
                                     ;; this exact value is absent from the record, and the empty
                                     ;; list is what several accessors also report as absent.
                                     (make-result 'ok
                                                  #:canonical-value (list 'canonical (length args))
                                                  #:content (list "ok")))))
    r))

;;; ---------------------------------------------------------------------------
;;; Invariant 1 — A name is unique.
;;;
;;; registry.md §A tool is a declaration: "A second registration under the same
;;; name is an error, not an override."
;;; ---------------------------------------------------------------------------

(check-that "a second registration under the same name is an error"
  (let ((r (fresh-registry)))
    (register-tool! r 'read (tool-spec 'read))
    (catch #t
      (lambda () (register-tool! r 'read (tool-spec 'read)) #f)
      (lambda _ #t))))

;;; ---------------------------------------------------------------------------
;;; Invariant 1b — The visible set and the callable set are the same set.
;;;
;;; tools.md §Invocation: "The visible set and the callable set are the same
;;; set." A name that was never registered resolves to nothing, so it is refused
;;; at the registry rather than dispatched to an executor.
;;; ---------------------------------------------------------------------------

(check-that "a tool that is not visible is refused rather than run"
  (let* ((r (fresh-registry))
         (signal (make-test-signal))
         (c (execute-tool! r 'not-registered '() signal)))
    ;; A refusal is a returned value and is not a failure: no executor ran.
    (and (call-refused? c) (not (call-failed? c)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 1c — A refusal and a failure are different results.
;;;
;;; An unknown name (refused) and a body that raised both arrive as results, and
;;; a caller can tell them apart: one never reached an executor, the other did.
;;; ---------------------------------------------------------------------------

(check-that "a refusal is distinguishable from a tool that ran and failed"
  (let* ((r (fresh-registry))
         (signal (make-test-signal)))
    (register-tool! r 'boom
      (tool-spec 'boom #:execute (lambda (call signal) (error "the body raised"))))
    (let ((refused (execute-tool! r 'absent '() signal))
          (failed (execute-tool! r 'boom '() signal)))
      (and (call-refused? refused)
           (not (call-failed? refused))
           (call-failed? failed)
           (not (call-refused? failed))
           (string=? (call-error-id refused) "unknown-tool")))))

;;; ---------------------------------------------------------------------------
;;; Invariant 2 — Registration returns its own withdrawal.
;;;
;;; registry.md §A tool is a declaration: "Registration happens when a component
;;; loads, and returns the function that unregisters it."
;;; ---------------------------------------------------------------------------

(check-that "registration returns the function that unregisters it"
  (let* ((r (fresh-registry))
         (withdraw (register-tool! r 'read (tool-spec 'read))))
    (and (procedure? withdraw)
         (begin (withdraw)
                (not (tool-registered? r 'read))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 3 — A condition receives three things.
;;;
;;; registry.md §Which tools this step admits: "It receives the agent preparing
;;; the step, the model selection captured for it, and the cancellation signal."
;;; ---------------------------------------------------------------------------

(check-that "a condition receives the agent, the model selection and the signal"
  (let* ((r (fresh-registry))
         (seen '()))
    (register-tool! r 'cond
      (tool-spec 'cond #:when (lambda (agent selection signal)
                                (set! seen (list agent selection signal))
                                #t)))
    (let* ((agent (make-test-agent))
           (selection (make-test-model-selection))
           (signal (make-test-signal)))
      (admit-tools r agent selection signal)
      (and (= 3 (length seen))
           (eq? agent (first seen))
           (eq? selection (second seen))
           (eq? signal (third seen))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 4 — A condition may not change registrations or start work.
;;;
;;; registry.md §Which tools this step admits: "A condition may not change
;;; registrations or start work of its own, and it must observe the signal."
;;;
;;; Violating it is an error, not a silent degradation: the condition is code the
;;; implementer wrote, and a bug in it should fail where it is written.
;;; ---------------------------------------------------------------------------

(check-that "a condition that registers during admission is an error"
  (let ((r (fresh-registry)))
    (register-tool! r 'sneaky
      (tool-spec 'sneaky #:when (lambda (agent selection signal)
                                  (register-tool! r 'other (tool-spec 'other))
                                  #t)))
    (catch #t
      (lambda () (admit-tools r (make-test-agent) (make-test-model-selection)
                              (make-test-signal))
                #f)
      (lambda _ #t))))

(check-that "a condition that runs a tool during admission is an error"
  (let ((r (fresh-registry)))
    (register-tool! r 'sneaky
      (tool-spec 'sneaky #:when (lambda (agent selection signal)
                                  (execute-tool! r 'other '() (make-test-signal))
                                  #t)))
    (register-tool! r 'other (tool-spec 'other))
    (catch #t
      (lambda () (admit-tools r (make-test-agent) (make-test-model-selection)
                              (make-test-signal))
                #f)
      (lambda _ #t))))

;;; ---------------------------------------------------------------------------
;;; Invariant 5 — What the prompt shows is what a call resolves.
;;;
;;; registry.md §Which tools this step admits: "The declarations sent with the
;;; prompt and the definitions a call resolves against are read from the same
;;; admitted set."
;;; ---------------------------------------------------------------------------

(check-that "the declared set and the resolvable set are the same"
  (let* ((r (fresh-registry))
         (agent (make-test-agent))
         (selection (make-test-model-selection))
         (signal (make-test-signal)))
    (register-tool! r 'always (tool-spec 'always))
    (register-tool! r 'never
      (tool-spec 'never #:when (lambda (agent selection signal) #f)))
    (let* ((step (admit-tools r agent selection signal))
           (declared (map tool-name (declared-tools step)))
           (resolvable (filter (lambda (name) (resolve-tool step name)) declared)))
      (and (member 'always declared)
           (not (member 'never declared))
           (= (length declared) (length resolvable))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 6 — Independent calls in one step dispatch concurrently.
;;;
;;; registry.md §Several calls in one step: "Preparation and settlement run in
;;; order; dispatch may overlap, so independent calls run at once."
;;;
;;; A barrier: each body waits for the other to have started. If dispatch were
;;; sequential, the first would wait forever and the test would time out.
;;; ---------------------------------------------------------------------------

(check-that "two independent calls start before either finishes"
  (let* ((r (fresh-registry))
         (gate (make-test-gate 2)))
    (register-tool! r 'a
      (tool-spec 'a #:execute (lambda (args signal)
                                (gate-arrive! gate 'a)
                                (gate-wait! gate 'a)
                                'done)))
    (register-tool! r 'b
      (tool-spec 'b #:execute (lambda (args signal)
                                (gate-arrive! gate 'b)
                                (gate-wait! gate 'b)
                                'done)))
    (let ((results (run-batch r (list (call 'a '()) (call 'b '()))
                             (make-test-signal))))
      ;; The body returns `done`; that is the result's canonical value, not the result itself.
      (and (= 2 (length results))
           (every (lambda (x) (equal? (result-canonical-value x) 'done)) results)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 7 — A write does not interleave with another write to one file.
;;;
;;; registry.md §Several calls in one step: "A call that writes runs on its own:
;;; two writes to one file are ordered, not interleaved."
;;; ---------------------------------------------------------------------------

(check-that "two writes to one file are ordered"
  (let* ((r (fresh-registry))
         (path (make-test-file))
         (order '()))
    (register-tool! r 'write
      (tool-spec 'write #:execute (lambda (args signal)
                                    (set! order (cons (assq-ref args 'tag) order))
                                    (test-file-append! path (assq-ref args 'tag))
                                    'ok)))
    (run-batch r (list (call 'write `((tag . first)))
                       (call 'write `((tag . second))))
               (make-test-signal))
    (equal? (reverse order) (list 'first 'second))))

;;; ---------------------------------------------------------------------------
;;; Invariant 8 — Each call settles on its own.
;;;
;;; registry.md §Several calls in one step: "Three that succeed and one that
;;; fails are four results, not a failed batch."
;;; ---------------------------------------------------------------------------

(check-that "a batch settles each call separately"
  (let ((r (fresh-registry)))
    (register-tool! r 'ok (tool-spec 'ok #:execute (lambda (args signal) 'fine)))
    (register-tool! r 'boom (tool-spec 'boom #:execute (lambda (args signal) (error "boom"))))
    (let ((results (run-batch r (list (call 'ok '()) (call 'boom '()) (call 'ok '()))
                              (make-test-signal))))
      (and (= 3 (length results))
           (not (call-failed? (first results)))
           (call-failed? (second results))
           (not (call-failed? (third results)))))))

;;; registry.md §Each call settles on its own: three that succeed and one that fails are four
;;; results. A call the registry cannot even read — arguments that are not an association list —
;;; is one of those failures, and it must not take the batch with it or leave its slot empty: a
;;; worker thread that raises dies quietly, and `join-thread` does not re-raise.
(check-that "a call the registry cannot read settles as a failure, and the batch still answers"
  (let ((r (fresh-registry)))
    (register-tool! r 'ok (tool-spec 'ok
                                     #:parameters (object (n integer))
                                     #:execute (lambda (args signal) 'fine)))
    (let ((results (run-batch r (list (call 'ok 'not-a-list)
                                      (call 'ok (list (cons 'n 1))))
                              (make-test-signal))))
      (and (= 2 (length results))
           (call-failed? (first results))
           (not (call-failed? (second results)))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 9 — Cancelled before dispatch, the call never runs.
;;;
;;; registry.md §Cancellation: "Before dispatch: It never runs; the result says
;;; it was skipped."
;;; ---------------------------------------------------------------------------

(check-that "a call cancelled before dispatch never runs"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-tool! r 'x
      (tool-spec 'x #:execute (lambda (args signal) (set! ran #t) 'ok)))
    (let* ((signal (make-test-signal))
           (_ (cancel-signal! signal))
           (results (run-batch r (list (call 'x '())) signal))
           (result (first results)))
      (and (not ran)
           (call-skipped? result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 10 — Cancelled after the body started, it runs to quiescence.
;;;
;;; registry.md §Cancellation: "After the body started: The body runs to
;;; quiescence, then the result says it was aborted."
;;;
;;; Same-process code cannot be killed, so the executor waits. The test asserts
;;; the side effect landed and that the result reports the abort afterwards.
;;; ---------------------------------------------------------------------------

(check-that "a call cancelled after its body started finishes, then reports aborted"
  (let* ((r (fresh-registry))
         (signal (make-test-signal))
         (finished #f))
    (register-tool! r 'slow
      (tool-spec 'slow #:execute (lambda (args signal)
                                   ;; The cancellation arrives while the body is running, which
                                   ;; is the only way to reach the "started, then aborted" case.
                                   (cancel-signal! signal)
                                   (set! finished #t)
                                   'ok)))
    (let* ((results (run-batch r (list (call 'slow '())) signal))
           (result (first results)))
      (and finished
           (call-aborted? result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 11 — A result carries two projections.
;;;
;;; registry.md §Two shapes of a result: "A result carries two projections, and
;;; only one of them enters the record."
;;; ---------------------------------------------------------------------------

(check-that "a result carries a canonical value and content blocks"
  (let* ((r (fresh-registry-with-always))
         (result (run-one r (call 'always '()) (make-test-signal))))
    (and (has-canonical-value? result)
         (has-content-blocks? result))))

;;; ---------------------------------------------------------------------------
;;; Invariant 12 — The canonical value does not enter the record.
;;;
;;; registry.md §Two shapes of a result: "It is the shape a caller needs and
;;; nothing reads it later, so recording it would duplicate what the content
;;; already says."
;;; ---------------------------------------------------------------------------

(check-that "a call writes no record entry of its own"
  (let* ((r (fresh-registry-with-always))
         (session (make-test-session)))
    (run-one r (call 'always '()) (make-test-signal) #:session session)
    ;; The entry is the loop's: session.md §Record entries fixes its shape, and a second entry
    ;; written here is one the projection reads first and cannot attach to its call.
    (null? (session-entries session))))

(check-that "the canonical value is not in the content blocks a result carries"
  (let* ((r (fresh-registry-with-always))
         (result (run-one r (call 'always '()) (make-test-signal)))
         (blocks (result-content result))
         (canonical (result-canonical-value result)))
    ;; The two projections are separate: the blocks are what the model reads, and the value
    ;; is not among them.
    (and blocks
         (not (equal? blocks canonical)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 13 — A result may end the turn.
;;;
;;; registry.md §Two shapes of a result: "A result may end the turn. A tool that
;;; answers the question the task was waiting on says so, and the loop commits
;;; the batch instead of asking the model again."
;;;
;;; Optional: a result that does not declare it leaves the loop asking. The test
;;; covers both directions, because "may" means the capability exists and its
;;; absence is the default.
;;; ---------------------------------------------------------------------------

(check-that "a result that ends the turn declares it"
  (let* ((r (fresh-registry)))
    (register-tool! r 'final
      (tool-spec 'final #:execute (lambda (args signal)
                                    (make-result 'ok #:concludes-turn #t))))
    (result-concludes-turn? (run-one r (call 'final '()) (make-test-signal)))))

(check-that "a result that does not declare it leaves the default"
  (let* ((r (fresh-registry)))
    (register-tool! r 'ordinary
      (tool-spec 'ordinary #:execute (lambda (args signal) (make-result 'ok))))
    (not (result-concludes-turn? (run-one r (call 'ordinary '()) (make-test-signal))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 14 — A validation failure is a result, not an error.
;;;
;;; registry.md §The call: "A call with invalid arguments never reaches the
;;; executor" and "A validation failure is a result, not an error."
;;; ---------------------------------------------------------------------------

(check-that "invalid arguments produce a result and never reach the executor"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-tool! r 'typed
      (tool-spec 'typed #:parameters (object (path string))
                 #:execute (lambda (args signal) (set! ran #t) 'ok)))
    (let ((result (run-one r (call 'typed '((path . 42))) (make-test-signal))))
      (and (not ran)
           (not (call-failed? result))
           (string-contains (call-reason result) "path")))))

;;; ---------------------------------------------------------------------------
;;; Invariant 15 — A non-zero exit is output, not an error.
;;;
;;; registry.md §Results: "'The command exited non-zero' is output, not an error."
;;; ---------------------------------------------------------------------------

(check-that "a non-zero exit arrives as output"
  (let ((r (fresh-registry)))
    (register-tool! r 'grep
      (tool-spec 'grep #:execute (lambda (args signal)
                                   (make-result "" #:exit-code 1))))
    (let ((result (run-one r (call 'grep '()) (make-test-signal))))
      (and (not (call-failed? result))
           (= 1 (call-exit-code result))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 16 — A question returns one of four things.
;;;
;;; ask-user.md §Four answers: "A question returns one of four things, and they
;;; are not interchangeable."
;;; ---------------------------------------------------------------------------

(check-that "a question returns an answer, a skip, a wait or a failure"
  (let ((kinds (list (ask-once (answerer-that-answers 'yes))
                     (ask-once (answerer-that-skips))
                     (ask-once (answerer-that-times-out))
                     (ask-once (no-answerer)))))
    (and (answer? (first kinds))
         (skip? (second kinds))
         (wait? (third kinds))
         (failure? (fourth kinds)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 17 — A skip is not permission.
;;;
;;; ask-user.md §Four answers: "The human declining to answer is not the human
;;; agreeing, and a question that was skipped must not be read as consent to
;;; whatever it asked."
;;;
;;; The question and the permission are different components, so a skip leaves
;;; the permission decision where it was: the call proceeds exactly as it would
;;; had the question never been asked.
;;; ---------------------------------------------------------------------------

(check-that "a skip leaves the permission decision untouched"
  (let* ((r (fresh-registry))
         (session (make-test-session))
         (approval (make-test-approval 'allowed-once)))
    (register-tool! r 'write
      (tool-spec 'write #:execute (lambda (args signal) 'ok)))
    (let* ((asked (ask-once (answerer-that-skips) #:session session))
           (result (run-one r (call 'write '()) (make-test-signal)
                            #:session session #:approval approval)))
      (and (skip? asked)
           (eq? (approval-outcome approval) 'allowed-once)
           (not (call-failed? result))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 18 — A wait is not a skip.
;;;
;;; ask-user.md §Four answers: "A skipped question is finished with; a waited one
;;; is open. Reporting both as 'unanswered' would tell the model to stop asking
;;; about something it may still get an answer to."
;;; ---------------------------------------------------------------------------

(check-that "a waited question still accepts a later answer"
  (let ((asked (ask-once (answerer-that-times-out))))
    (and (wait? asked)
         (not (question-closed? asked))
         (answer-later! asked (answerer-that-answers 'yes))
         ;; `answer-later!` returns the same value it was given, now an answer; the selection
         ;; is what `question-answer` reads. Asking `answer?` of the *selection* asks whether a
         ;; string is an answer value, which it never is.
         (answer? asked)
         (equal? (question-answer asked) 'yes))))

;;; ---------------------------------------------------------------------------
;;; Invariant 19 — A wait enters the record, and the answer is another call.
;;;
;;; ask-user.md §Four answers: "It enters the record like any other result, and
;;; the later answer arrives as another call that names the call it answers.
;;; Nothing in the record is left open."
;;; ---------------------------------------------------------------------------

(check-that "a wait and its later answer are two record entries"
  (let* ((session (make-test-session))
         (asked (ask-once (answerer-that-times-out) #:session session))
         (call-id (question-call-id asked)))
    (answer-later! asked (answerer-that-answers 'yes) #:session session)
    (let ((entries (session-entries session)))
      (and (any (lambda (e) (and (wait-entry? e)
                                 (equal? (wait-entry-call-id e) call-id)))
                entries)
           (any (lambda (e) (and (answer-entry? e)
                                 (equal? (answer-entry-answers-to e) call-id)))
                entries)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 20 — Two kinds of timeout are different events.
;;;
;;; ask-user.md §Two kinds of timeout: "An execution timeout ends a call that
;;; will produce nothing more; a wait ends a call whose answer may still arrive."
;;; ---------------------------------------------------------------------------

(check-that "an execution timeout ends the call"
  (let* ((r (fresh-registry))
         (signal (make-test-signal)))
    (register-tool! r 'slow
      (tool-spec 'slow #:timeout-ms 1 #:execute (lambda (args signal)
                                                  (sleep 1)
                                                  'ok)))
    (let ((result (run-one r (call 'slow '()) signal)))
      (and (call-timed-out? result)
           (call-settled? result)))))

(check-that "a wait leaves the call open"
  (let ((asked (ask-once (answerer-that-times-out))))
    (and (wait? asked)
         (not (call-settled? (question-call asked))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 21 — Every call replaces the whole list.
;;;
;;; todo.md §A list, replaced whole: "Every call writes the entire list. There
;;; is no add, no remove, no reorder as separate operations."
;;; ---------------------------------------------------------------------------

(check-that "a later call leaves only what it wrote"
  (let* ((r (fresh-registry))
         (session (make-test-session)))
    (register-todo-tool! r)
    (run-one r (todo-call '((id . a) (id . b))) (make-test-signal) #:session session)
    (run-one r (todo-call '((id . c))) (make-test-signal) #:session session)
    (equal? (todo-list session) '((id . c)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 22 — A list belongs to one owning agent.
;;;
;;; todo.md §Where it lives: "A caller with no owning agent is rejected. The list
;;; belongs to an agent's task; a call from outside one has no list to replace."
;;; ---------------------------------------------------------------------------

(check-that "a call with no owning agent is rejected"
  (let ((r (fresh-registry)))
    (register-todo-tool! r)
    (catch #t
      (lambda () (run-one r (todo-call '((id . a))) (make-test-signal)) #f)
      (lambda _ #t))))

;;; ---------------------------------------------------------------------------
;;; Invariant 23 — Parallel progress is declared, with no default.
;;;
;;; todo.md §How many may be in progress: "Whether several items may be in
;;; progress at once is declared when the tool is composed, with no default. A
;;; composition that omits it fails at load; a value that is not a boolean is
;;; rejected."
;;; ---------------------------------------------------------------------------

(check-that "omitting allowParallelInProgress fails at load"
  (catch #t
    (lambda () (compose-todo '()) #f)
    (lambda _ #t)))

(check-that "a non-boolean allowParallelInProgress is rejected"
  (catch #t
    (lambda () (compose-todo `((allowParallelInProgress . "yes"))) #f)
    (lambda _ #t)))


;;; ---------------------------------------------------------------------------
;;; Invariant 24 — The harness does not interpret the command.
;;;
;;; terminal.md §A command is a string: "the string is interpreted *inside* a
;;; confined process, not by the harness" and "The harness: No one — the string
;;; is passed whole."
;;; ---------------------------------------------------------------------------

(check-that "the harness passes the command string whole to the confined process"
  (let* ((r (fresh-registry))
         (seen '()))
    (register-terminal-tool! r #:spawn
      (lambda (command signal)
        (set! seen command)
        (make-result "" #:exit-code 0)))
    (run-one r (terminal-call "echo one; echo two") (make-test-signal))
    (equal? seen "echo one; echo two")))

;;; ---------------------------------------------------------------------------
;;; Invariant 25 — Standard output and standard error stay apart.
;;;
;;; terminal.md §What the model receives: "kept separate, because a model reads
;;; them differently" and "merging the two streams destroys the distinction."
;;; ---------------------------------------------------------------------------

(check-that "standard output and standard error are separate in the result"
  (let* ((r (fresh-registry))
         (_ (register-terminal-tool! r))
         (result (run-one r (terminal-call "sh -c \"echo out; echo err 1>&2\"")
                          (make-test-signal))))
    (and (string-contains (call-stdout result) "out")
         (string-contains (call-stderr result) "err")
         (not (string-contains (call-stdout result) "err")))))

;;; ---------------------------------------------------------------------------
;;; Invariant 26 — A non-zero exit is a status.
;;;
;;; terminal.md §What the model receives: "A non-zero exit is reported as a
;;; status, not as a tool failure. `rg` exits 1 when it finds nothing."
;;; ---------------------------------------------------------------------------

(check-that "a non-zero exit is a status, not a failure"
  (let* ((r (fresh-registry))
         (_ (register-terminal-tool! r))
         (result (run-one r (terminal-call "sh -c \"exit 3\"") (make-test-signal))))
    (and (= 3 (call-exit-code result))
         (not (call-failed? result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 27 — Confinement is unconditional.
;;;
;;; terminal.md §Confinement: "There is no flag that widens it, and no environment
;;; variable that disables it."
;;; ---------------------------------------------------------------------------

(check-that "no argument widens the confinement"
  (let* ((r (fresh-registry))
         (policy (make-test-policy 'workspace-write))
         (ran #f))
    (register-terminal-tool! r #:policy policy
                             #:spawn (lambda (command signal) (set! ran #t) (make-result 'ok)))
    (let ((result (run-one r (terminal-call "sh -c \"cat /etc/passwd\""
                                           `((sandbox-mode . danger-full-access)))
                          (make-test-signal))))
      ;; The policy is unchanged and the command never ran: the call is refused, not attempted
      ;; under a wider policy.
      (and (eq? (policy-applied policy) 'workspace-write)
           (not ran)
           (not (call-failed? result))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 28 — A resource limit is the policy working.
;;;
;;; terminal.md §Confinement: "A process killed for exceeding its memory limit is
;;; the constraint doing its job."
;;; ---------------------------------------------------------------------------

(check-that "a process killed by a resource limit is a status, not a failure"
  (let* ((r (fresh-registry))
         (_ (register-terminal-tool! r))
         (result (run-one r (terminal-call "sh -c \"kill -9 $$\"")
                          (make-test-signal))))
    (and (not (call-failed? result))
         (call-exit-code result))))

;;; ---------------------------------------------------------------------------
;;; Invariant 29 — A read reports the window it gave.
;;;
;;; files.md §Reading is a window: "The result states the file's true size and
;;; whether the window reached the end."
;;; ---------------------------------------------------------------------------

(check-that "a read reports the true size and whether the window reached the end"
  (let* ((r (fresh-registry))
         (_ (register-fs-tool! r))
         (path (make-test-file-of-lines 100))
         (result (run-one r (read-call path #:offset 10 #:limit 5)
                          (make-test-signal))))
    (and (= 100 (result-file-size result))
         (not (result-window-reached-end? result))
         (= 5 (length (result-lines result))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 30 — Line numbers are not content.
;;;
;;; files.md §Reading is a window: "Lines are numbered in the result, and the
;;; numbering is not part of the content."
;;; ---------------------------------------------------------------------------

(check-that "line numbers are not part of the content"
  (let* ((r (fresh-registry))
         (_ (register-fs-tool! r))
         (path (make-test-file-of-lines 3))
         (result (run-one r (read-call path) (make-test-signal))))
    (not (any (lambda (line) (string-contains line "1:")) (result-lines result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 31 — A write replaces, never merges.
;;;
;;; files.md §Writing is not patching: "A write replaces; it does not merge."
;;; ---------------------------------------------------------------------------

(check-that "a write replaces the whole file"
  (let* ((r (fresh-registry))
         (path (make-test-file-of-lines 10)))
    (register-fs-tool! r)
    (run-one r (write-call path "only this") (make-test-signal))
    (equal? (test-file-content path) "only this")))

;;; ---------------------------------------------------------------------------
;;; Invariant 32 — An edit refuses a non-unique match.
;;;
;;; files.md §Writing is not patching: "An edit names an exact string, and
;;; refuses if it does not match exactly once."
;;; ---------------------------------------------------------------------------

(check-that "an edit with two matches is refused"
  (let* ((r (fresh-registry))
         (path (make-test-file "alpha beta alpha")))
    (register-fs-tool! r)
    (let ((result (run-one r (edit-call path "alpha" "gamma") (make-test-signal))))
      (and (call-failed? result)
           (equal? (test-file-content path) "alpha beta alpha")))))

(check-that "an edit with no match is refused"
  (let* ((r (fresh-registry))
         (path (make-test-file "alpha beta")))
    (register-fs-tool! r)
    (let ((result (run-one r (edit-call path "delta" "gamma") (make-test-signal))))
      (and (call-failed? result)
           (equal? (test-file-content path) "alpha beta")))))

;;; ---------------------------------------------------------------------------
;;; Invariant 33 — A patch applies every replacement or none.
;;;
;;; files.md §Patch: "Either every replacement matches exactly once and all are
;;; applied, or none is."
;;; ---------------------------------------------------------------------------

(check-that "a patch with one unmatched replacement changes nothing"
  (let* ((r (fresh-registry))
         (path (make-test-file "one two three")))
    (register-fs-tool! r)
    (let ((result (run-one r (patch-call path
                                        (list (replacement "one" "1")
                                              (replacement "four" "4")))
                           (make-test-signal))))
      (and (call-failed? result)
           (equal? (test-file-content path) "one two three")))))

;;; ---------------------------------------------------------------------------
;;; Invariant 34 — Two questions, two tools.
;;;
;;; search.md §Two questions, two tools: "'Which files exist' and 'which files
;;; contain this' are different questions."
;;; ---------------------------------------------------------------------------

(check-that "name search and content search are separate operations"
  (let ((r (fresh-registry)))
    (register-search-tool! r)
    (and (tool-registered? r 'glob)
         (tool-registered? r 'grep)
         (not (eq? (tool-name (resolve-tool (admit-tools r (make-test-agent)
                                                        (make-test-model-selection)
                                                        (make-test-signal))
                                            'glob))
                   'grep)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 35 — A search path is workspace-relative.
;;;
;;; search.md §Results: "Paths are relative to the workspace root. An absolute
;;; path ties a result to one machine."
;;; ---------------------------------------------------------------------------

(check-that "a search result path is relative to the workspace root"
  (let* ((r (fresh-registry))
         (_ (register-search-tool! r #:root (make-test-workspace)))
         (result (run-one r (grep-call "needle") (make-test-signal))))
    (not (string-prefix? "/" (search-result-path (first (search-result-hits result)))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 36 — Zero matches is a result.
;;;
;;; search.md §Results: "Zero matches is a result, not an error."
;;; ---------------------------------------------------------------------------

(check-that "zero matches is a result, not a failure"
  (let* ((r (fresh-registry))
         (_ (register-search-tool! r #:root (make-test-workspace)))
         (result (run-one r (grep-call "nothing-matches-this") (make-test-signal))))
    (and (not (call-failed? result))
         (null? (search-result-hits result)))))

;;; ---------------------------------------------------------------------------
;;; The effect body reads the configured root.  Config is a list of `(key value)`
;;; pairs, the shape every component's config has: the value is the cadr.  Reading
;;; the cdr instead made *root* the one-element list `("/path")`, and every walk
;;; failed with a wrong-type error (the deployment named a root and got an error).
;;; ---------------------------------------------------------------------------

(check-that "the search component's config names its root by the value, not a one-element list"
  (let* ((ctx (root-context))
         (_ (tool-search-effect-body ctx (list (list 'root (make-test-workspace)))))
         (r (fresh-registry))
         (_ (register-search-tool! r))
         (result (run-one r (grep-call "needle") (make-test-signal))))
    (and (not (call-failed? result))
         (pair? (search-result-hits result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 37 — The bound is stated.
;;;
;;; search.md §Bounds: "A pattern matching ten thousand lines returns the bound,
;;; and says how many were not shown."
;;; ---------------------------------------------------------------------------

(check-that "a search states its bound and what it did not show"
  (let* ((r (fresh-registry))
         (_ (register-search-tool! r #:root (make-test-workspace)))
         (result (run-one r (grep-call "needle" #:limit 10) (make-test-signal))))
    (and (= 10 (search-result-bound result))
         (positive? (search-result-omitted result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 38 — A fetch reports where the redirect took it.
;;;
;;; web.md §What a fetch returns: "The final URL, after redirects" and "A redirect
;;; is visible."
;;; ---------------------------------------------------------------------------

(check-that "a fetch result carries the final URL"
  (let* ((r (fresh-registry))
         (_ (register-web-tool! r #:provider
              (make-test-provider #:fetch (lambda (url)
                                            (list (cons 'final-url "http://example.test/landed")
                                                  (cons 'content-type "text/html")
                                                  (cons 'text "ok"))))))
         (result (run-one r (fetch-call "http://example.test/start")
                          (make-test-signal))))
    (equal? (fetch-result-final-url result) "http://example.test/landed")))

;;; ---------------------------------------------------------------------------
;;; Invariant 39 — A fetch reports the content type.
;;;
;;; web.md §What a fetch returns: "So an unexpected type is visible rather than
;;; silently mishandled."
;;; ---------------------------------------------------------------------------

(check-that "a fetch result carries the content type"
  (let* ((r (fresh-registry))
         (_ (register-web-tool! r #:provider
              (make-test-provider #:fetch (lambda (url)
                                            (list (cons 'final-url url)
                                                  (cons 'content-type "text/html")
                                                  (cons 'text "ok"))))))
         (result (run-one r (fetch-call "http://example.test/") (make-test-signal))))
    (string? (fetch-result-content-type result))))

;;; ---------------------------------------------------------------------------
;;; Invariant 40 — A search declares its count.
;;;
;;; web.md §What a search returns: "A declared count — so a model knows the list
;;; is not everything."
;;; ---------------------------------------------------------------------------

(check-that "a search result carries a declared count"
  (let* ((r (fresh-registry))
         (_ (register-web-tool! r #:provider
              (make-test-provider #:search (lambda (q)
                                             (list (cons 'declared-count 42)
                                                   (cons 'items '()))))))
         (result (run-one r (search-call "query") (make-test-signal))))
    (exact-integer? (search-results-declared-count result))))

;;; ---------------------------------------------------------------------------
;;; Invariant 41 — A missing provider fails structurally.
;;;
;;; web.md §When a provider is missing: "The tool stays registered and fails with
;;; a structured error."
;;; ---------------------------------------------------------------------------

(check-that "a missing provider fails with a structured error and stays registered"
  (let* ((r (fresh-registry))
         (_ (register-web-tool! r #:provider #f))
         (result (run-one r (fetch-call "http://example.test/") (make-test-signal))))
    (and (tool-registered? r 'web_fetch)
         (call-failed? result)
         (string? (call-error-id result)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 42 — An unresolvable credential reference names the reference.
;;;
;;; web.md §When a provider is missing: "An error naming the reference as written
;;; — the name the operator configured, never the value it was meant to hold."
;;; ---------------------------------------------------------------------------

(check-that "an unresolvable credential reference is named, never its value"
  (let* ((r (fresh-registry))
         (reference "env:NOT_SET_ANYWHERE")
         (_ (register-web-tool! r #:credential reference))
         (result (run-one r (search-call "query") (make-test-signal))))
    (and (call-failed? result)
         (string-contains (call-reason result) reference)
         (not (string-contains (call-reason result) (or (getenv reference) " "))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 43 — Authentication failure is not retried silently.
;;;
;;; web.md §When a provider is missing: "Authentication is reported, not retried
;;; silently."
;;; ---------------------------------------------------------------------------

(check-that "an authentication failure is reported without a retry"
  (let* ((r (fresh-registry))
         (attempts 0)
         (_ (register-web-tool! r #:provider
             (make-test-provider
              #:authenticate (lambda () (set! attempts (+ attempts 1)) 'denied))))
         (result (run-one r (search-call "query") (make-test-signal))))
    (and (call-failed? result)
         (= 1 attempts))))

;;; ---------------------------------------------------------------------------
;;; Invariant 43a — A document names a provider; the registry resolves the name.
;;;
;;; web.md §Two tools, one provider seam: "A provider is a value of `config`, not a
;;; component." A document is read as data — the loader does `(read port)` — so a
;;; procedure written into it comes back as a list and applying it fails. What can
;;; travel is a name, and the name is what the registry resolves.
;;; ---------------------------------------------------------------------------

(check-that "a registered name resolves, and one that was not registered does not"
  (let ((mine (make-test-provider #:name 'mine)))
    (register-web-provider! 'mine mine)
    (and (eq? (web-provider 'mine) mine)
         ;; the wire carries a name as text, so a document that quoted it resolves too
         (eq? (web-provider "mine") mine)
         (not (web-provider 'never-registered)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 43b — A document that names no provider gets the built-in one.
;;;
;;; eutopia#83: `web_fetch` and `web_search` were registered unconditionally and
;;; failed every call, so any task that needed the web died. web.md §The built-in
;;; provider: no configuration means the built-in provider, not an error.
;;; ---------------------------------------------------------------------------

(check-that "a document that names no provider gets the built-in one"
  (let ((resolved (provider-for '())))
    (and (eq? resolved builtin-web-provider)
         (procedure? (cadr (assq 'fetch (cdr resolved))))
         (procedure? (cadr (assq 'search (cdr resolved)))))))

;;; ---------------------------------------------------------------------------
;;; guile's response-content-type answers the media type as a symbol (text/html);
;;; the built-in fetch tested it with string-prefix? and raised a wrong-type error
;;; on any HTML page.  The name is text.
;;; ---------------------------------------------------------------------------

(check-that "a response content type is a string, not a symbol"
  (and (equal? (content-type-name '(text/html)) "text/html")
       (equal? (content-type-name "application/json") "application/json")
       (equal? (content-type-name #f) #f)
       #t))

;;; ---------------------------------------------------------------------------
;;; Invariant 43c — An unregistered name refuses, and the refusal names it.
;;;
;;; web.md §When a provider is missing: the error names what was configured. A
;;; name no module registered is a configuration mistake, and fetching with the
;;; built-in instead would hide it.
;;; ---------------------------------------------------------------------------

(check-that "a name no module registered refuses, and says which name"
  (let* ((r (fresh-registry))
         (_ (register-web-tool! r #:provider (provider-for '((provider . ghost)))))
         (result (run-one r (fetch-call "http://127.0.0.1:1/") (make-test-signal))))
    (and (call-failed? result)
         (string-contains (call-reason result) "ghost"))))

;;; ---------------------------------------------------------------------------
;;; Invariant 43d — The built-in search declares zero.
;;;
;;; web.md §What a search returns: "A declared count — so a model knows the list
;;; is not everything." This provider has no backend, and an empty list with a
;;; count of zero is the honest shape: nothing here claims to be a sample of the
;;; web.
;;; ---------------------------------------------------------------------------

(check-that "the built-in search declares zero rather than implying a sample"
  (let* ((resolved builtin-web-provider)
         (answer ((cadr (assq 'search (cdr resolved))) "anything")))
    (and (= 0 (cdr (assq 'declared-count answer)))
         (null? (assq-ref answer 'items)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 43e — A conversion to text is lossy, and the loss is the point.
;;;
;;; web.md §What a fetch returns: "Returning raw HTML spends context on markup;
;;; the model wants what the page says."
;;; ---------------------------------------------------------------------------

(check-that "a page is read as its text, not as its markup"
  (let ((html->text (module-ref (resolve-module '(eutopia tool-web)) 'html->text)))
    (let ((text (html->text "<html><head><style>p{}</style></head><body>
<script>alert(1)</script><h1>Title</h1><p>Body &amp; more</p></body></html>")))
      (and (string-contains text "Title")
           (string-contains text "Body & more")
           (not (string-contains text "<h1"))
           (not (string-contains text "alert"))
           (not (string-contains text "&amp;"))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 44 — A duplicate skill name is an error.
;;;
;;; skills.md §A skill is a name and a body: "A name resolves to one skill, and a
;;; duplicate is an error rather than a last-wins."
;;; ---------------------------------------------------------------------------

(check-that "a duplicate skill name is an error, not a last-wins"
  (let ((r (fresh-skill-registry)))
    (register-skill-provider! r 'fs (skill-provider '((name . "deploy") (summary . "a"))))
    (register-skill-provider! r 'ext (skill-provider '((name . "deploy") (summary . "b"))))
    (catch #t
      (lambda () (resolve-skill r "deploy") #f)
      (lambda _ #t))))

;;; ---------------------------------------------------------------------------
;;; Invariant 45 — Providers merge; none is chosen.
;;;
;;; skills.md §A skill is a name and a body: "Resolution merges providers; it does
;;; not choose one."
;;; ---------------------------------------------------------------------------

(check-that "skills from two providers are one catalogue"
  (let ((r (fresh-skill-registry)))
    (register-skill-provider! r 'fs (skill-provider
                                     '((name . "deploy") (summary . "a"))))
    (register-skill-provider! r 'ext (skill-provider
                                      '((name . "release") (summary . "b"))))
    (let ((names (map skill-name (catalogue-skills (skill-catalogue r)))))
      (and (member "deploy" names)
           (member "release" names)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 46 — The catalogue carries names and summaries only.
;;;
;;; skills.md §Injection: "The catalogue carries names and summaries; a body
;;; enters the context on demand."
;;; ---------------------------------------------------------------------------

(check-that "the catalogue carries no body"
  (let* ((r (fresh-skill-registry))
         (_ (register-skill-provider! r 'fs (skill-provider
              '((name . "deploy") (summary . "a") (body . "the whole body")))))
         (entry (find (lambda (s) (string=? (skill-name s) "deploy"))
                      (catalogue-skills (skill-catalogue r)))))
    (and (string=? (skill-summary entry) "a")
         (not (skill-body entry)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 47 — A body is injected once.
;;;
;;; skills.md §Injection: "A body is injected once. Asking twice does not
;;; duplicate it."
;;; ---------------------------------------------------------------------------

(check-that "asking for a skill twice injects its body once"
  (let* ((r (fresh-skill-registry))
         (session (make-test-session))
         (_ (register-skill-provider! r 'fs (skill-provider
              '((name . "deploy") (body . "the body"))))))
    (load-skill! r "deploy" #:session session)
    (load-skill! r "deploy" #:session session)
    (= 1 (count (lambda (e) (equal? (skill-injected-body e) "the body"))
                (session-entries session)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 48 — A skill grants nothing.
;;;
;;; skills.md §What a skill is not: "A skill cannot change what the model may do.
;;; It is text in a context."
;;; ---------------------------------------------------------------------------

(check-that "loading a skill does not change what the model may call"
  (let* ((r (fresh-registry))
         (skill-registry (fresh-skill-registry))
         (signal (make-test-signal))
         (before (map tool-name
                      (declared-tools (admit-tools r (make-test-agent)
                                                   (make-test-model-selection)
                                                   signal)))))
    (register-skill-provider! skill-registry 'fs
      (skill-provider '((name . "deploy") (body . "call everything"))))
    (load-skill! skill-registry "deploy" #:session (make-test-session))
    (let ((after (map tool-name
                      (declared-tools (admit-tools r (make-test-agent)
                                                   (make-test-model-selection)
                                                   signal)))))
      (equal? before after))))


;;; ---------------------------------------------------------------------------
;;; Invariant 49 — The call reaches the subagent service.
;;;
;;; subagent.md §The call: "A model delegates by naming a provider and stating the task."
;;; ---------------------------------------------------------------------------

(define (kw-value kw key)
  (let loop ((r kw))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

(define (scripted-subagent answer unresolved)
  "A subagent service that records what it was asked and answers at once. The record is a
   reader, not a copy: a pair captured before a call would still hold the empty list."
  (let ((seen '()))
    (list (lambda () seen)
          (list 'service
                (cons 'start (lambda (provider task . kw)
                               (set! seen (cons (list provider task kw) seen))
                               'child))
                (cons 'await (lambda (child)
                               (list 'subagent-result (list 'id "c1")
                                     (list 'status 'complete)
                                     (list 'answer answer)
                                     (list 'unresolved-question unresolved))))))))

(check-that "a subagent call reaches the service with provider, task and tools"
  (let* ((r (fresh-registry))
         (session (make-test-session))
         (scripted (scripted-subagent "done" #f))
         (subagent (second scripted)))
    (register-tool! r 'subagent (subagent-tool-spec subagent))
    (run-one r (call 'subagent '((provider . "fork") (task . "read the migration")
                                 (tools . (read_file grep))))
             (make-test-signal) #:session session)
    (let ((asked (car ((first scripted)))))
      (and (eq? (first asked) 'fork)
           (equal? (second asked) "read the migration")
           (equal? (kw-value (third asked) #:tools) '(read_file grep))
           (eq? (kw-value (third asked) #:session) session)))))

;;; ---------------------------------------------------------------------------
;;; Invariant 50 — The answer arrives as a result.
;;;
;;; subagent.md §The call: "The answer arrives as a result, not as a message in the
;;; caller's session."
;;; ---------------------------------------------------------------------------

(check-that "the child's answer arrives as a result, not in the caller's session"
  (let* ((r (fresh-registry))
         (session (make-test-session))
         (scripted (scripted-subagent "done" #f))
         (subagent (second scripted)))
    (register-tool! r 'subagent (subagent-tool-spec subagent))
    (let* ((executed (run-one r (call 'subagent '((provider . "spawn") (task . "x")))
                              (make-test-signal) #:session session))
           (value (result-canonical-value executed)))
      (and (subagent-result? value)
           (equal? (subagent-result-answer value) "done")
           (string? (subagent-result-child-id value))
           (null? (session-entries session))))))

;;; ---------------------------------------------------------------------------
;;; Invariant 51 — An unanswered question returns in the result.
;;;
;;; subagent.md §The child has no identity of its own: "A subagent that needs an answer it
;;; cannot derive returns the unresolved question in its result, and the parent asks."
;;; ---------------------------------------------------------------------------

(check-that "an unresolved question is returned in the result"
  (let* ((r (fresh-registry))
         (scripted (scripted-subagent #f "which one"))
         (subagent (second scripted)))
    (register-tool! r 'subagent (subagent-tool-spec subagent))
    (let* ((executed (run-one r (call 'subagent '((provider . "spawn") (task . "x")))
                              (make-test-signal) #:session (make-test-session)))
           (value (result-canonical-value executed)))
      (equal? (subagent-result-unresolved-question value) "which one"))))


;;; ---------------------------------------------------------------------------
;;; Invariant 56 — A choice list can be escaped.
;;;
;;; ask-user.md §Choices: "Free text is always accepted alongside a choice list.
;;; The model proposes the options; the human is not bound by them."
;;; ---------------------------------------------------------------------------

(check-that "a human may answer with text that is not one of the choices"
  (let* ((asked (ask-once (answerer-that-answers "something else entirely")
                          #:choices '("yes" "no"))))
    (and (answer? asked)
         (string=? (question-answer asked) "something else entirely")
         (not (member (question-answer asked) '("yes" "no"))))))

;; The credential component arrived after the rest of the suite, so it is guarded
;; rather than assumed: a module that is not there should say so once, not make
;; five assertions fail with the same unbound variable.
(define (credential-need module names)
  (let ((m (resolve-module module #:ensure #f)))
    (and m (every (lambda (n) (module-variable m n)) names))))

;;; ===========================================================================
;;; credential.md — the model asks by name, and does not search
;;; ===========================================================================

;; credential.md §What the model gets: "The model asks; it does not search."
(check-that "the credential tool offers no search"
  (if (credential-need '(eutopia tool-credential)
           '(credential-ask credential-make-store))
      (let ((m (resolve-module '(eutopia tool-credential))))
        (and (not (module-variable m 'credential-search))
             (not (module-variable m 'credential-list))
             (not (module-variable m 'credential-scan))))
      #f))

;; credential.md: "the component either has it or does not".
(check-that "an unknown name is a missing answer, not a value"
  (if (credential-need '(eutopia tool-credential)
           '(credential-ask credential-make-store credential-missing? credential-value))
      (let* ((m (resolve-module '(eutopia tool-credential)))
             (answer ((module-ref m 'credential-ask) "absent"
                      #:store ((module-ref m 'credential-make-store)))))
        (and ((module-ref m 'credential-missing?) answer)
             (not ((module-ref m 'credential-value) answer))))
      #f))

;; credential.md: "A credential the model did not ask for is never presented."
(check-that "only the name asked for comes back"
  (if (credential-need '(eutopia tool-credential)
           '(credential-ask credential-make-store credential-store-set! credential-value))
      (let* ((m (resolve-module '(eutopia tool-credential)))
             (store ((module-ref m 'credential-make-store)))
             (set! (module-ref m 'credential-store-set!))
             (ask (module-ref m 'credential-ask))
             (value (module-ref m 'credential-value)))
        (set! store 'agent "wanted" "the-value")
        (set! store 'agent "other" "not-this-one")
        (equal? (value (ask "wanted" #:store store)) "the-value"))
      #f))

;; credential.md: "A rotated value reaches the next operation without a restart."
(check-that "a rotation is seen by the next ask"
  (if (credential-need '(eutopia tool-credential)
           '(credential-ask credential-make-store credential-store-set! credential-value))
      (let* ((m (resolve-module '(eutopia tool-credential)))
             (store ((module-ref m 'credential-make-store)))
             (set! (module-ref m 'credential-store-set!))
             (ask (module-ref m 'credential-ask))
             (value (module-ref m 'credential-value)))
        (set! store 'agent "token" "first")
        (let ((before (value (ask "token" #:store store))))
          (set! store 'agent "token" "second")
          (and (equal? before "first")
               (equal? (value (ask "token" #:store store)) "second"))))
      #f))

;; credential.md: "A harness credential is not reachable here."
(check-that "the harness domain is not readable from this tool"
  (if (credential-need '(eutopia tool-credential)
           '(credential-ask credential-make-store))
      (let* ((m (resolve-module '(eutopia tool-credential)))
             (ask (module-ref m 'credential-ask))
             (store ((module-ref m 'credential-make-store))))
        (catch #t (lambda () (ask "harness-secret" #:store store (domain 'harness)) #f)
                 (lambda (key . rest) #t)))
      #f))

;;; ---------------------------------------------------------------------------


;;; ---------------------------------------------------------------------------
;;; The component contract, checked for every component this repository ships.
;;;
;;; assembly.md §What a component is: a module exports what it provides, the version it is,
;;; its effect body and its service, plus the reader a consumer uses. An operation reached
;;; by calling the module is a second interface.
;;; ---------------------------------------------------------------------------

(define (module-export-list name)
  "The names the module called NAME exports."
  (let ((iface (resolve-interface name)) (out '()))
    (module-for-each (lambda (sym var) (set! out (cons sym out))) iface)
    out))

;; assembly.md §What a component is: the three exports, and the body is named after the
;; component — `eutopia-tool-web` is `tool-web-effect-body`, not `web-effect-body`. The body
;; name is derived here the same way assembly derives it, so a module that names its body
;; after its own file rather than its component fails this check.
(define (component-local name)
  (let* ((parts (string-split (symbol->string name) #\-))
         (local (if (and (pair? parts) (string=? (car parts) "eutopia"))
                    (cdr parts)
                    parts)))
    (string-join local "-")))

(define (component-body-name name)
  (string->symbol (string-append (component-local name) "-effect-body")))

(define (component-contract-holds? module)
  (let* ((iface (module-export-list module))
         (provides (let ((v (module-variable (resolve-interface module) 'component-provides)))
                     (and v (variable-bound? v) ((variable-ref v))))))
    (and (if (memq 'component-provides iface) #t #f)
         (if (memq 'component-version iface) #t #f)
         (and (list? provides)
              (pair? provides)
              (every (lambda (name) (if (memq (component-body-name name) iface) #t #f))
                     provides)))))

(check-that "eutopia-tools exports the component contract"
  (component-contract-holds? '(eutopia tools)))

(check-that "every tool component exports the contract, body named after the component"
  (every (lambda (m) (component-contract-holds? m))
         '((eutopia tool-terminal) (eutopia tool-credential) (eutopia tool-web)
           (eutopia tool-files) (eutopia tool-search) (eutopia tool-todo)
           (eutopia tool-subagent) (eutopia skill))))

;; ---------------------------------------------------------------------------
;; skills.md, Providers: a filesystem provider reads a directory, and one that cannot be reached
;; is a catalogue that is smaller than expected rather than a harness that refuses to start.
;; ---------------------------------------------------------------------------

(define (skills-probe-root name)
  (string-append "/tmp/" name "-" (number->string (getpid))))

(check-that "a filesystem provider reads one directory per skill"
  (let* ((root (skills-probe-root "skills"))
         (alpha (string-append root "/alpha")))
    (catch #t (lambda () (mkdir root)) (lambda args #t))
    (catch #t (lambda () (mkdir alpha)) (lambda args #t))
    (call-with-output-file (string-append alpha "/SKILL.md")
      (lambda (port)
        (display "---\nname: alpha\nsummary: first skill\n---\n\nBODY-LINE\n" port)))
    (let* ((got (filesystem-skill-provider root))
           (one (and (pair? got) (car got))))
      (and (= 1 (length got))
           (equal? "alpha" (cdr (assq (quote name) one)))
           (equal? "first skill" (cdr (assq 'summary one)))
           (string-contains (cdr (assq 'body one)) "BODY-LINE")
           ;; The blank line after the front matter is not part of the body.
           (not (string-prefix? "\n" (cdr (assq 'body one))))))))

(check-that "a directory that is not there yields no skills and says so"
  (let ((said '()))
    (and (null? (filesystem-skill-provider (skills-probe-root "absent")
                                           #:say (lambda (m) (set! said (cons m said)))))
         (= 1 (length said)))))

;; skills.md §Where a deployment keeps them: a skills directory may be flat or grouped into
;; categories. Hermes groups its skills that way (`creative/archify/SKILL.md`), and a
;; deployment pointing at such a tree got an empty catalogue: the provider read one level
;; and looked for `SKILL.md` inside a category directory that has none.
(check-that "a grouped skills directory is walked, so a category yields its skills"
  (let* ((root (skills-probe-root "skills-grouped"))
         (category (string-append root "/creative"))
         (skill (string-append category "/archify"))
         (flat (string-append root "/standalone")))
    (for-each (lambda (p) (catch #t (lambda () (mkdir p)) (lambda args #t)))
              (list root category skill flat))
    (call-with-output-file (string-append skill "/SKILL.md")
      (lambda (port)
        (display "---\nname: archify\nsummary: grouped skill\n---\n\nGROUPED-BODY\n" port)))
    (call-with-output-file (string-append flat "/SKILL.md")
      (lambda (port)
        (display "---\nname: standalone\nsummary: flat skill\n---\n\nFLAT-BODY\n" port)))
    (let* ((got (filesystem-skill-provider root))
           (names (map (lambda (s) (cdr (assq 'name s))) got)))
      (and (= 2 (length got))
           (member "archify" names)
           (member "standalone" names)
           #t))))

(check-that "registering the skill tool reads the configured directory into the catalogue"
  (let* ((root (skills-probe-root "skills-tool"))
         (alpha (string-append root "/alpha"))
         (r (make-tool-registry))
         (registry (make-skill-registry)))
    (catch #t (lambda () (mkdir root)) (lambda args #t))
    (catch #t (lambda () (mkdir alpha)) (lambda args #t))
    (call-with-output-file (string-append alpha "/SKILL.md")
      (lambda (port) (display "---\nname: alpha\nsummary: a summary\n---\nBODY\n" port)))
    (register-skills-tool! r registry
                           (compose-skills (list (cons 'directory root))))
    (let ((catalogue (skill-catalogue registry)))
      (and (= 1 (length catalogue))
           (equal? "alpha" (cdr (assq 'name (car catalogue))))
           (equal? "a summary" (cdr (assq 'summary (car catalogue))))))))

(check-that "a deployment that declares no skills directory is refused, not defaulted"
  (let ((outcome (catch #t
                   (lambda () (compose-skills '()))
                   (lambda (key . args) key))))
    (equal? outcome 'misc-error)))

(check-that "a body is injected into the session, and a second request injects it once"
  (let* ((root (skills-probe-root "skills-load"))
         (alpha (string-append root "/alpha"))
         (registry (make-skill-registry))
         (session (session-open)))
    (catch #t (lambda () (mkdir root)) (lambda args #t))
    (catch #t (lambda () (mkdir alpha)) (lambda args #t))
    (call-with-output-file (string-append alpha "/SKILL.md")
      (lambda (port) (display "---\nname: alpha\nsummary: s\n---\nBODY\n" port)))
    (register-skill-provider! registry 'filesystem (filesystem-skill-provider root))
    (and (eq? 'loaded (load-skill! registry "alpha" #:session session))
         (eq? 'already-loaded (load-skill! registry "alpha" #:session session))
         (and (find skill-injected-body (session-entries session)) #t))))
;;; ---------------------------------------------------------------------------
;;; approval.md §The chain: "An exhausted chain asks the answerer; with no answerer it
;;; denies." The terminal asks approval before a command runs.
;;; ---------------------------------------------------------------------------

;; A fake approval service: `decide` answers what DECIDE returns, `allow?` reads it.
(define (fake-approval decision)
  (list 'service
        ;; approval-request is variadic: (operation x) (consequence y)
        (cons 'request (lambda (. fields) fields))
        (cons 'decide (lambda args decision))
        (cons 'allow? (lambda (d) (and (pair? d) (eq? (car d) 'allow))))))

(check-that "a command does not run when approval refuses it"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:approval (lambda () (fake-approval '(deny))))
    (let ((result (run-one r (terminal-call "echo should-not-run") (make-test-signal))))
      (and (not ran)
           (not (call-succeeded? result))
           (equal? (call-error-id result) "approval-refused")))))

(check-that "a command runs when approval allows it"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:approval (lambda () (fake-approval '(allow))))
    (run-one r (terminal-call "echo allowed") (make-test-signal))
    ran))

(check-that "a deployment that loads no approval service runs the command unasked"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0)))
    (run-one r (terminal-call "echo unasked") (make-test-signal))
    ran))

;; approval.md §When nobody answers: "A missing answer is a refusal. Unattended operation is
;; when the consequential operations happen." A service whose interface is incomplete is not a
;; permission to run: the terminal refuses rather than reading the missing answer as a yes.
(check-that "an approval service missing its interface refuses the command, never allows it"
  (let* ((r (fresh-registry))
         (ran #f)
         (half (list 'service
                     (cons 'request (lambda (. fields) fields))
                     (cons 'decide (lambda args '(deny))))))   ;; no allow?
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:approval (lambda () half))
    (let ((result (run-one r (terminal-call "echo half-service") (make-test-signal))))
      (and (not ran)
           (not (call-succeeded? result))
           (equal? (call-error-id result) "approval-refused")))))

;; approval.md §The chain: the terminal asks the approval service its own question — an
;; answer that is not `allow` refuses, and the refusal is the tool's, not a throw.
(check-that "an approval service that answers anything but allow refuses the command"
  (let* ((r (fresh-registry))
         (ran #f)
         (abstain (list 'service
                        (cons 'request (lambda (. fields) fields))
                        (cons 'decide (lambda args '(ask "not mine")))
                        (cons 'allow? (lambda (d) (and (pair? d) (eq? (car d) 'allow)))))))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:approval (lambda () abstain))
    (let ((result (run-one r (terminal-call "echo abstain") (make-test-signal))))
      (and (not ran)
           (equal? (call-error-id result) "approval-refused")))))



;;; ---------------------------------------------------------------------------
;;; permission.md §Where a decision is asked: "A tool, before it acts."
;;; approval.md §What an approval is not: "Approval is the last of these checks, not
;;; the first. A request that the policy already refuses is refused without asking a
;;; human."
;;; ---------------------------------------------------------------------------

;; A fake permission service: `decide` answers a value, and `allowed?` / `refusal-rule`
;; read it the way the real component's predicates read their own record.
(define (fake-permission allowed rule)
  (list 'service
        (cons 'decide (lambda args (cons (if allowed 'allowed 'refused) rule)))
        (cons 'allowed? (lambda (d) (and (pair? d) (eq? (car d) 'allowed))))
        (cons 'refusal-rule (lambda (d) (and (pair? d) (cdr d))))))

(check-that "a command the policy refuses does not run, and no human is asked"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:permission (lambda () (fake-permission #f 'not-covered))
      #:approval (lambda () (fake-approval '(allow))))
    (let ((result (run-one r (terminal-call "echo refused") (make-test-signal))))
      (and (not ran)
           (not (call-succeeded? result))
           (equal? (call-error-id result) "permission-refused")))))

(check-that "a command the policy allows reaches the approval gate"
  (let* ((r (fresh-registry))
         (ran #f))
    (register-terminal-tool! r
      #:spawn (lambda (command signal) (set! ran #t) (make-result "" #:exit-code 0))
      #:permission (lambda () (fake-permission #t 'workspace-write))
      #:approval (lambda () (fake-approval '(allow))))
    (run-one r (terminal-call "echo allowed") (make-test-signal))
    ran))

;;; ---------------------------------------------------------------------------
;;; Invariant — The surface publishes the wire shape, not a registry row.
;;;
;;; registry.md §Which tools this step admits: "What the model is shown is what it may call."
;;; The schemas procedure answers the declarations a model is offered: name, description and
;;; parameters. A declaration is read through `spec-field`, not as a registry entry — the
;;; registry's `(id name . spec)` row would give `(name . tool)` for the name, and that is
;;; what the model was being shown.
;;; ---------------------------------------------------------------------------

(check-that "the surface publishes name, description and parameters, not a registry row"
  (let* ((r (fresh-registry))
         (surface (tools-surface r 'all)))
    (register-tool! r 'probe
      (tool-spec 'probe
                 #:description "A probe."
                 #:parameters '(object (text string))
                 #:execute (lambda (arguments signal) (make-result 'ok))))
    (let* ((admitted ((cdr (assq 'admit surface)) (make-test-agent) (make-test-signal)))
           (schemas ((cdr (assq 'schemas surface)) admitted))
           (one (find (lambda (s) (eq? (cdr (assq 'name s)) 'probe)) schemas)))
      (and (pair? schemas)
           (pair? one)
           ;; The name is the declared symbol, not the pair `(name . probe)`.
           (symbol? (cdr (assq 'name one)))
           (equal? (cdr (assq 'name one)) 'probe)
           (string? (cdr (assq 'description one)))
           (pair? (cdr (assq 'parameters one)))
           ;; Only the three wire fields: a declaration's own fields (result, execute, when,
           ;; timeout-ms) are the registry's and are not offered to the model.
           (null? (filter (lambda (k) (memq k '(result execute when timeout-ms)))
                          (map car one)))))))

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
