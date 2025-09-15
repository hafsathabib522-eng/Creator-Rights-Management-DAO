;; title: platform-aggregator
;; version: 1.0.0
;; summary: Multi-platform revenue aggregation and analytics dashboard
;; description: Comprehensive system for tracking and managing creator revenue across platforms

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INVALID-PLATFORM (err u501))
(define-constant ERR-INVALID-AMOUNT (err u502))
(define-constant ERR-PAYOUT-FAILED (err u503))
(define-constant ERR-INSUFFICIENT-BALANCE (err u504))
(define-constant ERR-ANALYTICS-ERROR (err u505))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE-PERCENTAGE u5) ;; 5% platform fee
(define-constant MIN-PAYOUT-AMOUNT u100000) ;; 0.1 STX minimum payout
(define-constant MAX-PLATFORMS-PER-USER u50)

;; Platform type constants
(define-constant PLATFORM-YOUTUBE "youtube")
(define-constant PLATFORM-SPOTIFY "spotify")
(define-constant PLATFORM-INSTAGRAM "instagram")
(define-constant PLATFORM-TIKTOK "tiktok")
(define-constant PLATFORM-TWITCH "twitch")
(define-constant PLATFORM-PATREON "patreon")
(define-constant PLATFORM-ONLYFANS "onlyfans")
(define-constant PLATFORM-SUBSTACK "substack")

;; Revenue type constants
(define-constant REVENUE-AD "advertising")
(define-constant REVENUE-SUBSCRIPTION "subscription")
(define-constant REVENUE-DONATION "donation")
(define-constant REVENUE-MERCHANDISE "merchandise")
(define-constant REVENUE-SPONSORSHIP "sponsorship")

;; Data structures
(define-map creator-profiles
  { creator: principal }
  {
    total-revenue: uint,
    total-payouts: uint,
    platform-count: uint,
    created-at: uint,
    last-updated: uint,
    verified: bool,
    payout-address: (optional principal)
  }
)

(define-map platform-connections
  { creator: principal, platform: (string-ascii 32) }
  {
    platform-id: (string-ascii 128),
    connected-at: uint,
    last-sync: uint,
    active: bool,
    total-earnings: uint,
    last-payout: uint
  }
)

(define-map revenue-records
  { record-id: uint }
  {
    creator: principal,
    platform: (string-ascii 32),
    amount: uint,
    revenue-type: (string-ascii 16),
    period-start: uint,
    period-end: uint,
    recorded-at: uint,
    verified: bool,
    payout-processed: bool
  }
)

(define-map payout-history
  { payout-id: uint }
  {
    creator: principal,
    amount: uint,
    platform-fee: uint,
    net-amount: uint,
    processed-at: uint,
    transaction-hash: (optional (buff 32)),
    status: (string-ascii 16)
  }
)

(define-map analytics-snapshots
  { snapshot-id: uint }
  {
    creator: principal,
    snapshot-date: uint,
    total-revenue: uint,
    revenue-growth: int,
    platform-breakdown: (list 10 { platform: (string-ascii 32), amount: uint }),
    top-revenue-type: (string-ascii 16)
  }
)

(define-map creator-platforms
  { creator: principal }
  { platforms: (list 50 (string-ascii 32)), count: uint }
)

(define-map platform-stats
  { platform: (string-ascii 32) }
  {
    total-creators: uint,
    total-revenue: uint,
    average-earnings: uint,
    last-updated: uint
  }
)

;; Contract state variables
(define-data-var next-record-id uint u1)
(define-data-var next-payout-id uint u1)
(define-data-var next-snapshot-id uint u1)
(define-data-var total-creators uint u0)
(define-data-var total-platform-revenue uint u0)
(define-data-var contract-paused bool false)

;; Private helper functions
(define-private (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER)
)

(define-private (is-valid-platform (platform (string-ascii 32)))
  (or
    (is-eq platform PLATFORM-YOUTUBE)
    (or
      (is-eq platform PLATFORM-SPOTIFY)
      (or
        (is-eq platform PLATFORM-INSTAGRAM)
        (or
          (is-eq platform PLATFORM-TIKTOK)
          (or
            (is-eq platform PLATFORM-TWITCH)
            (or
              (is-eq platform PLATFORM-PATREON)
              (or
                (is-eq platform PLATFORM-ONLYFANS)
                (is-eq platform PLATFORM-SUBSTACK)
              )
            )
          )
        )
      )
    )
  )
)

