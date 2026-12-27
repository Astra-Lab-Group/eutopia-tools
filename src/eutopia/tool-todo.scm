;;; eutopia-tool-todo — a list, replaced whole.
;;;
;;; Written from docs/reference/todo.md.
;;;
;;; Every call writes the entire list. There is no add, no remove, no reorder as separate
;;; operations: the model's intention is the whole list, and a partial update would make the
;;; caller's intention a thing assembled across calls.

(define-module (eutopia tool-todo)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (eutopia session)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (compose-todo register-todo-tool! todo-call
            todo-list todo-snapshot-of todo-tool-spec
            component-provides component-version component-config
            tool-todo-service tool-todo-effect-body))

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
  ;; The record keeps entries in the order they were written, so the last one is at the end:
  ;; walking from the newest keeps the name true and the answer the contract's, which is that
  ;; the last write wins.
  (let loop ((entries (reverse (session-raw-entries session))))
    (cond ((null? entries) #f)
          ((assq 'todo (entry-content-of (car entries)))
           (let ((p (assq 'todo (entry-content-of (car entries)))))
             (cdr p)))
          (else (loop (cdr entries))))))

;; The session is a record, and reading its entries here keeps the tool independent of how a
;; session is carried beyond carrying entries.
(define (session-raw-entries session) (record-entries-of session))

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
  (session-append session
                  (session-entry (list 'kind 'todo)
                                 (list 'content (list (cons 'todo (cons 'list items))))))
  #t)

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------

(define (todo-call items)
  "A call carrying the whole list. The list is one argument, not one argument per item."
  ;; The list is one argument: its value is the whole list.
  (call 'todo (list (cons 'items items))))

(define (todo-tool-spec)
  "The todo tool. It has no owning agent of its own: it writes to whichever session the call
   carries, and a call with no session is rejected."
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
                                        #:content (list (format #f "todo: ~a items"
                                                                (length items))))))))

(define (register-todo-tool! r . args)
  "Register the todo tool into R."
  (register-tool! r 'todo (todo-tool-spec)))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-todo))
(define (component-config)
  "What this component's configuration fields are (configuration.md §What a field accepts)."
  '((allowParallelInProgress ((type boolean)))))
(define (component-version) "0.1.1")

(define (tool-todo-service cfg)
  "What a consumer of this component may call: the composition a deployment declares, and the
   registration a caller wants by hand."
  (list 'service
        (cons 'compose compose-todo)
        (cons 'config cfg)
        (cons 'register! register-todo-tool!)))

;; registry.md, Which tools this step admits: the row joins the tools component's registry. The
;; composition is built here, so a document that names this tool without declaring
;; allowParallelInProgress fails at load rather than running with a default nobody chose.
(define (tool-todo-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let ((cfg (compose-todo (if (list? config) config '()))))
    (ctx-provide ctx 'eutopia-tool-todo (tool-todo-service cfg))
    (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
      (when tools
        ((service-ref tools 'add!) 'todo (todo-tool-spec))))))
