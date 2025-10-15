;; DAO Governance Contract
;; Manages VisionDAO governance, proposals, voting, and treasury management
;; Handles member registration, proposal lifecycle, and community decision-making

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u201))
(define-constant ERR_ALREADY_VOTED (err u202))
(define-constant ERR_INVALID_AMOUNT (err u203))
(define-constant ERR_PROPOSAL_EXPIRED (err u204))
(define-constant ERR_PROPOSAL_NOT_PASSED (err u205))
(define-constant ERR_ALREADY_EXECUTED (err u206))
(define-constant ERR_INSUFFICIENT_STAKE (err u207))
(define-constant ERR_MEMBER_NOT_FOUND (err u208))
(define-constant ERR_INVALID_VOTE (err u209))
(define-constant ERR_PROPOSAL_ACTIVE (err u210))

(define-constant MIN_PROPOSAL_STAKE u1000000)    ;; 1,000,000 microSTX to submit proposal
(define-constant MIN_MEMBER_STAKE u100000)       ;; 100,000 microSTX to join DAO
(define-constant PROPOSAL_DURATION u2016)        ;; ~14 days in blocks
(define-constant EXECUTION_DELAY u288)           ;; ~2 days delay after approval
(define-constant QUORUM_PERCENTAGE u2000)        ;; 20% quorum required (2000/10000)
(define-constant APPROVAL_THRESHOLD u5100)       ;; 51% approval required (5100/10000)
(define-constant MAX_FUNDING_REQUEST u50000000)  ;; Maximum funding per proposal

;; Proposal types
(define-constant PROPOSAL_TYPE_FUNDING u1)
(define-constant PROPOSAL_TYPE_PARAMETER u2)
(define-constant PROPOSAL_TYPE_MEDICAL_PARTNER u3)
(define-constant PROPOSAL_TYPE_PLATFORM u4)

;; Vote choices
(define-constant VOTE_YES u1)
(define-constant VOTE_NO u2)
(define-constant VOTE_ABSTAIN u3)

;; Proposal status
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_PASSED u2)
(define-constant STATUS_FAILED u3)
(define-constant STATUS_EXECUTED u4)
(define-constant STATUS_EXPIRED u5)

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var total-proposals uint u0)
(define-data-var total-members uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var total-distributed uint u0)
(define-data-var dao-admin principal CONTRACT_OWNER)

;; Data Maps
;; DAO member information
(define-map dao-members
    { member: principal }
    {
        stake-amount: uint,
        voting-power: uint,
        joined-at: uint,
        proposals-submitted: uint,
        votes-cast: uint,
        reputation-score: uint,
        is-active: bool
    }
)

;; Governance proposals
(define-map proposals
    { proposal-id: uint }
    {
        proposer: principal,
        title: (string-ascii 200),
        description: (string-ascii 1000),
        proposal-type: uint,
        funding-amount: uint,
        recipient: (optional principal),
        votes-yes: uint,
        votes-no: uint,
        votes-abstain: uint,
        total-votes: uint,
        created-at: uint,
        voting-ends: uint,
        execution-delay-ends: (optional uint),
        status: uint,
        executed: bool
    }
)

;; Individual vote records
(define-map votes
    { proposal-id: uint, voter: principal }
    {
        vote-choice: uint,
        voting-power: uint,
        voted-at: uint
    }
)

;; Treasury allocations and spending
(define-map treasury-allocations
    { allocation-id: uint }
    {
        purpose: (string-ascii 200),
        amount: uint,
        recipient: principal,
        approved-by-proposal: uint,
        allocated-at: uint,
        spent: bool
    }
)

;; Medical partner approval tracking
(define-map medical-partner-approvals
    { proposal-id: uint }
    {
        doctor: principal,
        approved: bool,
        approval-date: (optional uint)
    }
)

;; Platform parameter changes
(define-map parameter-changes
    { proposal-id: uint }
    {
        parameter-name: (string-ascii 100),
        old-value: uint,
        new-value: uint,
        applied: bool,
        applied-at: (optional uint)
    }
)

;; Member contribution tracking
(define-map member-contributions
    { member: principal }
    {
        total-donated: uint,
        surgeries-funded: uint,
        proposals-supported: uint,
        community-score: uint,
        last-activity: uint
    }
)

(define-data-var next-allocation-id uint u1)

;; Private Functions

;; Calculate voting power based on stake and reputation
(define-private (calculate-voting-power (stake-amount uint) (reputation-score uint))
    (+ stake-amount (/ (* stake-amount reputation-score) u100))
)

