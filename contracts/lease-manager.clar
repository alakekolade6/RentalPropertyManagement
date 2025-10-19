;; Lease Manager Contract
;; Manages rental agreements and lease terms

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-lease-expired (err u105))
(define-constant err-lease-active (err u106))
(define-constant err-insufficient-deposit (err u107))

;; Data Variables
(define-data-var next-property-id uint u1)
(define-data-var next-lease-id uint u1)
(define-data-var next-application-id uint u1)

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    address: (string-ascii 200),
    property-type: (string-ascii 50),
    bedrooms: uint,
    bathrooms: uint,
    square-feet: uint,
    monthly-rent: uint,
    security-deposit: uint,
    is-available: bool,
    created-at: uint,
    updated-at: uint,
    amenities: (string-ascii 500),
    utilities-included: bool
  }
)

(define-map leases
  { lease-id: uint }
  {
    property-id: uint,
    tenant: principal,
    landlord: principal,
    monthly-rent: uint,
    security-deposit: uint,
    lease-start: uint,
    lease-end: uint,
    status: (string-ascii 20),
    created-at: uint,
    updated-at: uint,
    deposit-paid: uint,
    rent-due-date: uint,
    late-fee-rate: uint,
    renewal-notice-period: uint
  }
)

(define-map rental-applications
  { application-id: uint }
  {
    property-id: uint,
    applicant: principal,
    monthly-income: uint,
    credit-score: uint,
    employment-status: (string-ascii 50),
    references: (string-ascii 500),
    application-date: uint,
    status: (string-ascii 20),
    background-check: bool,
    application-fee: uint,
    reviewed-by: (optional principal),
    reviewed-at: (optional uint)
  }
)

(define-map authorized-agents
  { agent: principal }
  {
    authorized: bool,
    agent-type: (string-ascii 30),
    properties-managed: (list 20 uint),
    authorized-at: uint,
    authorized-by: principal
  }
)

(define-map lease-renewals
  { lease-id: uint }
  {
    renewal-offered: bool,
    new-rent: uint,
    new-term-months: uint,
    offer-expires: uint,
    tenant-response: (optional bool),
    response-date: (optional uint)
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-agent)
  (default-to false
    (get authorized (map-get? authorized-agents { agent: tx-sender }))
  )
)

