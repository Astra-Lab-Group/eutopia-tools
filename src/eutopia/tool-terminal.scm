;;; eutopia-tool-terminal — a command is a string, interpreted inside a confined process.
;;;
;;; Written from docs/reference/terminal.md.
;;;
;;; "The string is interpreted *inside* a confined process, not by the harness", and the harness
;;; passes it whole: no one parses it, no one splits it, no one rewrites it. The confinement is
;;; unconditional — no argument widens it.
;;;
;;; The confinement is `eutopia-sandbox`'s: this component asks it to resolve the session's
;;; policy and to establish it. A deployment that loads this tool without the sandbox has no
;;; confinement, and the tool refuses to run rather than running unconfined: "could not be
;;; confined" and "ran anyway" are never the same outcome.

(define-module (eutopia tool-terminal)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 textual-ports)
  #:use-module (eutopia tools)
  #:export (
            component-provides component-version component-config
            tool-terminal-effect-body tool-terminal-service
            register-terminal-tool! terminal-call
            spawn-with-output))

(define (arg arguments key)
  (let ((p (assq key arguments)))
    (and p (cdr p))))

(define (kw args key)
  (let loop ((r args))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

;; ---------------------------------------------------------------------------
;; The default spawn
;; ---------------------------------------------------------------------------

(define (spawn-with-output command signal)
  "Run COMMAND through the shell in a child process and collect its streams separately.
   The string reaches `/bin/sh -c` whole: the harness does not interpret it, and it does not
   choose a different program depending on what the string contains.

   Standard output and standard error are separate because a command's answer and its
   complaints are different things, and a caller that cannot tell them apart reads a warning as
   a result."
  (let* ((err-file (string-append "/tmp/eutopia-term-err-"
                                  (number->string (getpid)) "-"
                                  (number->string (random 1000000))))
         (port (open-input-pipe (string-append command " 2>" err-file)))
         (stdout (get-string-all port))
         (status (close-pipe port))
         (stderr (if (file-exists? err-file)
                     (begin (let ((s (call-with-input-file err-file get-string-all)))
                              (delete-file err-file) s))
                     ""))
         (code (or (status:exit-val status) 1)))
    (make-result 'ok
                 #:exit-code code
                 #:stdout stdout
                 #:stderr stderr
                 #:canonical-value (list (cons 'exit-code code)
                                         (cons 'stdout stdout)
                                         (cons 'stderr stderr))
                 #:content (list stdout))))

(define (confined-spawn sandbox workspace-service workspace)
  "A spawn that resolves the session's policy and hands the start to SANDBOX.

   SESSION's current mode is folded by the sandbox, and its workspace root comes from the
   workspace component when the session is bound to one, else the configured fallback.
   `start` takes a resolved policy and a start request; a constraint the backend cannot
   establish raises, and that refusal is a result the model reads rather than a run.
   The command is passed to `/bin/sh -c` inside the confined process, whole."
  (lambda (command signal)
    (let* ((session (current-session))
           (policy ((service-ref sandbox 'resolve)
                    (list 'session session)
                    (list 'workspace-service workspace-service)
                    (list 'workspace workspace)))
           (handle ((service-ref sandbox 'start)
                    (list 'program "/bin/sh")
                    (list 'arguments (list "-c" command))
                    (list 'working-directory workspace)
                    (list 'policy policy)))
           (status ((service-ref sandbox 'wait) handle))
           (code (let ((p (assq 'code status))) (and p (cdr p))))
           (stdout (let ((p (assq 'output status))) (and p (cdr p))))
           (stderr (let ((p (assq 'error-output status))) (and p (cdr p)))))
      (make-result 'ok
                   #:exit-code (or code 1)
                   #:stdout (or stdout "")
                   #:stderr (or stderr "")
                   #:canonical-value (list (cons 'exit-code (or code 1))
                                           (cons 'stdout (or stdout ""))
                                           (cons 'stderr (or stderr "")))
                   #:content (list (or stdout ""))))))

;; ---------------------------------------------------------------------------
;; Registration
;; ---------------------------------------------------------------------------

(define (terminal-tool-spec . args)
  "The terminal tool's declaration.
   SPAWN is injectable so that a test can observe the command string without running it; POLICY
   is held so that a call may not change it.

   APPROVAL is a procedure of no arguments answering the `eutopia-approval` service, or #f.
   It is looked up at call time: the approval service is a component in the same assembly, and
   the answerer it asks through is provided after the effect bodies have run."
  (let ((spawn (or (kw args #:spawn) spawn-with-output))
        (policy (kw args #:policy))
        (approval (kw args #:approval))
        (permission (kw args #:permission))
        ;; The permission decision reads the session's resolution, and resolving it is the
        ;; sandbox's job. The caller that holds the sandbox hands it in, so this tool never
        ;; keeps a second copy of the policy.
        (sandbox (kw args #:sandbox))
        (workspace-service (kw args #:workspace-service))
        (workspace (kw args #:workspace)))
    (tool-spec
     'terminal
     #:description "Run a shell command in a confined process."
     #:parameters (object (command string) (sandbox-mode symbol))
     #:execute
     (lambda (arguments signal)
       ;; A call that names a wider sandbox mode is refused rather than honoured: confinement
       ;; has one owner and no call site may opt out of it.
       (let ((requested (arg arguments 'sandbox-mode)))
         (let ((command (arg arguments 'command)))
           (cond
            ((and requested (not (eq? requested 'workspace-write)))
             (make-result 'error #:error-id 'confinement-refused
                          #:reason "no argument widens the confinement"))
            ;; permission.md §Where a decision is asked: a tool, before it acts. The
            ;; permission decision is the first check, before any human is asked: a proposal
            ;; the policy already refuses is refused without asking a human (approval.md).
            (else
             (let* ((psvc (and (procedure? permission) (permission)))
                    (pdecision (and psvc (permission-decide psvc command sandbox
                                                            workspace-service workspace)))
                    (permitted? (if psvc (permission-allowed? psvc pdecision) #t)))
               (if (not permitted?)
                   (permission-refused-result psvc pdecision)
                   ;; approval.md: ask a human when state has consequences. A deployment that
                   ;; loads no approval service has no gate to ask through and runs the
                   ;; command unasked; one that does gets a decision, and the answer is the
                   ;; harness's, not ours.
                   (let* ((svc (and (procedure? approval) (approval)))
                          (allowed? (if svc
                                        (approval-allowed? svc command)
                                        #t)))
                     (if allowed?
                         (spawn command signal)
                         (make-result 'error #:error-id 'approval-refused
                                      #:reason "the operation was not approved")))))))))))))

(define (permission-decide svc command sandbox workspace-service workspace)
  "Ask the permission service about running COMMAND. The caller resolves the policy — this
   tool already holds the sandbox and the workspace it resolves against — and hands the
   resolution in: permission.md §The policy it reads. When nothing resolves, the field is
   still handed in, so the permission's own §Defaults answers: no policy means no permission."
  (let* ((decide (permission-predicate svc 'decide))
         (resolution (and sandbox
                         ((service-ref sandbox 'resolve)
                          (list 'session (current-session))
                          (list 'workspace-service workspace-service)
                          (list 'workspace workspace)))))
    (and decide
         (decide (list 'operation 'run-command)
                 (list 'subject command)
                 (list 'policy resolution)))))

(define (permission-predicate svc name)
  (let ((p (assq name (cdr svc)))) (and p (cdr p))))

;; permission.md: the answer is a value, not an exception; a refusal carries the rule that
;; decided. The service's own predicates read the decision, so this module needs no
;; permission import and a deployment's decision record stays the permission's business.
(define (permission-allowed? svc d)
  "Whether a permission decision allows the operation: the service's allowed? predicate."
  (let ((allowed? (permission-predicate svc 'allowed?)))
    (if (and allowed? d) (and (allowed? d) #t) #t)))

(define (permission-refused-result svc d)
  (let* ((rule (permission-predicate svc 'refusal-rule))
         (r (and rule d (rule d))))
    (make-result 'error #:error-id 'permission-refused
                 #:reason (format #f "the policy does not permit this: ~a"
                                 (or r 'not-covered)))))

(define (approval-allowed? svc command)
  "Ask the approval service whether COMMAND may run. A refusal is a refusal; an unanswered
   request is a refusal by absence (approval.md), so the answer is `allow?` and nothing else.

   approval.md §What the deployment leaves unnamed has no human in it: the tool asks the
   service whether this operation was declared one with a consequence, and a deployment that
   named none runs the command without showing anybody a prompt. The tool does not pick the
   operation class to ask about by itself.

   A service whose interface is incomplete refuses too: a missing answer is a refusal, and
   reading it as permission would turn a broken gate into an open one. The tool's caller
   already said it wants a gate by providing an approval service at all.

   The predicate is the approval component's own: its decision record carries a `kind`
   (allow, deny or ask), and `allow?` reads it. `allowed?` is eutopia-permission's
   predicate over its own record - a different component - and the approval service does
   not publish it."
  (let* ((svc-ref (lambda (k) (let ((p (assq k (cdr svc)))) (and p (cdr p)))))
         (asked-for? (svc-ref 'asked-for?))
         (request (svc-ref 'request))
         (decide (svc-ref 'decide))
         (allow? (svc-ref 'allow?)))
    (cond
     ((and asked-for? (not (asked-for? 'run-command))) #t)
     ((and request decide allow?)
      (let* ((r (request (list 'operation 'run-command)
                         (list 'consequence
                               (format #f "Run the shell command: ~a" command))))
             ;; approval.md: a grant is scoped to the session unless the deployment says
             ;; otherwise. The session a tool is running for is the one current-session names.
             (decision (decide (list 'request r)
                               (list 'session (current-session)))))
        (and (allow? decision) #t)))
     (else #f))))

(define (register-terminal-tool! r . args)
  "Register the terminal tool in REGISTRY R."
  (register-tool! r 'terminal (apply terminal-tool-spec args)))

(define (terminal-call command . args)
  "A call to the terminal tool.
   Extra arguments given as an alist are merged into the call's arguments, so a test can pass a
   field the tool should refuse without inventing a second constructor."
  ;; An extra argument is an alist of call arguments: ((sandbox-mode . danger-full-access)).
  (let ((extra (filter (lambda (x) (and (pair? x) (pair? (car x)))) args)))
    (call 'terminal
          (append (list (cons 'command command))
                  (append-map (lambda (alist) alist) extra)
                  (if (kw args #:approval)
                      (list (cons 'approval (kw args #:approval)))
                      '())))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-terminal))
(define (component-config)
  "What this component's configuration fields are (configuration.md §What a field accepts)."
  '((workspace ((type text)))))
(define (component-version) "0.3.0")

(define (tool-terminal-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'call terminal-call)
        (cons 'register! register-terminal-tool!)))

(define (workspace-of-config config)
  "The workspace root a deployment names for this tool, or the current directory. The
   workspace component is the place a session's root is recorded; this is the fallback a
   document that names none reaches."
  (let ((p (and (list? config) (assq 'workspace config))))
    (if (and p (string? (cadr p))) (cadr p) (getcwd))))

(define (tool-terminal-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`.

   The confinement is read from the context by key: `eutopia-sandbox` resolves the
   session's policy and establishes it. A deployment that loaded no sandbox has no
   confinement, and this body registers a terminal that refuses every command rather than
   one that runs unconfined."
  (ctx-provide ctx 'eutopia-tool-terminal (tool-terminal-service))
  (let* ((sandbox (ctx-ref/unchecked ctx 'eutopia-sandbox #f))
         (workspace-service (ctx-ref/unchecked ctx 'eutopia-workspace #f))
         (workspace (workspace-of-config config))
         (spawn (if sandbox
                    (confined-spawn sandbox workspace-service workspace)
                    (lambda (command signal)
                      (make-result 'error #:error-id 'confinement-unavailable
                                   #:reason "no sandbox component is loaded: a command is not run unconfined")))))
    ;; registry.md §Which tools this step admits: a tool row joins the registry the document's
    ;; tools component holds.
    (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
      (when tools
        ((service-ref tools 'add!) 'terminal
         (terminal-tool-spec #:spawn spawn
                             #:sandbox sandbox
                             #:workspace-service workspace-service
                             #:workspace workspace
                             ;; read from the root, not this effect body's derived ctx: the
                             ;; approval component's binding is installed after the bodies run.
                             #:approval (lambda () (ctx-ref/unchecked (ctx-root ctx) 'eutopia-approval #f))
                             ;; permission.md §Where a decision is asked: a tool, before it
                             ;; acts. Read from the root for the same reason.
                             #:permission (lambda () (ctx-ref/unchecked (ctx-root ctx) 'eutopia-permission #f))))))))

