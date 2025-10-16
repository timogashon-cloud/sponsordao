;; SponsorDAO - Smart Event Sponsorship DAO Contract
;; Handles sponsor registration, governance, treasury management, and benefit distribution

;; ===== CONSTANTS =====
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_SPONSOR_CONTRIBUTION u1000000) ;; 1 STX minimum
(define-constant VOTING_PERIOD u144) ;; ~24 hours in blocks
(define-constant QUORUM_THRESHOLD u30) ;; 30% of total sponsors

;; Sponsorship tiers and voting weights
(define-constant BRONZE_THRESHOLD u1000000)   ;; 1 STX
(define-constant SILVER_THRESHOLD u11000000)  ;; 11 STX 
(define-constant GOLD_THRESHOLD u51000000)    ;; 51 STX
(define-constant PLATINUM_THRESHOLD u100000000) ;; 100 STX

(define-constant BRONZE_WEIGHT u1)
(define-constant SILVER_WEIGHT u2)
(define-constant GOLD_WEIGHT u3)
(define-constant PLATINUM_WEIGHT u5)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u1001))
(define-constant ERR_ALREADY_SPONSOR (err u1002))
(define-constant ERR_NOT_SPONSOR (err u1003))
(define-constant ERR_INSUFFICIENT_CONTRIBUTION (err u1004))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u1005))
(define-constant ERR_VOTING_ENDED (err u1006))
(define-constant ERR_ALREADY_VOTED (err u1007))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1008))
(define-constant ERR_PROPOSAL_ACTIVE (err u1009))
(define-constant ERR_QUORUM_NOT_MET (err u1010))
(define-constant ERR_INVALID_TIER (err u1011))

;; ===== DATA STRUCTURES =====

;; Sponsor information
(define-map sponsors
    principal
    {
        join-block: uint,
        total-contribution: uint,
        tier: uint, ;; 1=Bronze, 2=Silver, 3=Gold, 4=Platinum
        voting-weight: uint,
        proposals-created: uint,
        votes-cast: uint,
        benefits-earned: uint,
        is-active: bool
    }
)

;; DAO governance proposals
(define-map proposals
    uint
    {
        creator: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        proposal-type: uint, ;; 1=funding, 2=governance, 3=treasury
        funding-amount: uint,
        votes-for: uint,
        votes-against: uint,
        voters-count: uint,
        created-at: uint,
        voting-ends-at: uint,
        executed: bool,
        passed: bool
    }
)

;; Track voting records
(define-map proposal-votes
    {proposal-id: uint, voter: principal}
    {vote: bool, voting-power: uint, timestamp: uint}
)

;; Treasury allocations and fund tracking
(define-map treasury-allocations
    uint ;; allocation-id
    {
        purpose: (string-ascii 100),
        amount: uint,
        allocated-at: uint,
        spent: uint,
        beneficiary: (optional principal)
    }
)

;; Sponsor benefits and performance tracking
(define-map sponsor-benefits
    principal
    {
        total-exposure-value: uint,
        events-sponsored: uint,
        roi-score: uint, ;; 0-100 scale
        last-benefit-block: uint,
        quarterly-benefits: uint
    }
)

;; ===== STORAGE VARIABLES =====
(define-data-var next-proposal-id uint u1)
(define-data-var next-allocation-id uint u1)
(define-data-var total-sponsors uint u0)
(define-data-var total-contributions uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var operational-fund uint u0)
(define-data-var dao-active bool true)

;; ===== PRIVATE FUNCTIONS =====

(define-private (calculate-tier (contribution uint))
    (if (>= contribution PLATINUM_THRESHOLD)
        u4
        (if (>= contribution GOLD_THRESHOLD)
            u3
            (if (>= contribution SILVER_THRESHOLD)
                u2
                u1
            )
        )
    )
)

(define-private (get-voting-weight (tier uint))
    (if (is-eq tier u4)
        PLATINUM_WEIGHT
        (if (is-eq tier u3)
            GOLD_WEIGHT
            (if (is-eq tier u2)
                SILVER_WEIGHT
                BRONZE_WEIGHT
            )
        )
    )
)

(define-private (is-sponsor (address principal))
    (match (map-get? sponsors address)
        sponsor-data (get is-active sponsor-data)
        false
    )
)

(define-private (calculate-voting-power (sponsor principal))
    (match (map-get? sponsors sponsor)
        sponsor-data (get voting-weight sponsor-data)
        u0
    )
)

(define-private (update-sponsor-stats (sponsor principal) (field (string-ascii 20)))
    (let (
        (current-data (unwrap! (map-get? sponsors sponsor) false))
    )
        (if (is-eq field "proposals")
            (map-set sponsors sponsor
                (merge current-data {proposals-created: (+ (get proposals-created current-data) u1)})
            )
            (if (is-eq field "votes")
                (map-set sponsors sponsor
                    (merge current-data {votes-cast: (+ (get votes-cast current-data) u1)})
                )
                false
            )
        )
    )
)

;; ===== PUBLIC FUNCTIONS =====

