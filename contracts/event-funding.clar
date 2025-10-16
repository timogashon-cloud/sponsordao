;; Event Funding - SponsorDAO Event Proposal and Funding System
;; Handles event proposals, funding allocation, performance tracking, and sponsor-event matching

;; ===== CONSTANTS =====
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_FUNDING_REQUEST u5000000) ;; 5 STX minimum
(define-constant MAX_FUNDING_REQUEST u500000000) ;; 500 STX maximum
(define-constant PROPOSAL_DURATION u288) ;; ~48 hours in blocks
(define-constant MIN_SPONSORS_REQUIRED u3) ;; Minimum sponsors to approve funding
(define-constant PERFORMANCE_TRACKING_PERIOD u1008) ;; ~1 week for performance updates

;; Event categories
(define-constant CATEGORY_TECH u1)
(define-constant CATEGORY_COMMUNITY u2)
(define-constant CATEGORY_BUSINESS u3)
(define-constant CATEGORY_CULTURE u4)

;; Event status codes
(define-constant STATUS_PROPOSED u1)
(define-constant STATUS_VOTING u2)
(define-constant STATUS_APPROVED u3)
(define-constant STATUS_FUNDED u4)
(define-constant STATUS_ACTIVE u5)
(define-constant STATUS_COMPLETED u6)
(define-constant STATUS_REJECTED u7)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u2001))
(define-constant ERR_EVENT_NOT_FOUND (err u2002))
(define-constant ERR_INVALID_FUNDING_AMOUNT (err u2003))
(define-constant ERR_VOTING_ENDED (err u2004))
(define-constant ERR_ALREADY_VOTED (err u2005))
(define-constant ERR_EVENT_NOT_APPROVED (err u2006))
(define-constant ERR_INSUFFICIENT_FUNDS (err u2007))
(define-constant ERR_ALREADY_FUNDED (err u2008))
(define-constant ERR_INVALID_CATEGORY (err u2009))
(define-constant ERR_EVENT_NOT_ACTIVE (err u2010))
(define-constant ERR_PERFORMANCE_WINDOW_CLOSED (err u2011))

;; ===== DATA STRUCTURES =====

;; Event proposals
(define-map events
    uint
    {
        organizer: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        category: uint,
        funding-goal: uint,
        approved-funding: uint,
        expected-attendees: uint,
        event-date: uint,
        location: (string-ascii 100),
        status: uint,
        created-at: uint,
        voting-ends-at: uint,
        votes-for: uint,
        votes-against: uint,
        sponsor-count: uint,
        performance-reported: bool
    }
)

;; Event voting records
(define-map event-votes
    {event-id: uint, sponsor: principal}
    {
        vote: bool,
        voting-weight: uint,
        timestamp: uint,
        funding-commitment: uint
    }
)

;; Event performance metrics
(define-map event-performance
    uint
    {
        actual-attendees: uint,
        engagement-score: uint, ;; 0-100 scale
        brand-mentions: uint,
        media-coverage: uint,
        lead-generation: uint,
        social-reach: uint,
        roi-rating: uint, ;; 0-100 scale
        reported-at: uint,
        verified: bool
    }
)

;; Sponsor-event relationships
(define-map sponsor-events
    {sponsor: principal, event-id: uint}
    {
        funding-contributed: uint,
        exposure-received: uint,
        satisfaction-score: uint, ;; 0-100 scale
        benefits-claimed: bool
    }
)

;; Event categories and metadata
(define-map event-categories
    uint
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        total-events: uint,
        total-funding: uint,
        avg-roi: uint
    }
)

;; Organizer reputation and history
(define-map organizer-profiles
    principal
    {
        events-created: uint,
        events-completed: uint,
        total-funding-received: uint,
        avg-performance-score: uint,
        reputation-score: uint, ;; 0-100 scale
        joined-at: uint
    }
)

;; ===== STORAGE VARIABLES =====
(define-data-var next-event-id uint u1)
(define-data-var total-events uint u0)
(define-data-var total-funding-allocated uint u0)
(define-data-var total-events-completed uint u0)
(define-data-var system-active bool true)
(define-data-var funding-pool uint u0)

