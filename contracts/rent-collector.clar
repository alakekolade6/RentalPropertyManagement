;; Rent Collector Contract
;; Automates rent collection and late fee calculations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-paid (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-payment-overdue (err u205))
(define-constant err-insufficient-funds (err u206))

;; Data Variables
(define-data-var next-payment-id uint u1)
(define-data-var next-schedule-id uint u1)

;; Data Maps
(define-map rent-schedules
  { schedule-id: uint }
  {
    lease-id: uint,
    tenant: principal,
    landlord: principal,
    monthly-rent: uint,
    due-date: uint,
    late-fee-rate: uint,
    grace-period: uint,
    auto-collect: bool,
    created-at: uint,
    is-active: bool
  }
)

(define-map rent-payments
  { payment-id: uint }
  {
    schedule-id: uint,
    lease-id: uint,
    tenant: principal,
    amount-due: uint,
    amount-paid: uint,
    late-fees: uint,
    payment-date: uint,
    due-date: uint,
    status: (string-ascii 20),
    payment-method: (string-ascii 30),
    transaction-hash: (optional (buff 32)),
    processed-at: uint
  }
)

(define-map payment-history
  { tenant: principal, period: uint }
  {
    total-paid: uint,
    on-time-payments: uint,
    late-payments: uint,
    missed-payments: uint,
    total-late-fees: uint
  }
)

(define-map auto-payment-settings
  { tenant: principal }
  {
    enabled: bool,
    payment-method: (string-ascii 30),
    backup-method: (string-ascii 30),
    pre-authorized: bool,
    setup-date: uint
  }
)

(define-map landlord-accounts
  { landlord: principal }
  {
    total-collected: uint,
    pending-collection: uint,
    last-collection: uint,
    account-details: (string-ascii 200),
    withdrawal-enabled: bool
  }
)

(define-map late-fee-policies
  { lease-id: uint }
  {
    base-fee: uint,
    daily-rate: uint,
    max-fee: uint,
    grace-period-days: uint,
    compound-daily: bool
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-tenant-authorized (schedule-id uint))
  (match (map-get? rent-schedules { schedule-id: schedule-id })
    schedule-data (is-eq tx-sender (get tenant schedule-data))
    false
  )
)

(define-private (is-landlord-authorized (schedule-id uint))
  (match (map-get? rent-schedules { schedule-id: schedule-id })
    schedule-data (is-eq tx-sender (get landlord schedule-data))
    false
  )
)

(define-private (calculate-late-fees (amount-due uint) (days-late uint) (late-fee-rate uint))
  (if (<= days-late u0)
    u0
    (/ (* amount-due late-fee-rate days-late) u10000) ;; Rate in basis points
  )
)

(define-private (calculate-days-late (due-date uint) (current-date uint))
  (if (> current-date due-date)
    (- current-date due-date)
    u0
  )
)

(define-private (is-payment-overdue (due-date uint) (grace-period uint))
  (> stacks-block-height (+ due-date grace-period))
)

(define-private (update-payment-history (tenant principal) (period uint) (amount uint) (is-late bool))
  (let (
    (current-history (default-to
      { total-paid: u0, on-time-payments: u0, late-payments: u0, missed-payments: u0, total-late-fees: u0 }
      (map-get? payment-history { tenant: tenant, period: period })
    ))
  )
    (map-set payment-history
      { tenant: tenant, period: period }
      {
        total-paid: (+ (get total-paid current-history) amount),
        on-time-payments: (if is-late (get on-time-payments current-history) (+ (get on-time-payments current-history) u1)),
        late-payments: (if is-late (+ (get late-payments current-history) u1) (get late-payments current-history)),
        missed-payments: (get missed-payments current-history),
        total-late-fees: (get total-late-fees current-history)
      }
    )
  )
)

;; Public Functions

