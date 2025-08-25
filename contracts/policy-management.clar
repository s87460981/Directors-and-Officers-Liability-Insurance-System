;; Policy Management Contract
;; Handles policy coverage customization based on company size and risk profile

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-INPUT (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-POLICY-EXPIRED (err u105))
(define-constant ERR-INVALID-STATUS (err u107))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Policy statuses
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-EXPIRED u2)
(define-constant STATUS-CANCELLED u3)
(define-constant STATUS-SUSPENDED u4)

;; Company size categories
(define-constant SIZE-SMALL u1)      ;; < 50 employees
(define-constant SIZE-MEDIUM u2)     ;; 50-500 employees
(define-constant SIZE-LARGE u3)      ;; 500-5000 employees
(define-constant SIZE-ENTERPRISE u4) ;; > 5000 employees

;; Coverage types
(define-constant COVERAGE-BASIC u1)
(define-constant COVERAGE-STANDARD u2)
(define-constant COVERAGE-PREMIUM u3)
(define-constant COVERAGE-ENTERPRISE u4)

;; Premium calculation constants
(define-constant BASE-PREMIUM-SMALL u100000)      ;; $1,000 in micro-units
(define-constant BASE-PREMIUM-MEDIUM u500000)     ;; $5,000 in micro-units
(define-constant BASE-PREMIUM-LARGE u1000000)     ;; $10,000 in micro-units
(define-constant BASE-PREMIUM-ENTERPRISE u2000000) ;; $20,000 in micro-units

;; Policy data structure
(define-map policies
  { policy-id: uint }
  {
    company-id: uint,
    company-size: uint,
    coverage-type: uint,
    coverage-limit: uint,
    deductible: uint,
    premium-amount: uint,
    policy-status: uint,
    start-date: uint,
    end-date: uint,
    renewal-date: uint,
    risk-multiplier: uint,
    created-by: principal,
    last-updated: uint
  }
)

;; Company policy mapping
(define-map company-policies
  { company-id: uint }
  {
    active-policy-id: uint,
    policy-count: uint,
    total-premiums-paid: uint,
    last-renewal: uint
  }
)

;; Coverage limits by company size and type
(define-map coverage-limits
  { company-size: uint, coverage-type: uint }
  {
    min-limit: uint,
    max-limit: uint,
    default-limit: uint,
    min-deductible: uint,
    max-deductible: uint,
    default-deductible: uint
  }
)

;; Policy counter
(define-data-var policy-counter uint u0)

;; Authorized policy managers
(define-map authorized-managers
  { manager: principal }
  { active: bool, policies-created: uint }
)

;; Initialize contract owner as authorized manager
(map-set authorized-managers
  { manager: CONTRACT-OWNER }
  { active: true, policies-created: u0 }
)

;; Initialize default coverage limits
(map-set coverage-limits
  { company-size: SIZE-SMALL, coverage-type: COVERAGE-BASIC }
  { min-limit: u1000000, max-limit: u5000000, default-limit: u2000000,
    min-deductible: u10000, max-deductible: u100000, default-deductible: u25000 }
)

(map-set coverage-limits
  { company-size: SIZE-SMALL, coverage-type: COVERAGE-STANDARD }
  { min-limit: u2000000, max-limit: u10000000, default-limit: u5000000,
    min-deductible: u25000, max-deductible: u200000, default-deductible: u50000 }
)

(map-set coverage-limits
  { company-size: SIZE-MEDIUM, coverage-type: COVERAGE-STANDARD }
  { min-limit: u5000000, max-limit: u25000000, default-limit: u10000000,
    min-deductible: u50000, max-deductible: u500000, default-deductible: u100000 }
)

(map-set coverage-limits
  { company-size: SIZE-LARGE, coverage-type: COVERAGE-PREMIUM }
  { min-limit: u10000000, max-limit: u100000000, default-limit: u25000000,
    min-deductible: u100000, max-deductible: u1000000, default-deductible: u250000 }
)

(map-set coverage-limits
  { company-size: SIZE-ENTERPRISE, coverage-type: COVERAGE-ENTERPRISE }
  { min-limit: u25000000, max-limit: u500000000, default-limit: u100000000,
    min-deductible: u250000, max-deductible: u5000000, default-deductible: u1000000 }
)

;; Public functions

;; Add authorized policy manager (only contract owner)
(define-public (add-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-authorized-manager manager)) ERR-ALREADY-EXISTS)
    (ok (map-set authorized-managers
      { manager: manager }
      { active: true, policies-created: u0 }
    ))
  )
)

;; Remove authorized policy manager (only contract owner)
(define-public (remove-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized-manager manager) ERR-NOT-FOUND)
    (ok (map-set authorized-managers
      { manager: manager }
      { active: false, policies-created: u0 }
    ))
  )
)

