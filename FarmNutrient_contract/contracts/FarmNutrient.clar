;; title: FarmNutrient
;; version: 1.0.0
;; summary: Tokenizes fertilizer composition data with oracle verification
;; description: This contract manages fertilizer composition NFTs with on-chain verification
;;              of application and environmental compliance through oracle inputs

;; traits
;;

;; token definitions
(define-non-fungible-token fertilizer-nft uint)

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-token-owner (err u101))
(define-constant err-token-exists (err u102))
(define-constant err-token-not-found (err u103))
(define-constant err-not-oracle (err u104))
(define-constant err-invalid-composition (err u105))
(define-constant err-not-compliant (err u106))

;; data vars
(define-data-var token-id-nonce uint u0)
(define-data-var oracle-address principal contract-owner)

;; data maps
;; Store fertilizer composition data
(define-map fertilizer-data
    uint ;; token-id
    {
        nitrogen: uint,        ;; N content (percentage * 100 for precision)
        phosphorus: uint,      ;; P content (percentage * 100)
        potassium: uint,       ;; K content (percentage * 100)
        manufacturer: (string-ascii 100),
        batch-number: (string-ascii 50),
        production-date: uint, ;; Unix timestamp
        expiry-date: uint      ;; Unix timestamp
    }
)

;; Store application records verified by oracle
(define-map application-records
    uint ;; record-id
    {
        fertilizer-token-id: uint,
        applicator: principal,
        location: (string-ascii 100),
        amount-applied: uint,  ;; in kg * 100 for precision
        application-date: uint,
        verified: bool,
        verification-date: (optional uint)
    }
)

(define-data-var application-record-nonce uint u0)

;; Store environmental compliance status
(define-map compliance-status
    uint ;; token-id
    {
        is-compliant: bool,
        last-check-date: uint,
        compliance-notes: (string-ascii 200)
    }
)

;; public functions

;; Mint a new fertilizer NFT with composition data
(define-public (mint-fertilizer-nft
    (nitrogen uint)
    (phosphorus uint)
    (potassium uint)
    (manufacturer (string-ascii 100))
    (batch-number (string-ascii 50))
    (production-date uint)
    (expiry-date uint))
    (let
        (
            (token-id (+ (var-get token-id-nonce) u1))
        )
        ;; Validate composition (total should not exceed 10000 = 100%)
        (asserts! (<= (+ (+ nitrogen phosphorus) potassium) u10000) err-invalid-composition)

        ;; Mint NFT
        (try! (nft-mint? fertilizer-nft token-id tx-sender))

        ;; Store composition data
        (map-set fertilizer-data token-id {
            nitrogen: nitrogen,
            phosphorus: phosphorus,
            potassium: potassium,
            manufacturer: manufacturer,
            batch-number: batch-number,
            production-date: production-date,
            expiry-date: expiry-date
        })

        ;; Initialize compliance status
        (map-set compliance-status token-id {
            is-compliant: false,
            last-check-date: u0,
            compliance-notes: ""
        })

        ;; Update nonce
        (var-set token-id-nonce token-id)

        (ok token-id)
    )
)

;; Transfer fertilizer NFT
(define-public (transfer (token-id uint) (sender principal) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender sender) err-not-token-owner)
        (nft-transfer? fertilizer-nft token-id sender recipient)
    )
)

;; Record fertilizer application
(define-public (record-application
    (fertilizer-token-id uint)
    (location (string-ascii 100))
    (amount-applied uint)
    (application-date uint))
    (let
        (
            (record-id (+ (var-get application-record-nonce) u1))
        )
        ;; Verify fertilizer token exists
        (asserts! (is-some (map-get? fertilizer-data fertilizer-token-id)) err-token-not-found)

        ;; Create application record
        (map-set application-records record-id {
            fertilizer-token-id: fertilizer-token-id,
            applicator: tx-sender,
            location: location,
            amount-applied: amount-applied,
            application-date: application-date,
            verified: false,
            verification-date: none
        })

        ;; Update nonce
        (var-set application-record-nonce record-id)

        (ok record-id)
    )
)

;; Oracle function to verify application
(define-public (verify-application (record-id uint) (verified bool))
    (let
        (
            (record (unwrap! (map-get? application-records record-id) err-token-not-found))
        )
        ;; Only oracle can verify
        (asserts! (is-eq tx-sender (var-get oracle-address)) err-not-oracle)

        ;; Update verification status
        (map-set application-records record-id
            (merge record {
                verified: verified,
                verification-date: (some stacks-block-height)
            })
        )

        (ok true)
    )
)

;; Oracle function to update compliance status
(define-public (update-compliance-status
    (token-id uint)
    (is-compliant bool)
    (compliance-notes (string-ascii 200)))
    (begin
        ;; Only oracle can update compliance
        (asserts! (is-eq tx-sender (var-get oracle-address)) err-not-oracle)

        ;; Verify token exists
        (asserts! (is-some (map-get? fertilizer-data token-id)) err-token-not-found)

        ;; Update compliance status
        (map-set compliance-status token-id {
            is-compliant: is-compliant,
            last-check-date: stacks-block-height,
            compliance-notes: compliance-notes
        })

        (ok true)
    )
)

;; Set oracle address (owner only)
(define-public (set-oracle-address (new-oracle principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set oracle-address new-oracle)
        (ok true)
    )
)

;; read only functions

;; Get fertilizer composition data
(define-read-only (get-fertilizer-data (token-id uint))
    (map-get? fertilizer-data token-id)
)

;; Get application record
(define-read-only (get-application-record (record-id uint))
    (map-get? application-records record-id)
)

;; Get compliance status
(define-read-only (get-compliance-status (token-id uint))
    (map-get? compliance-status token-id)
)

;; Get NFT owner
(define-read-only (get-owner (token-id uint))
    (ok (nft-get-owner? fertilizer-nft token-id))
)

;; Get current token ID nonce
(define-read-only (get-last-token-id)
    (ok (var-get token-id-nonce))
)

;; Get current application record nonce
(define-read-only (get-last-application-record-id)
    (ok (var-get application-record-nonce))
)

;; Get oracle address
(define-read-only (get-oracle-address)
    (ok (var-get oracle-address))
)

;; Check if fertilizer is compliant
(define-read-only (check-compliance (token-id uint))
    (match (map-get? compliance-status token-id)
        status (ok (get is-compliant status))
        (ok false)
    )
)

;; private functions
;; None required for this implementation
