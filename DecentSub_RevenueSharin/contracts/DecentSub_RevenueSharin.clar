;; Decentralized Subscription Revenue Sharing Contract
;; A smart contract for managing subscriptions and distributing revenue among stakeholders

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-subscription-expired (err u106))
(define-constant err-invalid-share (err u107))
(define-constant err-zero-amount (err u108))

;; Subscription duration in seconds (30 days)
(define-constant subscription-duration u2592000)

;; Data Variables
(define-data-var platform-fee-percentage uint u10) ;; 10% platform fee
(define-data-var total-revenue uint u0)
(define-data-var total-subscribers uint u0)

;; Data Maps

;; Service providers (content creators, service providers)
(define-map providers
  principal
  {
    name: (string-ascii 50),
    active: bool,
    total-earned: uint,
    subscriber-count: uint
  }
)

;; Revenue share stakeholders for each provider
(define-map stakeholders
  { provider: principal, stakeholder: principal }
  {
    share-percentage: uint,
    total-earned: uint
  }
)

;; Subscription plans
(define-map subscription-plans
  { provider: principal, plan-id: uint }
  {
    name: (string-ascii 50),
    price: uint,
    active: bool
  }
)

;; Active subscriptions
(define-map subscriptions
  { subscriber: principal, provider: principal }
  {
    plan-id: uint,
    start-time: uint,
    end-time: uint,
    active: bool
  }
)

;; Provider plan counter
(define-map provider-plan-count principal uint)

;; Pending withdrawals for stakeholders
(define-map pending-withdrawals principal uint)

;; Read-only functions

(define-read-only (get-provider (provider principal))
  (map-get? providers provider)
)

(define-read-only (get-stakeholder (provider principal) (stakeholder principal))
  (map-get? stakeholders { provider: provider, stakeholder: stakeholder })
)

(define-read-only (get-subscription-plan (provider principal) (plan-id uint))
  (map-get? subscription-plans { provider: provider, plan-id: plan-id })
)

(define-read-only (get-subscription (subscriber principal) (provider principal))
  (map-get? subscriptions { subscriber: subscriber, provider: provider })
)

(define-read-only (get-platform-fee)
  (ok (var-get platform-fee-percentage))
)

(define-read-only (get-total-revenue)
  (ok (var-get total-revenue))
)

(define-read-only (get-pending-withdrawal (stakeholder principal))
  (ok (default-to u0 (map-get? pending-withdrawals stakeholder)))
)

(define-read-only (is-subscription-active (subscriber principal) (provider principal) (current-time uint))
  (match (map-get? subscriptions { subscriber: subscriber, provider: provider })
    sub (and (get active sub) (>= (get end-time sub) current-time))
    false
  )
)

;; Public functions

;; Register as a provider
(define-public (register-provider (name (string-ascii 50)))
  (let ((provider tx-sender))
    (asserts! (is-none (map-get? providers provider)) err-already-exists)
    (ok (map-set providers provider {
      name: name,
      active: true,
      total-earned: u0,
      subscriber-count: u0
    }))
  )
)

;; Add stakeholder with revenue share percentage
(define-public (add-stakeholder (stakeholder principal) (share-percentage uint))
  (let ((provider tx-sender))
    (asserts! (is-some (map-get? providers provider)) err-not-found)
    (asserts! (<= share-percentage u100) err-invalid-share)
    (asserts! (is-none (map-get? stakeholders { provider: provider, stakeholder: stakeholder })) err-already-exists)
    (ok (map-set stakeholders 
      { provider: provider, stakeholder: stakeholder }
      {
        share-percentage: share-percentage,
        total-earned: u0
      }
    ))
  )
)

;; Create subscription plan
(define-public (create-subscription-plan (name (string-ascii 50)) (price uint))
  (let (
    (provider tx-sender)
    (current-count (default-to u0 (map-get? provider-plan-count provider)))
    (new-plan-id (+ current-count u1))
  )
    (asserts! (is-some (map-get? providers provider)) err-not-found)
    (asserts! (> price u0) err-invalid-amount)
    (map-set provider-plan-count provider new-plan-id)
    (ok (map-set subscription-plans
      { provider: provider, plan-id: new-plan-id }
      {
        name: name,
        price: price,
        active: true
      }
    ))
  )
)

