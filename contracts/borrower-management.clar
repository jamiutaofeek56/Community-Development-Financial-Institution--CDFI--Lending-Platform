;; Community Development Financial Institution - Borrower Management Contract
;; Handles borrower registration, qualification, and profile management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-BORROWER-NOT-FOUND (err u101))
(define-constant ERR-BORROWER-EXISTS (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-INSUFFICIENT-INCOME (err u104))
(define-constant ERR-POOR-CREDIT (err u105))

;; Minimum qualification thresholds
(define-constant MIN-INCOME u20000)
(define-constant MIN-CREDIT-SCORE u500)

;; Data Variables
(define-data-var next-borrower-id uint u1)
(define-data-var total-borrowers uint u0)

;; Data Maps
(define-map borrowers
  { borrower-id: uint }
  {
    principal: principal,
    income: uint,
    credit-score: uint,
    employment-status: (string-ascii 20),
    application-date: uint,
    status: (string-ascii 20),
    counseling-sessions: uint,
    last-updated: uint
  }
)

(define-map borrower-by-principal
  { principal: principal }
  { borrower-id: uint }
)

(define-map counseling-records
  { borrower-id: uint, session-id: uint }
  {
    session-date: uint,
    counselor: principal,
    topics: (string-ascii 100),
    outcome: (string-ascii 50),
    next-session: uint
  }
)

(define-map borrower-session-count
  { borrower-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-borrower (borrower-id uint))
  (map-get? borrowers { borrower-id: borrower-id })
)

(define-read-only (get-borrower-by-principal (borrower-principal principal))
  (match (map-get? borrower-by-principal { principal: borrower-principal })
    borrower-data (get-borrower (get borrower-id borrower-data))
    none
  )
)

(define-read-only (get-total-borrowers)
  (var-get total-borrowers)
)

(define-read-only (get-next-borrower-id)
  (var-get next-borrower-id)
)

(define-read-only (is-qualified (income uint) (credit-score uint))
  (and
    (>= income MIN-INCOME)
    (>= credit-score MIN-CREDIT-SCORE)
  )
)

(define-read-only (get-counseling-record (borrower-id uint) (session-id uint))
  (map-get? counseling-records { borrower-id: borrower-id, session-id: session-id })
)

(define-read-only (get-borrower-session-count (borrower-id uint))
  (default-to u0
    (get count (map-get? borrower-session-count { borrower-id: borrower-id }))
  )
)

;; Public functions

(define-public (register-borrower (income uint) (credit-score uint) (employment-status (string-ascii 20)))
  (let
    (
      (borrower-id (var-get next-borrower-id))
      (current-block block-height)
      (qualification-status (if (is-qualified income credit-score) "qualified" "under-review"))
    )
    ;; Validate inputs
    (asserts! (> income u0) ERR-INVALID-INPUT)
    (asserts! (> credit-score u0) ERR-INVALID-INPUT)
    (asserts! (> (len employment-status) u0) ERR-INVALID-INPUT)

    ;; Check if borrower already exists
    (asserts! (is-none (map-get? borrower-by-principal { principal: tx-sender })) ERR-BORROWER-EXISTS)

    ;; Create borrower record
    (map-set borrowers
      { borrower-id: borrower-id }
      {
        principal: tx-sender,
        income: income,
        credit-score: credit-score,
        employment-status: employment-status,
        application-date: current-block,
        status: qualification-status,
        counseling-sessions: u0,
        last-updated: current-block
      }
    )

    ;; Create principal mapping
    (map-set borrower-by-principal
      { principal: tx-sender }
      { borrower-id: borrower-id }
    )

    ;; Initialize session count
    (map-set borrower-session-count
      { borrower-id: borrower-id }
      { count: u0 }
    )

    ;; Update counters
    (var-set next-borrower-id (+ borrower-id u1))
    (var-set total-borrowers (+ (var-get total-borrowers) u1))

    (ok borrower-id)
  )
)

(define-public (update-borrower-status (borrower-id uint) (new-status (string-ascii 20)))
  (let
    (
      (borrower-data (unwrap! (get-borrower borrower-id) ERR-BORROWER-NOT-FOUND))
    )
    ;; Only contract owner can update status
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len new-status) u0) ERR-INVALID-INPUT)

    ;; Update borrower record
    (map-set borrowers
      { borrower-id: borrower-id }
      (merge borrower-data {
        status: new-status,
        last-updated: block-height
      })
    )

    (ok true)
  )
)

(define-public (update-borrower-income (borrower-id uint) (new-income uint))
  (let
    (
      (borrower-data (unwrap! (get-borrower borrower-id) ERR-BORROWER-NOT-FOUND))
    )
    ;; Only borrower themselves can update their income
    (asserts! (is-eq tx-sender (get principal borrower-data)) ERR-NOT-AUTHORIZED)
    (asserts! (> new-income u0) ERR-INVALID-INPUT)

    ;; Update borrower record
    (map-set borrowers
      { borrower-id: borrower-id }
      (merge borrower-data {
        income: new-income,
        last-updated: block-height
      })
    )

    (ok true)
  )
)

(define-public (record-counseling-session
  (borrower-id uint)
  (topics (string-ascii 100))
  (outcome (string-ascii 50))
  (next-session uint))
  (let
    (
      (borrower-data (unwrap! (get-borrower borrower-id) ERR-BORROWER-NOT-FOUND))
      (current-session-count (get-borrower-session-count borrower-id))
      (new-session-id (+ current-session-count u1))
    )
    ;; Only contract owner (counselor) can record sessions
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len topics) u0) ERR-INVALID-INPUT)
    (asserts! (> (len outcome) u0) ERR-INVALID-INPUT)

    ;; Record counseling session
    (map-set counseling-records
      { borrower-id: borrower-id, session-id: new-session-id }
      {
        session-date: block-height,
        counselor: tx-sender,
        topics: topics,
        outcome: outcome,
        next-session: next-session
      }
    )

    ;; Update session count
    (map-set borrower-session-count
      { borrower-id: borrower-id }
      { count: new-session-id }
    )

    ;; Update borrower's total counseling sessions
    (map-set borrowers
      { borrower-id: borrower-id }
      (merge borrower-data {
        counseling-sessions: new-session-id,
        last-updated: block-height
      })
    )

    (ok new-session-id)
  )
)

(define-public (approve-borrower (borrower-id uint))
  (let
    (
      (borrower-data (unwrap! (get-borrower borrower-id) ERR-BORROWER-NOT-FOUND))
    )
    ;; Only contract owner can approve
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    ;; Check qualification criteria
    (asserts! (>= (get income borrower-data) MIN-INCOME) ERR-INSUFFICIENT-INCOME)
    (asserts! (>= (get credit-score borrower-data) MIN-CREDIT-SCORE) ERR-POOR-CREDIT)

    ;; Update status to approved
    (map-set borrowers
      { borrower-id: borrower-id }
      (merge borrower-data {
        status: "approved",
        last-updated: block-height
      })
    )

    (ok true)
  )
)

(define-public (reject-borrower (borrower-id uint))
  (let
    (
      (borrower-data (unwrap! (get-borrower borrower-id) ERR-BORROWER-NOT-FOUND))
    )
    ;; Only contract owner can reject
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    ;; Update status to rejected
    (map-set borrowers
      { borrower-id: borrower-id }
      (merge borrower-data {
        status: "rejected",
        last-updated: block-height
      })
    )

    (ok true)
  )
)
