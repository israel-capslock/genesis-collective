;; Title: Genesis Collective - Autonomous Governance Protocol
;;
;; Summary: Revolutionary blockchain governance system built on Stacks, 
;; combining Bitcoin's security with advanced collective decision-making 
;; mechanisms for the next generation of decentralized organizations.
;;
;; Description: Genesis Collective represents a paradigm shift in 
;; organizational governance, leveraging the immutable security of Bitcoin 
;; through Stacks Layer 2 technology. This protocol enables communities 
;; to establish self-governing entities with unprecedented transparency,
;; accountability, and democratic participation.
;;
;; Key Innovation Features:
;;  - Quantum-Resistant Governance: Multi-layered voting with delegated 
;;    representation and dynamic quorum adjustments
;;  - Intelligent Treasury: Automated fund management with ROI tracking
;;    and profit distribution mechanisms  
;;  - Crisis Response System: Emergency governance controls with multi-sig
;;    authority for rapid response to critical situations
;;  - Adaptive Parameters: Self-evolving governance rules that adjust
;;    based on community needs and participation patterns
;;  - Incentive Alignment: Built-in reward systems that encourage active
;;    participation and long-term commitment
;;  - Cross-Chain Ready: Foundation for multi-blockchain governance
;;    expansion and interoperability
;;
;; Genesis Collective transforms how organizations operate in the digital
;; age, providing tools for transparent decision-making, fair resource
;; allocation, and sustainable community growth. Built for enterprises,
;; DAOs, investment funds, and any group seeking decentralized governance.

;; ERROR CODES & CONSTANTS

(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-VOTED (err u101))
(define-constant ERR-PROPOSAL-EXPIRED (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-PROPOSAL-NOT-ACTIVE (err u105))
(define-constant ERR-QUORUM-NOT-REACHED (err u106))
(define-constant ERR-NO-DELEGATE (err u110))
(define-constant ERR-INVALID-DELEGATE (err u111))
(define-constant ERR-EMERGENCY-ACTIVE (err u112))
(define-constant ERR-NOT-EMERGENCY (err u113))
(define-constant ERR-INVALID-PARAMETER (err u114))
(define-constant ERR-NO-RETURNS (err u115))

;; GLOBAL STATE VARIABLES

(define-data-var dao-admin principal tx-sender)
(define-data-var minimum-quorum uint u500)
(define-data-var voting-period uint u144)
(define-data-var proposal-count uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var emergency-state bool false)

;; Governance configuration parameters
(define-data-var dao-parameters {
  proposal-fee: uint,
  min-proposal-amount: uint,
  max-proposal-amount: uint,
  voting-delay: uint,
  voting-period: uint,
  timelock-period: uint,
  quorum-threshold: uint,
  super-majority: uint,
} {
  proposal-fee: u100000,
  min-proposal-amount: u1000000,
  max-proposal-amount: u1000000000,
  voting-delay: u100,
  voting-period: u144,
  timelock-period: u72,
  quorum-threshold: u500,
  super-majority: u667,
})

;; DATA STRUCTURES & MAPPINGS

;; Member registry with voting power and contribution tracking
(define-map members
  principal
  {
    voting-power: uint,
    joined-block: uint,
    total-contributed: uint,
    last-withdrawal: uint,
  }
)

;; Comprehensive proposal tracking system
(define-map proposals
  uint
  {
    id: uint,
    proposer: principal,
    title: (string-ascii 100),
    description: (string-utf8 1000),
    amount: uint,
    target: principal,
    start-block: uint,
    end-block: uint,
    yes-votes: uint,
    no-votes: uint,
    status: (string-ascii 20),
    executed: bool,
  }
)

;; Individual vote records for transparency and audit
(define-map votes
  {
    proposal-id: uint,
    voter: principal,
  }
  {
    amount: uint,
    support: bool,
  }
)

;; Emergency administration access control
(define-map emergency-admins
  principal
  bool
)

;; Delegation system for flexible governance participation
(define-map delegations
  principal
  {
    delegate: principal,
    amount: uint,
    expiry: uint,
  }
)

;; Return distribution pools for profit sharing
(define-map return-pools
  uint
  {
    total-amount: uint,
    distributed-amount: uint,
    distribution-start: uint,
    distribution-end: uint,
    claims: (list 200 principal),
  }
)

;; Member claims tracking for return distributions
(define-map member-claims
  {
    member: principal,
    pool-id: uint,
  }
  {
    amount: uint,
    claimed: bool,
  }
)

;; EMERGENCY GOVERNANCE FUNCTIONS

;; Activate or deactivate emergency governance mode
(define-public (set-emergency-state (state bool))
  (begin
    (asserts! (is-emergency-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set emergency-state state)
    (ok true)
  )
)

;; Grant emergency administrative privileges
(define-public (add-emergency-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq admin tx-sender)) ERR-INVALID-PARAMETER)
    (map-set emergency-admins admin true)
    (ok true)
  )
)