(define-private (is-property-owner (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property-data (is-eq tx-sender (get owner property-data))
    false
  )
)

(define-private (is-lease-active (lease-id uint))
  (match (map-get? leases { lease-id: lease-id })
    lease-data (and
      (is-eq (get status lease-data) "active")
      (>= (get lease-end lease-data) stacks-block-height)
    )
    false
  )
)

(define-private (calculate-lease-end (start-block uint) (term-months uint))
  (+ start-block (* term-months u4320)) ;; Approximate blocks per month
)

(define-private (validate-property-data
  (address (string-ascii 200))
  (property-type (string-ascii 50))
  (bedrooms uint)
  (bathrooms uint)
  (monthly-rent uint)
)
  (and
    (> (len address) u0)
    (> (len property-type) u0)
    (> bedrooms u0)
    (> bathrooms u0)
    (> monthly-rent u0)
  )
)

;; Public Functions

;; Authorize an agent (only contract owner)
(define-public (authorize-agent
  (agent principal)
  (agent-type (string-ascii 30))
)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-agents
      { agent: agent }
      {
        authorized: true,
        agent-type: agent-type,
        properties-managed: (list),
        authorized-at: stacks-block-height,
        authorized-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Register a new property
(define-public (register-property
  (address (string-ascii 200))
  (property-type (string-ascii 50))
  (bedrooms uint)
  (bathrooms uint)
  (square-feet uint)
  (monthly-rent uint)
  (security-deposit uint)
  (amenities (string-ascii 500))
  (utilities-included bool)
)
  (let (
    (property-id (var-get next-property-id))
  )
    (asserts! (validate-property-data address property-type bedrooms bathrooms monthly-rent) err-invalid-data)
    (asserts! (> security-deposit u0) err-invalid-data)
    
    (map-set properties
      { property-id: property-id }
      {
        owner: tx-sender,
        address: address,
        property-type: property-type,
        bedrooms: bedrooms,
        bathrooms: bathrooms,
        square-feet: square-feet,
        monthly-rent: monthly-rent,
        security-deposit: security-deposit,
        is-available: true,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        amenities: amenities,
        utilities-included: utilities-included
      }
    )
    
    (var-set next-property-id (+ property-id u1))
    (ok property-id)
  )
)

;; Submit rental application
(define-public (submit-application
  (property-id uint)
  (monthly-income uint)
  (credit-score uint)
  (employment-status (string-ascii 50))
  (references (string-ascii 500))
  (application-fee uint)
)
  (let (
    (application-id (var-get next-application-id))
    (property-data (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
  )
    (asserts! (get is-available property-data) err-lease-active)
    (asserts! (> monthly-income u0) err-invalid-data)
    (asserts! (> credit-score u0) err-invalid-data)
    
    (map-set rental-applications
      { application-id: application-id }
      {
        property-id: property-id,
        applicant: tx-sender,
        monthly-income: monthly-income,
        credit-score: credit-score,
        employment-status: employment-status,
        references: references,
        application-date: stacks-block-height,
        status: "pending",
        background-check: false,
        application-fee: application-fee,
        reviewed-by: none,
        reviewed-at: none
      }
    )
    
    (var-set next-application-id (+ application-id u1))
    (ok application-id)
  )
)

;; Approve rental application
(define-public (approve-application (application-id uint))
  (let (
    (application-data (unwrap! (map-get? rental-applications { application-id: application-id }) err-not-found))
    (property-id (get property-id application-data))
  )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (is-eq (get status application-data) "pending") err-invalid-data)
    
    (map-set rental-applications
      { application-id: application-id }
      (merge application-data {
        status: "approved",
        reviewed-by: (some tx-sender),
        reviewed-at: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; Create lease agreement
(define-public (create-lease
  (property-id uint)
  (tenant principal)
  (lease-start uint)
  (term-months uint)
  (rent-due-date uint)
  (late-fee-rate uint)
)
  (let (
    (lease-id (var-get next-lease-id))
    (property-data (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
    (lease-end (calculate-lease-end lease-start term-months))
  )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (get is-available property-data) err-lease-active)
    (asserts! (> term-months u0) err-invalid-data)
    
    ;; Create lease
    (map-set leases
      { lease-id: lease-id }
      {
        property-id: property-id,
        tenant: tenant,
        landlord: tx-sender,
        monthly-rent: (get monthly-rent property-data),
        security-deposit: (get security-deposit property-data),
        lease-start: lease-start,
        lease-end: lease-end,
        status: "pending",
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        deposit-paid: u0,
        rent-due-date: rent-due-date,
        late-fee-rate: late-fee-rate,
        renewal-notice-period: u30 ;; 30 days
      }
    )
    
    ;; Mark property as unavailable
    (map-set properties
      { property-id: property-id }
      (merge property-data { is-available: false, updated-at: stacks-block-height })
    )
    
    (var-set next-lease-id (+ lease-id u1))
    (ok lease-id)
  )
)

;; Sign lease (tenant confirmation)
(define-public (sign-lease (lease-id uint))
  (let (
    (lease-data (unwrap! (map-get? leases { lease-id: lease-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get tenant lease-data)) err-unauthorized)
    (asserts! (is-eq (get status lease-data) "pending") err-invalid-data)
    
    (map-set leases
      { lease-id: lease-id }
      (merge lease-data {
        status: "signed",
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Activate lease (after deposit payment)
(define-public (activate-lease (lease-id uint))
  (let (
    (lease-data (unwrap! (map-get? leases { lease-id: lease-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get landlord lease-data)) err-unauthorized)
    (asserts! (is-eq (get status lease-data) "signed") err-invalid-data)
    (asserts! (>= (get deposit-paid lease-data) (get security-deposit lease-data)) err-insufficient-deposit)
    
    (map-set leases
      { lease-id: lease-id }
      (merge lease-data {
        status: "active",
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Terminate lease
(define-public (terminate-lease (lease-id uint) (reason (string-ascii 100)))
  (let (
    (lease-data (unwrap! (map-get? leases { lease-id: lease-id }) err-not-found))
    (property-id (get property-id lease-data))
  )
    (asserts! (or (is-eq tx-sender (get landlord lease-data)) (is-eq tx-sender (get tenant lease-data))) err-unauthorized)
    (asserts! (is-eq (get status lease-data) "active") err-invalid-data)
    
    ;; Terminate lease
    (map-set leases
      { lease-id: lease-id }
      (merge lease-data {
        status: "terminated",
        updated-at: stacks-block-height
      })
    )
    
    ;; Make property available again
    (match (map-get? properties { property-id: property-id })
      property-data (map-set properties
        { property-id: property-id }
        (merge property-data { is-available: true, updated-at: stacks-block-height })
      )
      false
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get property details
(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

;; Get lease details
(define-read-only (get-lease (lease-id uint))
  (map-get? leases { lease-id: lease-id })
)

;; Get application details
(define-read-only (get-application (application-id uint))
  (map-get? rental-applications { application-id: application-id })
)

;; Check if agent is authorized
(define-read-only (is-agent-authorized (agent principal))
  (default-to false
    (get authorized (map-get? authorized-agents { agent: agent }))
  )
)

;; Get agent details
(define-read-only (get-agent-details (agent principal))
  (map-get? authorized-agents { agent: agent })
)

;; Get property count
(define-read-only (get-property-count)
  (- (var-get next-property-id) u1)
)

;; Get lease count
(define-read-only (get-lease-count)
  (- (var-get next-lease-id) u1)
)

;; Get application count
(define-read-only (get-application-count)
  (- (var-get next-application-id) u1)
)

;; Check lease status
(define-read-only (check-lease-status (lease-id uint))
  (match (map-get? leases { lease-id: lease-id })
    lease-data (some {
      status: (get status lease-data),
      is-expired: (< (get lease-end lease-data) stacks-block-height),
      days-remaining: (if (> (get lease-end lease-data) stacks-block-height)
                       (- (get lease-end lease-data) stacks-block-height)
                       u0)
    })
    none
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)

;; title: lease-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

