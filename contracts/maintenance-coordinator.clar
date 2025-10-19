;; Maintenance Coordinator Contract
;; Handles maintenance requests and contractor payments

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-already-exists (err u302))
(define-constant err-unauthorized (err u303))
(define-constant err-invalid-data (err u304))
(define-constant err-invalid-status (err u305))
(define-constant err-budget-exceeded (err u306))
(define-constant err-work-not-completed (err u307))

;; Data Variables
(define-data-var next-request-id uint u1)
(define-data-var next-contractor-id uint u1)
(define-data-var next-work-order-id uint u1)

;; Data Maps
(define-map maintenance-requests
  { request-id: uint }
  {
    property-id: uint,
    tenant: principal,
    landlord: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    priority: (string-ascii 10),
    category: (string-ascii 50),
    status: (string-ascii 20),
    created-at: uint,
    updated-at: uint,
    assigned-contractor: (optional uint),
    estimated-cost: uint,
    actual-cost: uint,
    completion-date: (optional uint),
    tenant-rating: (optional uint),
    photos: (string-ascii 200)
  }
)

(define-map contractors
  { contractor-id: uint }
  {
    contractor: principal,
    company-name: (string-ascii 100),
    specialties: (list 10 (string-ascii 50)),
    license-number: (string-ascii 50),
    insurance-verified: bool,
    rating: uint,
    total-jobs: uint,
    completed-jobs: uint,
    average-response-time: uint,
    hourly-rate: uint,
    is-available: bool,
    created-at: uint,
    last-active: uint
  }
)

(define-map work-orders
  { work-order-id: uint }
  {
    request-id: uint,
    contractor-id: uint,
    property-id: uint,
    work-description: (string-ascii 500),
    materials-needed: (string-ascii 300),
    estimated-hours: uint,
    hourly-rate: uint,
    material-cost: uint,
    total-estimate: uint,
    actual-hours: uint,
    actual-cost: uint,
    start-date: uint,
    completion-date: (optional uint),
    status: (string-ascii 20),
    quality-rating: (optional uint),
    payment-status: (string-ascii 20)
  }
)

(define-map contractor-payments
  { work-order-id: uint }
  {
    contractor-id: uint,
    amount: uint,
    payment-date: uint,
    payment-method: (string-ascii 30),
    transaction-reference: (string-ascii 100),
    approved-by: principal
  }
)

(define-map maintenance-budgets
  { property-id: uint }
  {
    annual-budget: uint,
    spent-amount: uint,
    remaining-budget: uint,
    emergency-reserve: uint,
    last-updated: uint
  }
)

(define-map emergency-contacts
  { property-id: uint }
  {
    emergency-contractors: (list 5 uint),
    after-hours-contact: (string-ascii 100),
    emergency-procedures: (string-ascii 500)
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-property-landlord (property-id uint) (user principal))
  ;; This would integrate with lease-manager contract in a real implementation
  true ;; Simplified for this example
)

(define-private (is-property-tenant (property-id uint) (user principal))
  ;; This would integrate with lease-manager contract in a real implementation
  true ;; Simplified for this example
)

(define-private (is-contractor-authorized (contractor-id uint))
  (match (map-get? contractors { contractor-id: contractor-id })
    contractor-data (and
      (is-eq tx-sender (get contractor contractor-data))
      (get is-available contractor-data)
    )
    false
  )
)

(define-private (calculate-contractor-rating (current-rating uint) (total-jobs uint) (new-rating uint))
  (if (is-eq total-jobs u0)
    new-rating
    (/ (+ (* current-rating total-jobs) new-rating) (+ total-jobs u1))
  )
)

(define-private (is-valid-priority (priority (string-ascii 10)))
  (or
    (is-eq priority "low")
    (is-eq priority "medium")
    (is-eq priority "high")
    (is-eq priority "emergency")
  )
)

(define-private (get-priority-response-time (priority (string-ascii 10)))
  (if (is-eq priority "emergency")
    u1 ;; 1 hour
    (if (is-eq priority "high")
      u24 ;; 24 hours
      (if (is-eq priority "medium")
        u72 ;; 72 hours
        u168 ;; 1 week
      )
    )
  )
)

;; Public Functions

;; Register contractor
(define-public (register-contractor
  (company-name (string-ascii 100))
  (specialties (list 10 (string-ascii 50)))
  (license-number (string-ascii 50))
  (hourly-rate uint)
)
  (let (
    (contractor-id (var-get next-contractor-id))
  )
    (asserts! (> (len company-name) u0) err-invalid-data)
    (asserts! (> hourly-rate u0) err-invalid-data)
    
    (map-set contractors
      { contractor-id: contractor-id }
      {
        contractor: tx-sender,
        company-name: company-name,
        specialties: specialties,
        license-number: license-number,
        insurance-verified: false,
        rating: u5, ;; Default 5-star rating
        total-jobs: u0,
        completed-jobs: u0,
        average-response-time: u0,
        hourly-rate: hourly-rate,
        is-available: true,
        created-at: stacks-block-height,
        last-active: stacks-block-height
      }
    )
    
    (var-set next-contractor-id (+ contractor-id u1))
    (ok contractor-id)
  )
)

