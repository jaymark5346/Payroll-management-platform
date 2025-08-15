;; Payroll Management Smart Contract
;; Handles employee management, salary calculations, tax deductions, and direct deposits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-tax-rate (err u106))

;; Data Variables
(define-data-var contract-balance uint u0)
(define-data-var next-employee-id uint u1)
(define-data-var current-timestamp uint u1)
(define-data-var federal-tax-rate uint u2200) ;; 22% represented as 2200 (divide by 10000)
(define-data-var state-tax-rate uint u500)    ;; 5% represented as 500 (divide by 10000)
(define-data-var social-security-rate uint u620) ;; 6.2% represented as 620 (divide by 10000)
(define-data-var medicare-rate uint u145)     ;; 1.45% represented as 145 (divide by 10000)

;; Data Maps
(define-map employees 
  { employee-id: uint }
  { 
    wallet-address: principal,
    name: (string-ascii 50),
    position: (string-ascii 50),
    salary: uint,
    is-active: bool,
    hire-date: uint
  })

(define-map employee-address-to-id
  { wallet-address: principal }
  { employee-id: uint })

(define-map payroll-history
  { employee-id: uint, pay-period: uint }
  {
    gross-pay: uint,
    federal-tax: uint,
    state-tax: uint,
    social-security: uint,
    medicare: uint,
    net-pay: uint,
    payment-date: uint,
    is-paid: bool
  })

(define-map company-admins
  { admin-address: principal }
  { is-admin: bool })

;; Initialize contract owner as admin
(map-set company-admins { admin-address: contract-owner } { is-admin: true })

;; Read-only functions
;; Get employee details
(define-read-only (get-employee (employee-id uint))
  (map-get? employees { employee-id: employee-id }))

;; Get employee ID by wallet address
(define-read-only (get-employee-id (wallet-address principal))
  (map-get? employee-address-to-id { wallet-address: wallet-address }))

;; Get payroll history
(define-read-only (get-payroll-record (employee-id uint) (pay-period uint))
  (map-get? payroll-history { employee-id: employee-id, pay-period: pay-period }))

;; Check if user is admin
(define-read-only (is-admin (user principal))
  (default-to false (get is-admin (map-get? company-admins { admin-address: user }))))

;; Get current timestamp
(define-read-only (get-current-timestamp)
  (var-get current-timestamp))

;; Increment timestamp (private function)
(define-private (increment-timestamp)
  (begin
    (var-set current-timestamp (+ (var-get current-timestamp) u1))
    (var-get current-timestamp)))

;; Get contract balance
(define-read-only (get-contract-balance)
  (var-get contract-balance))
(define-read-only (get-tax-rates)
  {
    federal-tax-rate: (var-get federal-tax-rate),
    state-tax-rate: (var-get state-tax-rate),
    social-security-rate: (var-get social-security-rate),
    medicare-rate: (var-get medicare-rate)
  })

;; Calculate net pay after taxes
(define-read-only (calculate-net-pay (gross-pay uint))
  (let 
    (
      (federal-tax (/ (* gross-pay (var-get federal-tax-rate)) u10000))
      (state-tax (/ (* gross-pay (var-get state-tax-rate)) u10000))
      (social-security (/ (* gross-pay (var-get social-security-rate)) u10000))
      (medicare (/ (* gross-pay (var-get medicare-rate)) u10000))
      (total-deductions (+ federal-tax (+ state-tax (+ social-security medicare))))
    )
    {
      gross-pay: gross-pay,
      federal-tax: federal-tax,
      state-tax: state-tax,
      social-security: social-security,
      medicare: medicare,
      total-deductions: total-deductions,
      net-pay: (- gross-pay total-deductions)
    }))

;; Private functions

;; Check if caller is admin
(define-private (assert-admin)
  (ok (asserts! (or (is-eq tx-sender contract-owner) (is-admin tx-sender)) err-unauthorized)))

;; Public functions

;; Add admin (only contract owner can do this)
(define-public (add-admin (admin-address principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set company-admins { admin-address: admin-address } { is-admin: true }))))

;; Remove admin (only contract owner can do this)
(define-public (remove-admin (admin-address principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-delete company-admins { admin-address: admin-address }))))

;; Add employee (only admins can do this)
(define-public (add-employee 
  (wallet-address principal) 
  (name (string-ascii 50)) 
  (position (string-ascii 50)) 
  (salary uint))
  (let 
    (
      (employee-id (var-get next-employee-id))
      (current-time (increment-timestamp))
    )
    (try! (assert-admin))
    (asserts! (is-none (map-get? employee-address-to-id { wallet-address: wallet-address })) err-already-exists)
    (asserts! (> salary u0) err-invalid-amount)
    
    (map-set employees 
      { employee-id: employee-id }
      {
        wallet-address: wallet-address,
        name: name,
        position: position,
        salary: salary,
        is-active: true,
        hire-date: current-time
      })
    
    (map-set employee-address-to-id 
      { wallet-address: wallet-address } 
      { employee-id: employee-id })
    
    (var-set next-employee-id (+ employee-id u1))
    (ok employee-id)))

