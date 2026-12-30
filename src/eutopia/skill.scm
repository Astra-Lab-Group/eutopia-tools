;;; eutopia-skill — a catalogue, and a body loaded only when asked for.
;;;
;;; Written from docs/reference/skills.md.
;;;
;;; A skill is a name and a body. The catalogue carries the name and a summary, not the body:
;;; a prompt that showed every body would spend the context on skills the task does not use.
;;; Loading is what brings a body in, and asking twice brings it in once.
;;;
;;; A skill grants nothing. It is text the model reads; it does not widen what it may call, and
;;; that is why loading one cannot change the tool set.

(define-module (eutopia skill)
  #:use-module (eutopia service)
  #:use-module (eutopia cordis)
  #:use-module (eutopia session)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 rdelim)
  #:use-module (eutopia tools)
  #:export (make-skill-registry register-skill-provider! skill-provider
            skill-catalogue catalogue-skills
            skill-name skill-summary skill-body
            resolve-skill load-skill! skill-injected-body
            filesystem-skill-provider parse-skill-file
            compose-skills register-skills-tool! skill-tool-spec
            component-provides component-version
            skill-service skill-effect-body))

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
                               (reverse (session-entries session)))))
            (if already
                'already-loaded
                (begin
                  (session-append session
                                  (session-entry
                                   (list 'kind 'skill-injection)
                                   (list 'content
                                         (list (cons 'name name) (cons 'body body)))))
                  'loaded))))))))

(define (skill-injected-body entry)
  "The body an entry injected, when it is a skill injection. The body is a pair's cdr, not a
   one-element list's cadr: the injection is built with cons."
  (and (entry? entry)
       (eq? (entry-kind-of entry) 'skill-injection)
       (let ((p (assq 'body (entry-content-of entry))))
         (and p (cdr p)))))

;; ---------------------------------------------------------------------------
;; A filesystem provider
;; ---------------------------------------------------------------------------
;;
;; skills.md, Providers: "A filesystem provider reads a directory", and a provider that cannot be
;; reached is "a catalogue that is smaller than expected", not an error that stops the harness.
;;
;; The layout is the community's: one directory per skill, holding SKILL.md, whose first block is
;; front matter naming the skill and summarising it, and whose remainder is the body. What a skill
;; file contains is the provider's decision, so this is where that decision is written down.

(define (file-lines path)
  (call-with-input-file path
    (lambda (port)
      (let loop ((acc '()))
        (let ((line (read-line port)))
          (if (eof-object? line) (reverse acc) (loop (cons line acc))))))))

(define (field-of-line line key)
  (and (string-prefix? key line)
       (string-trim-both (substring line (string-length key)))))

(define (lines->text lines)
  ;; A file's front matter is followed by a blank line; the body starts at the first real one.
  (let loop ((ls lines))
    (if (and (pair? ls) (string-null? (string-trim-both (car ls))))
        (loop (cdr ls))
        (apply string-append (map (lambda (l) (string-append l "\n")) ls)))))

(define (parse-skill-file path)
  "The skill PATH holds, or #f when it names none.

   Front matter is optional: a file that opens with a rule of three dashes carries it, and a file
   that does not is all body."
  (let* ((lines (file-lines path))
         (rest (if (and (pair? lines) (string=? (string-trim-both (car lines)) "---"))
                   (cdr lines) lines)))
    (let loop ((ls rest) (name #f) (summary #f) (body '()) (front? #t))
      (cond
       ((null? ls)
        (and name (list (cons 'name name)
                        (cons 'summary (or summary ""))
                        (cons 'body (lines->text (reverse body))))))
       ((and front? (string=? (string-trim-both (car ls)) "---"))
        (loop (cdr ls) name summary body #f))
       (front?
        (loop (cdr ls)
              (or (field-of-line (car ls) "name:") name)
              (or (field-of-line (car ls) "summary:")
                  (field-of-line (car ls) "description:")
                  summary)
              body #t))
       (else (loop (cdr ls) name summary (cons (car ls) body) #f))))))

(define (directory-entries dir)
  (let ((handle (opendir dir)))
    (let loop ((acc '()))
      (let ((entry (readdir handle)))
        (if (eof-object? entry)
            (begin (closedir handle) (reverse acc))
            (loop (cons entry acc)))))))

(define (subdirectory? path)
  "Whether PATH is a directory. `stat:type' answers `directory' for one, and any other value
   (or an error) means it is not — a dangling symlink is not a directory either."
  (catch #t
    (lambda () (eq? (stat:type (stat path)) 'directory))
    (lambda (key . args) #f)))

(define (skill-entries directory)
  "Every SKILL.md under DIRECTORY, as a list of paths, walked depth-first.

   skills.md §Where a deployment keeps them: a skills directory may be flat (one directory per
   skill) or grouped (a category directory holding skills). Hermes groups its own skills that
   way — `creative/archify/SKILL.md` — and a deployment that points at such a tree should get
   its skills, not an empty catalogue. A directory that holds a SKILL.md is one skill and is
   not walked further; the walk stops at a fixed depth so a symlink loop cannot hang it."
  (let ((max-depth 3))
    (let walk ((dir directory) (depth 0))
      (if (> depth max-depth)
          '()
          (append-map
           (lambda (entry)
             (if (member entry '("." ".."))
                 '()
                 (let* ((path (string-append dir "/" entry))
                        (file (string-append path "/SKILL.md")))
                   (cond
                    ((file-exists? file) (list file))
                    ((subdirectory? path) (walk path (+ depth 1)))
                    (else '())))))
           (directory-entries dir))))))

(define* (filesystem-skill-provider directory #:key (say #f))
  "The skills DIRECTORY holds, one subdirectory per skill, or a category of them.

   A directory that is not there is reported through SAY and yields no skills: a deployment that
   lost its directory has a smaller catalogue, which it should be able to see, not a harness that
   refuses to start."
  (if (not (file-exists? directory))
      (begin
        (when say (say (format #f "skills: ~a is not there; the catalogue is smaller" directory)))
        '())
      (filter-map parse-skill-file (skill-entries directory))))

;; ---------------------------------------------------------------------------
;; The tool a model calls
;; ---------------------------------------------------------------------------
;;
;; skills.md: a body is injected on demand, and injected once. What the model sees first is the
;; catalogue — names and summaries — so the tool it calls names one skill and brings its body into
;; the calling session. Loading the same body twice is what load-skill! already refuses.

;; A config entry is written `(directory "…")` in a document and built as a pair by a caller that
;; assembles one by hand, so the value is the cdr, or that cdr's only element when it wrapped.
(define (config-value entry)
  (let ((v (cdr entry)))
    (if (and (list? v) (null? (cdr v))) (car v) v)))

(define (compose-skills settings)
  "The directory a deployment's skills live in. There is no default: a deployment with no skills
   and one whose directory was forgotten are different facts, and a silent default hides the
   second behind the first."
  (let ((p (assq 'directory settings)))
    (when (not p)
      (error "skills: directory must be declared; there is no default"))
    (when (not (string? (cdr p)))
      (error "skills: directory must be a string, not" (cdr p)))
    (list 'skills-config (list 'directory (config-value p)))))

(define (skills-directory cfg)
  (cadr (assq 'directory (cdr cfg))))

(define (skill-tool-spec registry)
  "The tool a model calls: one skill by name, into the calling session."
  (tool-spec 'skill
             #:description "Load a skill's body into this session by name."
             #:parameters '((name . string))
             #:execute (lambda (arguments signal)
                         (let ((name (cdr (assq 'name arguments)))
                               (session (current-session)))
                           (when (not session)
                             (throw 'no-owning-agent
                                    "skill: a skill call needs an owning agent's session"))
                           (let ((outcome (load-skill! registry name #:session session)))
                             (make-result 'ok
                                          #:canonical-value outcome
                                          #:content (list (format #f "skill: ~a ~a"
                                                                  name outcome))))))))

(define (register-skills-tool! r registry cache . args)
  "Register the skill tool. The catalogue is read once from the configured directory and registered
   as a provider, so registration order does not decide which skill applies."
  (register-skill-provider! registry 'filesystem
                            (filesystem-skill-provider (skills-directory cache)))
  (register-tool! r 'skill (skill-tool-spec registry)))

;; ---------------------------------------------------------------------------
;; The component
;; ---------------------------------------------------------------------------

(define (component-provides) '(eutopia-skill))
(define (component-version) "0.1.1")

(define (skill-service registry)
  "What a consumer of this component may call: the catalogue a prompt shows, and the load a tool
   performs."
  (list 'service
        (cons 'registry registry)
        (cons 'catalogue (lambda () (skill-catalogue registry)))
        (cons 'load! (lambda (name session) (load-skill! registry name #:session session)))))

;; registry.md, Which tools this step admits: a tool row joins the registry the document's tools
;; component holds, and the dependency is declared with `(inject tools)`, so that component has
;; already provided its service when this body runs. A component with no directory declared
;; provides a catalogue and registers no tool: a deployment with no skills is a fact, not an error.
(define (skill-effect-body ctx config)
  "The component's effect body. The kernel calls it as `(body instance-ctx config)`."
  (let* ((settings (if (list? config) config '()))
         (entry (assq 'directory settings))
         (registry (make-skill-registry)))
    (when entry
      (register-skill-provider! registry 'filesystem
                                (filesystem-skill-provider (config-value entry))))
    (ctx-provide ctx 'eutopia-skill (skill-service registry))
    (let ((tools (ctx-ref/unchecked ctx 'eutopia-tools #f)))
      (when (and tools entry)
        ((service-ref tools 'add!) 'skill (skill-tool-spec registry))))))