;; Check if proposal has reached quorum
(define-private (has-quorum (proposal-id uint))
    (match (map-get? proposals { proposal-id: proposal-id })
        proposal-data
        (let (
            (total-votes (get total-votes proposal-data))
            (required-quorum (/ (* (var-get total-voting-power) QUORUM_PERCENTAGE) u10000))
        )
            (>= total-votes required-quorum)
        )
        false
    )
)

;; Check if proposal has passed
(define-private (has-proposal-passed (proposal-id uint))
    (match (map-get? proposals { proposal-id: proposal-id })
        proposal-data
        (let (
            (yes-votes (get votes-yes proposal-data))
            (total-votes (get total-votes proposal-data))
            (approval-votes-needed (/ (* total-votes APPROVAL_THRESHOLD) u10000))
        )
            (and 
                (has-quorum proposal-id)
                (>= yes-votes approval-votes-needed)
            )
        )
        false
    )
)

;; Update member reputation based on activity
(define-private (update-member-reputation (member principal) (activity-points uint))
    (match (map-get? dao-members { member: member })
        member-data
        (let (
            (new-reputation (+ (get reputation-score member-data) activity-points))
            (new-voting-power (calculate-voting-power (get stake-amount member-data) new-reputation))
        )
            (map-set dao-members { member: member }
                (merge member-data {
                    reputation-score: new-reputation,
                    voting-power: new-voting-power
                })
            )
            (ok true)
        )
        (ok false)
    )
)

;; Public Functions