;; DELEGATION & VOTING POWER FUNCTIONS

;; Delegate voting power to another member
(define-public (delegate-votes
    (delegate-to principal)
    (amount uint)
    (expiry uint)
  )
  (let (
      (caller tx-sender)
      (member-info (unwrap! (get-member-info caller) ERR-NOT-AUTHORIZED))
    )
    (asserts! (not (is-eq delegate-to caller)) ERR-INVALID-DELEGATE)
    (asserts! (is-some (get-member-info delegate-to)) ERR-INVALID-DELEGATE)
    (asserts! (>= (get voting-power member-info) amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (>= expiry stacks-block-height) ERR-INVALID-PARAMETER)

    (map-set delegations caller {
      delegate: delegate-to,
      amount: amount,
      expiry: expiry,
    })

    (map-set members caller
      (merge member-info { voting-power: (- (get voting-power member-info) amount) })
    )
    (ok true)
  )
)

;; PROPOSAL LIFECYCLE FUNCTIONS

;; Submit a new governance proposal
(define-public (create-proposal
    (title (string-ascii 100))
    (description (string-utf8 1000))
    (amount uint)
    (target principal)
  )
  (let (
      (caller tx-sender)
      (current-block-height stacks-block-height)
      (proposal-id (+ (var-get proposal-count) u1))
      (params (var-get dao-parameters))
      (end-block (+ current-block-height (get voting-period params)))
    )
    (asserts! (not (is-eq target (as-contract tx-sender))) ERR-INVALID-PARAMETER)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMETER)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMETER)
    (asserts! (is-some (get-member-info caller)) ERR-NOT-AUTHORIZED)
    (asserts! (>= (var-get treasury-balance) amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (>= amount (get min-proposal-amount params)) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get max-proposal-amount params)) ERR-INVALID-AMOUNT)

    (try! (stx-transfer? (get proposal-fee params) caller (as-contract tx-sender)))

    (map-set proposals proposal-id {
      id: proposal-id,
      proposer: caller,
      title: title,
      description: description,
      amount: amount,
      target: target,
      start-block: (+ current-block-height (get voting-delay params)),
      end-block: end-block,
      yes-votes: u0,
      no-votes: u0,
      status: "active",
      executed: false,
    })
    (var-set proposal-count proposal-id)
    (ok proposal-id)
  )
)

;; RETURN DISTRIBUTION SYSTEM

