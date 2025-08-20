;; Distribution Chain Contract
;; Manages distribution network, custody transfers, and location tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-DISTRIBUTOR-NOT-FOUND (err u301))
(define-constant ERR-SHIPMENT-NOT-FOUND (err u302))
(define-constant ERR-INVALID-INPUT (err u303))
(define-constant ERR-DISTRIBUTOR-NOT-VERIFIED (err u304))
(define-constant ERR-INVALID-STATUS (err u305))
(define-constant ERR-CUSTODY-NOT-HELD (err u306))
(define-constant ERR-LOCATION-NOT-FOUND (err u307))
(define-constant ERR-INVALID-TRANSFER (err u308))

;; Data Variables
(define-data-var next-distributor-id uint u1)
(define-data-var next-shipment-id uint u1)
(define-data-var next-location-id uint u1)
(define-data-var next-transfer-id uint u1)

;; Data Maps
(define-map distributors
  { distributor-id: uint }
  {
    name: (string-ascii 100),
    operator: principal,
    license-number: (string-ascii 50),
    address: (string-ascii 200),
    distributor-type: (string-ascii 30),
    verification-date: uint,
    is-verified: bool,
    country: (string-ascii 50),
    region: (string-ascii 50),
    created-at: uint
  }
)

(define-map shipments
  { shipment-id: uint }
  {
    batch-id: uint,
    drug-id: uint,
    quantity: uint,
    origin-distributor: uint,
    destination-distributor: uint,
    current-holder: uint,
    shipment-status: (string-ascii 20),
    created-at: uint,
    shipped-at: (optional uint),
    delivered-at: (optional uint),
    tracking-number: (string-ascii 50),
    transport-method: (string-ascii 30)
  }
)

(define-map custody-transfers
  { transfer-id: uint }
  {
    shipment-id: uint,
    from-distributor: uint,
    to-distributor: uint,
    transfer-time: uint,
    location-id: uint,
    transfer-type: (string-ascii 30),
    authorized-by: principal,
    received-by: principal,
    notes: (string-ascii 300),
    signature-hash: (string-ascii 64)
  }
)

(define-map locations
  { location-id: uint }
  {
    name: (string-ascii 100),
    address: (string-ascii 200),
    latitude: (string-ascii 20),
    longitude: (string-ascii 20),
    location-type: (string-ascii 30),
    distributor-id: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map shipment-locations
  { shipment-id: uint, location-id: uint }
  {
    arrival-time: uint,
    departure-time: (optional uint),
    status: (string-ascii 20),
    recorded-by: principal
  }
)

(define-map distributor-operators
  { operator: principal, distributor-id: uint }
  { authorized: bool, role: (string-ascii 30) }
)

(define-map distributor-network
  { from-distributor: uint, to-distributor: uint }
  {
    is-authorized: bool,
    established-date: uint,
    route-type: (string-ascii 30)
  }
)

;; Read-only functions

(define-read-only (get-distributor (distributor-id uint))
  (map-get? distributors { distributor-id: distributor-id })
)

(define-read-only (get-shipment (shipment-id uint))
  (map-get? shipments { shipment-id: shipment-id })
)

(define-read-only (get-custody-transfer (transfer-id uint))
  (map-get? custody-transfers { transfer-id: transfer-id })
)

(define-read-only (get-location (location-id uint))
  (map-get? locations { location-id: location-id })
)

(define-read-only (is-distributor-verified (distributor-id uint))
  (match (map-get? distributors { distributor-id: distributor-id })
    distributor-info (get is-verified distributor-info)
    false
  )
)

(define-read-only (is-operator-authorized (operator principal) (distributor-id uint))
  (match (map-get? distributor-operators { operator: operator, distributor-id: distributor-id })
    auth-info (get authorized auth-info)
    false
  )
)

(define-read-only (get-shipment-location (shipment-id uint) (location-id uint))
  (map-get? shipment-locations { shipment-id: shipment-id, location-id: location-id })
)

(define-read-only (is-network-authorized (from-distributor uint) (to-distributor uint))
  (match (map-get? distributor-network { from-distributor: from-distributor, to-distributor: to-distributor })
    network-info (get is-authorized network-info)
    false
  )
)

(define-read-only (get-current-shipment-holder (shipment-id uint))
  (match (map-get? shipments { shipment-id: shipment-id })
    shipment-info (some (get current-holder shipment-info))
    none
  )
)

;; Public functions

(define-public (register-distributor
  (name (string-ascii 100))
  (license-number (string-ascii 50))
  (address (string-ascii 200))
  (distributor-type (string-ascii 30))
  (country (string-ascii 50))
  (region (string-ascii 50)))
  (let
    (
      (distributor-id (var-get next-distributor-id))
      (operator tx-sender)
    )
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len license-number) u0) ERR-INVALID-INPUT)
    (asserts! (> (len address) u0) ERR-INVALID-INPUT)

    (map-set distributors
      { distributor-id: distributor-id }
      {
        name: name,
        operator: operator,
        license-number: license-number,
        address: address,
        distributor-type: distributor-type,
        verification-date: u0,
        is-verified: false,
        country: country,
        region: region,
        created-at: block-height
      }
    )

    (map-set distributor-operators
      { operator: operator, distributor-id: distributor-id }
      { authorized: true, role: "owner" }
    )

    (var-set next-distributor-id (+ distributor-id u1))
    (print {
      event: "distributor-registered",
      distributor-id: distributor-id,
      name: name,
      operator: operator
    })
    (ok distributor-id)
  )
)

