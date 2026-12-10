;;; eutopia-tool-credential — the model asks for a credential by name.
;;;
;;; Written from docs/reference/credential.md.
;;;
;;; The model asks; it does not search. A tool that offered search over secrets
;;; would invite the model to read values it has no business seeing, so there is
;;; no listing and no looking around: a name goes in, and either a value or
;;; "none is configured" comes out.
;;;
;;; Values come from the store, resolved per operation. A rotated value reaches
;;; the next operation without a restart and without an edit to configuration.

(define-module (eutopia tool-credential)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (
            component-provides component-version
            tool-credential-effect-body tool-credential-service service-ref
            credential-ask credential-make-store credential-store-set!
            credential? credential-name credential-value credential-missing?
            register-credential-tool!
            ;; keyword forms
            name domain store))

(define (karg args key default)
  (let loop ((r args))
    (cond ((null? r) default)
          ((null? (cdr r)) default)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

(define-syntax name
  (syntax-rules () ((_ v) (list 'name v))))
(define-syntax domain
  (syntax-rules () ((_ v) (list 'domain v))))
(define-syntax store
  (syntax-rules () ((_ v) (list 'store v))))

;; ---------------------------------------------------------------------------
;; The store seam
;; ---------------------------------------------------------------------------

;; A store answers for one domain and one name. The domains are the contract's:
;; `agent` is what a model-facing component may read, `user` is an account the
;; user already holds, and `harness` is the harness's own credentials — which
;; `eutopia-keyring` holds and nothing running on behalf of a model reads.
(define (credential-make-store . entries)
  "A store holding ((domain . name) . value) entries, for a deployment or a test.

   The entries live in a one-element list so that a write can replace them: a
   rotation has to be visible to the next ask, and a bare list cannot be mutated
   in place."
  (list entries))

(define (credential-store-set! store domain name value)
  "Set one value. A rotation is a set, and the next ask sees it."
  (set-car! store (cons (cons (cons domain name) value) (car store)))
  value)

(define (store-lookup store domain name)
  (let ((hit (assoc (cons domain name) (car store))))
    (and hit (cdr hit))))

;; ---------------------------------------------------------------------------
;; Asking
;; ---------------------------------------------------------------------------

(define* (credential-ask name #:key (store #f) (domain 'agent))
  "Ask for the credential called NAME.

   Returns a credential carrying the value, or a missing answer naming what was
   asked for. An unknown name is a result and not an error: the model asked a
   question and gets the answer to it.

   The harness domain is refused here rather than in a configuration: a
   component that runs on behalf of a model has no path to those values."
  (cond
   ((eq? domain 'harness)
    (error "credential: the harness domain is not readable from a model-facing tool"))
   ((not store)
    (list 'credential-missing (cons 'name name) (cons 'domain domain)))
   (else
    (let ((value (store-lookup store domain name)))
      (if value
          (list 'credential (cons 'name name) (cons 'value value) (cons 'domain domain))
          (list 'credential-missing (cons 'name name) (cons 'domain domain)))))))

(define (credential? x)
  (and (pair? x) (eq? (car x) 'credential)))
(define (credential-missing? x)
  (and (pair? x) (eq? (car x) 'credential-missing)))
(define (field-of x key)
  (let ((p (assq key (cdr x))))
    (and p (cdr p))))
(define (credential-name x) (field-of x 'name))
(define (credential-value x) (field-of x 'value))

;; ---------------------------------------------------------------------------
;; The tool
;; ---------------------------------------------------------------------------

(define (register-credential-tool! r . args)
  "Register the credential tool.

   It is named in the composition alongside the tools the model may call: a
   deployment whose model never needs a credential registers no such tool. There
   is no disable switch, because a component that can be switched off is a
   branch every caller has to reason about."
  (let ((store* (karg args #:store #f)))
    (register-tool!
     r 'credential
     (tool-spec
      'credential
      #:description "Ask for a credential by name. There is no search."
      #:parameters (object (name string))
      #:execute
      (lambda (arguments signal)
        (let ((wanted (let ((p (assq 'name arguments))) (and p (cdr p)))))
          (credential-ask wanted #:store store*)))))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-credential))
(define (component-version) "0.1.0")

(define (service-ref service key)
  "The operation KEY of SERVICE; one it does not carry is an error at the call site."
  (let ((p (assq key (cdr service))))
    (if p (cdr p) (error "eutopia-tool-credential: the service has no" key))))

(define (tool-credential-service)
  "What a consumer of this component may call."
  (list 'service
        (cons 'ask credential-ask)
        (cons 'make-store credential-make-store)
        (cons 'store-set! credential-store-set!)
        (cons 'register! register-credential-tool!)))

(define (tool-credential-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (ctx-provide ctx 'eutopia-tool-credential (tool-credential-service)))

