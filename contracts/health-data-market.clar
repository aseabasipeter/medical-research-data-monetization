;; Health Data Market Contract
;; Enable patients to monetize medical data while preserving privacy
;; Facilitate research data purchases and verify data quality

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u1000))
(define-constant ERR_INVALID_AMOUNT (err u1001))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1002))
(define-constant ERR_DATA_NOT_FOUND (err u1003))
(define-constant ERR_ALREADY_PURCHASED (err u1004))
(define-constant ERR_INVALID_QUALITY_SCORE (err u1005))
(define-constant ERR_DATA_ALREADY_EXISTS (err u1006))
(define-constant ERR_INVALID_PERMISSIONS (err u1007))
(define-constant ERR_RESEARCH_NOT_APPROVED (err u1008))
(define-constant ERR_PAYMENT_FAILED (err u1009))
(define-constant ERR_DATA_EXPIRED (err u1010))

;; Minimum quality score for data acceptance
(define-constant MIN_QUALITY_SCORE u70)

;; Data types
(define-map data-registry
  { data-id: uint }
  {
    contributor: principal,
    data-hash: (buff 32),
    data-type: (string-ascii 50),
    quality-score: uint,
    price: uint,
    anonymity-level: uint,
    permissions: (list 10 (string-ascii 20)),
    created-at: uint,
    expires-at: uint,
    total-purchases: uint,
    total-earnings: uint,
    is-active: bool
  }
)

(define-map researcher-profiles
  { researcher: principal }
  {
    organization: (string-ascii 100),
    research-areas: (list 5 (string-ascii 30)),
    verification-status: (string-ascii 20),
    total-purchases: uint,
    reputation-score: uint,
    is-approved: bool,
    created-at: uint
  }
)

(define-map data-purchases
  { purchase-id: uint }
  {
    data-id: uint,
    researcher: principal,
    purchase-price: uint,
    purchase-date: uint,
    access-duration: uint,
    research-purpose: (string-ascii 100),
    is-completed: bool
  }
)

(define-map contributor-earnings
  { contributor: principal }
  {
    total-earned: uint,
    total-data-entries: uint,
    average-quality-score: uint,
    last-contribution: uint,
    reputation-points: uint
  }
)

(define-map quality-assessors
  { assessor: principal }
  {
    is-approved: bool,
    total-assessments: uint,
    accuracy-score: uint,
    specialization: (string-ascii 50)
  }
)

(define-map privacy-consents
  { data-id: uint, researcher: principal }
  {
    consent-given: bool,
    consent-date: uint,
    usage-restrictions: (list 5 (string-ascii 30)),
    expiry-date: uint
  }
)

;; Data variables
(define-data-var next-data-id uint u1)
(define-data-var next-purchase-id uint u1)
(define-data-var platform-fee-percentage uint u250) ;; 2.5%
(define-data-var total-platform-earnings uint u0)
(define-data-var minimum-price uint u100)
(define-data-var maximum-price uint u10000)

;; Public functions

;; Register as a researcher
(define-public (register-researcher
    (organization (string-ascii 100))
    (research-areas (list 5 (string-ascii 30)))
    (verification-documents (buff 256))
  )
  (let
    (
      (researcher tx-sender)
    )
    (asserts! (is-none (map-get? researcher-profiles { researcher: researcher })) ERR_DATA_ALREADY_EXISTS)
    (ok (map-set researcher-profiles
      { researcher: researcher }
      {
        organization: organization,
        research-areas: research-areas,
        verification-status: "pending",
        total-purchases: u0,
        reputation-score: u50,
        is-approved: false,
        created-at: block-height
      }
    ))
  )
)

