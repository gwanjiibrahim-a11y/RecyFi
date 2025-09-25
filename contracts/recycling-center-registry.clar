;; RecyFi Recycling Center Registry Contract
;; Manages recycling centers, material categories, and recycling submissions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-CENTER-INACTIVE (err u104))
(define-constant ERR-INVALID-MATERIAL (err u105))
(define-constant ERR-INSUFFICIENT-WEIGHT (err u106))
(define-constant ERR-DAILY-LIMIT-EXCEEDED (err u107))
(define-constant ERR-INVALID-RATE (err u108))

;; Material type constants
(define-constant MATERIAL-PLASTIC u1)
(define-constant MATERIAL-GLASS u2)
(define-constant MATERIAL-METAL u3)
(define-constant MATERIAL-PAPER u4)
(define-constant MATERIAL-ELECTRONICS u5)

;; Data structures
(define-map recycling-centers
  { center-id: uint }
  {
    operator: principal,
    name: (string-ascii 100),
    location: (string-ascii 200),
    is-active: bool,
    total-submissions: uint,
    total-weight-processed: uint,
    registered-at: uint,
    reputation-score: uint
  }
)

(define-map material-rates
  { center-id: uint, material-type: uint }
  {
    rate-per-kg: uint,
    min-weight: uint,
    max-daily-weight: uint,
    is-accepted: bool,
    updated-at: uint
  }
)

(define-map recycling-submissions
  { submission-id: uint }
  {
    recycler: principal,
    center-id: uint,
    material-type: uint,
    weight-kg: uint,
    tokens-earned: uint,
    submitted-at: uint,
    verified: bool,
    verified-at: (optional uint),
    impact-score: uint
  }
)

(define-map daily-submissions
  { recycler: principal, center-id: uint, date: uint }
  { total-weight: uint, submission-count: uint }
)

(define-map user-stats
  { user: principal }
  {
    total-submissions: uint,
    total-weight-recycled: uint,
    total-tokens-earned: uint,
    favorite-material: uint,
    environmental-impact: uint,
    streak-days: uint
  }
)

;; Data variables
(define-data-var next-center-id uint u1)
(define-data-var next-submission-id uint u1)
(define-data-var total-active-centers uint u0)
(define-data-var total-recycling-submissions uint u0)
(define-data-var total-weight-processed uint u0)
(define-data-var base-impact-multiplier uint u10) ;; Impact score multiplier
(define-data-var min-center-reputation uint u50)
(define-data-var daily-user-limit uint u100) ;; Max kg per user per day

;; Read-only functions

(define-read-only (get-recycling-center (center-id uint))
  (map-get? recycling-centers { center-id: center-id })
)

(define-read-only (get-material-rate (center-id uint) (material-type uint))
  (map-get? material-rates { center-id: center-id, material-type: material-type })
)

(define-read-only (get-submission (submission-id uint))
  (map-get? recycling-submissions { submission-id: submission-id })
)

(define-read-only (get-user-stats (user principal))
  (map-get? user-stats { user: user })
)

(define-read-only (get-daily-submissions (recycler principal) (center-id uint) (date uint))
  (map-get? daily-submissions { recycler: recycler, center-id: center-id, date: date })
)

(define-read-only (is-center-active (center-id uint))
  (match (map-get? recycling-centers { center-id: center-id })
    center-data (get is-active center-data)
    false
  )
)

(define-read-only (calculate-tokens-for-weight (center-id uint) (material-type uint) (weight-kg uint))
  (match (map-get? material-rates { center-id: center-id, material-type: material-type })
    rate-data 
    (if (get is-accepted rate-data)
      (ok (* weight-kg (get rate-per-kg rate-data)))
      (err ERR-INVALID-MATERIAL)
    )
    (err ERR-NOT-FOUND)
  )
)

(define-read-only (get-total-stats)
  {
    total-centers: (var-get total-active-centers),
    total-submissions: (var-get total-recycling-submissions),
    total-weight: (var-get total-weight-processed)
  }
)

(define-read-only (is-valid-material-type (material-type uint))
  (or 
    (is-eq material-type MATERIAL-PLASTIC)
    (is-eq material-type MATERIAL-GLASS)
    (is-eq material-type MATERIAL-METAL)
    (is-eq material-type MATERIAL-PAPER)
    (is-eq material-type MATERIAL-ELECTRONICS)
  )
)

;; Administrative functions

(define-public (register-recycling-center
  (name (string-ascii 100))
  (location (string-ascii 200))
)
  (let
    (
      (center-id (var-get next-center-id))
    )
    (map-set recycling-centers
      { center-id: center-id }
      {
        operator: tx-sender,
        name: name,
        location: location,
        is-active: true,
        total-submissions: u0,
        total-weight-processed: u0,
        registered-at: stacks-block-height,
        reputation-score: u100
      }
    )
    (var-set next-center-id (+ center-id u1))
    (var-set total-active-centers (+ (var-get total-active-centers) u1))
    (ok center-id)
  )
)

