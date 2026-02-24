;; RecycleProof
;; Mints tokens representing recycled plastic inputs, providing on-chain
;; tracking metrics for circular economy accountability.

;; ============================================================
;; SIP-010 Fungible Token Trait
;; ============================================================

(define-trait sip010-ft-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 10) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)

;; ============================================================
;; Token Definition
;; ============================================================

(define-fungible-token recycle-proof-token)

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-AMOUNT        (err u103))
(define-constant ERR-INVALID-PARAMS        (err u104))
(define-constant ERR-RECYCLER-NOT-APPROVED (err u105))
(define-constant ERR-BATCH-ALREADY-CLOSED  (err u106))
(define-constant ERR-BATCH-NOT-CLOSED      (err u107))
(define-constant ERR-TRANSFER-FAILED       (err u108))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u109))

;; Plastic type identifiers
(define-constant PLASTIC-PET   u1)  ;; Polyethylene terephthalate
(define-constant PLASTIC-HDPE  u2)  ;; High-density polyethylene
(define-constant PLASTIC-PVC   u3)  ;; Polyvinyl chloride
(define-constant PLASTIC-LDPE  u4)  ;; Low-density polyethylene
(define-constant PLASTIC-PP    u5)  ;; Polypropylene
(define-constant PLASTIC-PS    u6)  ;; Polystyrene
(define-constant PLASTIC-OTHER u7)  ;; Other / mixed

;; Tokens minted per kilogram of recycled plastic (6 decimal precision)
(define-constant TOKENS-PER-KG u1000000)

;; Maximum kilograms per single batch submission
(define-constant MAX-KG-PER-BATCH u100000)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var token-uri (optional (string-utf8 256))
  (some u"https://recycleproof.example/metadata"))

(define-data-var total-kg-recycled    uint u0)
(define-data-var total-batches        uint u0)
(define-data-var next-batch-id        uint u1)
(define-data-var platform-fee-bps     uint u50)   ;; 0.50% default fee in basis points
(define-data-var fee-recipient        principal CONTRACT-OWNER)
(define-data-var minting-paused       bool false)

;; ============================================================
;; Data Maps
;; ============================================================

;; Approved recyclers allowed to submit batches
(define-map approved-recyclers
  principal
  {
    approved-at  : uint,   ;; block height of approval
    approved-by  : principal,
    name         : (string-ascii 64),
    total-kg     : uint,
    batch-count  : uint,
    active       : bool
  }
)

;; Admins who can approve/revoke recyclers
(define-map admins
  principal
  { added-at : uint, added-by : principal }
)

;; Recycling batch records
(define-map batches
  uint   ;; batch-id
  {
    recycler       : principal,
    plastic-type   : uint,
    kg-amount      : uint,
    tokens-minted  : uint,
    location       : (string-ascii 128),
    facility-id    : (string-ascii 32),
    submitted-at   : uint,   ;; block height
    closed         : bool,
    verifier       : (optional principal),
    verified-at    : (optional uint),
    notes          : (string-ascii 256)
  }
)

;; Per-recycler batch index list (recycler -> list of batch ids, capped at 100)
(define-map recycler-batches
  principal
  (list 100 uint)
)

;; Cumulative plastic-type metrics
(define-map plastic-type-metrics
  uint   ;; plastic-type
  {
    total-kg     : uint,
    batch-count  : uint,
    tokens-issued: uint
  }
)

;; Token burn records for retirement / offset claims
(define-map burn-records
  uint   ;; burn-id (sequential)
  {
    burner      : principal,
    amount      : uint,
    reason      : (string-ascii 128),
    burned-at   : uint
  }
)

(define-data-var next-burn-id uint u1)
(define-data-var total-burned uint u0)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-admin)
  (or (is-owner)
      (is-some (map-get? admins tx-sender)))
)

(define-private (is-approved-recycler (who principal))
  (match (map-get? approved-recyclers who)
    recycler (get active recycler)
    false
  )
)

(define-private (calculate-tokens (kg uint))
  (* kg TOKENS-PER-KG)
)

(define-private (calculate-fee (tokens uint))
  (/ (* tokens (var-get platform-fee-bps)) u10000)
)

(define-private (get-plastic-metrics (plastic-type uint))
  (default-to
    { total-kg: u0, batch-count: u0, tokens-issued: u0 }
    (map-get? plastic-type-metrics plastic-type)
  )
)

(define-private (update-plastic-metrics (plastic-type uint) (kg uint) (tokens uint))
  (let ((m (get-plastic-metrics plastic-type)))
    (map-set plastic-type-metrics plastic-type
      {
        total-kg     : (+ (get total-kg m) kg),
        batch-count  : (+ (get batch-count m) u1),
        tokens-issued: (+ (get tokens-issued m) tokens)
      }
    )
  )
)

(define-private (valid-plastic-type (t uint))
  (and (>= t u1) (<= t u7))
)