;; Subscribe to a plan
(define-public (subscribe (provider principal) (plan-id uint) (current-time uint))
  (let (
    (subscriber tx-sender)
    (plan (unwrap! (map-get? subscription-plans { provider: provider, plan-id: plan-id }) err-not-found))
    (price (get price plan))
    (end-time (+ current-time subscription-duration))
  )
    (asserts! (get active plan) err-not-found)
    (try! (stx-transfer? price subscriber (as-contract tx-sender)))
    
    ;; Distribute revenue
    (try! (distribute-revenue provider price))
    
    ;; Update subscription
    (map-set subscriptions
      { subscriber: subscriber, provider: provider }
      {
        plan-id: plan-id,
        start-time: current-time,
        end-time: end-time,
        active: true
      }
    )
    
    ;; Update stats
    (var-set total-revenue (+ (var-get total-revenue) price))
    (var-set total-subscribers (+ (var-get total-subscribers) u1))
    
    (ok true)
  )
)

;; Renew subscription
(define-public (renew-subscription (provider principal) (current-time uint))
  (let (
    (subscriber tx-sender)
    (sub (unwrap! (map-get? subscriptions { subscriber: subscriber, provider: provider }) err-not-found))
    (plan (unwrap! (map-get? subscription-plans { provider: provider, plan-id: (get plan-id sub) }) err-not-found))
    (price (get price plan))
    (new-end-time (+ current-time subscription-duration))
  )
    (try! (stx-transfer? price subscriber (as-contract tx-sender)))
    
    ;; Distribute revenue
    (try! (distribute-revenue provider price))
    
    ;; Update subscription
    (map-set subscriptions
      { subscriber: subscriber, provider: provider }
      {
        plan-id: (get plan-id sub),
        start-time: current-time,
        end-time: new-end-time,
        active: true
      }
    )
    
    ;; Update stats
    (var-set total-revenue (+ (var-get total-revenue) price))
    
    (ok true)
  )
)

;; Private function to distribute revenue
(define-private (distribute-revenue (provider principal) (amount uint))
  (let (
    (platform-fee (/ (* amount (var-get platform-fee-percentage)) u100))
    (provider-revenue (- amount platform-fee))
    (prov (unwrap! (map-get? providers provider) err-not-found))
  )
    ;; Update provider earnings
    (map-set providers provider 
      (merge prov { total-earned: (+ (get total-earned prov) provider-revenue) })
    )
    
    ;; Add to provider's pending withdrawal
    (map-set pending-withdrawals 
      provider 
      (+ (default-to u0 (map-get? pending-withdrawals provider)) provider-revenue)
    )
    
    (ok true)
  )
)

;; Distribute to stakeholders
(define-public (distribute-to-stakeholder (stakeholder principal) (amount uint))
  (let (
    (provider tx-sender)
    (stakeholder-info (unwrap! (map-get? stakeholders { provider: provider, stakeholder: stakeholder }) err-not-found))
    (provider-balance (default-to u0 (map-get? pending-withdrawals provider)))
  )
    (asserts! (>= provider-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-zero-amount)
    
    ;; Deduct from provider
    (map-set pending-withdrawals provider (- provider-balance amount))
    
    ;; Add to stakeholder
    (map-set pending-withdrawals 
      stakeholder 
      (+ (default-to u0 (map-get? pending-withdrawals stakeholder)) amount)
    )
    
    ;; Update stakeholder earnings
    (map-set stakeholders
      { provider: provider, stakeholder: stakeholder }
      (merge stakeholder-info { total-earned: (+ (get total-earned stakeholder-info) amount) })
    )
    
    (ok true)
  )
)

;; Withdraw earnings
(define-public (withdraw)
  (let (
    (stakeholder tx-sender)
    (balance (default-to u0 (map-get? pending-withdrawals stakeholder)))
  )
    (asserts! (> balance u0) err-insufficient-balance)
    (map-set pending-withdrawals stakeholder u0)
    (as-contract (stx-transfer? balance tx-sender stakeholder))
  )
)

;; Cancel subscription
(define-public (cancel-subscription (provider principal))
  (let (
    (subscriber tx-sender)
    (sub (unwrap! (map-get? subscriptions { subscriber: subscriber, provider: provider }) err-not-found))
  )
    (ok (map-set subscriptions
      { subscriber: subscriber, provider: provider }
      (merge sub { active: false })
    ))
  )
)

;; Admin functions

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u100) err-invalid-share)
    (ok (var-set platform-fee-percentage new-fee))
  )
)

(define-public (deactivate-provider (provider principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? providers provider)
      prov (ok (map-set providers provider (merge prov { active: false })))
      err-not-found
    )
  )
)