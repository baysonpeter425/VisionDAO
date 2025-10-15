;; Surgery Funding Contract
;; Manages cataract surgery funding, patient registration, and medical verification
;; Handles donations, surgery tracking, and outcome verification

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PATIENT_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_REGISTERED (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_FUNDING_COMPLETE (err u104))
(define-constant ERR_NOT_VERIFIED (err u105))
(define-constant ERR_SURGERY_NOT_COMPLETE (err u106))
(define-constant ERR_ALREADY_VERIFIED (err u107))
(define-constant ERR_INSUFFICIENT_FUNDING (err u108))
(define-constant ERR_INVALID_MEDICAL_PARTNER (err u109))

(define-constant MIN_SURGERY_COST u2500000)     ;; $25 in microSTX (assuming $1 = 100k microSTX)
(define-constant MAX_SURGERY_COST u5000000)     ;; $50 in microSTX
(define-constant PLATFORM_FEE_RATE u300)        ;; 3% platform fee (300/10000)
(define-constant MIN_DONATION_AMOUNT u10000)    ;; 10,000 microSTX minimum donation
(define-constant VERIFICATION_PERIOD u1008)     ;; ~7 days for verification
(define-constant FOLLOW_UP_PERIOD u4320)        ;; ~30 days for follow-up

;; Patient status constants
(define-constant STATUS_REGISTERED u0)
(define-constant STATUS_VERIFIED u1)
(define-constant STATUS_FUNDED u2)
(define-constant STATUS_SURGERY_COMPLETE u3)
(define-constant STATUS_OUTCOME_VERIFIED u4)

;; Surgery outcome constants
(define-constant OUTCOME_SUCCESS u1)
(define-constant OUTCOME_PARTIAL_SUCCESS u2)
(define-constant OUTCOME_COMPLICATIONS u3)
(define-constant OUTCOME_FAILURE u4)

;; Data Variables
(define-data-var next-patient-id uint u1)
(define-data-var total-patients uint u0)
(define-data-var total-donations uint u0)
(define-data-var total-surgeries-funded uint u0)
(define-data-var total-successful-surgeries uint u0)
(define-data-var platform-fees-collected uint u0)
(define-data-var contract-admin principal CONTRACT_OWNER)

;; Data Maps
;; Comprehensive patient information
(define-map patients
    { patient-id: uint }
    {
        patient-name: (string-ascii 100),
        age: uint,
        location: (string-ascii 100),
        medical-condition: (string-ascii 200),
        surgery-cost: uint,
        funding-raised: uint,
        status: uint,
        registered-at: uint,
        registrar: principal,
        verified-by: (optional principal),
        verified-at: (optional uint),
        surgery-date: (optional uint),
        outcome: (optional uint),
        is-priority: bool
    }
)

;; Medical verification records
(define-map medical-verifications
    { patient-id: uint }
    {
        verifying-doctor: principal,
        medical-notes: (string-ascii 500),
        severity-score: uint,
        verification-date: uint,
        recommended-cost: uint,
        urgency-level: uint
    }
)

;; Individual donations tracking
(define-map donations
    { patient-id: uint, donor: principal }
    {
        total-donated: uint,
        donation-count: uint,
        first-donation: uint,
        last-donation: uint
    }
)

;; Surgery completion records
(define-map surgery-records
    { patient-id: uint }
    {
        surgeon: principal,
        surgery-date: uint,
        procedure-notes: (string-ascii 500),
        complications: (string-ascii 200),
        initial-outcome: uint,
        follow-up-required: bool,
        cost-actual: uint
    }
)

;; Post-surgery outcome verification
(define-map outcome-verifications
    { patient-id: uint }
    {
        verifying-doctor: principal,
        verification-date: uint,
        final-outcome: uint,
        vision-improvement: uint,
        patient-satisfaction: uint,
        complications: (string-ascii 200),
        follow-up-needed: bool
    }
)

;; Medical partner registry
(define-map medical-partners
    { doctor: principal }
    {
        name: (string-ascii 100),
        license-number: (string-ascii 50),
        specialization: (string-ascii 100),
        location: (string-ascii 100),
        verified: bool,
        surgeries-performed: uint,
        success-rate: uint,
        registered-at: uint
    }
)

;; Patient priority queue for urgent cases
(define-map priority-queue
    { priority-level: uint }
    { patient-ids: (list 50 uint) }
)

;; Donation history for transparency
(define-map donation-history
    { donation-id: uint }
    {
        patient-id: uint,
        donor: principal,
        amount: uint,
        timestamp: uint,
        anonymous: bool
    }
)