;; Append a batch-id to a recycler's list (no-op if list is full)
(define-private (record-recycler-batch (who principal) (batch-id uint))
  (let ((current (default-to (list) (map-get? recycler-batches who))))
    (match (as-max-len? (append current batch-id) u100)
      updated (map-set recycler-batches who updated)
      false   ;; list is full - silently ignore (on-chain index only)
    )
  )
)

;; ============================================================
;; SIP-010 Read-Only Functions
;; ============================================================

(define-read-only (get-name)
  (ok "RecycleProof")
)

(define-read-only (get-symbol)
  (ok "RCP")
)

(define-read-only (get-decimals)
  (ok u6)
)

(define-read-only (get-balance (account principal))
  (ok (ft-get-balance recycle-proof-token account))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply recycle-proof-token))
)

(define-read-only (get-token-uri)
  (ok (var-get token-uri))
)

;; ============================================================
;; SIP-010 Transfer
;; ============================================================

(define-public (transfer
    (amount    uint)
    (sender    principal)
    (recipient principal)
    (memo      (optional (buff 34))))
  (begin
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0)           ERR-INVALID-AMOUNT)
    (try! (ft-transfer? recycle-proof-token amount sender recipient))
    (match memo m (begin (print m) true) true)
    (ok true)
  )
)

;; ============================================================
;; Admin Management
;; ============================================================

(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? admins new-admin)) ERR-ALREADY-EXISTS)
    (map-set admins new-admin
      { added-at: stacks-block-height, added-by: tx-sender }
    )
    (print { event: "admin-added", admin: new-admin, by: tx-sender,
             block: stacks-block-height })
    (ok true)
  )
)

(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? admins admin)) ERR-NOT-FOUND)
    (map-delete admins admin)
    (print { event: "admin-removed", admin: admin, by: tx-sender,
             block: stacks-block-height })
    (ok true)
  )
)

;; ============================================================
;; Recycler Management
;; ============================================================

