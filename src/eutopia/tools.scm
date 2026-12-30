;;; eutopia-tools — the registry a tool is declared to.
;;;
;;; Written from docs/reference/registry.md.
;;;
;;; "The registry holds declarations; it does not hold implementations." An executor registers a
;;; declaration; the registry validates a call against it, admits it against the step's
;;; conditions, and dispatches. It is a switchboard: it validates, it routes, it returns.

(define-module (eutopia tools)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (eutopia session)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 threads)
  #:export (
            component-provides component-version
            tools-effect-body tools-service tools-surface
            make-tool-registry
            register-tool! tool-spec tool-registered? tool-name object
            admit-tools declared-tools resolve-tool current-session
            run-one run-batch execute-tool!
            call call-id call-name call-args call-result
            call-settled? call-succeeded? call-failed? call-skipped? call-aborted?
            call-refused?
            call-timed-out? call-exit-code call-stdout call-stderr call-reason call-error-id
            make-result result-ok? result-canonical-value result-content
            has-canonical-value? has-content-blocks?
            result-concludes-turn?
            cancel-signal! signal-cancelled?
            ;; argument validation
            validate-arguments tool-parameters))

(define (karg args key default)
  (let loop ((rest args))
    (cond ((null? rest) default)
          ((eq? (car rest) key) (and (pair? (cdr rest)) (cadr rest)))
          (else (loop (cdr rest))))))

;; ---------------------------------------------------------------------------
;; The declaration
;; ---------------------------------------------------------------------------

;; A tool is a name, a description, a parameter shape, a result shape, and a procedure. The
;; declaration is what the registry holds; the procedure is what it dispatches to.
;; A parameter shape, written as the contract writes it: `(object (path string) (limit
;; integer))`. The fields are data — `path` names a parameter, it is not a variable.
(define-syntax object
  (syntax-rules ()
    ((_ field ...) (list 'object '(field ...)))))