;; Create new policy
(define-public (create-policy
  (company-id uint)
  (company-size uint)
  (coverage-type uint)
  (coverage-limit uint)
  (deductible uint)
  (risk-multiplier uint)
  (policy-duration uint)
)
  (let
    (
      (policy-id (+ (var-get policy-counter) u1))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
      (coverage-data (unwrap! (map-get? coverage-limits { company-size: company-size, coverage-type: coverage-type }) ERR-INVALID-INPUT))
      (current-block block-height)
      (end-block (+ current-block policy-duration))
      (renewal-block (- end-block u2628)) ;; 30 days before expiry
      (calculated-premium (calculate-premium company-size coverage-type coverage-limit risk-multiplier))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (> company-id u0) ERR-INVALID-INPUT)
    (asserts! (and (>= company-size SIZE-SMALL) (<= company-size SIZE-ENTERPRISE)) ERR-INVALID-INPUT)
    (asserts! (and (>= coverage-type COVERAGE-BASIC) (<= coverage-type COVERAGE-ENTERPRISE)) ERR-INVALID-INPUT)
    (asserts! (and (>= coverage-limit (get min-limit coverage-data)) (<= coverage-limit (get max-limit coverage-data))) ERR-INVALID-INPUT)
    (asserts! (and (>= deductible (get min-deductible coverage-data)) (<= deductible (get max-deductible coverage-data))) ERR-INVALID-INPUT)
    (asserts! (and (>= risk-multiplier u50) (<= risk-multiplier u200)) ERR-INVALID-INPUT)
    (asserts! (> policy-duration u0) ERR-INVALID-INPUT)

    ;; Check if company already has active policy
    (match (map-get? company-policies { company-id: company-id })
      existing-company-data
        (let ((existing-policy (unwrap! (map-get? policies { policy-id: (get active-policy-id existing-company-data) }) ERR-NOT-FOUND)))
          (asserts! (not (is-eq (get policy-status existing-policy) STATUS-ACTIVE)) ERR-ALREADY-EXISTS)
        )
      true ;; No existing policy, proceed
    )

    ;; Create policy
    (map-set policies
      { policy-id: policy-id }
      {
        company-id: company-id,
        company-size: company-size,
        coverage-type: coverage-type,
        coverage-limit: coverage-limit,
        deductible: deductible,
        premium-amount: calculated-premium,
        policy-status: STATUS-ACTIVE,
        start-date: current-block,
        end-date: end-block,
        renewal-date: renewal-block,
        risk-multiplier: risk-multiplier,
        created-by: tx-sender,
        last-updated: current-block
      }
    )

    ;; Update company policy mapping
    (match (map-get? company-policies { company-id: company-id })
      existing-data
        (map-set company-policies
          { company-id: company-id }
          (merge existing-data {
            active-policy-id: policy-id,
            policy-count: (+ (get policy-count existing-data) u1)
          })
        )
      (map-set company-policies
        { company-id: company-id }
        {
          active-policy-id: policy-id,
          policy-count: u1,
          total-premiums-paid: u0,
          last-renewal: u0
        }
      )
    )

    ;; Update manager stats
    (map-set authorized-managers
      { manager: tx-sender }
      (merge manager-data { policies-created: (+ (get policies-created manager-data) u1) })
    )

    ;; Update counter
    (var-set policy-counter policy-id)

    (ok { policy-id: policy-id, premium: calculated-premium, status: STATUS-ACTIVE })
  )
)

;; Update policy coverage
(define-public (update-coverage
  (policy-id uint)
  (new-coverage-limit uint)
  (new-deductible uint)
)
  (let
    (
      (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) ERR-NOT-FOUND))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
      (coverage-data (unwrap! (map-get? coverage-limits {
        company-size: (get company-size policy-data),
        coverage-type: (get coverage-type policy-data)
      }) ERR-INVALID-INPUT))
      (new-premium (calculate-premium
        (get company-size policy-data)
        (get coverage-type policy-data)
        new-coverage-limit
        (get risk-multiplier policy-data)
      ))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get policy-status policy-data) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (and (>= new-coverage-limit (get min-limit coverage-data)) (<= new-coverage-limit (get max-limit coverage-data))) ERR-INVALID-INPUT)
    (asserts! (and (>= new-deductible (get min-deductible coverage-data)) (<= new-deductible (get max-deductible coverage-data))) ERR-INVALID-INPUT)

    (ok (map-set policies
      { policy-id: policy-id }
      (merge policy-data {
        coverage-limit: new-coverage-limit,
        deductible: new-deductible,
        premium-amount: new-premium,
        last-updated: block-height
      })
    ))
  )
)

;; Renew policy
(define-public (renew-policy (policy-id uint) (new-duration uint))
  (let
    (
      (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) ERR-NOT-FOUND))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
      (company-data (unwrap! (map-get? company-policies { company-id: (get company-id policy-data) }) ERR-NOT-FOUND))
      (current-block block-height)
      (new-end-date (+ current-block new-duration))
      (new-renewal-date (- new-end-date u2628))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get policy-status policy-data) STATUS-ACTIVE) (is-eq (get policy-status policy-data) STATUS-EXPIRED)) ERR-INVALID-STATUS)
    (asserts! (> new-duration u0) ERR-INVALID-INPUT)

    ;; Update policy
    (map-set policies
      { policy-id: policy-id }
      (merge policy-data {
        policy-status: STATUS-ACTIVE,
        end-date: new-end-date,
        renewal-date: new-renewal-date,
        last-updated: current-block
      })
    )

    ;; Update company data
    (map-set company-policies
      { company-id: (get company-id policy-data) }
      (merge company-data { last-renewal: current-block })
    )

    (ok { policy-id: policy-id, new-end-date: new-end-date, status: STATUS-ACTIVE })
  )
)