(define-data-var next-donation-id uint u1)

;; Private Functions

;; Validate patient registration data
(define-private (is-valid-patient-data (name (string-ascii 100)) (age uint) (location (string-ascii 100)))
    (and 
        (> (len name) u0)
        (< (len name) u101)
        (> age u0)
        (< age u120)
        (> (len location) u0)
        (< (len location) u101)
    )
)

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
    (/ (* amount PLATFORM_FEE_RATE) u10000)
)

;; Update priority queue for urgent patients
(define-private (update-priority-queue (patient-id uint) (priority-level uint))
    (begin
        (match (map-get? priority-queue { priority-level: priority-level })
            existing-queue
            (map-set priority-queue { priority-level: priority-level }
                { patient-ids: (unwrap! (as-max-len? (append (get patient-ids existing-queue) patient-id) u50) ERR_UNAUTHORIZED) }
            )
            (map-set priority-queue { priority-level: priority-level }
                { patient-ids: (list patient-id) }
            )
        )
        (ok true)
    )
)

;; Check if medical partner is verified
(define-private (is-verified-medical-partner (doctor principal))
    (match (map-get? medical-partners { doctor: doctor })
        partner-data (get verified partner-data)
        false
    )
)

;; Public Functions

;; Register a new patient needing cataract surgery
(define-public (register-patient 
    (patient-name (string-ascii 100)) 
    (age uint) 
    (location (string-ascii 100)) 
    (medical-condition (string-ascii 200)) 
    (estimated-cost uint))
    (let (
        (patient-id (var-get next-patient-id))
    )
        (asserts! (is-valid-patient-data patient-name age location) ERR_INVALID_AMOUNT)
        (asserts! (>= estimated-cost MIN_SURGERY_COST) ERR_INVALID_AMOUNT)
        (asserts! (<= estimated-cost MAX_SURGERY_COST) ERR_INVALID_AMOUNT)
        (asserts! (> (len medical-condition) u0) ERR_INVALID_AMOUNT)
        
        ;; Create patient record
        (map-set patients { patient-id: patient-id }
            {
                patient-name: patient-name,
                age: age,
                location: location,
                medical-condition: medical-condition,
                surgery-cost: estimated-cost,
                funding-raised: u0,
                status: STATUS_REGISTERED,
                registered-at: stacks-block-height,
                registrar: tx-sender,
                verified-by: none,
                verified-at: none,
                surgery-date: none,
                outcome: none,
                is-priority: false
            }
        )
        
        ;; Update global counters
        (var-set next-patient-id (+ patient-id u1))
        (var-set total-patients (+ (var-get total-patients) u1))
        
        (ok patient-id)
    )
)