;; Create rent schedule
(define-public (create-rent-schedule
  (lease-id uint)
  (tenant principal)
  (monthly-rent uint)
  (due-date uint)
  (late-fee-rate uint)
  (grace-period uint)
)
  (let (
    (schedule-id (var-get next-schedule-id))
  )
    (asserts! (> monthly-rent u0) err-invalid-amount)
    (asserts! (> late-fee-rate u0) err-invalid-amount)
    
    (map-set rent-schedules
      { schedule-id: schedule-id }
      {
        lease-id: lease-id,
        tenant: tenant,
        landlord: tx-sender,
        monthly-rent: monthly-rent,
        due-date: due-date,
        late-fee-rate: late-fee-rate,
        grace-period: grace-period,
        auto-collect: false,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    
    ;; Initialize landlord account
    (map-set landlord-accounts
      { landlord: tx-sender }
      {
        total-collected: u0,
        pending-collection: u0,
        last-collection: u0,
        account-details: "",
        withdrawal-enabled: true
      }
    )
    
    (var-set next-schedule-id (+ schedule-id u1))
    (ok schedule-id)
  )
)

;; Process rent payment
(define-public (process-payment
  (schedule-id uint)
  (amount uint)
  (payment-method (string-ascii 30))
)
  (let (
    (payment-id (var-get next-payment-id))
    (schedule-data (unwrap! (map-get? rent-schedules { schedule-id: schedule-id }) err-not-found))
    (days-late (calculate-days-late (get due-date schedule-data) stacks-block-height))
    (late-fees (calculate-late-fees (get monthly-rent schedule-data) days-late (get late-fee-rate schedule-data)))
    (total-due (+ (get monthly-rent schedule-data) late-fees))
  )
    (asserts! (is-tenant-authorized schedule-id) err-unauthorized)
    (asserts! (>= amount total-due) err-invalid-amount)
    (asserts! (get is-active schedule-data) err-not-found)
    
    ;; Record payment
    (map-set rent-payments
      { payment-id: payment-id }
      {
        schedule-id: schedule-id,
        lease-id: (get lease-id schedule-data),
        tenant: tx-sender,
        amount-due: (get monthly-rent schedule-data),
        amount-paid: amount,
        late-fees: late-fees,
        payment-date: stacks-block-height,
        due-date: (get due-date schedule-data),
        status: "completed",
        payment-method: payment-method,
        transaction-hash: none,
        processed-at: stacks-block-height
      }
    )
    
    ;; Update landlord account
    (match (map-get? landlord-accounts { landlord: (get landlord schedule-data) })
      landlord-data (map-set landlord-accounts
        { landlord: (get landlord schedule-data) }
        (merge landlord-data {
          total-collected: (+ (get total-collected landlord-data) amount),
          last-collection: stacks-block-height
        })
      )
      false
    )
    
    ;; Update payment history
    (update-payment-history tx-sender stacks-block-height amount (> days-late u0))
    
    (var-set next-payment-id (+ payment-id u1))
    (ok payment-id)
  )
)

;; Set up automatic payments
(define-public (setup-auto-payment
  (payment-method (string-ascii 30))
  (backup-method (string-ascii 30))
)
  (begin
    (map-set auto-payment-settings
      { tenant: tx-sender }
      {
        enabled: true,
        payment-method: payment-method,
        backup-method: backup-method,
        pre-authorized: true,
        setup-date: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Process automatic payment
(define-public (process-auto-payment (schedule-id uint))
  (let (
    (schedule-data (unwrap! (map-get? rent-schedules { schedule-id: schedule-id }) err-not-found))
    (auto-settings (map-get? auto-payment-settings { tenant: (get tenant schedule-data) }))
  )
    (asserts! (is-landlord-authorized schedule-id) err-unauthorized)
    (asserts! (get auto-collect schedule-data) err-unauthorized)
    (asserts! (is-some auto-settings) err-not-found)
    (asserts! (get enabled (unwrap-panic auto-settings)) err-unauthorized)
    
    ;; Process payment automatically
    (process-payment schedule-id (get monthly-rent schedule-data) (get payment-method (unwrap-panic auto-settings)))
  )
)

;; Enable/disable auto-collect for schedule
(define-public (toggle-auto-collect (schedule-id uint) (enable bool))
  (let (
    (schedule-data (unwrap! (map-get? rent-schedules { schedule-id: schedule-id }) err-not-found))
  )
    (asserts! (is-landlord-authorized schedule-id) err-unauthorized)
    
    (map-set rent-schedules
      { schedule-id: schedule-id }
      (merge schedule-data { auto-collect: enable })
    )
    (ok true)
  )
)

;; Update rent amount
(define-public (update-rent-amount (schedule-id uint) (new-amount uint))
  (let (
    (schedule-data (unwrap! (map-get? rent-schedules { schedule-id: schedule-id }) err-not-found))
  )
    (asserts! (is-landlord-authorized schedule-id) err-unauthorized)
    (asserts! (> new-amount u0) err-invalid-amount)
    
    (map-set rent-schedules
      { schedule-id: schedule-id }
      (merge schedule-data { monthly-rent: new-amount })
    )
    (ok true)
  )
)

;; Apply late fees manually
(define-public (apply-late-fee (schedule-id uint) (additional-fee uint))
  (let (
    (schedule-data (unwrap! (map-get? rent-schedules { schedule-id: schedule-id }) err-not-found))
  )
    (asserts! (is-landlord-authorized schedule-id) err-unauthorized)
    (asserts! (> additional-fee u0) err-invalid-amount)
    
    ;; Create penalty payment entry
    (let (
      (payment-id (var-get next-payment-id))
    )
      (map-set rent-payments
        { payment-id: payment-id }
        {
          schedule-id: schedule-id,
          lease-id: (get lease-id schedule-data),
          tenant: (get tenant schedule-data),
          amount-due: u0,
          amount-paid: u0,
          late-fees: additional-fee,
          payment-date: u0,
          due-date: stacks-block-height,
          status: "pending",
          payment-method: "manual",
          transaction-hash: none,
          processed-at: stacks-block-height
        }
      )
      
      (var-set next-payment-id (+ payment-id u1))
      (ok payment-id)
    )
  )
)

;; Landlord withdrawal
(define-public (withdraw-funds (amount uint))
  (let (
    (landlord-data (unwrap! (map-get? landlord-accounts { landlord: tx-sender }) err-not-found))
  )
    (asserts! (get withdrawal-enabled landlord-data) err-unauthorized)
    (asserts! (<= amount (get total-collected landlord-data)) err-insufficient-funds)
    
    (map-set landlord-accounts
      { landlord: tx-sender }
      (merge landlord-data {
        total-collected: (- (get total-collected landlord-data) amount),
        last-collection: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get rent schedule
(define-read-only (get-rent-schedule (schedule-id uint))
  (map-get? rent-schedules { schedule-id: schedule-id })
)

;; Get payment details
(define-read-only (get-payment (payment-id uint))
  (map-get? rent-payments { payment-id: payment-id })
)

;; Get payment history
(define-read-only (get-payment-history (tenant principal) (period uint))
  (map-get? payment-history { tenant: tenant, period: period })
)

;; Get auto-payment settings
(define-read-only (get-auto-payment-settings (tenant principal))
  (map-get? auto-payment-settings { tenant: tenant })
)

;; Get landlord account
(define-read-only (get-landlord-account (landlord principal))
  (map-get? landlord-accounts { landlord: landlord })
)

;; Calculate current amount due
(define-read-only (calculate-amount-due (schedule-id uint))
  (match (map-get? rent-schedules { schedule-id: schedule-id })
    schedule-data (let (
      (days-late (calculate-days-late (get due-date schedule-data) stacks-block-height))
      (late-fees (calculate-late-fees (get monthly-rent schedule-data) days-late (get late-fee-rate schedule-data)))
    )
      (some {
        base-rent: (get monthly-rent schedule-data),
        late-fees: late-fees,
        total-due: (+ (get monthly-rent schedule-data) late-fees),
        days-late: days-late,
        is-overdue: (is-payment-overdue (get due-date schedule-data) (get grace-period schedule-data))
      })
    )
    none
  )
)

;; Check payment status
(define-read-only (check-payment-status (schedule-id uint))
  (match (map-get? rent-schedules { schedule-id: schedule-id })
    schedule-data (some {
      is-current: (<= stacks-block-height (get due-date schedule-data)),
      days-overdue: (calculate-days-late (get due-date schedule-data) stacks-block-height),
      next-due-date: (get due-date schedule-data),
      auto-collect-enabled: (get auto-collect schedule-data)
    })
    none
  )
)

;; Get schedule count
(define-read-only (get-schedule-count)
  (- (var-get next-schedule-id) u1)
)

;; Get payment count
(define-read-only (get-payment-count)
  (- (var-get next-payment-id) u1)
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)

;; title: rent-collector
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

