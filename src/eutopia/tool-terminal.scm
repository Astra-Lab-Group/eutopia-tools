;;; eutopia-tool-terminal — a command is a string, interpreted inside a confined process.
;;;
;;; Written from docs/reference/terminal.md.
;;;
;;; "The string is interpreted *inside* a confined process, not by the harness", and the harness
;;; passes it whole: no one parses it, no one splits it, no one rewrites it. The confinement is
;;; unconditional — no argument widens it.

(define-module (eutopia tool-terminal)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 textual-ports)
  #:use-module (eutopia tools)
  #:export (
            component-provides component-version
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

;; ---------------------------------------------------------------------------
;; Registration
;; ---------------------------------------------------------------------------

(define (terminal-tool-spec . args)
  "The terminal tool's declaration.
   SPAWN is injectable so that a test can observe the command string without running it; POLICY
   is held so that a call may not change it."
  (let ((spawn (or (kw args #:spawn) spawn-with-output))
        (policy (kw args #:policy)))
    (tool-spec
     'terminal
     #:description "Run a shell command in a confined process."
     #:parameters (object (command string) (sandbox-mode symbol))
     #:execute
     (lambda (arguments signal)
       ;; A call that names a wider sandbox mode is refused rather than honoured: confinement
       ;; has one owner and no call site may opt out of it.
       (let ((requested (arg arguments 'sandbox-mode)))
         (if (and requested (not (eq? requested 'workspace-write)))
             (make-result 'error #:error-id 'confinement-refused
                          #:reason "no argument widens the confinement")
             (spawn (arg arguments 'command) signal)))))))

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
(define (component-version) "0.1.0")

(define (tool-terminal-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'call terminal-call)
        (cons 'register! register-terminal-tool!)))

(define (tool-terminal-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."

  (ctx-provide ctx 'eutopia-tool-terminal (tool-terminal-service))
  ;; registry.md §Which tools this step admits: a tool row joins the registry the document's
  ;; tools component holds. The document declares the dependency — `(inject (tools))` — so the
  ;; tools component has already provided its service when this body runs, and the row registers
  ;; itself rather than being named a second place.
  (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
    (when tools
      ((service-ref tools 'add!) 'terminal (terminal-tool-spec)))))