(define-private (increment-record-id)
  (let ((current-id (var-get next-record-id)))
    (var-set next-record-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-payout-id)
  (let ((current-id (var-get next-payout-id)))
    (var-set next-payout-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-snapshot-id)
  (let ((current-id (var-get next-snapshot-id)))
    (var-set next-snapshot-id (+ current-id u1))
    current-id
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-PERCENTAGE) u100)
)

(define-private (add-platform-to-creator (creator principal) (platform (string-ascii 32)))
  (let (
    (current-data (default-to { platforms: (list), count: u0 }
                    (map-get? creator-platforms { creator: creator })))
  )
    (map-set creator-platforms
      { creator: creator }
      {
        platforms: (unwrap! (as-max-len?
                      (append (get platforms current-data) platform) u50)
                      ERR-NOT-AUTHORIZED),
        count: (+ (get count current-data) u1)
      }
    )
    (ok true)
  )
)

(define-private (update-platform-stats (platform (string-ascii 32)) (revenue-amount uint))
  (let (
    (current-stats (default-to
                     { total-creators: u0, total-revenue: u0, average-earnings: u0, last-updated: u0 }
                     (map-get? platform-stats { platform: platform })))
  )
    (let (
      (new-total-revenue (+ (get total-revenue current-stats) revenue-amount))
      (platform-creators (get total-creators current-stats))
    )
      (map-set platform-stats
        { platform: platform }
        {
          total-creators: platform-creators,
          total-revenue: new-total-revenue,
          average-earnings: (if (> platform-creators u0)
                              (/ new-total-revenue platform-creators)
                              u0),
          last-updated: stacks-block-height
        }
      )
    )
  )
)

;; Read-only functions
(define-read-only (get-creator-profile (creator principal))
  (map-get? creator-profiles { creator: creator })
)

(define-read-only (get-platform-connection (creator principal) (platform (string-ascii 32)))
  (map-get? platform-connections { creator: creator, platform: platform })
)

(define-read-only (get-revenue-record (record-id uint))
  (map-get? revenue-records { record-id: record-id })
)

(define-read-only (get-payout-info (payout-id uint))
  (map-get? payout-history { payout-id: payout-id })
)

(define-read-only (get-analytics-snapshot (snapshot-id uint))
  (map-get? analytics-snapshots { snapshot-id: snapshot-id })
)

(define-read-only (get-creator-platforms (creator principal))
  (map-get? creator-platforms { creator: creator })
)

(define-read-only (get-platform-stats (platform (string-ascii 32)))
  (map-get? platform-stats { platform: platform })
)

(define-read-only (calculate-creator-earnings (creator principal))
  (match (get-creator-profile creator)
    profile-data
    {
      total-earnings: (get total-revenue profile-data),
      pending-payout: (- (get total-revenue profile-data) (get total-payouts profile-data)),
      platform-fee: (calculate-platform-fee (get total-revenue profile-data))
    }
    { total-earnings: u0, pending-payout: u0, platform-fee: u0 }
  )
)

(define-read-only (get-total-creators)
  (var-get total-creators)
)

(define-read-only (get-total-platform-revenue)
  (var-get total-platform-revenue)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Public functions
(define-public (create-creator-profile (payout-address (optional principal)))
  (let (
    (existing-profile (get-creator-profile tx-sender))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none existing-profile) ERR-NOT-AUTHORIZED)
    
    (map-set creator-profiles
      { creator: tx-sender }
      {
        total-revenue: u0,
        total-payouts: u0,
        platform-count: u0,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        verified: false,
        payout-address: payout-address
      }
    )
    
    (var-set total-creators (+ (var-get total-creators) u1))
    
    (ok true)
  )
)

(define-public (connect-platform
  (platform (string-ascii 32))
  (platform-id (string-ascii 128))
)
  (begin
    (asserts! (is-valid-platform platform) ERR-INVALID-PLATFORM)
    (asserts! (is-some (get-creator-profile tx-sender)) ERR-NOT-AUTHORIZED)
    
    (map-set platform-connections
      { creator: tx-sender, platform: platform }
      {
        platform-id: platform-id,
        connected-at: stacks-block-height,
        last-sync: stacks-block-height,
        active: true,
        total-earnings: u0,
        last-payout: u0
      }
    )
    
    (try! (add-platform-to-creator tx-sender platform))
    
    ;; Update creator profile platform count
    (let (
      (profile-data (unwrap! (get-creator-profile tx-sender) ERR-NOT-AUTHORIZED))
    )
      (map-set creator-profiles
        { creator: tx-sender }
        (merge profile-data
          {
            platform-count: (+ (get platform-count profile-data) u1),
            last-updated: stacks-block-height
          }
        )
      )
    )
    
    (ok true)
  )
)

(define-public (record-revenue
  (platform (string-ascii 32))
  (amount uint)
  (revenue-type (string-ascii 16))
  (period-start uint)
  (period-end uint)
)
  (let (
    (record-id (increment-record-id))
    (profile-data (unwrap! (get-creator-profile tx-sender) ERR-NOT-AUTHORIZED))
    (connection-data (unwrap! (get-platform-connection tx-sender platform) ERR-INVALID-PLATFORM))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (get active connection-data) ERR-INVALID-PLATFORM)
    
    ;; Record revenue
    (map-set revenue-records
      { record-id: record-id }
      {
        creator: tx-sender,
        platform: platform,
        amount: amount,
        revenue-type: revenue-type,
        period-start: period-start,
        period-end: period-end,
        recorded-at: stacks-block-height,
        verified: false,
        payout-processed: false
      }
    )
    
    ;; Update creator profile
    (map-set creator-profiles
      { creator: tx-sender }
      (merge profile-data
        {
          total-revenue: (+ (get total-revenue profile-data) amount),
          last-updated: stacks-block-height
        }
      )
    )
    
    ;; Update platform connection
    (map-set platform-connections
      { creator: tx-sender, platform: platform }
      (merge connection-data
        {
          total-earnings: (+ (get total-earnings connection-data) amount),
          last-sync: stacks-block-height
        }
      )
    )
    
    ;; Update platform stats
    (update-platform-stats platform amount)
    
    ;; Update global stats
    (var-set total-platform-revenue (+ (var-get total-platform-revenue) amount))
    
    (ok record-id)
  )
)

(define-public (process-payout (creator principal) (amount uint))
  (let (
    (payout-id (increment-payout-id))
    (profile-data (unwrap! (get-creator-profile creator) ERR-NOT-AUTHORIZED))
    (platform-fee (calculate-platform-fee amount))
    (net-amount (- amount platform-fee))
    (payout-recipient (default-to creator (get payout-address profile-data)))
  )
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= amount MIN-PAYOUT-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (- (get total-revenue profile-data) (get total-payouts profile-data)))
              ERR-INSUFFICIENT-BALANCE)
    
    ;; Process STX transfer
    (try! (stx-transfer? net-amount (as-contract tx-sender) payout-recipient))
    
    ;; Record payout
    (map-set payout-history
      { payout-id: payout-id }
      {
        creator: creator,
        amount: amount,
        platform-fee: platform-fee,
        net-amount: net-amount,
        processed-at: stacks-block-height,
        transaction-hash: none,
        status: "completed"
      }
    )
    
    ;; Update creator profile
    (map-set creator-profiles
      { creator: creator }
      (merge profile-data
        {
          total-payouts: (+ (get total-payouts profile-data) amount),
          last-updated: stacks-block-height
        }
      )
    )
    
    (ok payout-id)
  )
)