;; Join the DAO as a sponsor
(define-public (join-sponsor (contribution uint))
    (let (
        (sender tx-sender)
        (current-balance (stx-get-balance sender))
        (tier (calculate-tier contribution))
        (voting-weight (get-voting-weight tier))
    )
        (asserts! (var-get dao-active) ERR_NOT_AUTHORIZED)
        (asserts! (not (is-sponsor sender)) ERR_ALREADY_SPONSOR)
        (asserts! (>= contribution MIN_SPONSOR_CONTRIBUTION) ERR_INSUFFICIENT_CONTRIBUTION)
        (asserts! (>= current-balance contribution) ERR_INSUFFICIENT_BALANCE)
        
        ;; Transfer contribution to contract
        (try! (stx-transfer? contribution sender (as-contract tx-sender)))
        
        ;; Add sponsor to registry
        (map-set sponsors sender {
            join-block: stacks-block-height,
            total-contribution: contribution,
            tier: tier,
            voting-weight: voting-weight,
            proposals-created: u0,
            votes-cast: u0,
            benefits-earned: u0,
            is-active: true
        })
        
        ;; Initialize sponsor benefits
        (map-set sponsor-benefits sender {
            total-exposure-value: u0,
            events-sponsored: u0,
            roi-score: u50, ;; Starting score
            last-benefit-block: stacks-block-height,
            quarterly-benefits: u0
        })
        
        ;; Update DAO counters
        (var-set total-sponsors (+ (var-get total-sponsors) u1))
        (var-set total-contributions (+ (var-get total-contributions) contribution))
        (var-set treasury-balance (+ (var-get treasury-balance) (* contribution u7) u10)) ;; 70% to treasury
        (var-set operational-fund (+ (var-get operational-fund) (* contribution u3) u10)) ;; 30% to operations
        
        (ok {sponsor: sender, tier: tier, voting-weight: voting-weight})
    )
)

;; Increase sponsor contribution and potentially upgrade tier
(define-public (increase-contribution (additional-amount uint))
    (let (
        (sender tx-sender)
        (current-data (unwrap! (map-get? sponsors sender) ERR_NOT_SPONSOR))
        (new-total (+ (get total-contribution current-data) additional-amount))
        (new-tier (calculate-tier new-total))
        (new-voting-weight (get-voting-weight new-tier))
    )
        (asserts! (var-get dao-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-sponsor sender) ERR_NOT_SPONSOR)
        (asserts! (>= (stx-get-balance sender) additional-amount) ERR_INSUFFICIENT_BALANCE)
        
        ;; Transfer additional contribution
        (try! (stx-transfer? additional-amount sender (as-contract tx-sender)))
        
        ;; Update sponsor data
        (map-set sponsors sender
            (merge current-data {
                total-contribution: new-total,
                tier: new-tier,
                voting-weight: new-voting-weight
            })
        )
        
        ;; Update DAO totals
        (var-set total-contributions (+ (var-get total-contributions) additional-amount))
        (var-set treasury-balance (+ (var-get treasury-balance) (* additional-amount u7) u10))
        (var-set operational-fund (+ (var-get operational-fund) (* additional-amount u3) u10))
        
        (ok {new-tier: new-tier, new-voting-weight: new-voting-weight, total-contribution: new-total})
    )
)

