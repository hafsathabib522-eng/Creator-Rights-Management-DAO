;; title: content-fingerprinting
;; version: 1.0.0
;; summary: Cross-platform content identification and ownership verification
;; description: Digital fingerprinting system for content creators to establish ownership

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-CONTENT-EXISTS (err u401))
(define-constant ERR-NOT-FOUND (err u402))
(define-constant ERR-INVALID-FINGERPRINT (err u403))
(define-constant ERR-INVALID-LICENSE (err u404))
(define-constant ERR-EXPIRED-CONTENT (err u405))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant REGISTRATION-FEE u1000000) ;; 1 STX in microSTX
(define-constant MIN-FINGERPRINT-LENGTH u32)
(define-constant MAX-FINGERPRINT-LENGTH u64)
(define-constant VERIFICATION-REWARD u100000) ;; 0.1 STX

;; Content type constants
(define-constant TYPE-AUDIO "audio")
(define-constant TYPE-VIDEO "video")
(define-constant TYPE-IMAGE "image")
(define-constant TYPE-TEXT "text")
(define-constant TYPE-CODE "code")

;; License type constants
(define-constant LICENSE-COPYRIGHT "copyright")
(define-constant LICENSE-CREATIVE-COMMONS "cc")
(define-constant LICENSE-PUBLIC-DOMAIN "public")
(define-constant LICENSE-COMMERCIAL "commercial")

;; Data structures
(define-map content-registry
  { content-id: uint }
  {
    creator: principal,
    fingerprint: (buff 64),
    content-hash: (buff 64),
    content-type: (string-ascii 16),
    title: (string-ascii 128),
    description: (string-ascii 512),
    license-type: (string-ascii 16),
    created-at: uint,
    verified: bool,
    verification-count: uint,
    usage-count: uint,
    expiry-block: uint
  }
)

(define-map fingerprint-lookup
  { fingerprint: (buff 64) }
  { content-id: uint, creator: principal }
)

(define-map creator-content
  { creator: principal }
  { content-ids: (list 100 uint), count: uint }
)

(define-map content-verifications
  { verification-id: uint }
  {
    content-id: uint,
    verifier: principal,
    verified-at: uint,
    verification-type: (string-ascii 32),
    notes: (string-ascii 256)
  }
)

(define-map usage-logs
  { usage-id: uint }
  {
    content-id: uint,
    platform: (string-ascii 64),
    user: principal,
    used-at: uint,
    usage-type: (string-ascii 32),
    authorized: bool
  }
)

(define-map platform-whitelist
  { platform: (string-ascii 64) }
  { authorized: bool, fee-percentage: uint }
)

;; Contract state variables
(define-data-var next-content-id uint u1)
(define-data-var next-verification-id uint u1)
(define-data-var next-usage-id uint u1)
(define-data-var total-content-registered uint u0)
(define-data-var total-verifications uint u0)
(define-data-var contract-paused bool false)

;; Private helper functions
(define-private (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER)
)

(define-private (is-content-creator (content-id uint) (user principal))
  (match (map-get? content-registry { content-id: content-id })
    content-data (is-eq (get creator content-data) user)
    false
  )
)

(define-private (is-valid-fingerprint (fingerprint (buff 64)))
  (and
    (>= (len fingerprint) MIN-FINGERPRINT-LENGTH)
    (<= (len fingerprint) MAX-FINGERPRINT-LENGTH)
  )
)