(define-public (create-analytics-snapshot
  (platform-breakdown (list 10 { platform: (string-ascii 32), amount: uint }))
  (top-revenue-type (string-ascii 16))
)
  (let (
    (snapshot-id (increment-snapshot-id))
    (profile-data (unwrap! (get-creator-profile tx-sender) ERR-NOT-AUTHORIZED))
    (current-revenue (get total-revenue profile-data))
  )
    (map-set analytics-snapshots
      { snapshot-id: snapshot-id }
      {
        creator: tx-sender,
        snapshot-date: stacks-block-height,
        total-revenue: current-revenue,
        revenue-growth: 0, ;; Calculate based on previous snapshot
        platform-breakdown: platform-breakdown,
        top-revenue-type: top-revenue-type
      }
    )
    
    (ok snapshot-id)
  )
)

(define-public (verify-revenue-record (record-id uint))
  (let (
    (record-data (unwrap! (get-revenue-record record-id) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set revenue-records
      { record-id: record-id }
      (merge record-data { verified: true })
    )
    
    (ok true)
  )
)

(define-public (update-payout-address (new-address (optional principal)))
  (let (
    (profile-data (unwrap! (get-creator-profile tx-sender) ERR-NOT-AUTHORIZED))
  )
    (map-set creator-profiles
      { creator: tx-sender }
      (merge profile-data
        {
          payout-address: new-address,
          last-updated: stacks-block-height
        }
      )
    )
    
    (ok true)
  )
)

(define-public (disconnect-platform (platform (string-ascii 32)))
  (let (
    (connection-data (unwrap! (get-platform-connection tx-sender platform) ERR-INVALID-PLATFORM))
  )
    (map-set platform-connections
      { creator: tx-sender, platform: platform }
      (merge connection-data { active: false })
    )
    
    (ok true)
  )
)

;; Admin functions
(define-public (verify-creator (creator principal))
  (let (
    (profile-data (unwrap! (get-creator-profile creator) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set creator-profiles
      { creator: creator }
      (merge profile-data { verified: true })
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
