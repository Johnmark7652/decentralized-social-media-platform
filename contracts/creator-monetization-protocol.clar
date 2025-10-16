
;; Creator Monetization Protocol
;; Facilitates direct creator payments and subscriptions

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-SUBSCRIPTION-NOT-FOUND (err u102))
(define-constant ERR-SUBSCRIPTION-EXISTS (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant ERR-EXPIRED-SUBSCRIPTION (err u105))
(define-constant ERR-INVALID-SUBSCRIPTION (err u106))

;; STX amounts in ustx
(define-constant MIN-TIP-AMOUNT u1000) ;; 0.001 STX
(define-constant MIN-SUBSCRIPTION-AMOUNT u100000) ;; 0.1 STX

;; Data Maps
(define-map creator-profiles
  { creator: principal }
  {
    earnings: uint,
    total-subscribers: uint,
    subscription-price: uint,
    subscription-duration: uint
  }
)

(define-map subscriptions
  { subscriber: principal, creator: principal }
  {
    start-height: uint,
    end-height: uint,
    amount: uint
  }
)

(define-map content-payments
  { content-hash: (buff 32) }
  {
    creator: principal,
    total-earnings: uint,
    pay-per-view-amount: uint
  }
)

;; Public Functions

;; Initialize or update creator profile
(define-public (initialize-creator-profile 
    (subscription-price uint)
    (subscription-duration uint))
  (let
    (
      (caller tx-sender)
      (existing-profile (map-get? creator-profiles {creator: caller}))
    )
    (asserts! (>= subscription-price MIN-SUBSCRIPTION-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (> subscription-duration u0) ERR-INVALID-SUBSCRIPTION)
    
    (map-set creator-profiles
      {creator: caller}
      {
        earnings: (default-to u0 (get earnings existing-profile)),
        total-subscribers: (default-to u0 (get total-subscribers existing-profile)),
        subscription-price: subscription-price,
        subscription-duration: subscription-duration
      }
    )
    
    (ok true)
  )
)

;; Subscribe to a creator
(define-public (subscribe-to-creator (creator principal))
  (let
    (
      (caller tx-sender)
      (creator-profile (unwrap! (map-get? creator-profiles {creator: creator}) ERR-SUBSCRIPTION-NOT-FOUND))
      (subscription-price (get subscription-price creator-profile))
      (subscription-duration (get subscription-duration creator-profile))
      (existing-subscription (map-get? subscriptions {subscriber: caller, creator: creator}))
    )
    (asserts! (is-none existing-subscription) ERR-SUBSCRIPTION-EXISTS)
    
    ;; Transfer subscription amount
    (try! (stx-transfer? subscription-price caller creator))
    
    ;; Update creator profile
    (map-set creator-profiles
      {creator: creator}
      (merge creator-profile
        {
          earnings: (+ (get earnings creator-profile) subscription-price),
          total-subscribers: (+ (get total-subscribers creator-profile) u1)
        }
      )
    )
    
    ;; Create subscription
    (map-set subscriptions
      {subscriber: caller, creator: creator}
      {
        start-height: u0,
        end-height: (+ u0 subscription-duration),
        amount: subscription-price
      }
    )
    
    (ok true)
  )
)

;; Send tip to creator
(define-public (tip-creator 
    (creator principal)
    (amount uint)
    (content-hash (optional (buff 32))))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (>= amount MIN-TIP-AMOUNT) ERR-INVALID-AMOUNT)
    
    ;; Transfer tip amount
    (try! (stx-transfer? amount caller creator))
    
    ;; Update creator earnings
    (match (map-get? creator-profiles {creator: creator})
      profile (map-set creator-profiles
        {creator: creator}
        (merge profile {earnings: (+ (get earnings profile) amount)}))
      (map-set creator-profiles
        {creator: creator}
        {
          earnings: amount,
          total-subscribers: u0,
          subscription-price: u0,
          subscription-duration: u0
        }
      )
    )
    
    ;; Update content earnings if content hash provided
    (match content-hash
      content-id (match (map-get? content-payments {content-hash: content-id})
        payment (map-set content-payments
          {content-hash: content-id}
          (merge payment {total-earnings: (+ (get total-earnings payment) amount)}))
        (map-set content-payments
          {content-hash: content-id}
          {
            creator: creator,
            total-earnings: amount,
            pay-per-view-amount: u0
          }
        ))
      true
    )
    
    (ok true)
  )
)

;; Setup pay-per-view content
(define-public (setup-pay-per-view
    (content-hash (buff 32))
    (amount uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (>= amount MIN-TIP-AMOUNT) ERR-INVALID-AMOUNT)
    
    (map-set content-payments
      {content-hash: content-hash}
      {
        creator: caller,
        total-earnings: u0,
        pay-per-view-amount: amount
      }
    )
    
    (ok true)
  )
)

;; Pay for content view
(define-public (pay-for-content-view (content-hash (buff 32)))
  (let
    (
      (caller tx-sender)
      (payment-info (unwrap! (map-get? content-payments {content-hash: content-hash}) ERR-SUBSCRIPTION-NOT-FOUND))
      (creator (get creator payment-info))
      (amount (get pay-per-view-amount payment-info))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Transfer payment amount
    (try! (stx-transfer? amount caller creator))
    
    ;; Update content earnings
    (map-set content-payments
      {content-hash: content-hash}
      (merge payment-info {total-earnings: (+ (get total-earnings payment-info) amount)})
    )
    
    ;; Update creator earnings
    (match (map-get? creator-profiles {creator: creator})
      profile (map-set creator-profiles
        {creator: creator}
        (merge profile {earnings: (+ (get earnings profile) amount)}))
      (map-set creator-profiles
        {creator: creator}
        {
          earnings: amount,
          total-subscribers: u0,
          subscription-price: u0,
          subscription-duration: u0
        }
      )
    )
    
    (ok true)
  )
)

;; Read Only Functions

;; Get creator profile
(define-read-only (get-creator-profile (creator principal))
  (map-get? creator-profiles {creator: creator})
)

;; Get subscription details
(define-read-only (get-subscription-details (subscriber principal) (creator principal))
  (map-get? subscriptions {subscriber: subscriber, creator: creator})
)

;; Get content payment info
(define-read-only (get-content-payment-info (content-hash (buff 32)))
  (map-get? content-payments {content-hash: content-hash})
)

;; Check if subscription is active
(define-read-only (is-subscription-active (subscriber principal) (creator principal))
  (match (map-get? subscriptions {subscriber: subscriber, creator: creator})
    subscription (< u0 (get end-height subscription))
    false
  )
)

;; Private Functions

;; Helper to calculate subscription end height
(define-private (calculate-subscription-end-height (duration uint))
  (+ u0 duration)
)

