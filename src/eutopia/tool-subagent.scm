;;; eutopia-tool-subagent — a child agent, and the four things it cannot do.
;;;
;;; Written from docs/reference/subagent.md.
;;;
;;; A subagent is a tool: it has no identity of its own, its tool set is a subset of the
;;; caller's, it may not ask a question, and its answer arrives as a result rather than as a
;;; message in the caller's session.
;;;
;;; Reclamation is the revert of the effect that created the child, not a shutdown the caller
;;; must remember to make.

(define-module (eutopia tool-subagent)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (start-subagent! await-subagent subagent-handle unload-agent!
            subagent-tools subagent-registry subagent-live?
            subagent-result? subagent-result-answer subagent-result-unresolved-question
            subagent-tool-name))

(define (kw args key)
  (let loop ((r args))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

;; ---------------------------------------------------------------------------
;; The child
;; ---------------------------------------------------------------------------

;; A child is a vector: kind, tools, registry, parent, live, answer, unresolved question.
(define (make-child tools registry parent unresolved)
  (vector 'subagent tools registry parent #t #f unresolved))

;; A child is read as an agent too: it carries the deployment's identity, not one of its own, so
;; asking for its name and role answers with the parent's.
(define (subagent-agent-view child)
  (let ((parent (vector-ref child 3)))
    (if parent
        (list 'agent
              (cons 'name (let ((p (assq 'name (cdr parent)))) (and p (cdr p))))
              (cons 'role (let ((p (assq 'role (cdr parent)))) (and p (cdr p))))
              (cons 'own-identity #f))
        (list 'agent (cons 'name #f) (cons 'role #f) (cons 'own-identity #f)))))

(define (subagent-tools child) (vector-ref child 1))
(define (subagent-registry child) (vector-ref child 2))
(define (subagent-parent child) (vector-ref child 3))
(define (subagent-live? child) (vector-ref child 4))

(define (child-narrow parent-registry requested)
  "The child's tools are a subset of the caller's. A child asking for a tool the caller does not
   have gets it removed rather than refused: what a child can do is bounded by what the caller
   could do, and the bound is not the child's to argue with."
  (let ((available (map (lambda (e) (entry-name-of e)) (registry-entries-of parent-registry))))
    (filter (lambda (name) (memq name available)) (or requested available))))

(define (entry-name-of e)
  (if (and (pair? e) (symbol? (cadr e))) (cadr e) #f))

(define (registry-entries-of r) (vector-ref r 1))

(define (child-registry parent-registry allowed)
  "A registry holding the declarations the child may use, minus the ones a child may never use."
  (let ((child (make-tool-registry)))
    (for-each
     (lambda (e)
       (let ((name (entry-name-of e)))
         ;; A subagent may not ask a question: asking is a conversation with a person, and a
         ;; tool does not hold one.
         (when (and (memq name allowed)
                    (not (eq? name 'ask_user_question)))
           (let ((p (assq name (map (lambda (x) (cons (cadr x) x)) (registry-entries-of parent-registry)))))
             (when p
               (vector-set! child 1 (cons (cdr p) (vector-ref child 1))))))))
     (registry-entries-of parent-registry))
    child))

;; (parent . child) pairs: unloading a parent reclaims what it started.
(define *children* '())

(define (start-subagent! r kind task . args)
  "Start a child. KIND is how it was asked for; the child's own identity is the deployment's."
  (let* ((parent (kw args #:parent))
         (requested (kw args #:tools))
         (unresolved (kw args #:needs-question))
         (allowed (child-narrow r requested))
         (child (make-child allowed (child-registry r allowed) parent #f)))
    (when unresolved (vector-set! child 6 unresolved))
    ;; Register the child against its parent so unloading the parent reclaims it.
    (when parent
      (set! *children* (cons (cons parent child) *children*)))
    child))

(define (subagent-handle child)
  "The handle is the revert of the effect that created the child."
  (lambda ()
    (vector-set! child 4 #f)
    #t))

(define (unload-agent! parent)
  "Every child the caller started is reclaimed."
  (for-each (lambda (pair)
              (when (eq? (car pair) parent)
                (vector-set! (cdr pair) 4 #f)))
            *children*)
  #t)

;; ---------------------------------------------------------------------------
;; Awaiting
;; ---------------------------------------------------------------------------

(define (subagent-result? x) (and (vector? x) (eq? (vector-ref x 0) 'subagent-result)))
(define (subagent-result-answer x) (vector-ref x 1))
(define (subagent-result-unresolved-question x) (vector-ref x 2))
(define (subagent-tool-name x) (vector-ref x 1))

(define (await-subagent child)
  "Await a child. Its answer arrives as a result, and an answer it could not derive arrives as
   the unresolved question for the parent to ask."
  (let ((unresolved (vector-ref child 6)))
    (vector 'subagent-result
            (if unresolved #f "done")
            unresolved)))
