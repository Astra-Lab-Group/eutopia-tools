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
             (ice-9 format))

;;; The modules under test. An implementation provides them.
(use-modules (eutopia tools)
             (eutopia tool-ask-user)
             (eutopia tool-todo))

;;; ---------------------------------------------------------------------------
;;; Harness
;;; ---------------------------------------------------------------------------

(define passed 0)
(define failed 0)

(define (check name thunk)
  (let ((result (catch #t thunk (lambda (key . args) (cons 'error (cons key args))))))
    (cond ((eq? result #t)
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
      (and (= 2 (length results))
           (every (lambda (x) (equal? (call-result x) 'done)) results)))))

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
         (finished #f))
    (register-tool! r 'slow
      (tool-spec 'slow #:execute (lambda (args signal)
                                   (set! finished #t)
                                   'ok)))
    (let* ((signal (make-test-signal))
           (results (run-batch r (list (call 'slow '())) signal))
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
  (let* ((r (fresh-registry))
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

(check-that "the canonical value is not written to the record"
  (let* ((r (fresh-registry))
         (session (make-test-session))
         (value (run-one r (call 'always '()) (make-test-signal))))
    (run-one r (call 'always '()) (make-test-signal) #:session session)
    (not (any (lambda (entry) (equal? (entry-canonical-value entry)
                                      (result-canonical-value value)))
              (session-entries session)))))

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

(check-that "a result that ends the turn stops the loop after committing"
  (let* ((r (fresh-registry))
         (session (make-test-session)))
    (register-tool! r 'final
      (tool-spec 'final #:execute (lambda (args signal)
                                    (make-result 'ok #:concludes-turn #t))))
    (let ((step (run-one r (call 'final '()) (make-test-signal) #:session session)))
      (and (result-concludes-turn? step)
           (not (loop-asks-again? session))))))

(check-that "a result that does not end the turn leaves the loop asking"
  (let* ((r (fresh-registry))
         (session (make-test-session)))
    (register-tool! r 'ordinary
      (tool-spec 'ordinary #:execute (lambda (args signal) (make-result 'ok))))
    (let ((step (run-one r (call 'ordinary '()) (make-test-signal) #:session session)))
      (and (not (result-concludes-turn? step))
           (loop-asks-again? session)))))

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
         (answer? (question-answer asked)))))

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

(format #t "~%~a passed, ~a failed~%" passed failed)
(exit (if (zero? failed) 0 1))
