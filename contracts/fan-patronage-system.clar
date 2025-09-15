;; title: fan-patronage-system
;; version: 1.0.0
;; summary: Direct creator support with subscriber benefits and exclusive access
;; description: Fan patronage and subscription system with tiered benefits and governance

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u600))
(define-constant ERR-INVALID-TIER (err u601))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u602))
(define-constant ERR-SUBSCRIPTION-EXPIRED (err u603))
(define-constant ERR-ALREADY-SUBSCRIBED (err u604))
(define-constant ERR-VOTING-CLOSED (err u605))
(define-constant ERR-CONTENT-LOCKED (err u606))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE-PERCENTAGE u3) ;; 3% platform fee
(define-constant MIN-DONATION-AMOUNT u10000) ;; 0.01 STX
(define-constant VOTING-PERIOD u1440) ;; ~10 days in blocks

;; Subscription tier constants
(define-constant TIER-BRONZE "bronze")
(define-constant TIER-SILVER "silver")
(define-constant TIER-GOLD "gold")
(define-constant TIER-PLATINUM "platinum")
(define-constant TIER-CUSTOM "custom")

;; Access level constants
(define-constant ACCESS-PUBLIC u0)
(define-constant ACCESS-BRONZE u1)
(define-constant ACCESS-SILVER u2)
(define-constant ACCESS-GOLD u3)
(define-constant ACCESS-PLATINUM u4)

;; Data structures
(define-map creator-tiers
  { creator: principal, tier: (string-ascii 16) }
  {
    price: uint,
    duration-blocks: uint,
    benefits: (string-ascii 512),
    access-level: uint,
    active: bool,
    subscriber-count: uint,
    total-earned: uint
  }
)

(define-map subscriptions
  { subscriber: principal, creator: principal }
  {
    tier: (string-ascii 16),
    subscribed-at: uint,
    expires-at: uint,
    total-paid: uint,
    auto-renew: bool,
    access-level: uint
  }
)

(define-map exclusive-content
  { content-id: uint }
  {
    creator: principal,
    title: (string-ascii 128),
    description: (string-ascii 512),
    content-hash: (buff 64),
    required-access-level: uint,
    created-at: uint,
    view-count: uint,
    like-count: uint
  }
)

(define-map content-access-log
  { log-id: uint }
  {
    content-id: uint,
    viewer: principal,
    accessed-at: uint,
    access-granted: bool,
    tier-level: uint
  }
)

(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    creator: principal,
    amount: uint,
    message: (string-ascii 256),
    donated-at: uint,
    anonymous: bool
  }
)

(define-map creator-governance
  { creator: principal }
  {
    total-subscribers: uint,
    active-polls: uint,
    governance-active: bool,
    min-tier-for-voting: uint
  }
)

(define-map governance-polls
  { poll-id: uint }
  {
    creator: principal,
    title: (string-ascii 128),
    description: (string-ascii 512),
    options: (list 5 (string-ascii 64)),
    created-at: uint,
    expires-at: uint,
    min-tier-required: uint,
    total-votes: uint,
    active: bool
  }
)

(define-map poll-votes
  { poll-id: uint, voter: principal }
  {
    option-index: uint,
    voted-at: uint,
    voter-tier: uint,
    weight: uint
  }
)

(define-map creator-stats
  { creator: principal }
  {
    total-subscribers: uint,
    total-revenue: uint,
    total-donations: uint,
    content-count: uint,
    average-tier-price: uint
  }
)

(define-map fan-profiles
  { fan: principal }
  {
    subscriptions-count: uint,
    total-spent: uint,
    total-donations: uint,
    favorite-creators: (list 20 principal),
    created-at: uint
  }
)

;; Contract state variables
(define-data-var next-content-id uint u1)
(define-data-var next-access-log-id uint u1)
(define-data-var next-donation-id uint u1)
(define-data-var next-poll-id uint u1)
(define-data-var total-creators uint u0)
(define-data-var total-subscribers uint u0)
(define-data-var total-platform-revenue uint u0)
(define-data-var contract-paused bool false)

