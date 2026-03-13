;; title: ProxyRelay
;; version: 1.0.0
;; summary: Delegated on-chain voting with power-of-attorney logic
;; description: ProxyRelay enables remote shareholder participation through
;;   delegated on-chain voting. Shareholders can grant proxy authority to
;;   delegates who vote on their behalf, with full revocation support and
;;   transparent tallying.

;; ============================================================================
;; Constants
;; ============================================================================

;; Contract deployer / admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u101))
(define-constant ERR_PROPOSAL_NOT_ACTIVE (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_NO_VOTING_POWER (err u104))
(define-constant ERR_PROPOSAL_EXPIRED (err u105))
(define-constant ERR_INVALID_DELEGATION (err u106))
(define-constant ERR_SELF_DELEGATION (err u107))
(define-constant ERR_ALREADY_DELEGATED (err u108))
(define-constant ERR_NO_DELEGATION (err u109))
(define-constant ERR_SHAREHOLDER_EXISTS (err u110))
(define-constant ERR_NOT_SHAREHOLDER (err u111))
(define-constant ERR_INVALID_INPUT (err u112))
(define-constant ERR_PROPOSAL_STILL_ACTIVE (err u113))

;; Proposal status values
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_CLOSED u2)
(define-constant STATUS_EXECUTED u3)

;; ============================================================================
;; Data Variables
;; ============================================================================

;; Auto-incrementing proposal ID counter
(define-data-var proposal-counter uint u0)

;; Total registered shares across all shareholders
(define-data-var total-shares uint u0)

;; ============================================================================
;; Data Maps
;; ============================================================================

;; Registered shareholders and their share counts
(define-map shareholders
  principal
  { shares: uint, active: bool }
)

;; Proxy delegation: grantor -> delegate
(define-map delegations
  principal                         ;; the shareholder (grantor)
  { delegate: principal, granted-at: uint }
)

;; Proposal storage
(define-map proposals
  uint                              ;; proposal-id
  {
    title: (string-ascii 80),
    description: (string-ascii 256),
    proposer: principal,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    start-height: uint,
    end-height: uint,
    quorum: uint                    ;; minimum total votes required
  }
)

;; Track whether an effective voter (delegate or direct) has cast a vote on
;; behalf of a given shareholder for a given proposal.
(define-map votes
  { proposal-id: uint, voter: principal }
  { in-favor: bool, power: uint }
)

;; ============================================================================
;; Private Functions
;; ============================================================================

;; Get a shareholder's share count (returns u0 if not registered)
(define-private (get-share-count (who principal))
  (match (map-get? shareholders who)
    entry (if (get active entry) (get shares entry) u0)
    u0
  )
)

;; Check if a principal is the delegate for a given grantor
(define-private (is-delegate-of (delegate principal) (grantor principal))
  (match (map-get? delegations grantor)
    d (is-eq (get delegate d) delegate)
    false
  )
)

;; ============================================================================
;; Public Functions - Admin / Shareholder Management
;; ============================================================================

;; Register a new shareholder with a given number of shares (admin only)
(define-public (register-shareholder (who principal) (shares uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (> shares u0) ERR_INVALID_INPUT)
    (asserts! (is-none (map-get? shareholders who)) ERR_SHAREHOLDER_EXISTS)
    (map-set shareholders who { shares: shares, active: true })
    (var-set total-shares (+ (var-get total-shares) shares))
    (ok true)
  )
)

;; Update share count for an existing shareholder (admin only)
(define-public (update-shares (who principal) (new-shares uint))
  (let
    (
      (entry (unwrap! (map-get? shareholders who) ERR_NOT_SHAREHOLDER))
      (old-shares (get shares entry))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (> new-shares u0) ERR_INVALID_INPUT)
    (map-set shareholders who (merge entry { shares: new-shares }))
    (var-set total-shares (+ (- (var-get total-shares) old-shares) new-shares))
    (ok true)
  )
)

;; Deactivate a shareholder (admin only). Also removes any active delegation.
(define-public (deactivate-shareholder (who principal))
  (let
    (
      (entry (unwrap! (map-get? shareholders who) ERR_NOT_SHAREHOLDER))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set shareholders who (merge entry { active: false }))
    (var-set total-shares (- (var-get total-shares) (get shares entry)))
    (map-delete delegations who)
    (ok true)
  )
)

;; ============================================================================
;; Public Functions - Delegation (Power of Attorney)
;; ============================================================================

;; Grant proxy voting power to a delegate
(define-public (delegate-vote (delegate principal))
  (let
    (
      (caller tx-sender)
      (caller-shares (get-share-count caller))
    )
    ;; Cannot delegate to yourself
    (asserts! (not (is-eq caller delegate)) ERR_SELF_DELEGATION)
    ;; Must be an active shareholder
    (asserts! (> caller-shares u0) ERR_NO_VOTING_POWER)
    ;; Must not already have an active delegation
    (asserts! (is-none (map-get? delegations caller)) ERR_ALREADY_DELEGATED)
    ;; Set the delegation
    (map-set delegations caller { delegate: delegate, granted-at: stacks-block-height })
    (ok true)
  )
)