(define-private (increment-content-id)
  (let ((current-id (var-get next-content-id)))
    (var-set next-content-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-verification-id)
  (let ((current-id (var-get next-verification-id)))
    (var-set next-verification-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-usage-id)
  (let ((current-id (var-get next-usage-id)))
    (var-set next-usage-id (+ current-id u1))
    current-id
  )
)

(define-private (add-content-to-creator (creator principal) (content-id uint))
  (let (
    (current-data (default-to { content-ids: (list), count: u0 }
                    (map-get? creator-content { creator: creator })))
  )
    (map-set creator-content
      { creator: creator }
      {
        content-ids: (unwrap! (as-max-len?
                        (append (get content-ids current-data) content-id) u100)
                        ERR-NOT-AUTHORIZED),
        count: (+ (get count current-data) u1)
      }
    )
    (ok true)
  )
)

(define-private (is-valid-content-type (content-type (string-ascii 16)))
  (or
    (is-eq content-type TYPE-AUDIO)
    (or
      (is-eq content-type TYPE-VIDEO)
      (or
        (is-eq content-type TYPE-IMAGE)
        (or
          (is-eq content-type TYPE-TEXT)
          (is-eq content-type TYPE-CODE)
        )
      )
    )
  )
)

(define-private (is-valid-license (license-type (string-ascii 16)))
  (or
    (is-eq license-type LICENSE-COPYRIGHT)
    (or
      (is-eq license-type LICENSE-CREATIVE-COMMONS)
      (or
        (is-eq license-type LICENSE-PUBLIC-DOMAIN)
        (is-eq license-type LICENSE-COMMERCIAL)
      )
    )
  )
)

;; Read-only functions
(define-read-only (get-content-info (content-id uint))
  (map-get? content-registry { content-id: content-id })
)

(define-read-only (get-content-by-fingerprint (fingerprint (buff 64)))
  (map-get? fingerprint-lookup { fingerprint: fingerprint })
)

(define-read-only (get-creator-content (creator principal))
  (map-get? creator-content { creator: creator })
)

(define-read-only (get-verification-info (verification-id uint))
  (map-get? content-verifications { verification-id: verification-id })
)

(define-read-only (get-usage-log (usage-id uint))
  (map-get? usage-logs { usage-id: usage-id })
)

(define-read-only (get-platform-status (platform (string-ascii 64)))
  (map-get? platform-whitelist { platform: platform })
)

(define-read-only (verify-content-ownership (fingerprint (buff 64)) (claimed-creator principal))
  (match (get-content-by-fingerprint fingerprint)
    lookup-data (is-eq (get creator lookup-data) claimed-creator)
    false
  )
)

(define-read-only (get-total-content-registered)
  (var-get total-content-registered)
)

(define-read-only (get-total-verifications)
  (var-get total-verifications)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Public functions
(define-public (register-content
  (fingerprint (buff 64))
  (content-hash (buff 64))
  (content-type (string-ascii 16))
  (title (string-ascii 128))
  (description (string-ascii 512))
  (license-type (string-ascii 16))
  (expiry-blocks uint)
)
  (let (
    (content-id (increment-content-id))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-fingerprint fingerprint) ERR-INVALID-FINGERPRINT)
    (asserts! (is-valid-content-type content-type) ERR-INVALID-FINGERPRINT)
    (asserts! (is-valid-license license-type) ERR-INVALID-LICENSE)
    (asserts! (is-none (get-content-by-fingerprint fingerprint)) ERR-CONTENT-EXISTS)
    
    ;; Transfer registration fee
    (try! (stx-transfer? REGISTRATION-FEE tx-sender CONTRACT-OWNER))
    
    ;; Register content
    (map-set content-registry
      { content-id: content-id }
      {
        creator: tx-sender,
        fingerprint: fingerprint,
        content-hash: content-hash,
        content-type: content-type,
        title: title,
        description: description,
        license-type: license-type,
        created-at: stacks-block-height,
        verified: false,
        verification-count: u0,
        usage-count: u0,
        expiry-block: (+ stacks-block-height expiry-blocks)
      }
    )
    
    ;; Create fingerprint lookup
    (map-set fingerprint-lookup
      { fingerprint: fingerprint }
      { content-id: content-id, creator: tx-sender }
    )
    
    ;; Add to creator's content list
    (try! (add-content-to-creator tx-sender content-id))
    
    ;; Update contract statistics
    (var-set total-content-registered (+ (var-get total-content-registered) u1))
    
    (ok content-id)
  )
)

(define-public (verify-content
  (content-id uint)
  (verification-type (string-ascii 32))
  (notes (string-ascii 256))
)
  (let (
    (verification-id (increment-verification-id))
    (content-data (unwrap! (get-content-info content-id) ERR-NOT-FOUND))
  )
    (asserts! (not (is-content-creator content-id tx-sender)) ERR-NOT-AUTHORIZED)
    
    ;; Record verification
    (map-set content-verifications
      { verification-id: verification-id }
      {
        content-id: content-id,
        verifier: tx-sender,
        verified-at: stacks-block-height,
        verification-type: verification-type,
        notes: notes
      }
    )
    
    ;; Update content verification status
    (map-set content-registry
      { content-id: content-id }
      (merge content-data
        {
          verified: true,
          verification-count: (+ (get verification-count content-data) u1)
        }
      )
    )
    
    ;; Reward verifier
    (try! (stx-transfer? VERIFICATION-REWARD CONTRACT-OWNER tx-sender))
    
    ;; Update statistics
    (var-set total-verifications (+ (var-get total-verifications) u1))
    
    (ok verification-id)
  )
)

(define-public (log-content-usage
  (content-id uint)
  (platform (string-ascii 64))
  (usage-type (string-ascii 32))
  (authorized bool)
)
  (let (
    (usage-id (increment-usage-id))
    (content-data (unwrap! (get-content-info content-id) ERR-NOT-FOUND))
  )
    ;; Log usage
    (map-set usage-logs
      { usage-id: usage-id }
      {
        content-id: content-id,
        platform: platform,
        user: tx-sender,
        used-at: stacks-block-height,
        usage-type: usage-type,
        authorized: authorized
      }
    )
    
    ;; Update usage count
    (map-set content-registry
      { content-id: content-id }
      (merge content-data
        { usage-count: (+ (get usage-count content-data) u1) }
      )
    )
    
    (ok usage-id)
  )
)

(define-public (update-content-metadata
  (content-id uint)
  (title (string-ascii 128))
  (description (string-ascii 512))
)
  (let (
    (content-data (unwrap! (get-content-info content-id) ERR-NOT-FOUND))
  )
    (asserts! (is-content-creator content-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set content-registry
      { content-id: content-id }
      (merge content-data { title: title, description: description })
    )
    
    (ok true)
  )
)

(define-public (authorize-platform
  (platform (string-ascii 64))
  (fee-percentage uint)
)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= fee-percentage u100) ERR-NOT-AUTHORIZED)
    
    (map-set platform-whitelist
      { platform: platform }
      { authorized: true, fee-percentage: fee-percentage }
    )
    
    (ok true)
  )
)

(define-public (revoke-platform-authorization (platform (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set platform-whitelist
      { platform: platform }
      { authorized: false, fee-percentage: u0 }
    )
    
    (ok true)
  )
)

;; Admin functions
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