;; Approve researcher (admin only)
(define-public (approve-researcher (researcher principal))
  (let
    (
      (profile (unwrap! (map-get? researcher-profiles { researcher: researcher }) ERR_DATA_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (ok (map-set researcher-profiles
      { researcher: researcher }
      (merge profile { is-approved: true, verification-status: "approved" })
    ))
  )
)

;; Contribute medical data
(define-public (contribute-data
    (data-hash (buff 32))
    (data-type (string-ascii 50))
    (price uint)
    (anonymity-level uint)
    (permissions (list 10 (string-ascii 20)))
    (validity-duration uint)
  )
  (let
    (
      (data-id (var-get next-data-id))
      (contributor tx-sender)
      (current-time block-height)
    )
    (asserts! (and (>= price (var-get minimum-price)) (<= price (var-get maximum-price))) ERR_INVALID_AMOUNT)
    (asserts! (and (>= anonymity-level u1) (<= anonymity-level u5)) ERR_INVALID_PERMISSIONS)
    (asserts! (> validity-duration u0) ERR_INVALID_AMOUNT)
    
    ;; Store data entry
    (map-set data-registry
      { data-id: data-id }
      {
        contributor: contributor,
        data-hash: data-hash,
        data-type: data-type,
        quality-score: u0, ;; To be assessed
        price: price,
        anonymity-level: anonymity-level,
        permissions: permissions,
        created-at: current-time,
        expires-at: (+ current-time validity-duration),
        total-purchases: u0,
        total-earnings: u0,
        is-active: true
      }
    )
    
    ;; Update contributor stats
    (update-contributor-stats contributor)
    
    ;; Increment data ID counter
    (var-set next-data-id (+ data-id u1))
    
    (ok data-id)
  )
)

;; Assess data quality (quality assessor only)
(define-public (assess-data-quality
    (data-id uint)
    (quality-score uint)
    (quality-notes (string-ascii 200))
  )
  (let
    (
      (data-entry (unwrap! (map-get? data-registry { data-id: data-id }) ERR_DATA_NOT_FOUND))
      (assessor tx-sender)
    )
    (asserts! (default-to false (get is-approved (map-get? quality-assessors { assessor: assessor }))) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= quality-score u0) (<= quality-score u100)) ERR_INVALID_QUALITY_SCORE)
    
    ;; Update data entry with quality score
    (map-set data-registry
      { data-id: data-id }
      (merge data-entry { quality-score: quality-score })
    )
    
    ;; Update assessor stats
    (let
      (
        (current-stats (default-to 
          { is-approved: true, total-assessments: u0, accuracy-score: u100, specialization: "general" }
          (map-get? quality-assessors { assessor: assessor })
        ))
      )
      (map-set quality-assessors
        { assessor: assessor }
        (merge current-stats { total-assessments: (+ (get total-assessments current-stats) u1) })
      )
    )
    
    (ok true)
  )
)

;; Purchase data access
(define-public (purchase-data-access
    (data-id uint)
    (research-purpose (string-ascii 100))
    (access-duration uint)
  )
  (let
    (
      (data-entry (unwrap! (map-get? data-registry { data-id: data-id }) ERR_DATA_NOT_FOUND))
      (researcher tx-sender)
      (purchase-id (var-get next-purchase-id))
      (data-price (get price data-entry))
      (platform-fee (/ (* data-price (var-get platform-fee-percentage)) u10000))
      (contributor-payment (- data-price platform-fee))
    )
    ;; Verify researcher is approved
    (asserts! (default-to false (get is-approved (map-get? researcher-profiles { researcher: researcher }))) ERR_RESEARCH_NOT_APPROVED)
    
    ;; Verify data is active and not expired
    (asserts! (get is-active data-entry) ERR_DATA_NOT_FOUND)
    (asserts! (>= (get quality-score data-entry) MIN_QUALITY_SCORE) ERR_INVALID_QUALITY_SCORE)
    (asserts! (> (get expires-at data-entry) block-height) ERR_DATA_EXPIRED)
    
    ;; Create purchase record
    (map-set data-purchases
      { purchase-id: purchase-id }
      {
        data-id: data-id,
        researcher: researcher,
        purchase-price: data-price,
        purchase-date: block-height,
        access-duration: access-duration,
        research-purpose: research-purpose,
        is-completed: false
      }
    )
    
    ;; Update data entry stats
    (map-set data-registry
      { data-id: data-id }
      (merge data-entry {
        total-purchases: (+ (get total-purchases data-entry) u1),
        total-earnings: (+ (get total-earnings data-entry) contributor-payment)
      })
    )
    
    ;; Update contributor earnings
    (update-contributor-earnings (get contributor data-entry) contributor-payment)
    
    ;; Update platform earnings
    (var-set total-platform-earnings (+ (var-get total-platform-earnings) platform-fee))
    
    ;; Update researcher stats
    (update-researcher-stats researcher data-price)
    
    ;; Increment purchase ID
    (var-set next-purchase-id (+ purchase-id u1))
    
    (ok purchase-id)
  )
)

;; Grant privacy consent
(define-public (grant-privacy-consent
    (data-id uint)
    (researcher principal)
    (usage-restrictions (list 5 (string-ascii 30)))
    (consent-duration uint)
  )
  (let
    (
      (data-entry (unwrap! (map-get? data-registry { data-id: data-id }) ERR_DATA_NOT_FOUND))
      (contributor tx-sender)
    )
    (asserts! (is-eq contributor (get contributor data-entry)) ERR_NOT_AUTHORIZED)
    
    (ok (map-set privacy-consents
      { data-id: data-id, researcher: researcher }
      {
        consent-given: true,
        consent-date: block-height,
        usage-restrictions: usage-restrictions,
        expiry-date: (+ block-height consent-duration)
      }
    ))
  )
)

;; Helper functions

;; Update contributor statistics
(define-private (update-contributor-stats (contributor principal))
  (let
    (
      (current-stats (default-to
        { total-earned: u0, total-data-entries: u0, average-quality-score: u0, last-contribution: u0, reputation-points: u0 }
        (map-get? contributor-earnings { contributor: contributor })
      ))
    )
    (map-set contributor-earnings
      { contributor: contributor }
      (merge current-stats {
        total-data-entries: (+ (get total-data-entries current-stats) u1),
        last-contribution: block-height,
        reputation-points: (+ (get reputation-points current-stats) u10)
      })
    )
  )
)

;; Update contributor earnings
(define-private (update-contributor-earnings (contributor principal) (amount uint))
  (let
    (
      (current-stats (default-to
        { total-earned: u0, total-data-entries: u0, average-quality-score: u0, last-contribution: u0, reputation-points: u0 }
        (map-get? contributor-earnings { contributor: contributor })
      ))
    )
    (map-set contributor-earnings
      { contributor: contributor }
      (merge current-stats {
        total-earned: (+ (get total-earned current-stats) amount),
        reputation-points: (+ (get reputation-points current-stats) u5)
      })
    )
  )
)

;; Update researcher statistics
(define-private (update-researcher-stats (researcher principal) (amount uint))
  (let
    (
      (current-profile (default-to
        { organization: "", research-areas: (list), verification-status: "pending", total-purchases: u0, reputation-score: u50, is-approved: false, created-at: u0 }
        (map-get? researcher-profiles { researcher: researcher })
      ))
    )
    (map-set researcher-profiles
      { researcher: researcher }
      (merge current-profile {
        total-purchases: (+ (get total-purchases current-profile) u1),
        reputation-score: (+ (get reputation-score current-profile) u1)
      })
    )
    true
  )
)

;; Read-only functions

;; Get data entry details
(define-read-only (get-data-entry (data-id uint))
  (map-get? data-registry { data-id: data-id })
)

;; Get researcher profile
(define-read-only (get-researcher-profile (researcher principal))
  (map-get? researcher-profiles { researcher: researcher })
)

;; Get contributor earnings
(define-read-only (get-contributor-earnings (contributor principal))
  (map-get? contributor-earnings { contributor: contributor })
)

;; Get purchase details
(define-read-only (get-purchase-details (purchase-id uint))
  (map-get? data-purchases { purchase-id: purchase-id })
)

;; Get privacy consent status
(define-read-only (get-privacy-consent (data-id uint) (researcher principal))
  (map-get? privacy-consents { data-id: data-id, researcher: researcher })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-data-entries: (- (var-get next-data-id) u1),
    total-purchases: (- (var-get next-purchase-id) u1),
    platform-earnings: (var-get total-platform-earnings),
    platform-fee-percentage: (var-get platform-fee-percentage)
  }
)

;; Admin functions

;; Set platform fee (admin only)
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-fee u1000) ERR_INVALID_AMOUNT) ;; Max 10%
    (ok (var-set platform-fee-percentage new-fee))
  )
)

;; Approve quality assessor (admin only)
(define-public (approve-quality-assessor (assessor principal) (specialization (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (ok (map-set quality-assessors
      { assessor: assessor }
      {
        is-approved: true,
        total-assessments: u0,
        accuracy-score: u100,
        specialization: specialization
      }
    ))
  )
)