;; Update employee salary (only admins)
(define-public (update-employee-salary (employee-id uint) (new-salary uint))
  (let 
    (
      (employee (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
    )
    (try! (assert-admin))
    (asserts! (> new-salary u0) err-invalid-amount)
    
    (map-set employees 
      { employee-id: employee-id }
      (merge employee { salary: new-salary }))
    (ok true)))

;; Deactivate employee (only admins)
(define-public (deactivate-employee (employee-id uint))
  (let 
    (
      (employee (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
    )
    (try! (assert-admin))
    
    (map-set employees 
      { employee-id: employee-id }
      (merge employee { is-active: false }))
    (ok true)))

;; Reactivate employee (only admins)
(define-public (reactivate-employee (employee-id uint))
  (let 
    (
      (employee (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
    )
    (try! (assert-admin))
    
    (map-set employees 
      { employee-id: employee-id }
      (merge employee { is-active: true }))
    (ok true)))

;; Update tax rates (only contract owner)
(define-public (update-tax-rates 
  (federal uint) 
  (state uint) 
  (social-security uint) 
  (medicare uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= federal u5000) err-invalid-tax-rate) ;; Max 50%
    (asserts! (<= state u2000) err-invalid-tax-rate)   ;; Max 20%
    (asserts! (<= social-security u1000) err-invalid-tax-rate) ;; Max 10%
    (asserts! (<= medicare u500) err-invalid-tax-rate) ;; Max 5%
    
    (var-set federal-tax-rate federal)
    (var-set state-tax-rate state)
    (var-set social-security-rate social-security)
    (var-set medicare-rate medicare)
    (ok true)))

;; Fund contract (anyone can fund)
(define-public (fund-contract (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set contract-balance (+ (var-get contract-balance) amount))
    (ok true)))

;; Process payroll for an employee (only admins)
(define-public (process-payroll (employee-id uint) (pay-period uint))
  (let 
    (
      (employee (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
      (gross-pay (get salary employee))
      (pay-calculation (calculate-net-pay gross-pay))
      (net-pay (get net-pay pay-calculation))
      (employee-wallet (get wallet-address employee))
      (payment-time (increment-timestamp))
    )
    (try! (assert-admin))
    (asserts! (get is-active employee) err-unauthorized)
    (asserts! (>= (var-get contract-balance) net-pay) err-insufficient-funds)
    (asserts! (is-none (map-get? payroll-history { employee-id: employee-id, pay-period: pay-period })) err-already-exists)
    
    ;; Record payroll entry
    (map-set payroll-history 
      { employee-id: employee-id, pay-period: pay-period }
      {
        gross-pay: gross-pay,
        federal-tax: (get federal-tax pay-calculation),
        state-tax: (get state-tax pay-calculation),
        social-security: (get social-security pay-calculation),
        medicare: (get medicare pay-calculation),
        net-pay: net-pay,
        payment-date: payment-time,
        is-paid: true
      })
    
    ;; Transfer payment to employee
    (try! (as-contract (stx-transfer? net-pay tx-sender employee-wallet)))
    (var-set contract-balance (- (var-get contract-balance) net-pay))
    
    (ok {
      employee-id: employee-id,
      pay-period: pay-period,
      gross-pay: gross-pay,
      net-pay: net-pay,
      payment-date: payment-time
    })))

;; Process payroll for multiple employees (batch processing)
(define-public (batch-process-payroll (employee-ids (list 50 uint)) (pay-period uint))
  (begin
    (try! (assert-admin))
    (ok (map process-single-payroll-in-batch 
         (map create-payroll-tuple employee-ids (list pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period pay-period))))))

(define-private (create-payroll-tuple (employee-id uint) (pay-period uint))
  { employee-id: employee-id, pay-period: pay-period })

(define-private (process-single-payroll-in-batch (payroll-data { employee-id: uint, pay-period: uint }))
  (process-payroll (get employee-id payroll-data) (get pay-period payroll-data)))

;; Emergency withdrawal (only contract owner)
(define-public (emergency-withdrawal (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get contract-balance)) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok true)))

;; Get employee's payroll history
(define-read-only (get-employee-payroll-history (employee-id uint) (pay-periods (list 12 uint)))
  (map get-payroll-for-period 
       (map create-history-tuple 
            (list employee-id employee-id employee-id employee-id employee-id employee-id employee-id employee-id employee-id employee-id employee-id employee-id) 
            pay-periods)))

(define-private (create-history-tuple (employee-id uint) (pay-period uint))
  { employee-id: employee-id, pay-period: pay-period })

(define-private (get-payroll-for-period (data { employee-id: uint, pay-period: uint }))
  (map-get? payroll-history { employee-id: (get employee-id data), pay-period: (get pay-period data) }))

;; Get total payments for a pay period
(define-read-only (calculate-total-payroll-cost (employee-ids (list 50 uint)))
  (fold + (map get-employee-salary employee-ids) u0))

(define-private (get-employee-salary (employee-id uint))
  (match (map-get? employees { employee-id: employee-id })
    employee (if (get is-active employee) (get salary employee) u0)
    u0))