;; Private helper functions
(define-private (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER)
)

(define-private (is-valid-tier (tier (string-ascii 16)))
  (or
    (is-eq tier TIER-BRONZE)
    (or
      (is-eq tier TIER-SILVER)
      (or
        (is-eq tier TIER-GOLD)
        (or
          (is-eq tier TIER-PLATINUM)
          (is-eq tier TIER-CUSTOM)
        )
      )
    )
  )
)

(define-private (get-tier-access-level (tier (string-ascii 16)))
  (if (is-eq tier TIER-BRONZE) ACCESS-BRONZE
    (if (is-eq tier TIER-SILVER) ACCESS-SILVER
      (if (is-eq tier TIER-GOLD) ACCESS-GOLD
        (if (is-eq tier TIER-PLATINUM) ACCESS-PLATINUM
          ACCESS-PUBLIC
        )
      )
    )
  )
)

(define-private (increment-content-id)
  (let ((current-id (var-get next-content-id)))
    (var-set next-content-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-access-log-id)
  (let ((current-id (var-get next-access-log-id)))
    (var-set next-access-log-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-donation-id)
  (let ((current-id (var-get next-donation-id)))
    (var-set next-donation-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-poll-id)
  (let ((current-id (var-get next-poll-id)))
    (var-set next-poll-id (+ current-id u1))
    current-id
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-PERCENTAGE) u100)
)

(define-private (is-subscription-active (subscriber principal) (creator principal))
  (match (map-get? subscriptions { subscriber: subscriber, creator: creator })
    sub-data (> (get expires-at sub-data) stacks-block-height)
    false
  )
)

(define-private (get-subscriber-access-level (subscriber principal) (creator principal))
  (match (map-get? subscriptions { subscriber: subscriber, creator: creator })
    sub-data
    (if (> (get expires-at sub-data) stacks-block-height)
      (get access-level sub-data)
      ACCESS-PUBLIC
    )
    ACCESS-PUBLIC
  )
)

;; Read-only functions
(define-read-only (get-creator-tier (creator principal) (tier (string-ascii 16)))
  (map-get? creator-tiers { creator: creator, tier: tier })
)

(define-read-only (get-subscription (subscriber principal) (creator principal))
  (map-get? subscriptions { subscriber: subscriber, creator: creator })
)

(define-read-only (get-exclusive-content (content-id uint))
  (map-get? exclusive-content { content-id: content-id })
)

(define-read-only (get-content-access-log (log-id uint))
  (map-get? content-access-log { log-id: log-id })
)

(define-read-only (get-donation-info (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

(define-read-only (get-creator-governance (creator principal))
  (map-get? creator-governance { creator: creator })
)

(define-read-only (get-governance-poll (poll-id uint))
  (map-get? governance-polls { poll-id: poll-id })
)

(define-read-only (get-poll-vote (poll-id uint) (voter principal))
  (map-get? poll-votes { poll-id: poll-id, voter: voter })
)

(define-read-only (get-creator-stats (creator principal))
  (map-get? creator-stats { creator: creator })
)

(define-read-only (get-fan-profile (fan principal))
  (map-get? fan-profiles { fan: fan })
)

(define-read-only (can-access-content (content-id uint) (viewer principal))
  (match (get-exclusive-content content-id)
    content-data
    (let (
      (required-level (get required-access-level content-data))
      (viewer-level (get-subscriber-access-level viewer (get creator content-data)))
    )
      (>= viewer-level required-level)
    )
    false
  )
)

(define-read-only (get-total-creators)
  (var-get total-creators)
)

(define-read-only (get-total-subscribers)
  (var-get total-subscribers)
)

(define-read-only (get-total-platform-revenue)
  (var-get total-platform-revenue)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Public functions
(define-public (create-subscription-tier
  (tier (string-ascii 16))
  (price uint)
  (duration-blocks uint)
  (benefits (string-ascii 512))
)
  (let (
    (access-level (get-tier-access-level tier))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-tier tier) ERR-INVALID-TIER)
    (asserts! (> price u0) ERR-INSUFFICIENT-PAYMENT)
    
    (map-set creator-tiers
      { creator: tx-sender, tier: tier }
      {
        price: price,
        duration-blocks: duration-blocks,
        benefits: benefits,
        access-level: access-level,
        active: true,
        subscriber-count: u0,
        total-earned: u0
      }
    )
    
    (ok true)
  )
)

(define-public (subscribe-to-creator
  (creator principal)
  (tier (string-ascii 16))
  (auto-renew bool)
)
  (let (
    (tier-data (unwrap! (get-creator-tier creator tier) ERR-INVALID-TIER))
    (subscription-price (get price tier-data))
    (duration (get duration-blocks tier-data))
    (platform-fee (calculate-platform-fee subscription-price))
    (creator-amount (- subscription-price platform-fee))
    (expires-at (+ stacks-block-height duration))
  )
    (asserts! (get active tier-data) ERR-INVALID-TIER)
    (asserts! (is-none (get-subscription tx-sender creator)) ERR-ALREADY-SUBSCRIBED)
    
    ;; Transfer payment
    (try! (stx-transfer? subscription-price tx-sender (as-contract tx-sender)))
    (try! (stx-transfer? creator-amount (as-contract tx-sender) creator))
    
    ;; Create subscription
    (map-set subscriptions
      { subscriber: tx-sender, creator: creator }
      {
        tier: tier,
        subscribed-at: stacks-block-height,
        expires-at: expires-at,
        total-paid: subscription-price,
        auto-renew: auto-renew,
        access-level: (get access-level tier-data)
      }
    )
    
    ;; Update tier stats
    (map-set creator-tiers
      { creator: creator, tier: tier }
      (merge tier-data
        {
          subscriber-count: (+ (get subscriber-count tier-data) u1),
          total-earned: (+ (get total-earned tier-data) creator-amount)
        }
      )
    )
    
    ;; Update global stats
    (var-set total-subscribers (+ (var-get total-subscribers) u1))
    (var-set total-platform-revenue (+ (var-get total-platform-revenue) platform-fee))
    
    (ok true)
  )
)

(define-public (create-exclusive-content
  (title (string-ascii 128))
  (description (string-ascii 512))
  (content-hash (buff 64))
  (required-access-level uint)
)
  (let (
    (content-id (increment-content-id))
  )
    (asserts! (<= required-access-level ACCESS-PLATINUM) ERR-INVALID-TIER)
    
    (map-set exclusive-content
      { content-id: content-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        content-hash: content-hash,
        required-access-level: required-access-level,
        created-at: stacks-block-height,
        view-count: u0,
        like-count: u0
      }
    )
    
    (ok content-id)
  )
)

(define-public (access-exclusive-content (content-id uint))
  (let (
    (content-data (unwrap! (get-exclusive-content content-id) ERR-CONTENT-LOCKED))
    (access-log-id (increment-access-log-id))
    (can-access (can-access-content content-id tx-sender))
    (viewer-level (get-subscriber-access-level tx-sender (get creator content-data)))
  )
    ;; Log access attempt
    (map-set content-access-log
      { log-id: access-log-id }
      {
        content-id: content-id,
        viewer: tx-sender,
        accessed-at: stacks-block-height,
        access-granted: can-access,
        tier-level: viewer-level
      }
    )
    
    (if can-access
      ;; Update view count if access granted
      (begin
        (map-set exclusive-content
          { content-id: content-id }
          (merge content-data
            { view-count: (+ (get view-count content-data) u1) }
          )
        )
        (ok { access-granted: true, content-hash: (get content-hash content-data) })
      )
      (ok { access-granted: false, content-hash: 0x00 })
    )
  )
)

(define-public (donate-to-creator
  (creator principal)
  (amount uint)
  (message (string-ascii 256))
  (anonymous bool)
)
  (let (
    (donation-id (increment-donation-id))
    (platform-fee (calculate-platform-fee amount))
    (creator-amount (- amount platform-fee))
  )
    (asserts! (>= amount MIN-DONATION-AMOUNT) ERR-INSUFFICIENT-PAYMENT)
    
    ;; Transfer donation
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (try! (stx-transfer? creator-amount (as-contract tx-sender) creator))
    
    ;; Record donation
    (map-set donations
      { donation-id: donation-id }
      {
        donor: tx-sender,
        creator: creator,
        amount: amount,
        message: message,
        donated-at: stacks-block-height,
        anonymous: anonymous
      }
    )
    
    ;; Update platform revenue
    (var-set total-platform-revenue (+ (var-get total-platform-revenue) platform-fee))
    
    (ok donation-id)
  )
)

(define-public (create-governance-poll
  (title (string-ascii 128))
  (description (string-ascii 512))
  (options (list 5 (string-ascii 64)))
  (min-tier-required uint)
)
  (let (
    (poll-id (increment-poll-id))
    (expires-at (+ stacks-block-height VOTING-PERIOD))
  )
    (asserts! (<= min-tier-required ACCESS-PLATINUM) ERR-INVALID-TIER)
    
    (map-set governance-polls
      { poll-id: poll-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        options: options,
        created-at: stacks-block-height,
        expires-at: expires-at,
        min-tier-required: min-tier-required,
        total-votes: u0,
        active: true
      }
    )
    
    (ok poll-id)
  )
)

(define-public (vote-on-poll (poll-id uint) (option-index uint))
  (let (
    (poll-data (unwrap! (get-governance-poll poll-id) ERR-VOTING-CLOSED))
    (voter-level (get-subscriber-access-level tx-sender (get creator poll-data)))
    (vote-weight (+ voter-level u1)) ;; Higher tiers get more vote weight
  )
    (asserts! (get active poll-data) ERR-VOTING-CLOSED)
    (asserts! (> (get expires-at poll-data) stacks-block-height) ERR-VOTING-CLOSED)
    (asserts! (>= voter-level (get min-tier-required poll-data)) ERR-NOT-AUTHORIZED)
    (asserts! (< option-index (len (get options poll-data))) ERR-INVALID-TIER)
    (asserts! (is-none (get-poll-vote poll-id tx-sender)) ERR-ALREADY-SUBSCRIBED)
    
    ;; Record vote
    (map-set poll-votes
      { poll-id: poll-id, voter: tx-sender }
      {
        option-index: option-index,
        voted-at: stacks-block-height,
        voter-tier: voter-level,
        weight: vote-weight
      }
    )
    
    ;; Update poll vote count
    (map-set governance-polls
      { poll-id: poll-id }
      (merge poll-data
        { total-votes: (+ (get total-votes poll-data) u1) }
      )
    )
    
    (ok true)
  )
)

(define-public (renew-subscription (creator principal))
  (let (
    (subscription-data (unwrap! (get-subscription tx-sender creator) ERR-NOT-AUTHORIZED))
    (tier-data (unwrap! (get-creator-tier creator (get tier subscription-data)) ERR-INVALID-TIER))
    (renewal-price (get price tier-data))
    (platform-fee (calculate-platform-fee renewal-price))
    (creator-amount (- renewal-price platform-fee))
    (new-expires-at (+ (get expires-at subscription-data) (get duration-blocks tier-data)))
  )
    (asserts! (get auto-renew subscription-data) ERR-NOT-AUTHORIZED)
    
    ;; Transfer renewal payment
    (try! (stx-transfer? renewal-price tx-sender (as-contract tx-sender)))
    (try! (stx-transfer? creator-amount (as-contract tx-sender) creator))
    
    ;; Update subscription
    (map-set subscriptions
      { subscriber: tx-sender, creator: creator }
      (merge subscription-data
        {
          expires-at: new-expires-at,
          total-paid: (+ (get total-paid subscription-data) renewal-price)
        }
      )
    )
    
    (ok true)
  )
)

;; Admin functions
(define-public (close-poll (poll-id uint))
  (let (
    (poll-data (unwrap! (get-governance-poll poll-id) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-eq tx-sender (get creator poll-data)) ERR-NOT-AUTHORIZED)
    
    (map-set governance-polls
      { poll-id: poll-id }
      (merge poll-data { active: false })
    )
    
    (ok true)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)