;; ===== PRIVATE FUNCTIONS =====

(define-private (is-valid-category (category uint))
    (and (>= category CATEGORY_TECH) (<= category CATEGORY_CULTURE))
)

(define-private (is-valid-funding-amount (amount uint))
    (and (>= amount MIN_FUNDING_REQUEST) (<= amount MAX_FUNDING_REQUEST))
)

(define-private (calculate-event-score (event-id uint))
    (match (map-get? events event-id)
        event-data
            (let (
                (votes-total (+ (get votes-for event-data) (get votes-against event-data)))
                (approval-rate (if (> votes-total u0) 
                    (/ (* (get votes-for event-data) u100) votes-total) u0))
                (sponsor-support (get sponsor-count event-data))
            )
                (+ approval-rate sponsor-support)
            )
        u0
    )
)

(define-private (update-organizer-profile (organizer principal) (action (string-ascii 20)))
    (let (
        (profile (default-to 
            {events-created: u0, events-completed: u0, total-funding-received: u0,
             avg-performance-score: u50, reputation-score: u50, joined-at: stacks-block-height}
            (map-get? organizer-profiles organizer)
        ))
    )
        (if (is-eq action "created")
            (map-set organizer-profiles organizer
                (merge profile {
                    events-created: (+ (get events-created profile) u1)
                })
            )
            (if (is-eq action "completed")
                (map-set organizer-profiles organizer
                    (merge profile {
                        events-completed: (+ (get events-completed profile) u1),
                        reputation-score: (if (> (+ (get reputation-score profile) u5) u100) u100 (+ (get reputation-score profile) u5))
                    })
                )
                true
            )
        )
    )
)

;; ===== PUBLIC FUNCTIONS =====

;; Create a new event funding proposal
(define-public (create-event-proposal 
    (title (string-ascii 100)) 
    (description (string-ascii 500)) 
    (category uint)
    (funding-goal uint)
    (expected-attendees uint)
    (event-date uint)
    (location (string-ascii 100))
    )
    (let (
        (sender tx-sender)
        (event-id (var-get next-event-id))
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-valid-category category) ERR_INVALID_CATEGORY)
        (asserts! (is-valid-funding-amount funding-goal) ERR_INVALID_FUNDING_AMOUNT)
        
        ;; Create event proposal
        (map-set events event-id {
            organizer: sender,
            title: title,
            description: description,
            category: category,
            funding-goal: funding-goal,
            approved-funding: u0,
            expected-attendees: expected-attendees,
            event-date: event-date,
            location: location,
            status: STATUS_VOTING,
            created-at: stacks-block-height,
            voting-ends-at: (+ stacks-block-height PROPOSAL_DURATION),
            votes-for: u0,
            votes-against: u0,
            sponsor-count: u0,
            performance-reported: false
        })
        
        ;; Update organizer profile
        (update-organizer-profile sender "created")
        
        ;; Update counters
        (var-set next-event-id (+ event-id u1))
        (var-set total-events (+ (var-get total-events) u1))
        
        (ok event-id)
    )
)