(define-public (approve-recycler
    (recycler principal)
    (name     (string-ascii 64)))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (map-set approved-recyclers recycler
      {
        approved-at  : stacks-block-height,
        approved-by  : tx-sender,
        name         : name,
        total-kg     : u0,
        batch-count  : u0,
        active       : true
      }
    )
    (print { event: "recycler-approved", recycler: recycler, name: name,
             by: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

(define-public (revoke-recycler (recycler principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (match (map-get? approved-recyclers recycler)
      r (begin
          (map-set approved-recyclers recycler
            (merge r { active: false })
          )
          (print { event: "recycler-revoked", recycler: recycler,
                   by: tx-sender, block: stacks-block-height })
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Batch Submission and Minting
;; ============================================================

(define-public (submit-batch
    (plastic-type  uint)
    (kg-amount     uint)
    (location      (string-ascii 128))
    (facility-id   (string-ascii 32))
    (notes         (string-ascii 256)))
  (let (
    (recycler   tx-sender)
    (batch-id   (var-get next-batch-id))
    (tokens-raw (calculate-tokens kg-amount))
    (fee        (calculate-fee tokens-raw))
    (tokens-net (- tokens-raw fee))
  )
    ;; Guards
    (asserts! (not (var-get minting-paused))    ERR-NOT-AUTHORIZED)
    (asserts! (is-approved-recycler recycler)   ERR-RECYCLER-NOT-APPROVED)
    (asserts! (valid-plastic-type plastic-type) ERR-INVALID-PARAMS)
    (asserts! (> kg-amount u0)                  ERR-INVALID-AMOUNT)
    (asserts! (<= kg-amount MAX-KG-PER-BATCH)   ERR-INVALID-AMOUNT)
    (asserts! (> (len location) u0)             ERR-INVALID-PARAMS)
    (asserts! (> (len facility-id) u0)          ERR-INVALID-PARAMS)

    ;; Mint net tokens to recycler
    (try! (ft-mint? recycle-proof-token tokens-net recycler))

    ;; Mint fee tokens to fee recipient (if fee > 0)
    (if (> fee u0)
      (try! (ft-mint? recycle-proof-token fee (var-get fee-recipient)))
      true
    )

    ;; Record batch
    (map-set batches batch-id
      {
        recycler       : recycler,
        plastic-type   : plastic-type,
        kg-amount      : kg-amount,
        tokens-minted  : tokens-raw,
        location       : location,
        facility-id    : facility-id,
        submitted-at   : stacks-block-height,
        closed         : false,
        verifier       : none,
        verified-at    : none,
        notes          : notes
      }
    )

    ;; Update recycler stats
    (match (map-get? approved-recyclers recycler)
      r (map-set approved-recyclers recycler
          (merge r {
            total-kg   : (+ (get total-kg r) kg-amount),
            batch-count: (+ (get batch-count r) u1)
          })
        )
      false
    )

    ;; Update global and per-type metrics
    (var-set total-kg-recycled (+ (var-get total-kg-recycled) kg-amount))
    (var-set total-batches     (+ (var-get total-batches) u1))
    (var-set next-batch-id     (+ batch-id u1))
    (update-plastic-metrics plastic-type kg-amount tokens-raw)
    (record-recycler-batch recycler batch-id)

    (print {
      event         : "batch-submitted",
      batch-id      : batch-id,
      recycler      : recycler,
      plastic-type  : plastic-type,
      kg-amount     : kg-amount,
      tokens-minted : tokens-raw,
      fee           : fee,
      tokens-net    : tokens-net,
      block         : stacks-block-height
    })
    (ok batch-id)
  )
)

;; ============================================================
;; Batch Verification
;; ============================================================

(define-public (verify-batch (batch-id uint))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (match (map-get? batches batch-id)
      batch (begin
        (asserts! (not (get closed batch)) ERR-BATCH-ALREADY-CLOSED)
        (map-set batches batch-id
          (merge batch {
            closed      : true,
            verifier    : (some tx-sender),
            verified-at : (some stacks-block-height)
          })
        )
        (print {
          event      : "batch-verified",
          batch-id   : batch-id,
          verifier   : tx-sender,
          block      : stacks-block-height
        })
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Token Burning (Offset / Retirement)
;; ============================================================

(define-public (burn-tokens
    (amount uint)
    (reason (string-ascii 128)))
  (let ((burn-id (var-get next-burn-id)))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (ft-get-balance recycle-proof-token tx-sender) amount)
              ERR-INSUFFICIENT-BALANCE)
    (try! (ft-burn? recycle-proof-token amount tx-sender))
    (map-set burn-records burn-id
      {
        burner    : tx-sender,
        amount    : amount,
        reason    : reason,
        burned-at : stacks-block-height
      }
    )
    (var-set next-burn-id (+ burn-id u1))
    (var-set total-burned  (+ (var-get total-burned) amount))
    (print {
      event    : "tokens-burned",
      burn-id  : burn-id,
      burner   : tx-sender,
      amount   : amount,
      reason   : reason,
      block    : stacks-block-height
    })
    (ok burn-id)
  )
)

;; ============================================================
;; Platform Configuration (Owner Only)
;; ============================================================

(define-public (set-fee-bps (new-bps uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-bps u1000) ERR-INVALID-PARAMS) ;; max 10%
    (var-set platform-fee-bps new-bps)
    (print { event: "fee-updated", new-bps: new-bps, by: tx-sender })
    (ok true)
  )
)

(define-public (set-fee-recipient (new-recipient principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set fee-recipient new-recipient)
    (print { event: "fee-recipient-updated", recipient: new-recipient,
             by: tx-sender })
    (ok true)
  )
)

(define-public (set-token-uri (new-uri (optional (string-utf8 256))))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set token-uri new-uri)
    (print { event: "uri-updated", by: tx-sender })
    (ok true)
  )
)

(define-public (set-minting-paused (paused bool))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set minting-paused paused)
    (print { event: "minting-paused-updated", paused: paused, by: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; Read-Only Queries
;; ============================================================

(define-read-only (get-batch (batch-id uint))
  (map-get? batches batch-id)
)

(define-read-only (get-recycler-info (recycler principal))
  (map-get? approved-recyclers recycler)
)

(define-read-only (get-recycler-batches (recycler principal))
  (default-to (list) (map-get? recycler-batches recycler))
)

(define-read-only (get-plastic-metrics-by-type (plastic-type uint))
  (get-plastic-metrics plastic-type)
)

(define-read-only (get-burn-record (burn-id uint))
  (map-get? burn-records burn-id)
)

(define-read-only (get-platform-stats)
  {
    total-supply       : (ft-get-supply recycle-proof-token),
    total-burned       : (var-get total-burned),
    total-kg-recycled  : (var-get total-kg-recycled),
    total-batches      : (var-get total-batches),
    next-batch-id      : (var-get next-batch-id),
    minting-paused     : (var-get minting-paused),
    platform-fee-bps   : (var-get platform-fee-bps),
    fee-recipient      : (var-get fee-recipient),
    current-block      : stacks-block-height
  }
)

(define-read-only (get-circulating-supply)
  (- (ft-get-supply recycle-proof-token) (var-get total-burned))
)

(define-read-only (is-recycler-approved (who principal))
  (is-approved-recycler who)
)

(define-read-only (is-admin-check (who principal))
  (or (is-eq who CONTRACT-OWNER)
      (is-some (map-get? admins who)))
)

(define-read-only (preview-mint (kg-amount uint))
  (let (
    (tokens-raw (calculate-tokens kg-amount))
    (fee        (calculate-fee tokens-raw))
  )
    {
      kg-amount   : kg-amount,
      tokens-raw  : tokens-raw,
      fee-tokens  : fee,
      tokens-net  : (- tokens-raw fee),
      fee-bps     : (var-get platform-fee-bps)
    }
  )
)