;; Join DAO by staking tokens
(define-public (join-dao (stake-amount uint))
    (let (
        (initial-voting-power (calculate-voting-power stake-amount u0))
    )
        (asserts! (>= stake-amount MIN_MEMBER_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (is-none (map-get? dao-members { member: tx-sender })) ERR_ALREADY_VOTED)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Register as DAO member
        (map-set dao-members { member: tx-sender }
            {
                stake-amount: stake-amount,
                voting-power: initial-voting-power,
                joined-at: stacks-block-height,
                proposals-submitted: u0,
                votes-cast: u0,
                reputation-score: u0,
                is-active: true
            }
        )
        
        ;; Initialize member contributions
        (map-set member-contributions { member: tx-sender }
            {
                total-donated: u0,
                surgeries-funded: u0,
                proposals-supported: u0,
                community-score: u0,
                last-activity: stacks-block-height
            }
        )
        
        ;; Update global statistics
        (var-set total-members (+ (var-get total-members) u1))
        (var-set total-voting-power (+ (var-get total-voting-power) initial-voting-power))
        
        (ok initial-voting-power)
    )
)

;; Submit new governance proposal
(define-public (submit-proposal 
    (title (string-ascii 200)) 
    (description (string-ascii 1000)) 
    (proposal-type uint) 
    (funding-amount uint) 
    (recipient (optional principal)))
    (let (
        (proposal-id (var-get next-proposal-id))
        (member-data (unwrap! (map-get? dao-members { member: tx-sender }) ERR_MEMBER_NOT_FOUND))
    )
        (asserts! (get is-active member-data) ERR_UNAUTHORIZED)
        (asserts! (>= (get stake-amount member-data) MIN_PROPOSAL_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (<= proposal-type PROPOSAL_TYPE_PLATFORM) ERR_INVALID_AMOUNT)
        (asserts! (<= funding-amount MAX_FUNDING_REQUEST) ERR_INVALID_AMOUNT)
        (asserts! (> (len title) u0) ERR_INVALID_AMOUNT)
        (asserts! (> (len description) u0) ERR_INVALID_AMOUNT)
        
        ;; Create proposal
        (map-set proposals { proposal-id: proposal-id }
            {
                proposer: tx-sender,
                title: title,
                description: description,
                proposal-type: proposal-type,
                funding-amount: funding-amount,
                recipient: recipient,
                votes-yes: u0,
                votes-no: u0,
                votes-abstain: u0,
                total-votes: u0,
                created-at: stacks-block-height,
                voting-ends: (+ stacks-block-height PROPOSAL_DURATION),
                execution-delay-ends: none,
                status: STATUS_ACTIVE,
                executed: false
            }
        )
        
        ;; Update member proposal count
        (map-set dao-members { member: tx-sender }
            (merge member-data {
                proposals-submitted: (+ (get proposals-submitted member-data) u1)
            })
        )
        
        ;; Update reputation for submitting proposal
        (let ((reputation-result (update-member-reputation tx-sender u10)))
            (var-set next-proposal-id (+ proposal-id u1))
            (var-set total-proposals (+ (var-get total-proposals) u1))
        )
        
        (ok proposal-id)
    )
)

;; Vote on governance proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-choice uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
        (member-data (unwrap! (map-get? dao-members { member: tx-sender }) ERR_MEMBER_NOT_FOUND))
        (voting-power (get voting-power member-data))
    )
        (asserts! (get is-active member-data) ERR_UNAUTHORIZED)
        (asserts! (<= stacks-block-height (get voting-ends proposal-data)) ERR_PROPOSAL_EXPIRED)
        (asserts! (is-eq (get status proposal-data) STATUS_ACTIVE) ERR_PROPOSAL_EXPIRED)
        (asserts! (<= vote-choice VOTE_ABSTAIN) ERR_INVALID_VOTE)
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
        
        ;; Record vote
        (map-set votes { proposal-id: proposal-id, voter: tx-sender }
            {
                vote-choice: vote-choice,
                voting-power: voting-power,
                voted-at: stacks-block-height
            }
        )
        
        ;; Update proposal vote counts
        (map-set proposals { proposal-id: proposal-id }
            (merge proposal-data {
                votes-yes: (if (is-eq vote-choice VOTE_YES) 
                              (+ (get votes-yes proposal-data) voting-power) 
                              (get votes-yes proposal-data)),
                votes-no: (if (is-eq vote-choice VOTE_NO) 
                             (+ (get votes-no proposal-data) voting-power) 
                             (get votes-no proposal-data)),
                votes-abstain: (if (is-eq vote-choice VOTE_ABSTAIN) 
                                  (+ (get votes-abstain proposal-data) voting-power) 
                                  (get votes-abstain proposal-data)),
                total-votes: (+ (get total-votes proposal-data) voting-power)
            })
        )
        
        ;; Update member vote count
        (map-set dao-members { member: tx-sender }
            (merge member-data {
                votes-cast: (+ (get votes-cast member-data) u1)
            })
        )
        
        ;; Update reputation for voting
        (let ((reputation-result (update-member-reputation tx-sender u5)))
            (ok voting-power)
        )
    )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (> stacks-block-height (get voting-ends proposal-data)) ERR_PROPOSAL_ACTIVE)
        (asserts! (is-eq (get status proposal-data) STATUS_ACTIVE) ERR_PROPOSAL_EXPIRED)
        
        (let (
            (proposal-passed (has-proposal-passed proposal-id))
            (new-status (if proposal-passed STATUS_PASSED STATUS_FAILED))
            (execution-delay (if proposal-passed 
                               (some (+ stacks-block-height EXECUTION_DELAY)) 
                               none))
        )
            ;; Update proposal status
            (map-set proposals { proposal-id: proposal-id }
                (merge proposal-data {
                    status: new-status,
                    execution-delay-ends: execution-delay
                })
            )
            
            (ok proposal-passed)
        )
    )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-eq (get status proposal-data) STATUS_PASSED) ERR_PROPOSAL_NOT_PASSED)
        (asserts! (not (get executed proposal-data)) ERR_ALREADY_EXECUTED)
        (asserts! (match (get execution-delay-ends proposal-data)
                    delay-end (>= stacks-block-height delay-end)
                    false) ERR_PROPOSAL_ACTIVE)
        
        ;; Execute based on proposal type
        (try! (let ((proposal-type (get proposal-type proposal-data)))
            (if (is-eq proposal-type PROPOSAL_TYPE_FUNDING)
                (execute-funding-proposal proposal-id)
                (if (is-eq proposal-type PROPOSAL_TYPE_MEDICAL_PARTNER)
                    (execute-medical-partner-proposal proposal-id)
                    (if (is-eq proposal-type PROPOSAL_TYPE_PARAMETER)
                        (execute-parameter-proposal proposal-id)
                        (if (is-eq proposal-type PROPOSAL_TYPE_PLATFORM)
                            (execute-platform-proposal proposal-id)
                            (ok true)
                        )
                    )
                )
            )
        ))
        
        ;; Mark as executed
        (map-set proposals { proposal-id: proposal-id }
            (merge proposal-data {
                status: STATUS_EXECUTED,
                executed: true
            })
        )
        
        (ok true)
    )
)