;; Vote on an event proposal (sponsors only)
(define-public (vote-on-event-proposal (event-id uint) (vote bool) (funding-commitment uint))
    (let (
        (sender tx-sender)
        (event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
        (vote-key {event-id: event-id, sponsor: sender})
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (<= stacks-block-height (get voting-ends-at event-data)) ERR_VOTING_ENDED)
        (asserts! (is-none (map-get? event-votes vote-key)) ERR_ALREADY_VOTED)
        
        ;; For simplicity, assume voting weight of 1 (in real implementation, would check sponsor contract)
        (let ((voting-weight u1))
            ;; Record vote
            (map-set event-votes vote-key {
                vote: vote,
                voting-weight: voting-weight,
                timestamp: stacks-block-height,
                funding-commitment: funding-commitment
            })
            
            ;; Update event vote counts
            (map-set events event-id
                (if vote
                    (merge event-data {
                        votes-for: (+ (get votes-for event-data) voting-weight),
                        sponsor-count: (+ (get sponsor-count event-data) u1),
                        approved-funding: (+ (get approved-funding event-data) funding-commitment)
                    })
                    (merge event-data {
                        votes-against: (+ (get votes-against event-data) voting-weight)
                    })
                )
            )
            
            (ok voting-weight)
        )
    )
)

;; Finalize event proposal after voting period
(define-public (finalize-event-proposal (event-id uint))
    (let (
        (event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
        (approved (and 
            (> (get votes-for event-data) (get votes-against event-data))
            (>= (get sponsor-count event-data) MIN_SPONSORS_REQUIRED)
        ))
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (> stacks-block-height (get voting-ends-at event-data)) ERR_VOTING_ENDED)
        (asserts! (is-eq (get status event-data) STATUS_VOTING) ERR_NOT_AUTHORIZED)
        
        ;; Update event status
        (map-set events event-id
            (merge event-data {
                status: (if approved STATUS_APPROVED STATUS_REJECTED)
            })
        )
        
        (ok approved)
    )
)

;; Fund an approved event (transfer funds from DAO)
(define-public (fund-approved-event (event-id uint))
    (let (
        (event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
        (funding-amount (get approved-funding event-data))
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status event-data) STATUS_APPROVED) ERR_EVENT_NOT_APPROVED)
        (asserts! (>= (var-get funding-pool) funding-amount) ERR_INSUFFICIENT_FUNDS)
        
        ;; Update event status and funding
        (map-set events event-id
            (merge event-data {
                status: STATUS_FUNDED
            })
        )
        
        ;; Update funding tracking
        (var-set funding-pool (- (var-get funding-pool) funding-amount))
        (var-set total-funding-allocated (+ (var-get total-funding-allocated) funding-amount))
        
        ;; Update organizer profile
        (let ((organizer-profile (default-to 
                {events-created: u0, events-completed: u0, total-funding-received: u0,
                 avg-performance-score: u50, reputation-score: u50, joined-at: stacks-block-height}
                (map-get? organizer-profiles (get organizer event-data))
            )))
            (map-set organizer-profiles (get organizer event-data)
                (merge organizer-profile {
                    total-funding-received: (+ (get total-funding-received organizer-profile) funding-amount)
                })
            )
        )
        
        (ok funding-amount)
    )
)

;; Report event performance metrics
(define-public (report-event-performance 
    (event-id uint)
    (actual-attendees uint)
    (engagement-score uint)
    (brand-mentions uint)
    (social-reach uint)
    )
    (let (
        (sender tx-sender)
        (event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq sender (get organizer event-data)) ERR_NOT_AUTHORIZED)
        (asserts! (or (is-eq (get status event-data) STATUS_FUNDED) 
                      (is-eq (get status event-data) STATUS_ACTIVE)) ERR_EVENT_NOT_ACTIVE)
        (asserts! (<= (- stacks-block-height (get event-date event-data)) PERFORMANCE_TRACKING_PERIOD) ERR_PERFORMANCE_WINDOW_CLOSED)
        
        ;; Calculate ROI rating based on performance vs expectations
        (let (
            (attendance-ratio (if (> (get expected-attendees event-data) u0)
                (if (> (/ (* actual-attendees u100) (get expected-attendees event-data)) u100) u100 (/ (* actual-attendees u100) (get expected-attendees event-data)))
                u50))
            (roi-rating (/ (+ attendance-ratio engagement-score) u2))
        )
            ;; Record performance metrics
            (map-set event-performance event-id {
                actual-attendees: actual-attendees,
                engagement-score: engagement-score,
                brand-mentions: brand-mentions,
                media-coverage: u0, ;; Could be added later
                lead-generation: u0, ;; Could be tracked separately
                social-reach: social-reach,
                roi-rating: roi-rating,
                reported-at: stacks-block-height,
                verified: false
            })
            
            ;; Update event status
            (map-set events event-id
                (merge event-data {
                    status: STATUS_COMPLETED,
                    performance-reported: true
                })
            )
            
            ;; Update organizer profile
            (update-organizer-profile sender "completed")
            (var-set total-events-completed (+ (var-get total-events-completed) u1))
            
            (ok roi-rating)
        )
    )
)

;; Claim sponsor benefits after event completion
(define-public (claim-sponsor-benefits (event-id uint))
    (let (
        (sender tx-sender)
        (event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
        (vote-record (unwrap! (map-get? event-votes {event-id: event-id, sponsor: sender}) ERR_NOT_AUTHORIZED))
        (performance (map-get? event-performance event-id))
    )
        (asserts! (var-get system-active) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status event-data) STATUS_COMPLETED) ERR_EVENT_NOT_ACTIVE)
        (asserts! (get vote vote-record) ERR_NOT_AUTHORIZED) ;; Must have voted yes
        
        (match performance
            perf-data
                (let (
                    (funding-contribution (get funding-commitment vote-record))
                    (exposure-value (* funding-contribution (get roi-rating perf-data) u10)) ;; Simple calculation
                )
                    ;; Record sponsor-event relationship
                    (map-set sponsor-events {sponsor: sender, event-id: event-id} {
                        funding-contributed: funding-contribution,
                        exposure-received: exposure-value,
                        satisfaction-score: (get roi-rating perf-data),
                        benefits-claimed: true
                    })
                    
                    (ok exposure-value)
                )
            (err u2010) ;; No performance data - use error code instead of constant
        )
    )
)

