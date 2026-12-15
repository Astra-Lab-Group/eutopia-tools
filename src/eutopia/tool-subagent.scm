;;; eutopia-tool-subagent — the call a model makes to delegate work.
;;;
;;; Written from docs/reference/subagent.md. This module is one component and one tool: it
;;; translates a model's call into the subagent service's operations, and shapes what came
;;; back into the result the model reads.
;;;
;;; It does not start, seed or reclaim a child. That is `eutopia-subagent`, reached through
;;; the context by key — the same seam every other tool component uses — so a deployment
;;; that mounts a different subagent component changes no tool.

(define-module (eutopia tool-subagent)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (eutopia tools)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:export (component-provides component-version
            tool-subagent-effect-body tool-subagent-service
            subagent-tool-spec subagent-call
            subagent-result? subagent-result-child-id subagent-result-status
            subagent-result-answer subagent-result-unresolved-question))

(define (arg arguments key)
  (let ((p (and (list? arguments) (assq key arguments))))
    (and p (cdr p))))

(define (result-field result key)
  (let ((p (and (list? result) (assq key (filter pair? result)))))
    (and p (cadr p))))

;; ---------------------------------------------------------------------------
;; The call
;; ---------------------------------------------------------------------------

(define (subagent-call subagent arguments)
  "Delegate the task in ARGUMENTS to a child through SUBAGENT's service, and return the
   result the model reads. The child's parent is the calling session, which the tools layer
   makes available while a call runs."
  (let* ((provider (let ((p (arg arguments 'provider)))
                     (cond ((not p) 'spawn)
                           ((string? p) (string->symbol p))
                           (else p))))
         (task (or (arg arguments 'task) ""))
         (tools (let ((t (arg arguments 'tools))) (if (list? t) t '())))
         (session (current-session))
         (child ((service-ref subagent 'start) provider task
                 #:session session #:tools tools))
         (result ((service-ref subagent 'await) child))
         (answer (result-field result 'answer)))
    (make-result 'ok
                 #:canonical-value
                 (list 'subagent-result
                       (list 'child-id (result-field result 'id))
                       (list 'status (result-field result 'status))
                       (list 'answer answer)
                       (list 'unresolved-question (result-field result 'unresolved-question)))
                 ;; The answer is what the model reads.
                 #:content (list (if (string? answer) answer "")))))

(define (subagent-result? x) (and (pair? x) (eq? (car x) 'subagent-result)))
(define (subagent-result-child-id x) (result-field x 'child-id))
(define (subagent-result-status x) (result-field x 'status))
(define (subagent-result-answer x) (result-field x 'answer))
(define (subagent-result-unresolved-question x) (result-field x 'unresolved-question))

(define (subagent-tool-spec subagent)
  "The declaration a model sees: a provider, a task, and optionally the tools it may use."
  (tool-spec
   'subagent
   #:description "Delegate a self-contained task to a child agent and read its answer."
   #:parameters (object (provider string) (task string) (tools list))
   #:execute
   (lambda (arguments signal)
     (subagent-call subagent arguments))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-subagent))
(define (component-version) "0.1.0")

(define (tool-subagent-service subagent)
  (list 'service
        (cons 'call (lambda (arguments) (subagent-call subagent arguments)))))

(define (tool-subagent-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let ((subagent (ctx-ref/unchecked ctx 'eutopia-subagent #f))
        (tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
    (ctx-provide ctx 'eutopia-tool-subagent (tool-subagent-service subagent))
    (when (and tools subagent)
      ((service-ref tools 'add!) 'subagent (subagent-tool-spec subagent)))))