;; Execute funding proposal
(define-private (execute-funding-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap-panic (map-get? proposals { proposal-id: proposal-id })))
        (funding-amount (get funding-amount proposal-data))
        (recipient (unwrap-panic (get recipient proposal-data)))
        (allocation-id (var-get next-allocation-id))
    )
        (asserts! (<= funding-amount (var-get treasury-balance)) ERR_INVALID_AMOUNT)
        
        ;; Record treasury allocation
        (map-set treasury-allocations { allocation-id: allocation-id }
            {
                purpose: (get title proposal-data),
                amount: funding-amount,
                recipient: recipient,
                approved-by-proposal: proposal-id,
                allocated-at: stacks-block-height,
                spent: false
            }
        )
        
        ;; Transfer funds
        (try! (as-contract (stx-transfer? funding-amount tx-sender recipient)))
        
        ;; Update treasury balance
        (var-set treasury-balance (- (var-get treasury-balance) funding-amount))
        (var-set total-distributed (+ (var-get total-distributed) funding-amount))
        (var-set next-allocation-id (+ allocation-id u1))
        
        (ok true)
    )
)

;; Execute medical partner approval
(define-private (execute-medical-partner-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap-panic (map-get? proposals { proposal-id: proposal-id })))
        (partner (unwrap-panic (get recipient proposal-data)))
    )
        ;; Record approval decision
        (map-set medical-partner-approvals { proposal-id: proposal-id }
            {
                doctor: partner,
                approved: true,
                approval-date: (some stacks-block-height)
            }
        )
        
        (ok true)
    )
)

;; Execute parameter change proposal
(define-private (execute-parameter-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap-panic (map-get? proposals { proposal-id: proposal-id })))
        (new-value (get funding-amount proposal-data)) ;; Repurpose funding-amount for parameter value
    )
        ;; Record parameter change (simplified)
        (map-set parameter-changes { proposal-id: proposal-id }
            {
                parameter-name: "Parameter Change", ;; Simplified since title is string-ascii 200
                old-value: u0, ;; Would get current value in real implementation
                new-value: new-value,
                applied: true,
                applied-at: (some stacks-block-height)
            }
        )
        
        (ok true)
    )
)

;; Execute platform proposal
(define-private (execute-platform-proposal (proposal-id uint))
    (begin
        ;; Platform-specific logic would go here
        ;; For now, just mark as executed
        (ok true)
    )
)

;; Fund DAO treasury
(define-public (fund-treasury (amount uint))
    (begin
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        ;; Transfer funds to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update treasury balance
        (var-set treasury-balance (+ (var-get treasury-balance) amount))
        
        ;; Update member contributions if member
        (match (map-get? member-contributions { member: tx-sender })
            contrib-data
            (begin
                (map-set member-contributions { member: tx-sender }
                    (merge contrib-data {
                        total-donated: (+ (get total-donated contrib-data) amount),
                        last-activity: stacks-block-height
                    })
                )
                true
            )
            true
        )
        
        (ok amount)
    )
)

;; Read-only Functions

;; Get DAO member information
(define-read-only (get-member-info (member principal))
    (map-get? dao-members { member: member })
)

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
    (map-get? proposals { proposal-id: proposal-id })
)

;; Get vote information
(define-read-only (get-vote-info (proposal-id uint) (voter principal))
    (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get treasury allocation
(define-read-only (get-treasury-allocation (allocation-id uint))
    (map-get? treasury-allocations { allocation-id: allocation-id })
)

;; Get medical partner approval status
(define-read-only (get-medical-partner-approval (proposal-id uint))
    (map-get? medical-partner-approvals { proposal-id: proposal-id })
)

;; Get member contributions
(define-read-only (get-member-contributions (member principal))
    (map-get? member-contributions { member: member })
)

;; Get DAO statistics
(define-read-only (get-dao-stats)
    {
        total-members: (var-get total-members),
        total-proposals: (var-get total-proposals),
        total-voting-power: (var-get total-voting-power),
        treasury-balance: (var-get treasury-balance),
        total-distributed: (var-get total-distributed),
        next-proposal-id: (var-get next-proposal-id)
    }
)

;; Check if proposal can be executed
(define-read-only (can-execute-proposal (proposal-id uint))
    (match (map-get? proposals { proposal-id: proposal-id })
        proposal-data
        (and 
            (is-eq (get status proposal-data) STATUS_PASSED)
            (not (get executed proposal-data))
            (match (get execution-delay-ends proposal-data)
                delay-end (>= stacks-block-height delay-end)
                false
            )
        )
        false
    )
)

;; Get voting results for proposal
(define-read-only (get-voting-results (proposal-id uint))
    (match (map-get? proposals { proposal-id: proposal-id })
        proposal-data
        (some {
            proposal-id: proposal-id,
            votes-yes: (get votes-yes proposal-data),
            votes-no: (get votes-no proposal-data),
            votes-abstain: (get votes-abstain proposal-data),
            total-votes: (get total-votes proposal-data),
            has-quorum: (has-quorum proposal-id),
            has-passed: (has-proposal-passed proposal-id)
        })
        none
    )
)