;; Add funds to the funding pool (DAO treasury function)
(define-public (add-to-funding-pool (amount uint))
    (let (
        (sender tx-sender)
    )
        (asserts! (is-eq sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set funding-pool (+ (var-get funding-pool) amount))
        (ok (var-get funding-pool))
    )
)

;; ===== READ-ONLY FUNCTIONS =====

(define-read-only (get-event (event-id uint))
    (map-get? events event-id)
)

(define-read-only (get-event-vote (event-id uint) (sponsor principal))
    (map-get? event-votes {event-id: event-id, sponsor: sponsor})
)

(define-read-only (get-event-performance (event-id uint))
    (map-get? event-performance event-id)
)

(define-read-only (get-sponsor-event-relationship (sponsor principal) (event-id uint))
    (map-get? sponsor-events {sponsor: sponsor, event-id: event-id})
)

(define-read-only (get-organizer-profile (organizer principal))
    (map-get? organizer-profiles organizer)
)

(define-read-only (get-system-stats)
    {
        total-events: (var-get total-events),
        total-funding-allocated: (var-get total-funding-allocated),
        total-events-completed: (var-get total-events-completed),
        next-event-id: (var-get next-event-id),
        funding-pool: (var-get funding-pool),
        system-active: (var-get system-active)
    }
)

(define-read-only (get-category-name (category uint))
    (if (is-eq category CATEGORY_TECH)
        "Technology"
        (if (is-eq category CATEGORY_COMMUNITY)
            "Community"
            (if (is-eq category CATEGORY_BUSINESS)
                "Business"
                (if (is-eq category CATEGORY_CULTURE)
                    "Culture"
                    "Unknown"
                )
            )
        )
    )
)

(define-read-only (get-status-name (status uint))
    (if (is-eq status STATUS_PROPOSED)
        "Proposed"
        (if (is-eq status STATUS_VOTING)
            "Voting"
            (if (is-eq status STATUS_APPROVED)
                "Approved"
                (if (is-eq status STATUS_FUNDED)
                    "Funded"
                    (if (is-eq status STATUS_ACTIVE)
                        "Active"
                        (if (is-eq status STATUS_COMPLETED)
                            "Completed"
                            "Rejected"
                        )
                    )
                )
            )
        )
    )
)

(define-read-only (is-event-fundable (event-id uint))
    (match (map-get? events event-id)
        event-data (and
            (is-eq (get status event-data) STATUS_APPROVED)
            (>= (var-get funding-pool) (get approved-funding event-data))
        )
        false
    )
)

;; title: event-funding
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

