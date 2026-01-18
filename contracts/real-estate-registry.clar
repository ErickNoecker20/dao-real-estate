;; real-estate-registry
;; On-chain registry maintaining records for real-estate and proofs
;; Manages property ownership, transfers, and verification

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PROPERTY-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-TRANSFER (err u103))
(define-constant ERR-NOT-OWNER (err u104))
(define-constant ERR-PROPERTY-LOCKED (err u105))
(define-constant ERR-INVALID-PRICE (err u106))
(define-constant ERR-INVALID-METADATA (err u107))

;; Data Variables
(define-data-var property-count uint u0)
(define-data-var transfer-count uint u0)

;; Property Status
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-LOCKED u2)
(define-constant STATUS-TRANSFERRED u3)

;; Data Maps

;; Property registry
(define-map properties
    uint
    {
        owner: principal,
        property-hash: (buff 32),
        location-hash: (buff 32),
        price: uint,
        status: uint,
        registered-at: uint,
        last-updated: uint,
        verified: bool
    }
)

;; Property metadata
(define-map property-metadata
    uint
    {
        property-type: (string-ascii 50),
        size-sqft: uint,
        bedrooms: uint,
        bathrooms: uint,
        year-built: uint
    }
)

;; Transfer history
(define-map transfers
    uint
    {
        property-id: uint,
        from: principal,
        to: principal,
        transfer-price: uint,
        timestamp: uint,
        proof-hash: (buff 32)
    }
)

;; Owner to properties mapping
(define-map owner-properties
    {owner: principal, property-id: uint}
    bool
)

;; Property verification proofs
(define-map property-proofs
    uint
    {
        proof-hash: (buff 32),
        verifier: principal,
        verified-at: uint,
        proof-type: (string-ascii 20)
    }
)

;; Property listing status
(define-map property-listings
    uint
    {
        listed: bool,
        asking-price: uint,
        listed-at: uint
    }
)

;; Read-only functions

(define-read-only (get-property (property-id uint))
    (map-get? properties property-id)
)

(define-read-only (get-property-metadata (property-id uint))
    (map-get? property-metadata property-id)
)

(define-read-only (get-transfer (transfer-id uint))
    (map-get? transfers transfer-id)
)

(define-read-only (get-property-proof (property-id uint))
    (map-get? property-proofs property-id)
)

(define-read-only (get-property-listing (property-id uint))
    (map-get? property-listings property-id)
)

(define-read-only (is-property-owner (property-id uint) (user principal))
    (match (map-get? properties property-id)
        property (is-eq (get owner property) user)
        false
    )
)

(define-read-only (owns-property (owner principal) (property-id uint))
    (default-to false (map-get? owner-properties {owner: owner, property-id: property-id}))
)

(define-read-only (get-property-count)
    (ok (var-get property-count))
)

(define-read-only (get-transfer-count)
    (ok (var-get transfer-count))
)

(define-read-only (is-property-active (property-id uint))
    (match (map-get? properties property-id)
        property (is-eq (get status property) STATUS-ACTIVE)
        false
    )
)

;; Public functions

;; Register a new property
(define-public (register-property 
    (property-hash (buff 32))
    (location-hash (buff 32))
    (price uint)
    (property-type (string-ascii 50))
    (size-sqft uint)
    (bedrooms uint)
    (bathrooms uint)
    (year-built uint))
    (let
        (
            (property-id (var-get property-count))
            (caller tx-sender)
        )
        (asserts! (> price u0) ERR-INVALID-PRICE)
        (asserts! (> size-sqft u0) ERR-INVALID-METADATA)
        
        ;; Create property record
        (map-set properties property-id {
            owner: caller,
            property-hash: property-hash,
            location-hash: location-hash,
            price: price,
            status: STATUS-ACTIVE,
            registered-at: stacks-block-height,
            last-updated: stacks-block-height,
            verified: false
        })
        
        ;; Store metadata
        (map-set property-metadata property-id {
            property-type: property-type,
            size-sqft: size-sqft,
            bedrooms: bedrooms,
            bathrooms: bathrooms,
            year-built: year-built
        })
        
        ;; Map owner to property
        (map-set owner-properties {owner: caller, property-id: property-id} true)
        
        (var-set property-count (+ property-id u1))
        (ok property-id)
    )
)

