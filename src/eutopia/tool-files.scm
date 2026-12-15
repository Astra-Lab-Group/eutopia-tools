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

(define (read-tool-spec)
  "Read a file, or a window of one."
  (tool-spec
   'read
   #:description "Read a file, or a window of one."
   #:parameters (object (path string) (offset integer) (limit integer))
   #:execute (lambda (arguments signal) (read-execute arguments))))

(define (register-read-tool! r)
  (register-tool! r 'read (read-tool-spec)))

(define (write-tool-spec)
  "Write a file whole. Replaces; does not merge."
  (tool-spec
   'write
   #:description "Write a file whole. Replaces; does not merge."
   #:parameters (object (path string) (text string))
   #:execute (lambda (arguments signal) (write-execute arguments))))

(define (register-write-tool! r)
  (register-tool! r 'write (write-tool-spec)))

(define (edit-tool-spec)
  "Replace an exact string that occurs exactly once."
  (tool-spec
   'edit
   #:description "Replace an exact string that occurs exactly once."
   #:parameters (object (path string) (old string) (new string))
   #:execute (lambda (arguments signal) (edit-execute arguments))))

(define (register-edit-tool! r)
  (register-tool! r 'edit (edit-tool-spec)))

(define (patch-tool-spec)
  "Apply every replacement, or none."
  (tool-spec
   'patch
   #:description "Apply every replacement, or none."
   #:parameters (object (path string) (replacements list))
   #:execute (lambda (arguments signal) (patch-execute arguments))))

(define (register-patch-tool! r)
  (register-tool! r 'patch (patch-tool-spec)))

(define (register-fs-tool! r . args)
  "Register read, write, edit and patch."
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
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-tool-fs (tool-fs-service))
  (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
    (when tools
      ((service-ref tools 'add!) 'read (read-tool-spec))
      ((service-ref tools 'add!) 'write (write-tool-spec))
      ((service-ref tools 'add!) 'edit (edit-tool-spec))
      ((service-ref tools 'add!) 'patch (patch-tool-spec)))))
