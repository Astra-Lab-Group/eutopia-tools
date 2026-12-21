;;; eutopia-tool-files — reading a window, writing whole, editing only when unambiguous.
;;;
;;; Written from docs/reference/files.md.
;;;
;;; A write replaces; it does not merge. An edit names an exact string and refuses unless it
;;; matches exactly once. A patch applies every replacement or none. Line numbers are shown in a
;;; read and are not part of the content.

(define-module (eutopia tool-files)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 textual-ports)
  #:use-module (eutopia tools)
  #:export (register-fs-tool!
            read-call write-call edit-call patch-call replacement
            result-file-size result-window-reached-end? result-lines
            read-file-lines count-occurrences
            read-tool-spec write-tool-spec edit-tool-spec patch-tool-spec
            component-provides component-version tool-fs-service tool-fs-effect-body))

;; ---------------------------------------------------------------------------
;; Small helpers
;; ---------------------------------------------------------------------------

(define (arg arguments key)
  (let ((p (assq key arguments)))
    (and p (cdr p))))

(define (read-file-lines path)
  (call-with-input-file path
    (lambda (port)
      (let loop ((acc '()))
        (let ((line (get-line port)))
          (if (eof-object? line) (reverse acc) (loop (cons line acc))))))))

(define (count-occurrences haystack needle)
  "How many times NEEDLE occurs in HAYSTACK, counting non-overlapping occurrences."
  (let loop ((start 0) (n 0))
    (let ((at (string-contains haystack needle start)))
      (cond ((not at) n)
            (else (loop (+ at (string-length needle)) (+ n 1)))))))

(define (replace-once text old new)
  (let ((at (string-contains text old)))
    (string-append (substring text 0 at)
                   new
                   (substring text (+ at (string-length old))))))

(define (write-text! path text)
  (call-with-output-file path
    (lambda (port)
      (display text port)
      (force-output port)))
  text)

;; ---------------------------------------------------------------------------
;; Reading a call's canonical value
;; ---------------------------------------------------------------------------

(define (canonical-of x)
  "The canonical value of a call or a result, whichever the caller holds."
  (cond
   ((not x) #f)
   ((and (pair? x) (eq? (car x) 'call))
    (let ((p (assq 'result (cdr x))))
      (canonical-of (and p (if (and (pair? (cdr p)) (null? (cddr p)))
                               (cadr p) (cdr p))))))
   ((and (pair? x) (eq? (car x) 'result))
    ;; A result writes its fields as lists, so a field's value is its cadr.
    (let ((p (assq 'canonical-value (cdr x))))
      (and p (if (and (pair? (cdr p)) (null? (cddr p)))
                 (cadr p) (cdr p)))))
   (else x)))

(define (field-of x key)
  (let ((p (assq key (canonical-of x))))
    (and p (cdr p))))

(define (result-file-size x) (field-of x 'file-size))
(define (result-window-reached-end? x) (field-of x 'reached-end))
(define (result-lines x) (field-of x 'lines))

;; ---------------------------------------------------------------------------
;; Calls
;; ---------------------------------------------------------------------------

(define (kw args key)
  "Read a keyword argument out of a rest list. Args is flat: (#:offset 10 #:limit 5)."
  (let loop ((r args))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

(define (read-call path . args)
  (call 'read
        (append (list (cons 'path path))
                (if (kw args #:offset) (list (cons 'offset (kw args #:offset))) '())
                (if (kw args #:limit) (list (cons 'limit (kw args #:limit))) '()))))

(define (write-call path text)
  (call 'write (list (cons 'path path) (cons 'text text))))

(define (edit-call path old new)
  (call 'edit (list (cons 'path path) (cons 'old old) (cons 'new new))))

(define (replacement old new)
  (list (cons 'old old) (cons 'new new)))

(define (patch-call path replacements)
  (call 'patch (list (cons 'path path) (cons 'replacements replacements))))

;; ---------------------------------------------------------------------------
;; What each tool does
;; ---------------------------------------------------------------------------

(define (read-execute arguments)
  (let* ((path (arg arguments 'path))
         (offset (arg arguments 'offset))
         (limit (arg arguments 'limit))
         (all (read-file-lines path))
         (size (length all))
         (start (min (or offset 0) size))
         (end (if limit (min size (+ start limit)) size))
         (window (take (drop all start) (max 0 (- end start)))))
    ;; The window is the content; the numbering a display adds is not.
    (make-result 'ok
                 #:canonical-value (list (cons 'file-size size)
                                         (cons 'reached-end (>= end size))
                                         (cons 'lines window))
                 #:content (list (format #f "~a lines of ~a" (length window) size)))))

(define (write-execute arguments)
  (let ((path (arg arguments 'path))
        (text (arg arguments 'text)))
    (write-text! path text)
    (make-result 'ok
                 #:canonical-value text
                 #:content (list (format #f "wrote ~a bytes" (string-length text))))))

(define (edit-execute arguments)
  (let* ((path (arg arguments 'path))
         (old (arg arguments 'old))
         (new (arg arguments 'new))
         (text (call-with-input-file path get-string-all))
         (n (count-occurrences text old)))
    (cond
     ((= n 0)
      (make-result 'error #:error-id 'no-match
                   #:reason "the string does not occur in the file"))
     ((> n 1)
      (make-result 'error #:error-id 'ambiguous-match
                   #:reason (format #f "the string occurs ~a times" n)))
     (else
      (let ((replaced (replace-once text old new)))
        (write-text! path replaced)
        (make-result 'ok #:canonical-value replaced
                     #:content (list "replaced one occurrence")))))))

(define (patch-execute arguments)
  (let* ((path (arg arguments 'path))
         (reps (arg arguments 'replacements))
         (text (call-with-input-file path get-string-all))
         (unmatched (find (lambda (rep)
                            (not (= 1 (count-occurrences text (arg rep 'old)))))
                          reps)))
    (if unmatched
        ;; Either every replacement matches exactly once and all are applied, or none is.
        (make-result 'error #:error-id 'unmatched-replacement
                     #:reason (format #f "no single match for ~s" (arg unmatched 'old)))
        (let ((applied (fold (lambda (rep acc)
                               (replace-once acc (arg rep 'old) (arg rep 'new)))
                             text reps)))
          (write-text! path applied)
          (make-result 'ok #:canonical-value applied
                       #:content (list (format #f "applied ~a replacements" (length reps))))))))

;; ---------------------------------------------------------------------------
;; Registration
;; ---------------------------------------------------------------------------

;; permission.md §Where a decision is asked: "A tool, before it acts." The caller hands in
;; the resolution it already resolved (the sandbox's `resolve`), and the permission service
;; answers whether the path may be written. A deployment that loads no permission service has
;; no boundary to read, so the tool acts.
(define (permit? permission op path sandbox workspace-service workspace)
  (let* ((svc (and (procedure? permission) (permission))))
    (if (not svc)
        #t
        (let* ((decide (permission-fn svc 'decide))
               (allowed? (permission-fn svc 'allowed?'))
               (resolution (and decide sandbox
                               ((service-ref sandbox 'resolve)
                                (list 'session (current-session))
                                (list 'workspace-service workspace-service)
                                (list 'workspace workspace))))
               (d (and decide resolution
                       (decide (list 'operation op)
                               (list 'subject path)
                               (list 'policy resolution)))))
          (if (and allowed? d) (and (allowed? d) #t) #t)))))

(define (permission-fn svc name)
  (let ((p (assq name (cdr svc)))) (and p (cdr p))))

(define (permission-refused-result permission op path sandbox workspace-service workspace)
  (let* ((svc (and (procedure? permission) (permission)))
         (rule (and svc (permission-fn svc 'refusal-rule)))
         (decide (and svc (permission-fn svc 'decide)))
         (resolution (and decide sandbox
                         ((service-ref sandbox 'resolve)
                          (list 'session (current-session))
                          (list 'workspace-service workspace-service)
                          (list 'workspace workspace))))
         (d (and decide resolution
                 (decide (list 'operation op)
                         (list 'subject path)
                         (list 'policy resolution))))
         (r (and rule d (rule d))))
    (make-result 'error #:error-id 'permission-refused
                 #:reason (format #f "the policy does not permit this: ~a" (or r 'not-covered)))))

;; A spec's execute runs the gate first, then the body: permission.md §Where a decision is
;; asked — a tool, before it acts, and a refusal is a result the model reads rather than a
;; write that happened. The values are captured here, because an execute is called with
;; `(arguments signal)` alone.
(define (gated op permission sandbox workspace-service workspace body)
  "BODY, preceded by the permission decision for OP on the path the arguments name."
  (lambda (arguments signal)
    (let ((path (arg arguments 'path)))
      (cond
       ((not path) (body arguments signal))
       ((not (permit? permission op path sandbox workspace-service workspace))
        (permission-refused-result permission op path sandbox workspace-service workspace))
       (else (body arguments signal))))))

(define (read-tool-spec . args)
  "Read a file, or a window of one."
  (tool-spec
   'read
   #:description "Read a file, or a window of one."
   #:parameters (object (path string) (offset integer) (limit integer))
   #:execute (gated 'read (kw args #:permission) (kw args #:sandbox)
                    (kw args #:workspace-service) (kw args #:workspace)
                    (lambda (arguments signal) (read-execute arguments)))))

(define (register-read-tool! r . args)
  (register-tool! r 'read (apply read-tool-spec args)))

(define (write-tool-spec . args)
  "Write a file whole. Replaces; does not merge."
  (tool-spec
   'write
   #:description "Write a file whole. Replaces; does not merge."
   #:parameters (object (path string) (text string))
   #:execute (gated 'write (kw args #:permission) (kw args #:sandbox)
                    (kw args #:workspace-service) (kw args #:workspace)
                    (lambda (arguments signal) (write-execute arguments)))))

(define (register-write-tool! r . args)
  (register-tool! r 'write (apply write-tool-spec args)))

(define (edit-tool-spec . args)
  "Replace an exact string that occurs exactly once."
  (tool-spec
   'edit
   #:description "Replace an exact string that occurs exactly once."
   #:parameters (object (path string) (old string) (new string))
   #:execute (gated 'edit (kw args #:permission) (kw args #:sandbox)
                    (kw args #:workspace-service) (kw args #:workspace)
                    (lambda (arguments signal) (edit-execute arguments)))))

(define (register-edit-tool! r . args)
  (register-tool! r 'edit (apply edit-tool-spec args)))

(define (patch-tool-spec . args)
  "Apply every replacement, or none."
  (tool-spec
   'patch
   #:description "Apply every replacement, or none."
   #:parameters (object (path string) (replacements list))
   #:execute (gated 'patch (kw args #:permission) (kw args #:sandbox)
                    (kw args #:workspace-service) (kw args #:workspace)
                    (lambda (arguments signal) (patch-execute arguments)))))

(define (register-patch-tool! r . args)
  (register-tool! r 'patch (apply patch-tool-spec args)))

(define (register-fs-tool! r . args)
  "Register read, write, edit and patch. ARGS may carry #:permission, the procedure a tool
   calls before it acts, and the sandbox and workspace the decision is resolved against."
  (register-read-tool! r)
  (register-write-tool! r)
  (register-edit-tool! r)
  (register-patch-tool! r))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-fs))
(define (component-version) "0.1.1")

(define (tool-fs-service)
  "What a consumer of this component may call: the four registrations."
  (list 'service
        (cons 'register! register-fs-tool!)))

;; registry.md, Which tools this step admits: the rows join the tools component's registry. Four
;; rows rather than one tool with a mode, because reading, writing, replacing one string and
;; applying a set are questions a caller asks separately.
(define (tool-fs-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`.

   The permission decision reads the session's resolution, so the sandbox and the workspace
   are read here and handed to each row: a tool that asks whether it may write needs the
   policy, and the policy has one owner."
  (ctx-provide ctx 'eutopia-tool-fs (tool-fs-service))
  (let* ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f))
         (sandbox (ctx-ref/unchecked ctx 'eutopia-sandbox #f))
         (workspace-service (ctx-ref/unchecked ctx 'eutopia-workspace #f))
         (workspace (let ((p (and (list? config) (assq 'workspace config))))
                      (if (and p (string? (cadr p))) (cadr p) (getcwd))))
         (gate (list #:permission (lambda () (ctx-ref/unchecked (ctx-root ctx) 'eutopia-permission #f))
                     #:sandbox sandbox
                     #:workspace-service workspace-service
                     #:workspace workspace)))
    (when tools
      ((service-ref tools 'add!) 'read (apply read-tool-spec gate))
      ((service-ref tools 'add!) 'write (apply write-tool-spec gate))
      ((service-ref tools 'add!) 'edit (apply edit-tool-spec gate))
      ((service-ref tools 'add!) 'patch (apply patch-tool-spec gate)))))