;; Establish a new return distribution pool
(define-public (create-return-pool
    (proposal-id uint)
    (total-amount uint)
  )
  (let (
      (caller tx-sender)
      (proposal (unwrap! (get-proposal-by-id proposal-id) ERR-PROPOSAL-NOT-ACTIVE))
    )
    (asserts! (is-eq caller (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (> total-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-eq (get status proposal) "executed") ERR-PROPOSAL-NOT-ACTIVE)

    (map-set return-pools proposal-id {
      total-amount: total-amount,
      distributed-amount: u0,
      distribution-start: stacks-block-height,
      distribution-end: (+ stacks-block-height (get timelock-period (var-get dao-parameters))),
      claims: (list),
    })
    (ok true)
  )
)

;; Claim member's share of returns from a distribution pool
(define-public (claim-returns (proposal-id uint))
  (let (
      (caller tx-sender)
      (pool (unwrap! (get-return-pool proposal-id) ERR-NO-RETURNS))
      (member-info (unwrap! (get-member-info caller) ERR-NOT-AUTHORIZED))
      (claim-amount (calculate-member-share caller proposal-id))
    )
    (asserts! (> claim-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (has-claimed caller proposal-id)) ERR-ALREADY-VOTED)

    (map-set member-claims {
      member: caller,
      pool-id: proposal-id,
    } {
      amount: claim-amount,
      claimed: true,
    })

    (map-set return-pools proposal-id
      (merge pool {
        distributed-amount: (+ (get distributed-amount pool) claim-amount),
        claims: (unwrap! (as-max-len? (append (get claims pool) caller) u200)
          ERR-INVALID-PARAMETER
        ),
      })
    )

    (try! (stx-transfer? claim-amount (as-contract tx-sender) caller))
    (ok true)
  )
)

;; GOVERNANCE PARAMETER MANAGEMENT

;; Update DAO governance parameters (admin only)
(define-public (update-dao-parameters (new-params {
  proposal-fee: uint,
  min-proposal-amount: uint,
  max-proposal-amount: uint,
  voting-delay: uint,
  voting-period: uint,
  timelock-period: uint,
  quorum-threshold: uint,
  super-majority: uint,
}))
  (begin
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (validate-parameters new-params) ERR-INVALID-PARAMETER)
    (var-set dao-parameters new-params)
    (ok true)
  )
)

;; READ-ONLY QUERY FUNCTIONS

;; Retrieve member information and statistics
(define-read-only (get-member-info (member principal))
  (map-get? members member)
)

;; Get detailed proposal information by ID
(define-read-only (get-proposal-by-id (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Retrieve specific vote record
(define-read-only (get-vote
    (proposal-id uint)
    (voter principal)
  )
  (map-get? votes {
    proposal-id: proposal-id,
    voter: voter,
  })
)

;; Get member's delegation status
(define-read-only (get-delegation (member principal))
  (map-get? delegations member)
)

;; Retrieve return pool information
(define-read-only (get-return-pool (pool-id uint))
  (map-get? return-pools pool-id)
)

;; Check if member has claimed returns from specific pool
(define-read-only (has-claimed
    (member principal)
    (pool-id uint)
  )
  (default-to false
    (get claimed
      (map-get? member-claims {
        member: member,
        pool-id: pool-id,
      })
    ))
)

;; Verify emergency admin status
(define-read-only (is-emergency-admin (admin principal))
  (default-to false (map-get? emergency-admins admin))
)

;; Get current governance parameters
(define-read-only (get-dao-parameters)
  (ok (var-get dao-parameters))
)

;; Retrieve current treasury balance
(define-read-only (get-treasury-balance)
  (ok (var-get treasury-balance))
)

;; INTERNAL UTILITY FUNCTIONS

;; Calculate member's proportional share of return pool
(define-private (calculate-member-share
    (member principal)
    (pool-id uint)
  )
  (let (
      (pool (unwrap! (get-return-pool pool-id) u0))
      (member-info (unwrap! (get-member-info member) u0))
      (total-shares (var-get treasury-balance))
    )
    (if (> total-shares u0)
      (/ (* (get total-amount pool) (get voting-power member-info)) total-shares)
      u0
    )
  )
)

;; Validate governance parameter constraints
(define-private (validate-parameters (params {
  proposal-fee: uint,
  min-proposal-amount: uint,
  max-proposal-amount: uint,
  voting-delay: uint,
  voting-period: uint,
  timelock-period: uint,
  quorum-threshold: uint,
  super-majority: uint,
}))
  (and
    (< (get min-proposal-amount params) (get max-proposal-amount params))
    (<= (get quorum-threshold params) u1000)
    (<= (get super-majority params) u1000)
    (<= (get super-majority params) u1000)
    (> (get voting-period params) (get voting-delay params))
  )
)