(define (tool-spec name . args)
  "A tool's declaration. The fields are pairs, so a value that is itself a list stays one
   value rather than being flattened into the field."
  (list 'tool-spec
        (cons 'name name)
        (cons 'description (or (karg args #:description #f) ""))
        (cons 'parameters (or (karg args #:parameters #f) '()))
        (cons 'result (or (karg args #:result #f) 'any))
        (cons 'when (karg args #:when #f))
        (cons 'timeout-ms (karg args #:timeout-ms #f))
        (cons 'execute (or (karg args #:execute #f)
                           (lambda (arguments signal) (list 'ok arguments))))))

(define (spec-field spec key)
  "A declaration's field. The fields are pairs, so the value is the cdr."
  (let ((p (assq key (cdr spec))))
    (and p (cdr p))))

(define (tool-name spec) (spec-field spec 'name))

(define (tool-parameters spec) (spec-field spec 'parameters))

;; ---------------------------------------------------------------------------
;; The registry
;; ---------------------------------------------------------------------------

(define (make-tool-registry)
  (vector 'tool-registry '() 0))

(define (registry-entries r) (vector-ref r 1))

;; An entry is (id name . spec): the id is what a withdrawal matches on, the name is what a
;; lookup matches on, and the spec is the declaration itself.
(define (entry-id e) (car e))
(define (entry-name e) (cadr e))
(define (entry-spec e) (cddr e))

(define (register-tool! r name spec)
  "Register SPEC under NAME and return the procedure that withdraws it.
   \"A second registration under the same name is an error, not an override.\" A duplicate is a
   second component claiming the same capability, and silently keeping one of them makes which
   one wins a matter of load order."
  (when (find (lambda (e) (eq? (entry-name e) name)) (registry-entries r))
    (error "tools: a tool named" name "is already registered"))
  (let ((id (vector-ref r 2)))
    (vector-set! r 2 (+ id 1))
    (vector-set! r 1 (cons (cons id (cons name spec)) (registry-entries r)))
    (lambda ()
      (vector-set! r 1 (remove (lambda (e) (= (entry-id e) id)) (registry-entries r)))
      #t)))

(define (tool-registered? r name)
  (and (find (lambda (e) (eq? (entry-name e) name)) (registry-entries r)) #t))

(define (lookup-tool r name)
  "The declaration registered under NAME, or #f."
  (let ((hit (find (lambda (e) (eq? (entry-name e) name)) (registry-entries r))))
    (and hit (entry-spec hit))))

;; ---------------------------------------------------------------------------
;; Which tools this step admits
;; ---------------------------------------------------------------------------

(define *admitting* #f)
(define *current-session* #f)

(define (current-session) *current-session*)

(define (admit-tools r agent selection signal)
  "The tools whose condition holds for this agent, selection and signal.
   \"A condition that registers during admission is an error\" and \"a condition that runs a
   tool during admission is an error\": admission answers a question about the set, and a
   condition that changes the set or executes cannot answer it."
  (when *admitting*
    (error "tools: admission is already in progress"))
  (set! *admitting* #t)
  (let ((outcome
         (catch #t
           (lambda ()
             (let ((admitted
                    (filter
                     (lambda (entry)
                       (let ((condition (spec-field (entry-spec entry) 'when)))
                         (if condition
                             (let* ((before (length (registry-entries r)))
                                    (reply (condition agent selection signal)))
                               (when (not (= before (length (registry-entries r))))
                                 (error "tools: a condition registered a tool during admission"))
                               (and reply #t))
                             #t)))
                     (registry-entries r))))
               (list 'step (cons 'tools (map entry-spec admitted)))))
           (lambda (key . args) (cons 'raised (cons key args))))))
    ;; Cleared on every path: a flag left set makes the next admission fail for a reason that is
    ;; no longer true.
    (set! *admitting* #f)
    (if (and (pair? outcome) (eq? (car outcome) 'raised))
        (apply throw (cadr outcome) (cddr outcome))
        outcome)))

(define (declared-tools step)
  "The declarations this step admits."
  (cdr (assq 'tools (cdr step))))

(define (resolve-tool step name)
  "The declaration for NAME if this step admits it, or #f. The declared set and the resolvable
   set are the same set, so this is a lookup in the one list."
  (find (lambda (spec) (eq? (spec-field spec 'name) name)) (declared-tools step)))

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------

(define (rfield result key)
  "A field of a call or a result.
   Two shapes exist: a result writes its fields as lists, so `(status ok)` yields `ok`; a call
   writes them as pairs, so `(name . ok)` yields `ok`. A reader should not have to know which,
   and a value that is itself the empty list must not be mistaken for absent."
  (let ((p (assq key (cdr result))))
    (cond ((not p) #f)
          ((not (pair? (cdr p))) (cdr p))
          ((null? (cddr p)) (cadr p))
          (else (cdr p)))))

;; registry.md §The call: `call(name, arguments)`. The call is tagged and its fields are
;; two-element lists, the same shape a result uses, so one reader serves both — which is what
;; `rfield` is for.
(define (call name args)
  (list 'call (list 'name name) (list 'arguments args)))

(define (call-name c) (rfield c 'name))
(define (call-args c) (rfield c 'arguments))

;; A result carries two projections. The canonical value is what a caller needs; the content
;; blocks are what enters the record. Only one of them is recorded.
(define (make-result . args)
  "A result. Its status defaults to ok: a body that returns normally succeeded, and a body that
   fails raises. \"(make-result #:exit-code 1)\" is a succeeded call that exited non-zero."
  ;; A leading symbol is the status; keywords are arguments. Anything else means no status was
  ;; given, and a body that returned normally succeeded.
  (let* ((first (and (pair? args) (car args)))
         (has-status (and (symbol? first) (not (keyword? first))))
         (status (if has-status first 'ok))
         (rest (if has-status (cdr args) args)))
    (list 'result
          (list 'status status)
          (list 'canonical-value (karg rest #:canonical-value #f))
          (list 'content (or (karg rest #:content #f) '()))
          (list 'concludes-turn (or (karg rest #:concludes-turn #f) #f))
          (list 'aborted (or (karg rest #:aborted #f) #f))
          (list 'reason (karg rest #:reason #f))
          (list 'exit-code (karg rest #:exit-code #f))
          (list 'stdout (karg rest #:stdout #f))
          (list 'stderr (karg rest #:stderr #f))
          (list 'timed-out (or (karg rest #:timed-out #f) #f))
          (list 'error-id (karg rest #:error-id #f)))))

(define (result-ok? x) (eq? (rfield (as-result x) 'status) 'ok))
(define (result-canonical-value x)
  "The canonical value, from a call or a result."
  (rfield (as-result x) 'canonical-value))
(define (result-content x) (rfield (as-result x) 'content))
;; These take a call, like every other call-* accessor: the caller holds a call, and reaching
;; for its result to ask a question about it is one step too many.
(define (as-result x)
  "The result inside a call or a result. A call's result field is a pair, so one step reaches
   the value; asking a result for its own result would loop."
  (cond ((not x) #f)
        ((and (pair? x) (eq? (car x) 'result)) x)
        ((and (pair? x) (eq? (car x) 'call)) (rfield x 'result))
        (else x)))

(define (has-canonical-value? x) (and (rfield (as-result x) 'canonical-value) #t))
(define (has-content-blocks? x) (and (list? (rfield (as-result x) 'content)) #t))
(define (result-concludes-turn? x) (and (rfield (as-result x) 'concludes-turn) #t))

;;; A call's own accessors answer about a call's outcome, whether or not a result was produced.
(define (call-result c) (rfield c 'result))
(define (call-settled? c) (and (rfield c 'result) #t))
(define (call-succeeded? c)
  (let ((r (rfield c 'result))) (and r (result-ok? r) #t)))
(define (call-failed? c)
  "Whether the tool ran and failed. A refusal never ran, so it is not a failure:
   \"a refusal and a failure are different results\"."
  (and (as-result c) (not (result-ok? (as-result c))) (not (call-refused? c)) #t))
(define (call-skipped? c) (and (rfield c 'skipped) #t))
(define (call-refused? c)
  "Whether the registry refused the call before any executor ran. A refusal is an answer,
   not an error in the tool: the name was not visible, or the arguments did not validate.
   \"A refusal and a failure are different results\" — this is the question that separates
   them."
  (let ((r (as-result c)))
    (and r
         (not (result-ok? r))
         (memq (rfield r 'error-id)
               '(invalid-arguments confinement-refused unknown-tool))
         #t)))
(define (call-aborted? c)
  (let ((r (rfield c 'result))) (and r (rfield r 'aborted) #t)))
(define (call-timed-out? c)
  (let ((r (rfield c 'result))) (and r (rfield r 'timed-out) #t)))
;; These live on the result, not on the call: the call is the request, the result is what came
;; back from executing it.
(define (call-exit-code c) (rfield (as-result c) 'exit-code))
(define (call-stdout c) (rfield (as-result c) 'stdout))
(define (call-stderr c) (rfield (as-result c) 'stderr))
(define (call-reason c)
  (let ((r (as-result c)))
    (or (rfield r 'reason) (rfield r 'error-id))))
(define (call-error-id c)
  "The kind of error a call reported, as a string: an error kind is a name a caller may match
   on or print, and a string serves both."
  (let ((id (rfield (as-result c) 'error-id)))
    (cond ((not id) #f)
          ((string? id) id)
          ((symbol? id) (symbol->string id))
          (else (format #f "~a" id)))))
(define (call-id c) (rfield c 'id))

;; ---------------------------------------------------------------------------
;; The signal
;; ---------------------------------------------------------------------------

(define (cancel-signal! signal)
  (when (vector? signal) (vector-set! signal 1 #t))
  #t)

(define (signal-cancelled? signal)
  (and (vector? signal) (vector-ref signal 1)))

;; ---------------------------------------------------------------------------
;; Executing
;; ---------------------------------------------------------------------------

(define (validate-arguments spec args)
  "A call with invalid arguments never reaches the executor. Returns #t, or the name of the first
   field that does not fit the declaration."
  (let ((params (spec-field spec 'parameters)))
    (cond
     ((not params) #t)
     ((eq? params '()) #t)
     (else
      (let* ((fields (if (and (pair? params) (eq? (car params) 'object))
                         ;; The `object` form builds `(object ((path string) (offset integer)))`,
                         ;; whose cdr is a one-element list holding the fields.
                         (let ((inner (cdr params)))
                           (if (and (= 1 (length inner)) (list? (car inner)))
                               (car inner)
                               inner))
                         params))
             (allowed (map car fields)))
        (let loop ((rest args))
          (cond
           ((null? rest) #t)
           ((not (memq (caar rest) allowed)) (car (car rest)))
           (else
            (let* ((name (caar rest))
                   (value (cdar rest))
                   ;; The declaration writes a field as `(path string)`, so its type is the
                   ;; field's cadr; a pair `(path . string)` would be the cdr.
                   (declared (let ((f (assq name fields)))
                               (and f
                                    (if (and (pair? (cdr f)) (null? (cddr f)))
                                        (cadr f)
                                        (cdr f)))))
                   (ok (cond
                        ((not declared) #t)
                        ((eq? declared 'string) (string? value))
                        ((eq? declared 'integer) (integer? value))
                        ((eq? declared 'list) (list? value))
                        ((eq? declared 'boolean) (boolean? value))
                        (else #t))))
              (if ok (loop (cdr rest)) name))))))))))

(define (make-call name args . kw)
  "A call is an alist: its name, its arguments, its result, whether it was skipped.
   The fields are pairs, so a reader takes one step to the value."
  (list 'call
        (list 'name name)
        (list 'arguments args)
        (list 'result (karg kw #:result #f))
        (list 'skipped (karg kw #:skipped #f))))

(define (run-with-timeout body args signal timeout)
  "Run BODY, or give up after TIMEOUT milliseconds.
   Execution timeout is final: the call ends with whatever it had."
  (if (not timeout)
      (catch #t (lambda () (body args signal))
                (lambda (key . rest)
                  (if (eq? key 'no-owning-agent)
                      (apply throw key rest)
                      (make-result 'error #:error-id key))))
      (let ((done #f) (value #f))
        (call-with-new-thread
         (lambda ()
           (set! value (catch #t (lambda () (body args signal))
                               (lambda (key . rest)
                                 (make-result 'error #:error-id key))))
           (set! done #t)))
        (let loop ((waited 0))
          (cond (done value)
                ((>= waited timeout)
                 (make-result 'error #:timed-out #t #:error-id 'execution-timeout))
                (else (usleep 1000) (loop (+ waited 1))))))))

(define (execute-tool! r name args signal . kw)
  "Validate, dispatch, and return the call with its result. Does not admit: admission is the
   step's question, asked once for the batch."
  (when *admitting*
    (error "tools: a condition ran a tool during admission"))
  (let ((spec (lookup-tool r name)))
    (cond
     ((not spec)
      (make-call name args #:result (make-result 'error #:error-id 'unknown-tool)))
     ((signal-cancelled? signal)
      ;; Cancelled before dispatch: never runs, and it is skipped rather than failed — nothing
      ;; went wrong with the tool.
      (make-call name args #:skipped #t
                 #:result (make-result 'ok #:aborted #t #:reason 'cancelled)))
     ((not (eq? #t (validate-arguments spec args)))
      ;; A validation failure is a result, not an error thrown at the caller, and it names the
      ;; field: "the offending field named, not a value returned and tripped over later".
      (make-call name args
                 #:result (make-result 'error #:error-id 'invalid-arguments
                                       #:reason (format #f "invalid argument: ~a"
                                                        (validate-arguments spec args)))))
     (else
      (let* ((session (karg kw #:session #f))
             ;; A body that records something — a todo snapshot, a question — needs the session
             ;; it is acting for. It reaches the body as a keyword argument.
             ;; The body's own signature is (arguments signal); the session arrives as a
             ;; keyword so a body that records something can reach it, and a body that does
             ;; not ignores it.
             ;; A body that records something reaches the session through the dynamic state
             ;; rather than a third argument: the body's signature is (arguments signal), and
             ;; widening every tool's signature to carry a session would make the common case
             ;; pay for the rare one.
             (_ (set! *current-session* session))   ; reset by the caller after each call
             (body (lambda (a s) ((spec-field spec 'execute) a s)))
             (raw (run-with-timeout body args signal
                                    (spec-field spec 'timeout-ms)))
             ;; A body may return a bare value or a result. Both are results to the caller.
             (normalised (if (and (pair? raw) (eq? (car raw) 'result))
                             raw
                             (make-result 'ok #:canonical-value raw))))
        (make-call name args
                   #:result
                   ;; "After the body started: the body runs to quiescence, then the result
                   ;; says it was aborted."
                   (if (signal-cancelled? signal)
                       (make-result 'ok #:aborted #t #:reason 'cancelled
                                    #:canonical-value (rfield normalised 'canonical-value))
                       normalised)))))))

(define (run-one r c signal . kw)
  "Run one call and return the call with its result."
  (let ((session (karg kw #:session #f)))
    ;; The session reaches a body through dynamic state; it is cleared after every call so a
    ;; call without a session cannot see the previous one's.
    (set! *current-session* #f)
    ;; The session travels so a body that records something — a todo snapshot, a question —
    ;; sees the agent it is acting for. The entry a call leaves in the record is the loop's:
    ;; session.md §Record entries fixes its shape (the call's identifier, the tool's name and
    ;; the text reported), and a second entry written here would be one the projection reads
    ;; first and cannot attach to its call.
    (execute-tool! r (call-name c) (call-args c) signal #:session session)))

(define (call-path c)
  "The path a call writes, when it names one.

   A call whose arguments cannot be read writes no path and takes a lane of its own: lane
   assignment happens before any call runs, so a reader that threw here would take the whole
   batch down instead of failing the one call."
  (let ((args (catch #t (lambda () (call-args c)) (lambda _ #f))))
    (and (list? args)
         (let ((p (assq 'path args)))
           (and p (cdr p))))))

;; registry.md §Each call settles on its own: three that succeed and one that fails are four
;; results. A worker thread that raises dies without telling anyone — `join-thread` does not
;; re-raise — so the slot it was filling stays empty, and an empty slot reaches the loop as a
;; call that reported nothing. The error becomes that call's result instead, which is what the
;; batch promises: every call answers, in the order it was given.
(define (settle-one r c signal session)
  (catch #t
    (lambda ()
      (run-one r c signal #:session session))
    (lambda (key . args)
      ;; The model gets a result it can read, and the operator still gets the trace: an error
      ;; swallowed by a worker thread is invisible from both sides otherwise.
      (let ((reason (format #f "~a" (if (pair? args) (car args) key))))
        (format (current-error-port) "tools: a call did not settle: ~a: ~a~%" key reason)
        (list 'call
              (list 'name (safe-call-field c 'name))
              (list 'arguments (safe-call-field c 'arguments))
              (list 'result (make-result 'error
                                         #:error-id key
                                         #:reason reason)))))))

;; The call may be what raised, so its own fields are read defensively: a reader that throws
;; here would raise inside the handler and lose the original error.
(define (safe-call-field c key)
  (catch #t (lambda () (rfield c key)) (lambda _ #f)))

(define (run-batch r calls signal . kw)
  "Run several calls in one step.
   Two independent calls start before either finishes; two writes to one file are ordered, not
   interleaved. Each call settles separately, and the answer is in the order the calls were
   given."
  (let* ((session (karg kw #:session #f))
         (n (length calls))
         (slots (make-vector n #f))
         ;; A call that writes a path shares a lane with every call writing that same path; a
         ;; call that names none gets a lane of its own.
         (lanes (let loop ((cs calls) (i 0) (acc '()))
                  (cond
                   ((null? cs) (reverse acc))
                   (else
                    (let* ((c (car cs))
                           (p (call-path c))
                           (key (if p p (list 'solo i))))
                      (loop (cdr cs) (+ i 1) (cons (cons key i) acc)))))))
         (lane-keys (delete-duplicates (map car lanes))))
    (let ((threads
           (map (lambda (key)
                  (let ((indices (map cdr (filter (lambda (x) (equal? (car x) key)) lanes))))
                    (call-with-new-thread
                     (lambda ()
                       ;; Within a lane, in the order the caller gave.
                       (for-each (lambda (i)
                                   (vector-set! slots i
                                                (settle-one r (list-ref calls i) signal
                                                            session)))
                                 (sort indices <))))))
                lane-keys)))
      (for-each (lambda (th) (join-thread th)) threads))
    (map (lambda (i) (vector-ref slots i)) (iota n))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tools))
(define (component-version) "0.1.2")

;; The registry belongs to the component instance, not to a caller: a document names this
;; component, and every tool row in that document registers into the one registry this instance
;; holds. A caller that wants its own registry asks for one with `make-registry`.
(define (tools-service . maybe-registry)
  "What a consumer of this component may call."
  (let ((registry (or (and (pair? maybe-registry) (car maybe-registry))
                      (make-tool-registry))))
    (list 'service
          (cons 'make-registry make-tool-registry)
          (cons 'register! register-tool!)
          ;; registry.md §Which tools this step admits: "A registry publishes the surface the
          ;; loop wants." `add!` is how a tool row joins, and `surface` is what the program asks
          ;; for. Both work on the registry this instance holds.
          (cons 'add! (lambda (name spec) (register-tool! registry name spec)))
          (cons 'surface (lambda (selection) (tools-surface registry selection)))
          (cons 'admit (lambda args (apply admit-tools registry args)))
          ;; `declared` and `resolve` read a *step* — the result of admitting — not the
          ;; registry, so they are passed through unchanged.
          (cons 'declared declared-tools)
          (cons 'resolve resolve-tool)
          (cons 'run-one (lambda args (apply run-one registry args)))
          (cons 'run-batch (lambda args (apply run-batch registry args)))
          (cons 'execute! (lambda args (apply execute-tool! registry args))))))

;; registry.md §Which tools this step admits: "A registry publishes the surface the loop wants."
;; It takes the selection and answers the three procedures, so the shape of a declaration stays
;; inside the component that owns it and a deployment does not rebuild the adapter.
(define (tools-surface registry selection)
  (list (cons 'admit
              (lambda (agent signal)
                (declared-tools (admit-tools registry agent selection signal))))
        (cons 'schemas
              (lambda (admitted)
                ;; ADMITTED is the declarations themselves — what `admit` returned through
                ;; `declared-tools` (a list of `tool-spec` forms). A declaration is read
                ;; through `spec-field`, not as a registry entry: `entry-name` is for the
                ;; registry's `(id name . spec)` rows and would give `(name . tool)` here.
                ;; What a model is shown is the wire shape — name, description, parameters —
                ;; and nothing else (`registry.md` §Which tools this step admits).
                (map (lambda (spec)
                       (list (cons 'name (tool-name spec))
                             (cons 'description (or (spec-field spec 'description) ""))
                             (cons 'parameters (or (tool-parameters spec) '()))))
                     admitted)))
        (cons 'run
              (lambda (calls record)
                ;; The record is the loop's; this component settles calls and reports outcomes.
                ;; It is also the session a body acts for: run-one clears the dynamic session
                ;; before every call and restores it from this argument, so a body that records
                ;; something — a todo snapshot, a skill injection — sees the calling agent's
                ;; session. Passing the calls on without it left every such body to conclude
                ;; that nobody was asking.
                (run-batch registry calls #f #:session record)))))

(define (tools-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-tools (tools-service)))