(define-public (verify-distributor (distributor-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? distributors { distributor-id: distributor-id })) ERR-DISTRIBUTOR-NOT-FOUND)

    (let
      (
        (distributor-info (unwrap-panic (map-get? distributors { distributor-id: distributor-id })))
      )
      (map-set distributors
        { distributor-id: distributor-id }
        (merge distributor-info {
          is-verified: true,
          verification-date: block-height
        })
      )
      (print {
        event: "distributor-verified",
        distributor-id: distributor-id,
        verification-date: block-height
      })
      (ok true)
    )
  )
)

(define-public (create-shipment
  (batch-id uint)
  (drug-id uint)
  (quantity uint)
  (destination-distributor uint)
  (tracking-number (string-ascii 50))
  (transport-method (string-ascii 30)))
  (let
    (
      (shipment-id (var-get next-shipment-id))
      (origin-distributor-id (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-distributor-verified origin-distributor-id) ERR-DISTRIBUTOR-NOT-VERIFIED)
    (asserts! (is-distributor-verified destination-distributor) ERR-DISTRIBUTOR-NOT-VERIFIED)
    (asserts! (is-network-authorized origin-distributor-id destination-distributor) ERR-INVALID-TRANSFER)
    (asserts! (> quantity u0) ERR-INVALID-INPUT)
    (asserts! (> (len tracking-number) u0) ERR-INVALID-INPUT)

    (map-set shipments
      { shipment-id: shipment-id }
      {
        batch-id: batch-id,
        drug-id: drug-id,
        quantity: quantity,
        origin-distributor: origin-distributor-id,
        destination-distributor: destination-distributor,
        current-holder: origin-distributor-id,
        shipment-status: "created",
        created-at: block-height,
        shipped-at: none,
        delivered-at: none,
        tracking-number: tracking-number,
        transport-method: transport-method
      }
    )

    (var-set next-shipment-id (+ shipment-id u1))
    (print {
      event: "shipment-created",
      shipment-id: shipment-id,
      batch-id: batch-id,
      origin-distributor: origin-distributor-id,
      destination-distributor: destination-distributor,
      quantity: quantity
    })
    (ok shipment-id)
  )
)

(define-public (ship-package (shipment-id uint))
  (let
    (
      (shipment-info (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
      (operator-distributor-id (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-eq (get current-holder shipment-info) operator-distributor-id) ERR-CUSTODY-NOT-HELD)
    (asserts! (is-eq (get shipment-status shipment-info) "created") ERR-INVALID-STATUS)

    (map-set shipments
      { shipment-id: shipment-id }
      (merge shipment-info {
        shipment-status: "in-transit",
        shipped-at: (some block-height)
      })
    )

    (print {
      event: "shipment-dispatched",
      shipment-id: shipment-id,
      shipped-at: block-height,
      origin-distributor: operator-distributor-id
    })
    (ok true)
  )
)

(define-public (transfer-custody
  (shipment-id uint)
  (to-distributor uint)
  (location-id uint)
  (transfer-type (string-ascii 30))
  (notes (string-ascii 300))
  (signature-hash (string-ascii 64)))
  (let
    (
      (transfer-id (var-get next-transfer-id))
      (shipment-info (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
      (from-distributor (get current-holder shipment-info))
      (from-operator tx-sender)
    )
    (asserts! (is-eq (get current-holder shipment-info) from-distributor) ERR-CUSTODY-NOT-HELD)
    (asserts! (is-operator-authorized from-operator from-distributor) ERR-NOT-AUTHORIZED)
    (asserts! (is-distributor-verified to-distributor) ERR-DISTRIBUTOR-NOT-VERIFIED)
    (asserts! (is-some (map-get? locations { location-id: location-id })) ERR-LOCATION-NOT-FOUND)
    (asserts! (> (len signature-hash) u0) ERR-INVALID-INPUT)

    (map-set custody-transfers
      { transfer-id: transfer-id }
      {
        shipment-id: shipment-id,
        from-distributor: from-distributor,
        to-distributor: to-distributor,
        transfer-time: block-height,
        location-id: location-id,
        transfer-type: transfer-type,
        authorized-by: from-operator,
        received-by: tx-sender,
        notes: notes,
        signature-hash: signature-hash
      }
    )

    (map-set shipments
      { shipment-id: shipment-id }
      (merge shipment-info { current-holder: to-distributor })
    )

    (var-set next-transfer-id (+ transfer-id u1))
    (print {
      event: "custody-transferred",
      transfer-id: transfer-id,
      shipment-id: shipment-id,
      from-distributor: from-distributor,
      to-distributor: to-distributor,
      location-id: location-id
    })
    (ok transfer-id)
  )
)

(define-public (deliver-shipment (shipment-id uint))
  (let
    (
      (shipment-info (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
      (operator-distributor-id (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-eq (get current-holder shipment-info) operator-distributor-id) ERR-CUSTODY-NOT-HELD)
    (asserts! (is-eq (get destination-distributor shipment-info) operator-distributor-id) ERR-INVALID-TRANSFER)
    (asserts! (is-eq (get shipment-status shipment-info) "in-transit") ERR-INVALID-STATUS)

    (map-set shipments
      { shipment-id: shipment-id }
      (merge shipment-info {
        shipment-status: "delivered",
        delivered-at: (some block-height)
      })
    )

    (print {
      event: "shipment-delivered",
      shipment-id: shipment-id,
      delivered-at: block-height,
      destination-distributor: operator-distributor-id
    })
    (ok true)
  )
)

(define-public (register-location
  (name (string-ascii 100))
  (address (string-ascii 200))
  (latitude (string-ascii 20))
  (longitude (string-ascii 20))
  (location-type (string-ascii 30)))
  (let
    (
      (location-id (var-get next-location-id))
      (distributor-id (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len address) u0) ERR-INVALID-INPUT)

    (map-set locations
      { location-id: location-id }
      {
        name: name,
        address: address,
        latitude: latitude,
        longitude: longitude,
        location-type: location-type,
        distributor-id: distributor-id,
        is-active: true,
        created-at: block-height
      }
    )

    (var-set next-location-id (+ location-id u1))
    (print {
      event: "location-registered",
      location-id: location-id,
      name: name,
      distributor-id: distributor-id
    })
    (ok location-id)
  )
)

(define-public (record-shipment-location
  (shipment-id uint)
  (location-id uint))
  (let
    (
      (shipment-info (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
      (location-info (unwrap! (map-get? locations { location-id: location-id }) ERR-LOCATION-NOT-FOUND))
      (operator-distributor-id (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-eq (get current-holder shipment-info) operator-distributor-id) ERR-CUSTODY-NOT-HELD)

    (map-set shipment-locations
      { shipment-id: shipment-id, location-id: location-id }
      {
        arrival-time: block-height,
        departure-time: none,
        status: "arrived",
        recorded-by: tx-sender
      }
    )

    (print {
      event: "location-recorded",
      shipment-id: shipment-id,
      location-id: location-id,
      arrival-time: block-height
    })
    (ok true)
  )
)

(define-public (establish-network-route
  (to-distributor uint)
  (route-type (string-ascii 30)))
  (let
    (
      (from-distributor (unwrap! (get-distributor-id-by-operator tx-sender) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-distributor-verified from-distributor) ERR-DISTRIBUTOR-NOT-VERIFIED)
    (asserts! (is-distributor-verified to-distributor) ERR-DISTRIBUTOR-NOT-VERIFIED)
    (asserts! (not (is-eq from-distributor to-distributor)) ERR-INVALID-INPUT)

    (map-set distributor-network
      { from-distributor: from-distributor, to-distributor: to-distributor }
      {
        is-authorized: true,
        established-date: block-height,
        route-type: route-type
      }
    )

    (print {
      event: "network-route-established",
      from-distributor: from-distributor,
      to-distributor: to-distributor,
      route-type: route-type
    })
    (ok true)
  )
)

;; Private helper functions

(define-private (get-distributor-id-by-operator (operator principal))
  (let
    (
      (distributor-id u1) ;; This would need to be implemented with a reverse lookup
    )
    ;; In a real implementation, you'd need a reverse lookup map
    ;; For now, returning a placeholder
    (some distributor-id)
  )
)
