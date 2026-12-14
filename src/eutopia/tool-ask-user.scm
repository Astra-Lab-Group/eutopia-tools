;;; eutopia-tool-ask-user — a question the model asks a human mid-task.
;;;
;;; Written from docs/reference/ask-user.md.
;;;
;;; A question has no notion of permission. Its answer is information; nothing proceeds or stops
;;; because of it. A question and an approval are separate components, and an approval is not
;;; expressed as a question.

(define-module (eutopia tool-ask-user)
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (eutopia session)
  #:export (ask-once
            answer? skip? wait? failure?
            question-closed? answer-later!
            answer-entry? answer-entry-answers-to
            question-call question-answer
            ;; the answerers a surface provides
            answerer-that-answers answerer-that-skips
            answerer-that-times-out no-answerer))

(define (karg args key default)
  (let loop ((rest args))
    (cond ((null? rest) default)
          ((eq? (car rest) key) (and (pair? (cdr rest)) (cadr rest)))
          (else (loop (cdr rest))))))

;; ---------------------------------------------------------------------------
;; Four answers, and they are not interchangeable
;; ---------------------------------------------------------------------------

;; An answer: the human answered.
(define (make-answer entries)
  (vector 'answer entries #f))

;; A skip: this question was not answered. Continue without it, do not ask again. It is not
;; consent, and it is not the same thing as a wait.
(define (make-skip)
  (vector 'skip #f #f))

;; A wait: no answer arrived before the deadline, and one may still arrive. The call stays open.
(define (make-wait call-id questions)
  (vector 'wait call-id questions))

;; A failure: there is nobody to ask.
(define (make-failure reason)
  (vector 'failure reason #f))

(define (answer? x) (and (vector? x) (eq? (vector-ref x 0) 'answer)))
(define (skip? x) (and (vector? x) (eq? (vector-ref x 0) 'skip)))
(define (wait? x) (and (vector? x) (eq? (vector-ref x 0) 'wait)))
(define (failure? x) (and (vector? x) (eq? (vector-ref x 0) 'failure)))

(define (question-closed? x)
  "A skipped or failed question is finished with; a waited one is open."
  (cond ((wait? x) #f)
        ((answer? x) #t)
        (else #t)))

(define (question-call x)
  "The call a waited question belongs to, as a call value.
   A caller asks whether that call has settled; an id would be a number with no answer to that."
  (and (wait? x)
       (list 'call
             (list 'name 'ask-user)
             (list 'arguments '())
             (list 'result #f)
             (list 'id (vector-ref x 1)))))

(define (question-answer x)
  "What the human selected. A caller asking this wants the answer, not the envelope it came in."
  (and (answer? x)
       (let ((entries (vector-ref x 1)))
         (and (pair? entries)
              (let* ((entry (car entries))
                     (p (if (and (pair? entry) (eq? (car entry) 'entry))
                            (assq 'selected (cdr entry))
                            (assq 'selected entry))))
                (and p (let ((v (cdr p)))
                         (if (and (pair? v) (null? (cdr v))) (car v) v))))))))

;; ---------------------------------------------------------------------------
;; An entry in an answer
;; ---------------------------------------------------------------------------

(define (answer-entry? x)
  "Whether an entry is an answer. The two record-keeping spellings are both answer entries:
   `entry` is what an answer carries for one question, `answer-entry` is what a session records
   when a waited question is later answered."
  ;; An answer carries `entry` as a field of its own value; a session records `answer-entry`
  ;; as the kind of an entry. Both are answers to a question, and a reader must recognise
  ;; either without the caller saying which one it holds.
  (or (and (entry? x) (eq? (entry-kind-of x) 'answer-entry))
      (and (pair? x) (memq (car x) '(entry answer-entry)))))

(define (answer-entry-answers-to entry)
  "The call an answer entry answers. The field is a pair, so its value is the cdr."
  (let ((p (assq 'answers-to (if (entry? entry)
                                  (entry-content-of entry)
                                  (cdr entry)))))
    (and p (cdr p))))

;; ---------------------------------------------------------------------------
;; Asking
;; ---------------------------------------------------------------------------

(define *call-counter* 0)

(define (ask-once answerer . args)
  "Ask ANSOWERER once. The answerer is the surface: it answers, skips, times out, or is absent.
   The four outcomes come back distinct, because a caller that cannot tell them apart reads a
   timeout as consent."
  (let ((session (karg args #:session #f))
        (question (karg args #:question "?")))
    ;; A choice list is the model's proposal and the human is not bound by it, so it is not
    ;; enforced here: free text is always accepted alongside it.
    (set! *call-counter* (+ *call-counter* 1))
    (cond
     ((not answerer)
      (make-failure 'nobody-to-ask))
     (else
      (let ((outcome (catch #t answerer (lambda (key . rest) 'timed-out))))
        (cond
         ((eq? outcome 'skipped) (make-skip))
         ((eq? outcome 'timed-out)
          ;; A wait carries the id of the call and the questions, so a later answer can reach
          ;; the same call. The wait is recorded as an entry: a later answer is a second one.
          (let ((w (make-wait *call-counter* (list question))))
            (when session
              (session-append session
                              (session-entry
                               (list 'kind 'wait-entry)
                               (list 'content (list (cons 'call-id (vector-ref w 1)))))))
            w))
         ((eq? outcome 'no-answer) (make-failure 'nobody-to-ask))
         (else (make-answer (list (list 'entry
                                        (cons 'answers-to *call-counter*)
                                        (cons 'selected outcome)))))))))))

(define (arg args key)
  (let loop ((r args))
    (cond ((null? r) #f)
          ((null? (cdr r)) #f)
          ((eq? (car r) key) (cadr r))
          (else (loop (cddr r))))))

(define (answer-later! asked answerer . args)
  "A waited question still accepts a later answer.
   The waited value becomes the answer: the caller holds that value, and a question that is open
   must be the thing an answer arrives through. The session, when one is given, records the wait
   and then the answer, so the two are two entries."
  (when (not (wait? asked))
    (error "ask-user: only a waited question accepts a later answer"))
  (let* ((session (arg args #:session))
         (outcome (catch #t answerer (lambda (key . rest) 'timed-out)))
         (answer (cond
                  ((eq? outcome 'skipped) (make-skip))
                  ((eq? outcome 'timed-out) asked)
                  (else (make-answer
                         (list (list 'entry
                                     (cons 'answers-to (vector-ref asked 1))
                                     (cons 'selected outcome))))))))
    ;; A wait is one entry in the record, and the answer that closes it is another: a later
    ;; reader can see that the question was open and then closed.
    (when session
      (session-append session
                      (session-entry
                       (list 'kind 'answer-entry)
                       (list 'content (list (cons 'answers-to (vector-ref asked 1)))))))
    (vector-set! asked 0 'answer)
    (vector-set! asked 1 (and (answer? answer) (vector-ref answer 1)))
    asked))

;; ---------------------------------------------------------------------------
;; Answerers a surface provides
;; ---------------------------------------------------------------------------

(define (answerer-that-answers value)
  (lambda () value))

(define (answerer-that-skips)
  (lambda () 'skipped))

(define (answerer-that-times-out)
  (lambda () 'timed-out))

(define (no-answerer)
  #f)
