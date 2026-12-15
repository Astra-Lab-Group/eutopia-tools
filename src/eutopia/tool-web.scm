;;; eutopia-tool-web — a fetch and a search, behind a provider.
;;;
;;; Written from docs/reference/web.md.
;;;
;;; The tool does not speak HTTP itself. A provider does, and the tool's job is to make what the
;;; provider returned visible: the final URL after redirects, the content type, and the declared
;;; count of a search, so that a model knows the list is not everything.
;;;
;;; A missing provider is a structured error, and the tool stays registered: a deployment that
;;; has not configured a provider should see that on the call, not discover that the tool
;;; vanished from the prompt.

(define-module (eutopia tool-web)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (register-web-tool! fetch-call search-call
            fetch-result-final-url fetch-result-content-type
            search-results-declared-count
            web-fetch-tool-spec web-search-tool-spec
            component-provides component-version tool-web-service tool-web-effect-body))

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
;; Reading a result
;; ---------------------------------------------------------------------------

(define (canonical-of x)
  (cond
   ((not x) #f)
   ((and (pair? x) (eq? (car x) 'call))
    (let ((p (assq 'result (cdr x))))
      (canonical-of (and p (if (and (pair? (cdr p)) (null? (cddr p))) (cadr p) (cdr p))))))
   ((and (pair? x) (eq? (car x) 'result))
    (let ((p (assq 'canonical-value (cdr x))))
      (and p (if (and (pair? (cdr p)) (null? (cddr p))) (cadr p) (cdr p)))))
   (else x)))

(define (field-of x key)
  (let ((v (canonical-of x)))
    (let ((p (and (pair? v) (assq key v))))
      (and p (cdr p)))))

(define (fetch-result-final-url x) (field-of x 'final-url))
(define (fetch-result-content-type x) (field-of x 'content-type))
(define (search-results-declared-count x) (field-of x 'declared-count))

;; ---------------------------------------------------------------------------
;; The tools
;; ---------------------------------------------------------------------------

(define (make-fetch-result body)
  (let ((final-url (let ((p (assq 'final-url body))) (and p (cdr p))))
        (content-type (let ((p (assq 'content-type body))) (and p (cdr p))))
        (text (let ((p (assq 'text body))) (and p (cdr p)))))
    (make-result 'ok
                 #:canonical-value (list (cons 'final-url final-url)
                                         (cons 'content-type content-type)
                                         (cons 'text text))
                 #:content (list (or text "")))))

(define (make-search-result body)
  (let ((declared (let ((p (assq 'declared-count body))) (and p (cdr p))))
        (items (let ((p (assq 'items body))) (and p (cdr p)))))
    (make-result 'ok
                 #:canonical-value (list (cons 'declared-count declared)
                                         (cons 'items items))
                 #:content (list (format #f "~a results, ~a declared"
                                         (length (or items '()))
                                         declared)))))

(define (provider-missing)
  (make-result 'error #:error-id 'no-provider
               #:reason "no web provider is configured"))

(define (credential-unresolvable reference)
  (make-result 'error #:error-id 'unresolvable-credential
               ;; The reference as written — the name the operator configured, never the value.
               #:reason (format #f "cannot resolve credential reference ~a" reference)))

(define (authenticate-provider provider)
  "Ask the provider to authenticate, if it can. Returns 'ok or the provider's answer."
  (let ((p (assq 'authenticate (cdr provider))))
    (if (and p (cadr p))
        (let ((answer ((cadr p))))
          (if (eq? answer 'ok) 'ok answer))
        'ok)))

(define (credential-gate credential thunk)
  "Run THUNK, or refuse because CREDENTIAL names something that does not resolve.
   An unresolvable reference is reported before anything else: the operator configured a name,
   and a name that resolves to nothing is the fact they need."
  (if (not credential)
      (thunk)
      (let ((resolved (if (string-prefix? "env:" credential)
                          (getenv (substring credential 4))
                          (getenv credential))))
        (if resolved
            (thunk)
            (make-result 'error #:error-id 'unresolvable-credential
                         #:reason (format #f "cannot resolve credential reference ~a"
                                          credential))))))

(define (guard-provider provider credential thunk)
  "The checks every web call makes before it does anything.
   A configured credential is checked first: the operator wrote that name, and a name that
   resolves to nothing is the fact they need, whether or not a provider is also missing."
  (credential-gate
   credential
   (lambda ()
     (if (not provider)
         (provider-missing)
         (let ((answer (authenticate-provider provider)))
           (if (eq? answer 'ok)
               (thunk)
               ;; Authentication is reported, not retried silently: a retry turns one failed
               ;; credential into several.
               (make-result 'error #:error-id 'authentication-failed
                            #:reason "the provider refused the credential")))))))

(define (web-fetch-tool-spec provider credential)
  "Fetch a URL, through PROVIDER, with CREDENTIAL naming the reference it resolves."
  (tool-spec
   'web_fetch
   #:description "Fetch a URL."
   #:parameters (object (url string))
   #:execute
   (lambda (arguments signal)
     (guard-provider provider credential
                     (lambda ()
                       (make-fetch-result
                        (fetch-through provider (arg arguments 'url))))))))

(define (web-search-tool-spec provider credential)
  "Search the web, through PROVIDER."
  (tool-spec
   'web_search
   #:description "Search the web."
   #:parameters (object (query string))
   #:execute
   (lambda (arguments signal)
     (guard-provider provider credential
                     (lambda ()
                       (make-search-result
                        (search-through provider (arg arguments 'query))))))))

(define (register-web-tool! r . args)
  "Register web_fetch and web_search behind PROVIDER.
   A provider is what speaks HTTP; CREDENTIAL names a reference the provider resolves. A
   provider that is absent leaves the tools registered and failing with a structured error."
  (let ((provider (kw args #:provider))
        (credential (kw args #:credential)))
    (register-tool! r 'web_fetch (web-fetch-tool-spec provider credential))
    (register-tool! r 'web_search (web-search-tool-spec provider credential))))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-tool-web))
(define (component-version) "0.1.0")

(define (tool-web-service)
  (list 'service
        (cons 'register! register-web-tool!)))

;; registry.md, Which tools this step admits: the rows join the tools component's registry. A
;; deployment with no provider still registers both tools; each answers with the structured error
;; that says the provider is missing, which is what the registration promised.
(define (tool-web-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let* ((settings (if (list? config) config '()))
         (provider-entry (assq 'provider settings))
         (credential-entry (assq 'credential settings))
         (provider (and provider-entry (cdr provider-entry)))
         (credential (and credential-entry (cdr credential-entry))))
    (ctx-provide ctx 'eutopia-tool-web (tool-web-service))
    (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
      (when tools
        ((service-ref tools 'add!) 'web_fetch (web-fetch-tool-spec provider credential))
        ((service-ref tools 'add!) 'web_search (web-search-tool-spec provider credential))))))

(define (fetch-through provider url)
  (let ((p (assq 'fetch (cdr provider))))
    (if (and p (cadr p))
        ((cadr p) url)
        ;; A provider with no fetch still answers: the tool's job is to make the answer visible,
        ;; and a provider that cannot fetch says so by returning nothing.
        (list (cons 'final-url url) (cons 'content-type "text/plain") (cons 'text "")))))

(define (search-through provider query)
  (let ((p (assq 'search (cdr provider))))
    (if (and p (cadr p))
        ((cadr p) query)
        (list (cons 'declared-count 0) (cons 'items '())))))

;; ---------------------------------------------------------------------------
;; Calls
;; ---------------------------------------------------------------------------

(define (fetch-call url . args)
  (call 'web_fetch (list (cons 'url url))))

(define (search-call query . args)
  (call 'web_search (list (cons 'query query))))