(define-public (set-material-rate
  (center-id uint)
  (material-type uint)
  (rate-per-kg uint)
  (min-weight uint)
  (max-daily-weight uint)
)
  (begin
    (asserts! (is-valid-material-type material-type) ERR-INVALID-MATERIAL)
    (asserts! (> rate-per-kg u0) ERR-INVALID-RATE)
    (match (map-get? recycling-centers { center-id: center-id })
      center-data
      (begin
        (asserts! (is-eq (get operator center-data) tx-sender) ERR-UNAUTHORIZED)
        (map-set material-rates
          { center-id: center-id, material-type: material-type }
          {
            rate-per-kg: rate-per-kg,
            min-weight: min-weight,
            max-daily-weight: max-daily-weight,
            is-accepted: true,
            updated-at: stacks-block-height
          }
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

(define-public (toggle-center-status (center-id uint))
  (match (map-get? recycling-centers { center-id: center-id })
    center-data
    (begin
      (asserts! (is-eq (get operator center-data) tx-sender) ERR-UNAUTHORIZED)
      (map-set recycling-centers
        { center-id: center-id }
        (merge center-data { is-active: (not (get is-active center-data)) })
      )
      (if (get is-active center-data)
        (var-set total-active-centers (- (var-get total-active-centers) u1))
        (var-set total-active-centers (+ (var-get total-active-centers) u1))
      )
      (ok true)
    )
    ERR-NOT-FOUND
  )
)

;; Core recycling functions

(define-public (submit-recycling
  (center-id uint)
  (material-type uint)
  (weight-kg uint)
)
  (let
    (
      (submission-id (var-get next-submission-id))
      (current-date (/ stacks-block-height u144)) ;; Approximate day
      (recycler tx-sender)
    )
    (asserts! (is-center-active center-id) ERR-CENTER-INACTIVE)
    (asserts! (is-valid-material-type material-type) ERR-INVALID-MATERIAL)
    (asserts! (> weight-kg u0) ERR-INVALID-AMOUNT)
    
    ;; Check daily limits
    (let
      (
        (daily-data (default-to 
          { total-weight: u0, submission-count: u0 }
          (map-get? daily-submissions { recycler: recycler, center-id: center-id, date: current-date })
        ))
      )
      (asserts! (<= (+ (get total-weight daily-data) weight-kg) (var-get daily-user-limit)) ERR-DAILY-LIMIT-EXCEEDED)
      
      ;; Check material rate and minimum weight
      (match (map-get? material-rates { center-id: center-id, material-type: material-type })
        rate-data
        (begin
          (asserts! (get is-accepted rate-data) ERR-INVALID-MATERIAL)
          (asserts! (>= weight-kg (get min-weight rate-data)) ERR-INSUFFICIENT-WEIGHT)
          
          ;; Calculate tokens and impact
          (let
            (
              (tokens-earned (* weight-kg (get rate-per-kg rate-data)))
              (impact-score (* weight-kg (var-get base-impact-multiplier) material-type))
            )
            
            ;; Record submission
            (map-set recycling-submissions
              { submission-id: submission-id }
              {
                recycler: recycler,
                center-id: center-id,
                material-type: material-type,
                weight-kg: weight-kg,
                tokens-earned: tokens-earned,
                submitted-at: stacks-block-height,
                verified: false,
                verified-at: none,
                impact-score: impact-score
              }
            )
            
            ;; Update daily tracking
            (map-set daily-submissions
              { recycler: recycler, center-id: center-id, date: current-date }
              {
                total-weight: (+ (get total-weight daily-data) weight-kg),
                submission-count: (+ (get submission-count daily-data) u1)
              }
            )
            
            ;; Update user stats
            (let
              (
                (user-data (default-to 
                  {
                    total-submissions: u0,
                    total-weight-recycled: u0,
                    total-tokens-earned: u0,
                    favorite-material: material-type,
                    environmental-impact: u0,
                    streak-days: u0
                  }
                  (map-get? user-stats { user: recycler })
                ))
              )
              (map-set user-stats
                { user: recycler }
                {
                  total-submissions: (+ (get total-submissions user-data) u1),
                  total-weight-recycled: (+ (get total-weight-recycled user-data) weight-kg),
                  total-tokens-earned: (+ (get total-tokens-earned user-data) tokens-earned),
                  favorite-material: (if (is-eq (get favorite-material user-data) material-type)
                    material-type
                    (get favorite-material user-data)
                  ),
                  environmental-impact: (+ (get environmental-impact user-data) impact-score),
                  streak-days: (get streak-days user-data) ;; TODO: Calculate streak
                }
              )
            )
            
            ;; Update global stats
            (var-set next-submission-id (+ submission-id u1))
            (var-set total-recycling-submissions (+ (var-get total-recycling-submissions) u1))
            (var-set total-weight-processed (+ (var-get total-weight-processed) weight-kg))
            
            (ok { submission-id: submission-id, tokens-earned: tokens-earned, impact-score: impact-score })
          )
        )
        ERR-NOT-FOUND
      )
    )
  )
)

(define-public (verify-submission (submission-id uint))
  (match (map-get? recycling-submissions { submission-id: submission-id })
    submission-data
    (begin
      ;; Only the center operator can verify
      (match (map-get? recycling-centers { center-id: (get center-id submission-data) })
        center-data
        (begin
          (asserts! (is-eq (get operator center-data) tx-sender) ERR-UNAUTHORIZED)
          (asserts! (not (get verified submission-data)) ERR-ALREADY-EXISTS)
          
          ;; Mark as verified
          (map-set recycling-submissions
            { submission-id: submission-id }
            (merge submission-data 
              {
                verified: true,
                verified-at: (some stacks-block-height)
              }
            )
          )
          
          ;; Update center stats
          (map-set recycling-centers
            { center-id: (get center-id submission-data) }
            (merge center-data 
              {
                total-submissions: (+ (get total-submissions center-data) u1),
                total-weight-processed: (+ (get total-weight-processed center-data) (get weight-kg submission-data))
              }
            )
          )
          
          (ok true)
        )
        ERR-NOT-FOUND
      )
    )
    ERR-NOT-FOUND
  )
)

;; System configuration functions (owner only)

(define-public (set-daily-limit (new-limit uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set daily-user-limit new-limit)
    (ok true)
  )
)

(define-public (set-impact-multiplier (new-multiplier uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set base-impact-multiplier new-multiplier)
    (ok true)
  )
)