;; Revoke a previously granted delegation
(define-public (revoke-delegation)
  (begin
    (asserts! (is-some (map-get? delegations tx-sender)) ERR_NO_DELEGATION)
    (map-delete delegations tx-sender)
    (ok true)
  )
)

;; ============================================================================
;; Public Functions - Proposal Management
;; ============================================================================

;; Create a new proposal (admin only)
(define-public (create-proposal
    (title (string-ascii 80))
    (description (string-ascii 256))
    (duration uint)
    (quorum uint)
  )
  (let
    (
      (id (+ (var-get proposal-counter) u1))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (> duration u0) ERR_INVALID_INPUT)
    (map-set proposals id {
      title: title,
      description: description,
      proposer: tx-sender,
      status: STATUS_ACTIVE,
      votes-for: u0,
      votes-against: u0,
      start-height: stacks-block-height,
      end-height: (+ stacks-block-height duration),
      quorum: quorum
    })
    (var-set proposal-counter id)
    (ok id)
  )
)

;; Close a proposal after its voting window has ended (admin only)
(define-public (close-proposal (proposal-id uint))
  (let
    (
      (prop (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status prop) STATUS_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
    (asserts! (>= stacks-block-height (get end-height prop)) ERR_PROPOSAL_STILL_ACTIVE)
    (map-set proposals proposal-id (merge prop { status: STATUS_CLOSED }))
    (ok true)
  )
)

;; ============================================================================
;; Public Functions - Voting
;; ============================================================================

;; Cast a direct vote (shareholder votes with their own shares)
(define-public (vote (proposal-id uint) (in-favor bool))
  (let
    (
      (prop (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (caller tx-sender)
      (power (get-share-count caller))
    )
    ;; Proposal must be active
    (asserts! (is-eq (get status prop) STATUS_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
    ;; Must not have exceeded voting window
    (asserts! (< stacks-block-height (get end-height prop)) ERR_PROPOSAL_EXPIRED)
    ;; Must hold shares
    (asserts! (> power u0) ERR_NO_VOTING_POWER)
    ;; Must not have already voted on this proposal
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller }))
              ERR_ALREADY_VOTED)
    ;; Record the vote
    (map-set votes { proposal-id: proposal-id, voter: caller }
      { in-favor: in-favor, power: power })
    ;; Update tallies
    (if in-favor
      (map-set proposals proposal-id
        (merge prop { votes-for: (+ (get votes-for prop) power) }))
      (map-set proposals proposal-id
        (merge prop { votes-against: (+ (get votes-against prop) power) }))
    )
    (ok true)
  )
)

;; Cast a proxy vote on behalf of a grantor (delegate only)
(define-public (vote-as-proxy (proposal-id uint) (grantor principal) (in-favor bool))
  (let
    (
      (prop (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (caller tx-sender)
      (power (get-share-count grantor))
    )
    ;; Caller must be the registered delegate for the grantor
    (asserts! (is-delegate-of caller grantor) ERR_INVALID_DELEGATION)
    ;; Proposal must be active
    (asserts! (is-eq (get status prop) STATUS_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
    ;; Must not have exceeded voting window
    (asserts! (< stacks-block-height (get end-height prop)) ERR_PROPOSAL_EXPIRED)
    ;; Grantor must hold shares
    (asserts! (> power u0) ERR_NO_VOTING_POWER)
    ;; Grantor must not have already voted on this proposal
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: grantor }))
              ERR_ALREADY_VOTED)
    ;; Record the vote under the grantor's identity
    (map-set votes { proposal-id: proposal-id, voter: grantor }
      { in-favor: in-favor, power: power })
    ;; Update tallies
    (if in-favor
      (map-set proposals proposal-id
        (merge prop { votes-for: (+ (get votes-for prop) power) }))
      (map-set proposals proposal-id
        (merge prop { votes-against: (+ (get votes-against prop) power) }))
    )
    (ok true)
  )
)

;; ============================================================================
;; Read-Only Functions
;; ============================================================================

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get the current proposal counter
(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

;; Get shareholder info
(define-read-only (get-shareholder (who principal))
  (map-get? shareholders who)
)

;; Get the total registered shares
(define-read-only (get-total-shares)
  (var-get total-shares)
)

;; Get delegation info for a shareholder
(define-read-only (get-delegation (who principal))
  (map-get? delegations who)
)

;; Check if a shareholder has voted on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Check whether a proposal has met its quorum
(define-read-only (has-quorum (proposal-id uint))
  (match (map-get? proposals proposal-id)
    prop (ok (>= (+ (get votes-for prop) (get votes-against prop)) (get quorum prop)))
    ERR_PROPOSAL_NOT_FOUND
  )
)

;; Get the result of a closed proposal
(define-read-only (get-proposal-result (proposal-id uint))
  (match (map-get? proposals proposal-id)
    prop (if (is-eq (get status prop) STATUS_ACTIVE)
           ERR_PROPOSAL_STILL_ACTIVE
           (ok {
             passed: (> (get votes-for prop) (get votes-against prop)),
             votes-for: (get votes-for prop),
             votes-against: (get votes-against prop),
             quorum-met: (>= (+ (get votes-for prop) (get votes-against prop)) (get quorum prop))
           })
         )
    ERR_PROPOSAL_NOT_FOUND
  )
)