;; Transfer property ownership
(define-public (transfer-property (property-id uint) (new-owner principal) (transfer-price uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
            (transfer-id (var-get transfer-count))
        )
        (asserts! (is-eq (get owner property) caller) ERR-NOT-OWNER)
        (asserts! (is-eq (get status property) STATUS-ACTIVE) ERR-PROPERTY-LOCKED)
        (asserts! (not (is-eq caller new-owner)) ERR-INVALID-TRANSFER)
        (asserts! (> transfer-price u0) ERR-INVALID-PRICE)
        
        ;; Update property ownership
        (map-set properties property-id (merge property {
            owner: new-owner,
            price: transfer-price,
            status: STATUS-ACTIVE,
            last-updated: stacks-block-height
        }))
        
        ;; Record transfer
        (map-set transfers transfer-id {
            property-id: property-id,
            from: caller,
            to: new-owner,
            transfer-price: transfer-price,
            timestamp: stacks-block-height,
            proof-hash: (get property-hash property)
        })
        
        ;; Update owner mappings
        (map-set owner-properties {owner: caller, property-id: property-id} false)
        (map-set owner-properties {owner: new-owner, property-id: property-id} true)
        
        (var-set transfer-count (+ transfer-id u1))
        (ok transfer-id)
    )
)

;; Verify property with proof
(define-public (verify-property (property-id uint) (proof-hash (buff 32)) (proof-type (string-ascii 20)))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (or (is-eq caller CONTRACT-OWNER) (is-eq caller (get owner property))) ERR-NOT-AUTHORIZED)
        
        ;; Update property verification status
        (map-set properties property-id (merge property {
            verified: true,
            last-updated: stacks-block-height
        }))
        
        ;; Store proof
        (map-set property-proofs property-id {
            proof-hash: proof-hash,
            verifier: caller,
            verified-at: stacks-block-height,
            proof-type: proof-type
        })
        
        (ok true)
    )
)

;; List property for sale
(define-public (list-property (property-id uint) (asking-price uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (is-eq (get owner property) caller) ERR-NOT-OWNER)
        (asserts! (is-eq (get status property) STATUS-ACTIVE) ERR-PROPERTY-LOCKED)
        (asserts! (> asking-price u0) ERR-INVALID-PRICE)
        
        (map-set property-listings property-id {
            listed: true,
            asking-price: asking-price,
            listed-at: stacks-block-height
        })
        
        (ok true)
    )
)

;; Unlist property from sale
(define-public (unlist-property (property-id uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (is-eq (get owner property) caller) ERR-NOT-OWNER)
        
        (map-set property-listings property-id {
            listed: false,
            asking-price: u0,
            listed-at: u0
        })
        
        (ok true)
    )
)

;; Update property price
(define-public (update-property-price (property-id uint) (new-price uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (is-eq (get owner property) caller) ERR-NOT-OWNER)
        (asserts! (> new-price u0) ERR-INVALID-PRICE)
        
        (map-set properties property-id (merge property {
            price: new-price,
            last-updated: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Lock property (prevent transfers)
(define-public (lock-property (property-id uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (or (is-eq caller CONTRACT-OWNER) (is-eq caller (get owner property))) ERR-NOT-AUTHORIZED)
        
        (map-set properties property-id (merge property {
            status: STATUS-LOCKED,
            last-updated: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Unlock property
(define-public (unlock-property (property-id uint))
    (let
        (
            (property (unwrap! (map-get? properties property-id) ERR-PROPERTY-NOT-FOUND))
            (caller tx-sender)
        )
        (asserts! (or (is-eq caller CONTRACT-OWNER) (is-eq caller (get owner property))) ERR-NOT-AUTHORIZED)
        
        (map-set properties property-id (merge property {
            status: STATUS-ACTIVE,
            last-updated: stacks-block-height
        }))
        
        (ok true)
    )
)
