;;; eutopia-tool-todo — a list, replaced whole.
;;;
;;; Written from docs/reference/todo.md.
;;;
;;; Every call writes the entire list. There is no add, no remove, no reorder as separate
;;; operations: the model's intention is the whole list, and a partial update would make the
;;; caller's intention a thing assembled across calls.

(define-module (eutopia tool-todo)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (compose-todo register-todo-tool! todo-call
            todo-list todo-snapshot-of))

(define (karg args key default)
  (let loop ((rest args))
    (cond ((null? rest) default)
          ((eq? (car rest) key) (and (pair? (cdr rest)) (cadr rest)))
          (else (loop (cdr rest))))))

;; ---------------------------------------------------------------------------
;; Composition
;; ---------------------------------------------------------------------------

;; "Whether several items may be in progress at once is declared when the tool is composed, with
;; no default." Omitting it fails at load; a value that is not a boolean is rejected. There is no
;; default because the two answers are not interchangeable: an agent that runs a subagent and one
;; that runs several have different lists.
(define (compose-todo settings)
  (let ((p (assq 'allowParallelInProgress settings)))
    (when (not p)
      (error "todo: allowParallelInProgress must be declared; there is no default"))
    (when (not (boolean? (cdr p)))
      (error "todo: allowParallelInProgress must be a boolean, not" (cdr p)))
    (list 'todo-config (list 'allowParallelInProgress (cdr p)))))

(define (config-parallel? cfg)
  (cadr (assq 'allowParallelInProgress (cdr cfg))))

;; ---------------------------------------------------------------------------
;; The list lives in the session
;; ---------------------------------------------------------------------------

;; "A todo write appends a snapshot to the calling agent's session. The list is not state held by
;; this tool." So the tool has no list of its own: a later call replaces what an earlier one
;; wrote because the session holds snapshots and the last one wins.
(define (todo-snapshot-of session)
  "The last snapshot written, or #f. A snapshot is the entry's `todo` field."
  (let loop ((entries (session-raw-entries session)))
    (cond ((null? entries) #f)
          ((assq 'todo (car entries))
           (let ((p (assq 'todo (car entries))))
             (cdr p)))
          (else (loop (cdr entries))))))

;; The session fixture is a vector; reading it here keeps the tool independent of how a session
;; is implemented beyond carrying entries.
(define (session-raw-entries session) (vector-ref session 1))

(define (todo-list session)
  "The list as last written. A snapshot is `(list . items)`."
  (let ((snapshot (todo-snapshot-of session)))
    (and snapshot
         (if (and (pair? snapshot) (eq? (car snapshot) 'list))
             (cdr snapshot)
             snapshot))))

(define (append-snapshot! session items)
  ;; A later call replaces what an earlier one wrote because the session holds snapshots and the
  ;; last one wins; there is no add, no remove and no reorder.
  (vector-set! session 1
               (cons (list (cons 'todo (cons 'list items))) (vector-ref session 1)))
  #t)

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------

(define (todo-call items)
  "A call carrying the whole list. The list is one argument, not one argument per item."
  ;; The list is one argument: its value is the whole list.
  (call 'todo (list (cons 'items items))))

(define (register-todo-tool! r . args)
  "Register the todo tool. The tool has no owning agent of its own: it writes to whichever
   session the call carries, and a call with no session is rejected."
  (register-tool! r 'todo
    (tool-spec 'todo
               #:description "Replace the whole task list."
               #:parameters '((items . list))
               #:execute (lambda (arguments signal)
                           (let ((items (cdr (assq 'items arguments)))
                                 (session (current-session)))
                             (when (not session)
                               (throw 'no-owning-agent "todo: a todo call needs an owning agent's session"))
                             (append-snapshot! session items)
                             (make-result 'ok
                                          #:canonical-value items
                                          #:content (list (format #f "todo: ~a items" (length items)))))))))
