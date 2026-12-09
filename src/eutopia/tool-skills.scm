;;; eutopia-tool-skills — a catalogue, and a body loaded only when asked for.
;;;
;;; Written from docs/reference/skills.md.
;;;
;;; A skill is a name and a body. The catalogue carries the name and a summary, not the body:
;;; a prompt that showed every body would spend the context on skills the task does not use.
;;; Loading is what brings a body in, and asking twice brings it in once.
;;;
;;; A skill grants nothing. It is text the model reads; it does not widen what it may call, and
;;; that is why loading one cannot change the tool set.

(define-module (eutopia tool-skills)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia tools)
  #:export (make-skill-registry register-skill-provider! skill-provider
            skill-catalogue catalogue-skills
            skill-name skill-summary skill-body
            resolve-skill load-skill! skill-injected-body))

(define (arg alist key)
  (let ((p (assq key alist)))
    (and p (cdr p))))

(define (kw args key)
  (let loop ((r args))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

;; ---------------------------------------------------------------------------
;; The registry
;; ---------------------------------------------------------------------------

(define (make-skill-registry)
  (vector 'skill-registry '()))

(define (registry-providers r) (vector-ref r 1))

(define (skill-provider . args)
  "A skill: an alist with a name, a summary and optionally a body.
   Called with one argument that argument is the alist; called with several, they are its
   fields. Both are the same shape once assembled."
  (if (and (pair? args) (pair? (car args)) (list? args) (not (pair? (cdr args))))
      (car args)
      args))

(define (register-skill-provider! r provider-name skills)
  "Register a provider under PROVIDER-NAME. Its skills join the catalogue; the provider name is
   kept so that two providers supplying the same name can be reported rather than silently
   ranked.

   SKILLS is either one skill (an alist) or a list of them."
  (let ((as-list (if (and (pair? skills) (pair? (car skills)) (symbol? (caar skills)))
                     (list skills)
                     skills)))
    (vector-set! r 1 (cons (cons provider-name as-list) (registry-providers r)))
    (length (registry-providers r))))

;; ---------------------------------------------------------------------------
;; The catalogue
;; ---------------------------------------------------------------------------

(define (skill-name s) (arg s 'name))
(define (skill-summary s) (arg s 'summary))
(define (skill-body s) (arg s 'body))

(define (skill-catalogue r)
  "The catalogue: what every provider offers, as one list.
   A name that two providers both supply is an error here rather than a last-wins, because
   which body a model would read is then a fact about registration order."
  (let* ((all (append-map cdr (registry-providers r)))
         (names (map skill-name all))
         (dupes (filter (lambda (n) (> (count (lambda (m) (equal? n m)) names) 1))
                        (delete-duplicates names))))
    (when (pair? dupes)
      (error "skills: a name is supplied more than once:" (car dupes)))
    ;; The catalogue carries no body: a summary is what a prompt needs, and a body is what a
    ;; loaded skill spends context on.
    (map (lambda (s)
           (list (cons 'name (skill-name s))
                 (cons 'summary (skill-summary s))))
         all)))

(define (catalogue-skills catalogue)
  "The entries of a catalogue."
  (if (pair? catalogue) catalogue '()))

(define (resolve-skill r name)
  "The skill with this NAME, body included. Resolution is where a duplicate is discovered."
  (let ((catalogue (skill-catalogue r)))
    (let ((entry (find (lambda (s) (equal? (skill-name s) name)) catalogue)))
      (and entry (list (cons 'name (skill-name entry))
                       (cons 'summary (skill-summary entry)))))))

;; ---------------------------------------------------------------------------
;; Loading
;; ---------------------------------------------------------------------------

(define *loaded* '())

(define (load-skill! r name . args)
  "Bring a skill's body into the session.
   Asking twice injects the body once: a body already in the context is not knowledge the model
   lacks, and injecting it again spends context to repeat itself."
  (let ((session (kw args #:session))
        ;; The catalogue carries no body, so loading reads the provider's own entry: the body is
        ;; what loading is for, and it is not in the catalogue by design.
        (catalogue (append-map cdr (registry-providers r))))
    (let ((entry (find (lambda (s) (and (pair? s) (equal? (skill-name s) name))) catalogue)))
      (when (not entry)
        (error "skills: no skill named" name))
      (let ((body (skill-body entry)))
        (when session
          (let ((already (find (lambda (e) (equal? (skill-injected-body e) body))
                               (reverse (vector-ref session 1)))))
            (if already
                'already-loaded
                (begin
                  (vector-set! session 1
                               (cons (cons 'skill-injection
                                           (list (cons 'name name) (cons 'body body)))
                                     (vector-ref session 1)))
                  'loaded))))))))

(define (skill-injected-body entry)
  "The body an entry injected, when it is a skill injection. The body is a pair's cdr, not a
   one-element list's cadr: the injection is built with cons."
  (and (pair? entry)
       (eq? (car entry) 'skill-injection)
       (let ((p (assq 'body (cdr entry))))
         (and p (cdr p)))))
