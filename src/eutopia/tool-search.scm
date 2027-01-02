;;; eutopia-tool-search — two questions, two tools.
;;;
;;; Written from docs/reference/search.md.
;;;
;;; "Which files exist" and "which files contain this" are different questions, and a single
;;; tool that answers whichever one it guessed at makes both answers unreliable.
;;;
;;; A search result names a path relative to the workspace root, states the bound it applied,
;;; and states what it did not show: a caller that cannot tell "nothing matched" from "I stopped
;;; looking" will believe the wrong one.

(define-module (eutopia tool-search)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 textual-ports)
  #:use-module (eutopia tools)
  #:export (register-search-tool! grep-call glob-call
            search-result-hits search-result-bound search-result-omitted
            search-result-path search-result-line
            grep-tool-spec glob-tool-spec
            component-provides component-version tool-search-service tool-search-effect-body))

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
;; The workspace and the walk
;; ---------------------------------------------------------------------------

(define *root* ".")

(define (grep-tool-spec)
  "Find the files whose content matches."
  (tool-spec
   'grep
   #:description "Find the files whose content matches."
   #:parameters (object (pattern string) (limit integer))
   #:execute (lambda (arguments signal) (grep-execute arguments))))

(define (glob-tool-spec)
  "Find the files whose name matches."
  (tool-spec
   'glob
   #:description "Find the files whose name matches."
   #:parameters (object (pattern string) (limit integer))
   #:execute (lambda (arguments signal) (glob-execute arguments))))

(define (register-search-tool! r . args)
  "Register grep and glob. The two are separate tools because they answer separate questions."
  (let ((root (or (kw args #:root) *root*)))
    (set! *root* root)
    (register-tool! r 'grep (grep-tool-spec))
    (register-tool! r 'glob (glob-tool-spec))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-search))
(define (component-version) "0.1.1")

(define (tool-search-service)
  "What a consumer of this component may call: the two registrations."
  (list 'service
        (cons 'register! register-search-tool!)))

;; registry.md, Which tools this step admits: the rows join the tools component's registry. A
;; deployment that names no root keeps the one this module starts with.
(define (tool-search-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let* ((settings (if (list? config) config '()))
         (entry (assq 'root settings)))
    ;; config is a list of `(key value)` pairs: the value is the cadr.  The cdr is the
    ;; one-element list, and a list as *root* made every walk fail.
    (when entry (set! *root* (cadr entry)))
    (ctx-provide ctx 'eutopia-tool-search (tool-search-service))
    (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
      (when tools
        ((service-ref tools 'add!) 'grep (grep-tool-spec))
        ((service-ref tools 'add!) 'glob (glob-tool-spec))))))

(define (directory-entries path)
  (if (not (file-exists? path))
      '()
      (let ((d (opendir path)))
        (let loop ((acc '()))
          (let ((name (readdir d)))
            (cond ((eof-object? name) (closedir d) (reverse acc))
                  ((member name '("." "..")) (loop acc))
                  (else (loop (cons name acc)))))))))

(define (walk root)
  "Every regular file under ROOT, as full paths."
  (let loop ((stack (list root)) (acc '()))
    (cond
     ((null? stack) (reverse acc))
     (else
      (let* ((here (car stack))
             (entries (map (lambda (e) (string-append here "/" e)) (directory-entries here)))
             (files (filter (lambda (p) (and (file-exists? p) (not (eq? (stat:type (stat p)) 'directory)))) entries))
             (dirs (filter (lambda (p) (and (file-exists? p) (eq? (stat:type (stat p)) 'directory))) entries)))
        (loop (append dirs (cdr stack)) (append files acc)))))))

(define (relative-to-root path)
  "A result path is relative to the workspace root: an absolute path is a fact about this
   machine, and the caller asked about the workspace."
  (let ((prefix (string-append *root* "/")))
    (if (string-prefix? prefix path)
        (substring path (string-length prefix))
        path)))

(define (file-lines path)
  (catch #t
    (lambda ()
      (call-with-input-file path
        (lambda (port)
          (let loop ((acc '()))
            (let ((line (get-line port)))
              (if (eof-object? line) (reverse acc) (loop (cons line acc))))))))
    (lambda (key . rest) '())))

(define (make-search-result hits bound omitted)
  (make-result 'ok
               #:canonical-value (list (cons 'hits hits)
                                       (cons 'bound bound)
                                       (cons 'omitted omitted))
               #:content (list (format #f "~a hits, ~a not shown" (length hits) omitted))))

(define (grep-execute arguments)
  (let* ((pattern (arg arguments 'pattern))
         (limit (arg arguments 'limit))
         (all (append-map
               (lambda (path)
                 (let ((lines (file-lines path)))
                   (let loop ((ls lines) (n 1) (acc '()))
                     (cond ((null? ls) (reverse acc))
                           ((and (string? (car ls)) (string-contains (car ls) pattern))
                            (loop (cdr ls) (+ n 1)
                                  (cons (list (cons 'path (relative-to-root path))
                                              (cons 'line n)) acc)))
                           (else (loop (cdr ls) (+ n 1) acc))))))
               (walk *root*)))
         (shown (if limit (take all (min limit (length all))) all))
         (omitted (if limit (max 0 (- (length all) (length shown))) 0)))
    ;; A search states its bound and what it did not show: zero matches is a result, and
    ;; stopping early is a result too.
    (make-search-result shown limit omitted)))

(define (glob-execute arguments)
  (let* ((pattern (arg arguments 'pattern))
         (limit (arg arguments 'limit))
         (all (filter (lambda (path)
                        (let ((name (car (last-pair (string-split path #\/)))))
                          (and (string? name)
                               ;; A simple glob: * is the only metacharacter used here.
                               (if (string-contains pattern "*")
                                   (let* ((parts (string-split pattern #\*))
                                          (prefix (car parts))
                                          (suffix (car (reverse parts))))
                                     (and (string-prefix? prefix name)
                                          (string-suffix? suffix name)))
                                   (string=? pattern name)))))
                      (walk *root*)))
         (shown (if limit (take all (min limit (length all))) all))
         (omitted (if limit (max 0 (- (length all) (length shown))) 0)))
    (make-search-result (map (lambda (p) (list (cons 'path (relative-to-root p))))
                             shown)
                        limit omitted)))

;; ---------------------------------------------------------------------------
;; Calls and result accessors
;; ---------------------------------------------------------------------------

(define (grep-call pattern . args)
  (call 'grep
        (append (list (cons 'pattern pattern))
                (if (kw args #:limit) (list (cons 'limit (kw args #:limit))) '()))))

(define (glob-call pattern . args)
  (call 'glob
        (append (list (cons 'pattern pattern))
                (if (kw args #:limit) (list (cons 'limit (kw args #:limit))) '()))))

(define (canonical-of x)
  (cond
   ((not x) #f)
   ((and (pair? x) (eq? (car x) 'call))
    ;; A call writes its fields as pairs, so the value is the field's cdr.
    (let ((p (assq 'result (cdr x))))
      (canonical-of (and p (if (and (pair? (cdr p)) (null? (cddr p))) (cadr p) (cdr p))))))
   ((and (pair? x) (eq? (car x) 'result))
    ;; A result writes its fields as lists, so the value is the field's cadr.
    (let ((p (assq 'canonical-value (cdr x))))
      (and p (if (and (pair? (cdr p)) (null? (cddr p))) (cadr p) (cdr p)))))
   (else x)))

(define (field-of x key)
  "A field of the canonical value. The canonical value is an alist, so the field is one assq
   away; a call or a result is unwrapped first."
  (let ((v (canonical-of x)))
    (let ((p (and (pair? v) (assq key v))))
      (and p (cdr p)))))

(define (search-result-hits x) (field-of x 'hits))
(define (search-result-bound x) (field-of x 'bound))
(define (search-result-omitted x) (field-of x 'omitted))
(define (search-result-path hit) (let ((p (assq 'path hit))) (and p (cdr p))))
(define (search-result-line hit) (let ((p (assq 'line hit))) (and p (cdr p))))
