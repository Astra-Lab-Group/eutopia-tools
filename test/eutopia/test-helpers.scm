;;; Fixtures for the tool-surface suite.
;;;
;;; These are test scaffolding, not part of any component's contract. They live here rather
;;; than in the modules under test because a component that exported `make-test-signal` would
;;; be shipping test code as API: the next caller would find it, depend on it, and the module
;;; would grow a second reason to change.
;;;
;;; A fixture is deliberately thin. It builds the smallest object the contract talks about, so
;;; that a test which passes says something about the component rather than about the fixture.

(define-module (eutopia test-helpers)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 threads)
  #:use-module (ice-9 textual-ports)
  #:use-module (eutopia tools)
  #:use-module (eutopia session)
  #:use-module (eutopia skill)
  #:export (make-test-signal
            make-test-session
            make-test-agent make-test-model-selection
            make-test-policy make-test-approval
            make-test-gate gate-arrive! gate-wait!
            make-test-provider
            make-test-file make-test-file-of-lines test-file-content
            test-file-append! entry-canonical-value entry-content
            loop-asks-again? approval-outcome question-call-id
            wait-entry? wait-entry-call-id policy-applied
            make-test-workspace fresh-skill-registry
            agent-name agent-role agent-has-identity-of-own? tool-registered-in?))

;; ---------------------------------------------------------------------------
;; The cancellation signal
;; ---------------------------------------------------------------------------