;; Create a governance proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (proposal-type uint) (funding-amount uint))
    (let (
        (sender tx-sender)
        (proposal-id (var-get next-proposal-id))
        (sponsor-data (unwrap! (map-get? sponsors sender) ERR_NOT_SPONSOR))
    )
        (asserts! (var-get dao-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-sponsor sender) ERR_NOT_SPONSOR)
        (asserts! (or (>= (get tier sponsor-data) u3) (is-eq sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED) ;; Gold+ or owner
        
        ;; Create proposal
        (map-set proposals proposal-id {
            creator: sender,
            title: title,
            description: description,
            proposal-type: proposal-type,
            funding-amount: funding-amount,
            votes-for: u0,
            votes-against: u0,
            voters-count: u0,
            created-at: stacks-block-height,
            voting-ends-at: (+ stacks-block-height VOTING_PERIOD),
            executed: false,
            passed: false
        })
        
        ;; Update stats
        (update-sponsor-stats sender "proposals")
        (var-set next-proposal-id (+ proposal-id u1))
        
        (ok proposal-id)
    )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
    (let (
        (sender tx-sender)
        (proposal-data (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (voting-power (calculate-voting-power sender))
        (vote-key {proposal-id: proposal-id, voter: sender})
    )
        (asserts! (var-get dao-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-sponsor sender) ERR_NOT_SPONSOR)
        (asserts! (<= stacks-block-height (get voting-ends-at proposal-data)) ERR_VOTING_ENDED)
        (asserts! (is-none (map-get? proposal-votes vote-key)) ERR_ALREADY_VOTED)
        
        ;; Record vote
        (map-set proposal-votes vote-key {
            vote: vote,
            voting-power: voting-power,
            timestamp: stacks-block-height
        })
        
        ;; Update proposal vote counts
        (map-set proposals proposal-id
            (if vote
                (merge proposal-data {
                    votes-for: (+ (get votes-for proposal-data) voting-power),
                    voters-count: (+ (get voters-count proposal-data) u1)
                })
                (merge proposal-data {
                    votes-against: (+ (get votes-against proposal-data) voting-power),
                    voters-count: (+ (get voters-count proposal-data) u1)
                })
            )
        )
        
        ;; Update sponsor stats
        (update-sponsor-stats sender "votes")
        
        (ok voting-power)
    )
)

;; Execute a proposal after voting ends
(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
        (required-quorum (/ (* (var-get total-sponsors) QUORUM_THRESHOLD) u100))
        (passed (and 
            (> (get votes-for proposal-data) (get votes-against proposal-data))
            (>= (get voters-count proposal-data) required-quorum)
        ))
    )
        (asserts! (var-get dao-active) ERR_NOT_AUTHORIZED)
        (asserts! (> stacks-block-height (get voting-ends-at proposal-data)) ERR_PROPOSAL_ACTIVE)
        (asserts! (not (get executed proposal-data)) ERR_NOT_AUTHORIZED)
        (asserts! (>= (get voters-count proposal-data) required-quorum) ERR_QUORUM_NOT_MET)
        
        ;; Mark as executed
        (map-set proposals proposal-id
            (merge proposal-data {executed: true, passed: passed})
        )
        
        ;; If passed and requires funding, allocate from treasury
        (if (and passed (> (get funding-amount proposal-data) u0))
            (begin
                (asserts! (>= (var-get treasury-balance) (get funding-amount proposal-data)) ERR_INSUFFICIENT_BALANCE)
                (var-set treasury-balance (- (var-get treasury-balance) (get funding-amount proposal-data)))
                
                ;; Create treasury allocation record
                (let ((allocation-id (var-get next-allocation-id)))
                    (map-set treasury-allocations allocation-id {
                        purpose: (get title proposal-data),
                        amount: (get funding-amount proposal-data),
                        allocated-at: stacks-block-height,
                        spent: u0,
                        beneficiary: (some (get creator proposal-data))
                    })
                    (var-set next-allocation-id (+ allocation-id u1))
                )
                
                (ok {executed: true, passed: true, funded: (get funding-amount proposal-data)})
            )
            (ok {executed: true, passed: passed, funded: u0})
        )
    )
)

;; Distribute benefits to sponsors based on performance
(define-public (distribute-benefits (sponsor principal) (exposure-value uint) (roi-boost uint))
    (let (
        (sender tx-sender)
        (sponsor-data (unwrap! (map-get? sponsors sponsor) ERR_NOT_SPONSOR))
        (benefits-data (unwrap! (map-get? sponsor-benefits sponsor) ERR_NOT_SPONSOR))
    )
        (asserts! (or (is-eq sender CONTRACT_OWNER) (is-eq sender (as-contract tx-sender))) ERR_NOT_AUTHORIZED)
        (asserts! (is-sponsor sponsor) ERR_NOT_SPONSOR)
        
        ;; Update sponsor benefits
        (map-set sponsor-benefits sponsor
            (merge benefits-data {
                total-exposure-value: (+ (get total-exposure-value benefits-data) exposure-value),
                events-sponsored: (+ (get events-sponsored benefits-data) u1),
                roi-score: (if (> (+ (get roi-score benefits-data) roi-boost) u100) u100 (+ (get roi-score benefits-data) roi-boost)),
                last-benefit-block: stacks-block-height,
                quarterly-benefits: (+ (get quarterly-benefits benefits-data) exposure-value)
            })
        )
        
        ;; Update sponsor's total benefits earned
        (map-set sponsors sponsor
            (merge sponsor-data {
                benefits-earned: (+ (get benefits-earned sponsor-data) exposure-value)
            })
        )
        
        (ok exposure-value)
    )
)

;; ===== READ-ONLY FUNCTIONS =====

(define-read-only (get-sponsor-info (sponsor principal))
    (map-get? sponsors sponsor)
)

(define-read-only (get-sponsor-benefits (sponsor principal))
    (map-get? sponsor-benefits sponsor)
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-treasury-allocation (allocation-id uint))
    (map-get? treasury-allocations allocation-id)
)

(define-read-only (get-dao-stats)
    {
        total-sponsors: (var-get total-sponsors),
        total-contributions: (var-get total-contributions),
        treasury-balance: (var-get treasury-balance),
        operational-fund: (var-get operational-fund),
        next-proposal-id: (var-get next-proposal-id),
        dao-active: (var-get dao-active)
    }
)

(define-read-only (get-sponsor-tier-name (tier uint))
    (if (is-eq tier u4)
        "Platinum"
        (if (is-eq tier u3)
            "Gold"
            (if (is-eq tier u2)
                "Silver"
                "Bronze"
            )
        )
    )
)

(define-read-only (is-proposal-active (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal-data (and 
            (<= stacks-block-height (get voting-ends-at proposal-data))
            (not (get executed proposal-data))
        )
        false
    )
)

(define-read-only (get-contract-balance)
    (stx-get-balance (as-contract tx-sender))
)

;; title: sponsor-dao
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