;; Cancel policy
(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) ERR-NOT-FOUND))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get policy-status policy-data) STATUS-ACTIVE) ERR-INVALID-STATUS)

    (ok (map-set policies
      { policy-id: policy-id }
      (merge policy-data {
        policy-status: STATUS-CANCELLED,
        last-updated: block-height
      })
    ))
  )
)

;; Suspend policy
(define-public (suspend-policy (policy-id uint))
  (let
    (
      (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) ERR-NOT-FOUND))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get policy-status policy-data) STATUS-ACTIVE) ERR-INVALID-STATUS)

    (ok (map-set policies
      { policy-id: policy-id }
      (merge policy-data {
        policy-status: STATUS-SUSPENDED,
        last-updated: block-height
      })
    ))
  )
)

;; Record premium payment
(define-public (record-premium-payment (policy-id uint) (amount uint))
  (let
    (
      (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) ERR-NOT-FOUND))
      (manager-data (unwrap! (map-get? authorized-managers { manager: tx-sender }) ERR-NOT-AUTHORIZED))
      (company-data (unwrap! (map-get? company-policies { company-id: (get company-id policy-data) }) ERR-NOT-FOUND))
    )
    (asserts! (get active manager-data) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-INPUT)

    (ok (map-set company-policies
      { company-id: (get company-id policy-data) }
      (merge company-data {
        total-premiums-paid: (+ (get total-premiums-paid company-data) amount)
      })
    ))
  )
)

;; Read-only functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

;; Get company policy info
(define-read-only (get-company-policy (company-id uint))
  (map-get? company-policies { company-id: company-id })
)

;; Get coverage limits
(define-read-only (get-coverage-limits (company-size uint) (coverage-type uint))
  (map-get? coverage-limits { company-size: company-size, coverage-type: coverage-type })
)

;; Check if policy is active
(define-read-only (is-policy-active (policy-id uint))
  (match (map-get? policies { policy-id: policy-id })
    policy-data (ok (and
      (is-eq (get policy-status policy-data) STATUS-ACTIVE)
      (> (get end-date policy-data) block-height)
    ))
    ERR-NOT-FOUND
  )
)

;; Check if policy needs renewal
(define-read-only (needs-renewal (policy-id uint))
  (match (map-get? policies { policy-id: policy-id })
    policy-data (ok (and
      (is-eq (get policy-status policy-data) STATUS-ACTIVE)
      (<= (get renewal-date policy-data) block-height)
    ))
    ERR-NOT-FOUND
  )
)

;; Calculate premium quote
(define-read-only (get-premium-quote
  (company-size uint)
  (coverage-type uint)
  (coverage-limit uint)
  (risk-multiplier uint)
)
  (ok (calculate-premium company-size coverage-type coverage-limit risk-multiplier))
)

;; Check if manager is authorized
(define-read-only (is-authorized-manager (manager principal))
  (match (map-get? authorized-managers { manager: manager })
    manager-data (get active manager-data)
    false
  )
)

;; Get manager stats
(define-read-only (get-manager-stats (manager principal))
  (map-get? authorized-managers { manager: manager })
)

;; Get current policy counter
(define-read-only (get-policy-counter)
  (ok (var-get policy-counter))
)

;; Private functions

;; Calculate premium based on company size, coverage type, limit, and risk
(define-private (calculate-premium
  (company-size uint)
  (coverage-type uint)
  (coverage-limit uint)
  (risk-multiplier uint)
)
  (let
    (
      (base-premium (get-base-premium company-size))
      (coverage-multiplier (get-coverage-multiplier coverage-type))
      (limit-factor (/ coverage-limit u1000000)) ;; Per million coverage
      (risk-factor (/ risk-multiplier u100))
    )
    (/ (* (* (* base-premium coverage-multiplier) limit-factor) risk-factor) u100)
  )
)

;; Get base premium by company size
(define-private (get-base-premium (company-size uint))
  (if (is-eq company-size SIZE-SMALL)
    BASE-PREMIUM-SMALL
    (if (is-eq company-size SIZE-MEDIUM)
      BASE-PREMIUM-MEDIUM
      (if (is-eq company-size SIZE-LARGE)
        BASE-PREMIUM-LARGE
        BASE-PREMIUM-ENTERPRISE
      )
    )
  )
)

;; Get coverage multiplier by coverage type
(define-private (get-coverage-multiplier (coverage-type uint))
  (if (is-eq coverage-type COVERAGE-BASIC)
    u100
    (if (is-eq coverage-type COVERAGE-STANDARD)
      u150
      (if (is-eq coverage-type COVERAGE-PREMIUM)
        u200
        u300
      )
    )
  )
)