;; Submit maintenance request
(define-public (submit-maintenance-request
  (property-id uint)
  (title (string-ascii 100))
  (description (string-ascii 500))
  (priority (string-ascii 10))
  (category (string-ascii 50))
  (photos (string-ascii 200))
)
  (let (
    (request-id (var-get next-request-id))
  )
    (asserts! (is-property-tenant property-id tx-sender) err-unauthorized)
    (asserts! (is-valid-priority priority) err-invalid-data)
    (asserts! (> (len title) u0) err-invalid-data)
    (asserts! (> (len description) u0) err-invalid-data)
    
    (map-set maintenance-requests
      { request-id: request-id }
      {
        property-id: property-id,
        tenant: tx-sender,
        landlord: tx-sender, ;; Would be retrieved from property data
        title: title,
        description: description,
        priority: priority,
        category: category,
        status: "submitted",
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        assigned-contractor: none,
        estimated-cost: u0,
        actual-cost: u0,
        completion-date: none,
        tenant-rating: none,
        photos: photos
      }
    )
    
    (var-set next-request-id (+ request-id u1))
    (ok request-id)
  )
)

;; Assign contractor to request
(define-public (assign-contractor (request-id uint) (contractor-id uint))
  (let (
    (request-data (unwrap! (map-get? maintenance-requests { request-id: request-id }) err-not-found))
    (contractor-data (unwrap! (map-get? contractors { contractor-id: contractor-id }) err-not-found))
  )
    (asserts! (is-property-landlord (get property-id request-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status request-data) "submitted") err-invalid-status)
    (asserts! (get is-available contractor-data) err-unauthorized)
    
    (map-set maintenance-requests
      { request-id: request-id }
      (merge request-data {
        assigned-contractor: (some contractor-id),
        status: "assigned",
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Create work order
(define-public (create-work-order
  (request-id uint)
  (work-description (string-ascii 500))
  (materials-needed (string-ascii 300))
  (estimated-hours uint)
  (material-cost uint)
)
  (let (
    (work-order-id (var-get next-work-order-id))
    (request-data (unwrap! (map-get? maintenance-requests { request-id: request-id }) err-not-found))
    (contractor-id (unwrap! (get assigned-contractor request-data) err-not-found))
    (contractor-data (unwrap! (map-get? contractors { contractor-id: contractor-id }) err-not-found))
    (total-estimate (+ (* estimated-hours (get hourly-rate contractor-data)) material-cost))
  )
    (asserts! (is-contractor-authorized contractor-id) err-unauthorized)
    (asserts! (is-eq (get status request-data) "assigned") err-invalid-status)
    (asserts! (> estimated-hours u0) err-invalid-data)
    
    (map-set work-orders
      { work-order-id: work-order-id }
      {
        request-id: request-id,
        contractor-id: contractor-id,
        property-id: (get property-id request-data),
        work-description: work-description,
        materials-needed: materials-needed,
        estimated-hours: estimated-hours,
        hourly-rate: (get hourly-rate contractor-data),
        material-cost: material-cost,
        total-estimate: total-estimate,
        actual-hours: u0,
        actual-cost: u0,
        start-date: stacks-block-height,
        completion-date: none,
        status: "in-progress",
        quality-rating: none,
        payment-status: "pending"
      }
    )
    
    ;; Update request status
    (map-set maintenance-requests
      { request-id: request-id }
      (merge request-data {
        status: "in-progress",
        estimated-cost: total-estimate,
        updated-at: stacks-block-height
      })
    )
    
    (var-set next-work-order-id (+ work-order-id u1))
    (ok work-order-id)
  )
)

;; Complete work order
(define-public (complete-work-order
  (work-order-id uint)
  (actual-hours uint)
  (additional-materials uint)
  (completion-notes (string-ascii 500))
)
  (let (
    (work-order-data (unwrap! (map-get? work-orders { work-order-id: work-order-id }) err-not-found))
    (contractor-id (get contractor-id work-order-data))
    (actual-cost (+ (* actual-hours (get hourly-rate work-order-data)) (get material-cost work-order-data) additional-materials))
  )
    (asserts! (is-contractor-authorized contractor-id) err-unauthorized)
    (asserts! (is-eq (get status work-order-data) "in-progress") err-invalid-status)
    (asserts! (> actual-hours u0) err-invalid-data)
    
    ;; Update work order
    (map-set work-orders
      { work-order-id: work-order-id }
      (merge work-order-data {
        actual-hours: actual-hours,
        actual-cost: actual-cost,
        completion-date: (some stacks-block-height),
        status: "completed"
      })
    )
    
    ;; Update maintenance request
    (match (map-get? maintenance-requests { request-id: (get request-id work-order-data) })
      request-data (map-set maintenance-requests
        { request-id: (get request-id work-order-data) }
        (merge request-data {
          status: "completed",
          actual-cost: actual-cost,
          completion-date: (some stacks-block-height),
          updated-at: stacks-block-height
        })
      )
      false
    )
    
    ;; Update contractor stats
    (map-set contractors
      { contractor-id: contractor-id }
      (merge (unwrap-panic (map-get? contractors { contractor-id: contractor-id })) {
        completed-jobs: (+ (get completed-jobs (unwrap-panic (map-get? contractors { contractor-id: contractor-id }))) u1),
        last-active: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Process contractor payment
(define-public (process-payment
  (work-order-id uint)
  (payment-method (string-ascii 30))
  (transaction-reference (string-ascii 100))
)
  (let (
    (work-order-data (unwrap! (map-get? work-orders { work-order-id: work-order-id }) err-not-found))
    (contractor-id (get contractor-id work-order-data))
  )
    (asserts! (is-property-landlord (get property-id work-order-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status work-order-data) "completed") err-work-not-completed)
    (asserts! (is-eq (get payment-status work-order-data) "pending") err-already-exists)
    
    ;; Record payment
    (map-set contractor-payments
      { work-order-id: work-order-id }
      {
        contractor-id: contractor-id,
        amount: (get actual-cost work-order-data),
        payment-date: stacks-block-height,
        payment-method: payment-method,
        transaction-reference: transaction-reference,
        approved-by: tx-sender
      }
    )
    
    ;; Update work order payment status
    (map-set work-orders
      { work-order-id: work-order-id }
      (merge work-order-data { payment-status: "paid" })
    )
    
    (ok true)
  )
)

;; Rate contractor performance
(define-public (rate-contractor (work-order-id uint) (rating uint))
  (let (
    (work-order-data (unwrap! (map-get? work-orders { work-order-id: work-order-id }) err-not-found))
    (contractor-id (get contractor-id work-order-data))
    (contractor-data (unwrap! (map-get? contractors { contractor-id: contractor-id }) err-not-found))
  )
    (asserts! (is-property-landlord (get property-id work-order-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status work-order-data) "completed") err-work-not-completed)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-data)
    
    ;; Update work order rating
    (map-set work-orders
      { work-order-id: work-order-id }
      (merge work-order-data { quality-rating: (some rating) })
    )
    
    ;; Update contractor rating
    (let (
      (new-rating (calculate-contractor-rating (get rating contractor-data) (get total-jobs contractor-data) rating))
    )
      (map-set contractors
        { contractor-id: contractor-id }
        (merge contractor-data {
          rating: new-rating,
          total-jobs: (+ (get total-jobs contractor-data) u1)
        })
      )
    )
    
    (ok true)
  )
)

;; Set maintenance budget
(define-public (set-maintenance-budget
  (property-id uint)
  (annual-budget uint)
  (emergency-reserve uint)
)
  (begin
    (asserts! (is-property-landlord property-id tx-sender) err-unauthorized)
    (asserts! (> annual-budget u0) err-invalid-data)
    
    (map-set maintenance-budgets
      { property-id: property-id }
      {
        annual-budget: annual-budget,
        spent-amount: u0,
        remaining-budget: annual-budget,
        emergency-reserve: emergency-reserve,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get maintenance request
(define-read-only (get-maintenance-request (request-id uint))
  (map-get? maintenance-requests { request-id: request-id })
)

;; Get contractor details
(define-read-only (get-contractor (contractor-id uint))
  (map-get? contractors { contractor-id: contractor-id })
)

;; Get work order
(define-read-only (get-work-order (work-order-id uint))
  (map-get? work-orders { work-order-id: work-order-id })
)

;; Get contractor payment
(define-read-only (get-contractor-payment (work-order-id uint))
  (map-get? contractor-payments { work-order-id: work-order-id })
)

;; Get maintenance budget
(define-read-only (get-maintenance-budget (property-id uint))
  (map-get? maintenance-budgets { property-id: property-id })
)

;; Get available contractors by specialty
(define-read-only (get-contractors-by-specialty (specialty (string-ascii 50)))
  ;; In a real implementation, this would filter contractors
  ;; For now, returning a simplified response
  (list u1 u2 u3)
)

;; Calculate maintenance costs
(define-read-only (calculate-maintenance-costs (property-id uint) (period uint))
  ;; In a real implementation, this would aggregate costs
  (some {
    total-spent: u1000,
    number-of-requests: u5,
    average-cost: u200,
    emergency-costs: u300
  })
)

;; Get request count
(define-read-only (get-request-count)
  (- (var-get next-request-id) u1)
)

;; Get contractor count
(define-read-only (get-contractor-count)
  (- (var-get next-contractor-id) u1)
)

;; Get work order count
(define-read-only (get-work-order-count)
  (- (var-get next-work-order-id) u1)
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)

;; title: maintenance-coordinator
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