;; A signal is what a tool body consults to learn it was cancelled. The contract says a call is
;; cancelled before dispatch, or after its body started (and then runs to quiescence). The
;; fixture is a box with a flag, and `cancel-signal!` is the component's operation that raises it.
(define (make-test-signal)
  (vector 'test-signal #f))

;; ---------------------------------------------------------------------------
;; A session
;; ---------------------------------------------------------------------------

(define (make-test-session)
  (session-open))


;; ---------------------------------------------------------------------------
;; An agent and the model selection it runs under
;; ---------------------------------------------------------------------------

(define (make-test-agent . args)
  "An agent with a name and a role. Keywords override the defaults; a bare symbol is the name."
  (let loop ((rest args) (name 'test-agent) (role 'executor))
    (cond
     ((null? rest) (list 'agent (cons 'name name) (cons 'role role) (cons 'own-identity #f)))
     ((eq? (car rest) #:name) (loop (cddr rest) (cadr rest) role))
     ((eq? (car rest) #:role) (loop (cddr rest) name (cadr rest)))
     ((symbol? (car rest)) (loop (cdr rest) (car rest) role))
     (else (loop (cdr rest) name role)))))

(define (make-test-model-selection . args)
  (list 'model-selection (list 'model "test-model")))

;; ---------------------------------------------------------------------------
;; Policy and approval
;; ---------------------------------------------------------------------------

(define (make-test-policy . args)
  (let ((kind (if (pair? args) (car args) 'workspace-write)))
    (list 'policy (list 'kind kind))))

(define (make-test-approval . args)
  (let ((outcome (if (pair? args) (car args) 'allowed-once)))
    (list 'approval (list 'outcome outcome))))

;; ---------------------------------------------------------------------------
;; A gate, for the parallel-call assertions
;; ---------------------------------------------------------------------------

;; Two independent calls must start before either finishes. A gate is how a test holds one call
;; at a point until another has arrived: `gate-arrive!` records the arrival and `gate-wait!`
;; blocks until every expected arrival is in.
(define (make-test-gate expected)
  (let ((state (vector 'test-gate expected '() (make-condition-variable) (make-mutex))))
    state))

(define (gate-arrive! gate who)
  (let ((mutex (vector-ref gate 4)))
    (with-mutex mutex
      (vector-set! gate 2 (cons who (vector-ref gate 2)))
      (signal-condition-variable (vector-ref gate 3))))
  #t)

(define (gate-wait! gate who)
  (let ((mutex (vector-ref gate 4))
        (cv (vector-ref gate 3))
        (expected (vector-ref gate 1)))
    (with-mutex mutex
      (let loop ((waited 0))
        (if (>= (length (vector-ref gate 2)) expected)
            #t
            (begin
              (wait-condition-variable cv mutex)
              (loop (+ waited 1))))))))

;; ---------------------------------------------------------------------------
;; A provider
;; ---------------------------------------------------------------------------

(define (make-test-provider . args)
  "A provider with a name, an authenticate procedure, a fetch and a search, as the web contract
   describes. What it does not have is a field it was not given."
  (let loop ((rest args) (name 'test-provider) (authenticate #f) (fetch #f) (search #f))
    (cond
     ((null? rest)
      (list 'provider
            (list 'name name)
            (list 'authenticate authenticate)
            (list 'fetch fetch)
            (list 'search search)))
     ((eq? (car rest) #:authenticate) (loop (cddr rest) name (cadr rest) fetch search))
     ((eq? (car rest) #:fetch) (loop (cddr rest) name authenticate (cadr rest) search))
     ((eq? (car rest) #:search) (loop (cddr rest) name authenticate fetch (cadr rest)))
     ((eq? (car rest) #:name) (loop (cddr rest) (cadr rest) authenticate fetch search))
     (else (loop (cdr rest) name authenticate fetch search)))))

;; ---------------------------------------------------------------------------
;; Files
;; ---------------------------------------------------------------------------

(define (make-test-file . args)
  "A fresh file holding CONTENT when one is given, and its path."
  (let ((path (string-append "/tmp/eutopia-tools-test-"
                             (number->string (get-internal-real-time))
                             "-" (number->string (random 1000000))))
        (content (if (pair? args) (car args) "")))
    (call-with-output-file path (lambda (port) (display content port)))
    path))

(define (make-test-file-of-lines n)
  "A file with N lines, line i reading `line-i`. The content is what the read assertions count."
  (let ((path (make-test-file)))
    (call-with-output-file path
      (lambda (port)
        (let loop ((i 1))
          (when (<= i n)
            (format port "line-~a~%" i)
            (loop (+ i 1))))))
    path))

(define (test-file-content path)
  (call-with-input-file path
    (lambda (port) (let loop ((acc '()) (line (get-line port)))
                     (if (eof-object? line)
                         (string-concatenate (reverse acc))
                         (loop (cons line acc) (get-line port)))))))

(define (test-file-append! path text)
  "Append TEXT to PATH, creating it when it does not exist."
  (let ((port (open-file path "a")))
    (display text port)
    (close-port port)
    #t))

(define (entry-canonical-value entry)
  (let ((p (assq 'canonical-value (if (entry? entry)
                                      (entry-content-of entry)
                                      entry))))
    (and p (cdr p))))

(define (entry-content entry)
  (let ((p (assq 'content (if (entry? entry)
                              (entry-content-of entry)
                              entry))))
    (and p (cdr p))))

(define (loop-asks-again? session)
  "Whether the loop would ask the model again after this step. A result that concludes the turn
   leaves the loop finished; anything else leaves it asking."
  (let ((entries (record-entries-of session)))
    (and (pair? entries)
         (let ((p (assq 'concluded (if (entry? (car entries))
                                       (entry-content-of (car entries))
                                       (car entries)))))
           ;; No entry at all means no step concluded.
           (not (and p (cdr p)))))))

(define (approval-outcome approval)
  "What a policy decided. A skip must leave this unchanged."
  (let ((p (assq 'outcome (cdr approval))))
    (and p (cadr p))))

(define (question-call-id asked)
  "The call a waited question belongs to. A wait carries the id of the call, not the call."
  (and (vector? asked)
       (>= (vector-length asked) 2)
       (vector-ref asked 1)))

(define (wait-entry? entry)
  "Whether a recorded entry is a question that was left open."
  (or (and (entry? entry) (eq? (entry-kind-of entry) 'wait-entry))
      (and (pair? entry) (eq? (car entry) 'wait-entry))))

(define (wait-entry-call-id entry)
  "The call a recorded wait belongs to. The field is a pair, so its value is the cdr."
  (let ((p (assq 'call-id (if (entry? entry)
                              (entry-content-of entry)
                              (cdr entry)))))
    (and p (cdr p))))

(define (policy-applied policy)
  "What a policy decided to apply. A call must not be able to change it."
  (let ((p (assq 'kind (cdr policy))))
    (and p (cadr p))))

(define (make-test-workspace . args)
  "A directory with the files a search assertion needs: one that matches `needle` more than
   once, one that does not match, and a nested directory."
  (let ((root (string-append "/tmp/eutopia-tools-ws-"
                             (number->string (get-internal-real-time))
                             "-" (number->string (random 1000000)))))
    (mkdir root)
    (mkdir (string-append root "/sub"))
    (call-with-output-file (string-append root "/a.txt")
      (lambda (port)
        (let loop ((i 1))
          (when (<= i 40)
            (display (if (even? i) "a needle here\n" "nothing\n") port)
            (loop (+ i 1))))))
    (call-with-output-file (string-append root "/sub/b.txt")
      (lambda (port) (display "another needle\n" port)))
    (call-with-output-file (string-append root "/c.txt")
      (lambda (port) (display "no match at all\n" port)))
    root))

(define (fresh-skill-registry)
  "A skill registry with no providers. Its own fixture rather than `fresh-registry`: a tool
   registry admits tools, and a skill catalogue is a different question."
  (make-skill-registry))

(define (agent-fields agent)
  "An agent's fields. A subagent is read through its parent: it has no identity of its own."
  (cond
   ((and (pair? agent) (eq? (car agent) 'agent)) (cdr agent))
   ((and (vector? agent) (eq? (vector-ref agent 0) 'subagent))
    (let ((parent (vector-ref agent 3)))
      (if parent (cdr parent) '())))
   (else '())))

(define (agent-name agent)
  (let ((p (assq 'name (agent-fields agent)))) (and p (cdr p))))

(define (agent-role agent)
  (let ((p (assq 'role (agent-fields agent)))) (and p (cdr p))))

(define (agent-has-identity-of-own? agent)
  "Whether an agent declared an identity of its own. A child does not."
  (let ((p (assq 'own-identity (agent-fields agent)))) (and p (cdr p))))

(define (tool-registered-in? registry name)
  (let ((entries (vector-ref registry 1)))
    (and (find (lambda (e) (and (pair? e) (eq? (cadr e) name))) entries) #t)))
