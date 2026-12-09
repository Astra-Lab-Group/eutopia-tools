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
  (and (wait? x) (vector-ref x 1)))

(define (question-answer x)
  (and (answer? x) (vector-ref x 1)))

;; ---------------------------------------------------------------------------
;; An entry in an answer
;; ---------------------------------------------------------------------------

(define (answer-entry? x)
  (and (pair? x) (eq? (car x) 'entry)))

(define (answer-entry-answers-to entry)
  (let ((p (assq 'answers-to (cdr entry))))
    (and p (cadr p))))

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
          ;; the same call.
          (make-wait (list 'call-id *call-counter*) (list question)))
         ((eq? outcome 'no-answer) (make-failure 'nobody-to-ask))
         (else (make-answer (list (list 'entry (list 'answers-to question)
                                        (list 'selected outcome)))))))))))

(define (answer-later! asked answerer)
  "A waited question still accepts a later answer. Returns a closed answer."
  (when (not (wait? asked))
    (error "ask-user: only a waited question accepts a later answer"))
  (let ((outcome (catch #t answerer (lambda (key . rest) 'timed-out))))
    (cond
     ((eq? outcome 'skipped) (make-skip))
     ((eq? outcome 'timed-out) asked)
     (else (make-answer (list (list 'entry
                                    (list 'answers-to (vector-ref asked 2))
                                    (list 'selected outcome))))))))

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
