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
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 format)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 regex)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (eutopia tools)
  #:export (register-web-tool! fetch-call search-call
            fetch-result-final-url fetch-result-content-type
            search-results-declared-count
            web-fetch-tool-spec web-search-tool-spec
            register-web-provider! web-provider builtin-web-provider provider-for
            content-type-name
            component-provides component-config component-version
            tool-web-service tool-web-effect-body))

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
;; The provider seam
;; ---------------------------------------------------------------------------

;; web.md §Two tools, one provider seam: "A provider is a value of `config`, not a component."
;; A document is read as data — the loader does `(read port)` — so a procedure written into
;; the instance document comes back as a list and applying it fails: a document can name a
;; provider but cannot carry one. The registry is what the name resolves through, the same
;; arrangement the model layer has for formats (model.md §Providers): a module supplies the
;; provider, the document names it, and this component adapts the two.
;;
;; A module registers its provider as it loads — `(register-web-provider! 'mine ...)` at the
;; top level — and a deployment loads that module by naming it in its profile, which is how a
;; profile's own module reaches the load path in the first place (composition.md §Profiles).

(define default-providers '())
(define current-providers (make-parameter default-providers))

(define (register-web-provider! name provider)
  "Register PROVIDER under NAME: a document may then write NAME as its `provider`.

   PROVIDER is the shape web.md describes — an alist carrying `name`, `fetch`, `search` and
   an optional `authenticate`. The registration is a name, never the procedure: a name is
   what survives being written down and read back."
  (current-providers (cons (list name provider) (current-providers)))
  (list 'registered name))

(define (provider-name value)
  "VALUE as a provider's name: the symbol a document wrote, or the string the wire carried."
  (cond ((symbol? value) value)
        ((string? value) (string->symbol value))
        (else #f)))

(define (web-provider name)
  "The provider registered under NAME, or #f when no module registered one under it."
  (let ((key (provider-name name)))
    (and key
         (let ((row (assoc key (current-providers))))
           (and row (cadr row))))))

;; ---------------------------------------------------------------------------
;; The built-in provider
;; ---------------------------------------------------------------------------

;; web.md §Scope says this repository does not define any provider — a provider is a module —
;; and yet a deployment that configures none got two tools that were registered and always
;; failed (eutopia#83). This is the fallback for that case, and only that case: it fetches
;; over HTTP and it has no search backend, so a search answers an empty list with a declared
;; count of zero rather than failing. A deployment that wants either done differently
;; registers a provider of its own under a name and writes that name into the document.

(define *script-or-style*
  (make-regexp "<(script|style)[^>]*>.*?</\\1[ \t]*>" regexp/icase))
(define *break*
  (make-regexp "</(p|div|li|h[1-6]|tr|section|article|header|footer|blockquote)[ \t]*>|<br[ \t]*/?[ \t]*>"
               regexp/icase))
(define *tag* (make-regexp "<[^>]*>"))
(define *entities*
  (list (list (make-regexp "&nbsp;" regexp/icase) " ")
        (list (make-regexp "&lt;" regexp/icase) "<")
        (list (make-regexp "&gt;" regexp/icase) ">")
        (list (make-regexp "&quot;" regexp/icase) "\"")
        (list (make-regexp "&#39;|&apos;" regexp/icase) "'")
        ;; Last: decoding `&amp;` first would turn `&amp;lt;` into `<`.
        (list (make-regexp "&amp;" regexp/icase) "&")))

(define (html->text html)
  "HTML as the text a model reads (web.md §What a fetch returns): no script, no style, no
   markup, and the entities a reader would otherwise see written out as `&amp;`."
  (let* ((no-blocks (regexp-substitute/global #f *script-or-style* html 'pre 'post))
         (with-breaks (regexp-substitute/global #f *break* no-blocks 'pre "\n" 'post))
         (plain (regexp-substitute/global #f *tag* with-breaks 'pre 'post)))
    (string-trim-both
     (fold (lambda (pair text)
             (regexp-substitute/global #f (car pair) text 'pre (cadr pair) 'post))
           plain *entities*))))

(define (resolve-location base location)
  "LOCATION as an absolute URL, resolved against BASE. A document that redirects to a path
   without its host would otherwise be fetched as a relative URL and refused."
  (let ((uri (string->uri base)))
    (define (same-origin path)
      (string-append (uri-scheme uri) "://" (uri-host uri)
                     (if (uri-port uri) (string-append ":" (number->string (uri-port uri))) "")
                     path))
    (cond ((string-prefix? "http://" location) location)
          ((string-prefix? "https://" location) location)
          ((string-prefix? "//" location)
           (string-append (if (string-prefix? "https:" base) "https:" "http:") location))
          ((string-prefix? "/" location) (same-origin location))
          (else
           (let ((path (uri-path uri)))
             (same-origin (string-append (substring path 0 (1+ (or (string-index-right path #\/) 0)))
                                         location)))))))

(define (response-text response port)
  "PORT's text, decoded as its header says and as UTF-8 when it says nothing.

   RFC 2616 gives a `text/*` body with no `charset` a default of ISO-8859-1, which is what
   turns a UTF-8 page into mojibake before anyone reads it. A server that does state a
   charset is believed; one that does not is read as UTF-8, which is what servers that omit
   it almost always mean."
  (let* ((type (response-content-type response))
         (charset (and (pair? type) (assq-ref (cdr type) 'charset))))
    (catch #t (lambda () (set-port-encoding! port (or charset "utf-8"))) (lambda _ #f))
    (read-string port)))

(define (content-type-name type)
  "The content type's name as text, or #f.
   guile's response-content-type answers a symbol (text/html) in a list, not a string,
   and the prefix test a caller makes on the name needs text.  A name already written as
   text passes through."
  (cond ((string? type) type)
        ((and (pair? type) (car type))
         (let ((name (car type)))
           (if (string? name) name (symbol->string name))))
        (else #f)))

(define (builtin-fetch url)
  "Fetch URL over HTTP and answer the three parts a fetch returns (web.md §What a fetch
   returns): the text, the final URL after redirects, and the content type. A page that is
   not HTML comes back as it is; a request that fails says so in the text rather than
   raising, because the tool's contract is a result."
  (let loop ((url url) (hops 5))
    (call-with-values
        (lambda ()
          (catch #t
            (lambda () (http-get url #:streaming? #t))
            (lambda _ (values #f #f))))
      (lambda (response port)
        (define (answer type text)
          (list (cons 'final-url url) (cons 'content-type type) (cons 'text text)))
        (if (not response)
            (answer "text/plain" (format #f "the request to ~a failed" url))
            (let ((code (response-code response)))
              (cond
               ((and (memq code '(301 302 303 307 308)) (positive? hops))
                (let ((to (begin (when port (close-port port))
                                (response-location response))))
                  (if to
                      (loop (resolve-location url (uri->string to)) (1- hops))
                      (answer "text/plain" (format #f "HTTP ~a without a Location" code)))))
               ((= code 200)
                (let* ((type (response-content-type response))
                       (name (content-type-name type))
                       (text (if port (response-text response port) "")))
                  (answer (or name "application/octet-stream")
                          (if (and name (string-prefix? "text/" name))
                              (html->text text)
                              text))))
               (else
                (when port (close-port port))
                (answer "text/plain" (format #f "HTTP ~a" code))))))))))

(define (builtin-search query)
  "An empty answer with a declared count of zero (web.md §What a search returns).

   This provider has no search backend, and saying so as an empty list is the honest shape:
   `declared-count` is zero, so nothing here claims to be a sample of the web."
  (list (cons 'declared-count 0) (cons 'items '())))

;; The provider a deployment gets when its document names none.
(define builtin-web-provider
  (list 'provider
        (list 'name 'builtin)
        (list 'authenticate #f)
        (list 'fetch builtin-fetch)
        (list 'search builtin-search)))

;; A name the document wrote that no module registered: every call refuses, and the refusal
;; names the name — a configuration mistake has to be visible as one, and silently fetching
;; with the built-in instead would hide it.
(define (unknown-provider name)
  (let ((refuse (lambda (ignored)
                  (make-result 'error
                               #:error-id 'unknown-provider
                               #:reason (format #f "no web provider is registered under ~a"
                                                (provider-name name))))))
    (list 'provider
          (list 'name (provider-name name))
          (list 'authenticate #f)
          (list 'fetch refuse)
          (list 'search refuse))))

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
                       ;; A provider that answers with a failure — the name the document
                       ;; wrote was not registered, say — keeps it: wrapping that in a
                       ;; fetch result would report `ok` with empty text, which is how a
                       ;; refusal becomes a silent success.
                       (let ((answer (fetch-through provider (arg arguments 'url))))
                         (if (and (pair? answer) (eq? (car answer) 'result))
                             answer
                             (make-fetch-result answer))))))))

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
                       (let ((answer (search-through provider (arg arguments 'query))))
                         (if (and (pair? answer) (eq? (car answer) 'result))
                             answer
                             (make-search-result answer))))))))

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
(define (component-config)
  "What this component's configuration fields are (configuration.md §What a field accepts).

   `provider` is the name a document writes, not a procedure: a document is read as data, so
   the name is what can travel, and it resolves through `register-web-provider!`. `credential`
   names a reference the provider resolves, never a value."
  '((provider ((type text)))
    (credential ((type credential)))))
(define (component-version) "0.1.2")

(define (tool-web-service)
  (list 'service
        (cons 'register! register-web-tool!)))

;; registry.md, Which tools this step admits: the rows join the tools component's registry. A
;; deployment with no provider still registers both tools; each answers with the structured error
;; that says the provider is missing, which is what the registration promised.
(define (provider-for settings)
  "The provider SETTINGS names, resolved.

   No `provider` entry means the deployment chose nothing, and the built-in one answers for it
   (web.md §The built-in provider): a document that configured nothing gets a web that works
   rather than two tools that are registered and always fail (eutopia#83). An entry that names
   nothing is the absence the caller asked for, and stays an error. A name no module registered
   refuses, and the refusal names it — a configuration mistake has to be visible as one."
  (let ((entry (assq 'provider settings)))
    (cond ((not entry) builtin-web-provider)
          ((not (cdr entry)) #f)
          ((web-provider (cdr entry)))
          (else (unknown-provider (cdr entry))))))

(define (tool-web-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let* ((settings (if (list? config) config '()))
         (credential-entry (assq 'credential settings))
         (credential (and credential-entry (cdr credential-entry)))
         (provider (provider-for settings)))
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