;; Medical professional verifies patient case
(define-public (verify-patient 
    (patient-id uint) 
    (medical-notes (string-ascii 500)) 
    (severity-score uint) 
    (recommended-cost uint) 
    (urgency-level uint))
    (let (
        (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
    )
        (asserts! (is-verified-medical-partner tx-sender) ERR_INVALID_MEDICAL_PARTNER)
        (asserts! (is-eq (get status patient-data) STATUS_REGISTERED) ERR_ALREADY_VERIFIED)
        (asserts! (>= recommended-cost MIN_SURGERY_COST) ERR_INVALID_AMOUNT)
        (asserts! (<= recommended-cost MAX_SURGERY_COST) ERR_INVALID_AMOUNT)
        (asserts! (<= severity-score u10) ERR_INVALID_AMOUNT)
        (asserts! (<= urgency-level u5) ERR_INVALID_AMOUNT)
        
        ;; Create medical verification record
        (map-set medical-verifications { patient-id: patient-id }
            {
                verifying-doctor: tx-sender,
                medical-notes: medical-notes,
                severity-score: severity-score,
                verification-date: stacks-block-height,
                recommended-cost: recommended-cost,
                urgency-level: urgency-level
            }
        )
        
        ;; Update patient status and cost
        (map-set patients { patient-id: patient-id }
            (merge patient-data {
                status: STATUS_VERIFIED,
                verified-by: (some tx-sender),
                verified-at: (some stacks-block-height),
                surgery-cost: recommended-cost,
                is-priority: (>= urgency-level u4)
            })
        )
        
        ;; Add to priority queue if urgent
        (if (>= urgency-level u4)
            (update-priority-queue patient-id urgency-level)
            (ok true)
        )
    )
)

;; Donate funds for a specific patient's surgery
(define-public (fund-surgery (patient-id uint) (amount uint) (anonymous bool))
    (let (
        (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
        (current-donations (default-to { total-donated: u0, donation-count: u0, first-donation: u0, last-donation: u0 }
                           (map-get? donations { patient-id: patient-id, donor: tx-sender })))
        (platform-fee (calculate-platform-fee amount))
        (donation-amount (- amount platform-fee))
        (donation-id (var-get next-donation-id))
    )
        (asserts! (>= (get status patient-data) STATUS_VERIFIED) ERR_NOT_VERIFIED)
        (asserts! (< (get status patient-data) STATUS_FUNDED) ERR_FUNDING_COMPLETE)
        (asserts! (>= amount MIN_DONATION_AMOUNT) ERR_INVALID_AMOUNT)
        (asserts! (> donation-amount u0) ERR_INVALID_AMOUNT)
        
        ;; Transfer donation to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Record individual donation
        (map-set donations { patient-id: patient-id, donor: tx-sender }
            {
                total-donated: (+ (get total-donated current-donations) donation-amount),
                donation-count: (+ (get donation-count current-donations) u1),
                first-donation: (if (is-eq (get donation-count current-donations) u0) 
                                  stacks-block-height 
                                  (get first-donation current-donations)),
                last-donation: stacks-block-height
            }
        )
        
        ;; Record donation in history
        (map-set donation-history { donation-id: donation-id }
            {
                patient-id: patient-id,
                donor: tx-sender,
                amount: donation-amount,
                timestamp: stacks-block-height,
                anonymous: anonymous
            }
        )
        
        ;; Update patient funding status
        (let (
            (new-funding-raised (+ (get funding-raised patient-data) donation-amount))
            (is-fully-funded (>= new-funding-raised (get surgery-cost patient-data)))
        )
            (map-set patients { patient-id: patient-id }
                (merge patient-data {
                    funding-raised: new-funding-raised,
                    status: (if is-fully-funded STATUS_FUNDED (get status patient-data))
                })
            )
            
            ;; Update global statistics
            (var-set total-donations (+ (var-get total-donations) donation-amount))
            (var-set platform-fees-collected (+ (var-get platform-fees-collected) platform-fee))
            (var-set next-donation-id (+ donation-id u1))
            
            (if is-fully-funded
                (var-set total-surgeries-funded (+ (var-get total-surgeries-funded) u1))
                true
            )
        )
        
        (ok donation-amount)
    )
)

;; Complete surgery and record details
(define-public (complete-surgery 
    (patient-id uint) 
    (procedure-notes (string-ascii 500)) 
    (complications (string-ascii 200)) 
    (initial-outcome uint) 
    (actual-cost uint))
    (let (
        (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
    )
        (asserts! (is-verified-medical-partner tx-sender) ERR_INVALID_MEDICAL_PARTNER)
        (asserts! (is-eq (get status patient-data) STATUS_FUNDED) ERR_INSUFFICIENT_FUNDING)
        (asserts! (<= initial-outcome OUTCOME_FAILURE) ERR_INVALID_AMOUNT)
        (asserts! (>= actual-cost MIN_SURGERY_COST) ERR_INVALID_AMOUNT)
        (asserts! (<= actual-cost MAX_SURGERY_COST) ERR_INVALID_AMOUNT)
        
        ;; Record surgery details
        (map-set surgery-records { patient-id: patient-id }
            {
                surgeon: tx-sender,
                surgery-date: stacks-block-height,
                procedure-notes: procedure-notes,
                complications: complications,
                initial-outcome: initial-outcome,
                follow-up-required: (or (is-eq initial-outcome OUTCOME_PARTIAL_SUCCESS) 
                                       (is-eq initial-outcome OUTCOME_COMPLICATIONS)),
                cost-actual: actual-cost
            }
        )
        
        ;; Update patient status
        (map-set patients { patient-id: patient-id }
            (merge patient-data {
                status: STATUS_SURGERY_COMPLETE,
                surgery-date: (some stacks-block-height),
                outcome: (some initial-outcome)
            })
        )
        
        ;; Transfer payment to surgeon
        (try! (as-contract (stx-transfer? actual-cost tx-sender tx-sender)))
        
        ;; Update success statistics
        (if (is-eq initial-outcome OUTCOME_SUCCESS)
            (var-set total-successful-surgeries (+ (var-get total-successful-surgeries) u1))
            true
        )
        
        (ok true)
    )
)

;; Verify post-surgery outcome
(define-public (verify-outcome 
    (patient-id uint) 
    (final-outcome uint) 
    (vision-improvement uint) 
    (patient-satisfaction uint) 
    (complications (string-ascii 200)))
    (let (
        (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
    )
        (asserts! (is-verified-medical-partner tx-sender) ERR_INVALID_MEDICAL_PARTNER)
        (asserts! (is-eq (get status patient-data) STATUS_SURGERY_COMPLETE) ERR_SURGERY_NOT_COMPLETE)
        (asserts! (<= final-outcome OUTCOME_FAILURE) ERR_INVALID_AMOUNT)
        (asserts! (<= vision-improvement u100) ERR_INVALID_AMOUNT)
        (asserts! (<= patient-satisfaction u10) ERR_INVALID_AMOUNT)
        
        ;; Record outcome verification
        (map-set outcome-verifications { patient-id: patient-id }
            {
                verifying-doctor: tx-sender,
                verification-date: stacks-block-height,
                final-outcome: final-outcome,
                vision-improvement: vision-improvement,
                patient-satisfaction: patient-satisfaction,
                complications: complications,
                follow-up-needed: (or (< vision-improvement u80) 
                                     (< patient-satisfaction u7))
            }
        )
        
        ;; Update patient final status
        (map-set patients { patient-id: patient-id }
            (merge patient-data {
                status: STATUS_OUTCOME_VERIFIED,
                outcome: (some final-outcome)
            })
        )
        
        (ok true)
    )
)

;; Register medical partner
(define-public (register-medical-partner 
    (name (string-ascii 100)) 
    (license-number (string-ascii 50)) 
    (specialization (string-ascii 100)) 
    (location (string-ascii 100)))
    (begin
        (asserts! (> (len name) u0) ERR_INVALID_AMOUNT)
        (asserts! (> (len license-number) u0) ERR_INVALID_AMOUNT)
        (asserts! (> (len specialization) u0) ERR_INVALID_AMOUNT)
        (asserts! (> (len location) u0) ERR_INVALID_AMOUNT)
        
        (map-set medical-partners { doctor: tx-sender }
            {
                name: name,
                license-number: license-number,
                specialization: specialization,
                location: location,
                verified: false,
                surgeries-performed: u0,
                success-rate: u0,
                registered-at: stacks-block-height
            }
        )
        
        (ok true)
    )
)

;; Admin function to verify medical partners
(define-public (verify-medical-partner (doctor principal) (verified bool))
    (let (
        (partner-data (unwrap! (map-get? medical-partners { doctor: doctor }) ERR_INVALID_MEDICAL_PARTNER))
    )
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
        
        (map-set medical-partners { doctor: doctor }
            (merge partner-data { verified: verified })
        )
        
        (ok verified)
    )
)

;; Read-only Functions

;; Get comprehensive patient information
(define-read-only (get-patient-info (patient-id uint))
    (map-get? patients { patient-id: patient-id })
)

;; Get medical verification details
(define-read-only (get-medical-verification (patient-id uint))
    (map-get? medical-verifications { patient-id: patient-id })
)

;; Get donation information for specific donor and patient
(define-read-only (get-donation-info (patient-id uint) (donor principal))
    (map-get? donations { patient-id: patient-id, donor: donor })
)

;; Get surgery record details
(define-read-only (get-surgery-record (patient-id uint))
    (map-get? surgery-records { patient-id: patient-id })
)

;; Get outcome verification details
(define-read-only (get-outcome-verification (patient-id uint))
    (map-get? outcome-verifications { patient-id: patient-id })
)

;; Get medical partner information
(define-read-only (get-medical-partner-info (doctor principal))
    (map-get? medical-partners { doctor: doctor })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-patients: (var-get total-patients),
        total-donations: (var-get total-donations),
        total-surgeries-funded: (var-get total-surgeries-funded),
        total-successful-surgeries: (var-get total-successful-surgeries),
        platform-fees-collected: (var-get platform-fees-collected),
        next-patient-id: (var-get next-patient-id)
    }
)

;; Get priority queue for specific urgency level
(define-read-only (get-priority-queue (priority-level uint))
    (map-get? priority-queue { priority-level: priority-level })
)

;; Get donation history record
(define-read-only (get-donation-history (donation-id uint))
    (map-get? donation-history { donation-id: donation-id })
)

;; Calculate funding progress for patient
(define-read-only (get-funding-progress (patient-id uint))
    (match (map-get? patients { patient-id: patient-id })
        patient-data
        (some {
            patient-id: patient-id,
            funding-raised: (get funding-raised patient-data),
            surgery-cost: (get surgery-cost patient-data),
            funding-percentage: (/ (* (get funding-raised patient-data) u100) (get surgery-cost patient-data)),
            is-fully-funded: (>= (get funding-raised patient-data) (get surgery-cost patient-data))
        })
        none
    )
)

