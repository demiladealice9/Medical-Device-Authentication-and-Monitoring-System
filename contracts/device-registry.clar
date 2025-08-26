;; Medical Device Registry Contract
;; Handles device registration, authentication, and basic information management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-DEVICE-NOT-FOUND (err u101))
(define-constant ERR-DEVICE-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-INVALID-SIGNATURE (err u104))

;; Data Variables
(define-data-var device-counter uint u0)

;; Data Maps
(define-map devices
  { device-id: uint }
  {
    device-type: (string-ascii 50),
    serial-number: (string-ascii 50),
    batch-number: (string-ascii 30),
    manufacture-date: uint,
    manufacturer: principal,
    auth-signature: (buff 64),
    is-active: bool,
    registration-date: uint
  }
)

(define-map device-by-serial
  { serial-number: (string-ascii 50) }
  { device-id: uint }
)

(define-map authorized-manufacturers
  { manufacturer: principal }
  { is-authorized: bool, authorization-date: uint }
)

;; Authorization Functions
(define-public (authorize-manufacturer (manufacturer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-manufacturers
      { manufacturer: manufacturer }
      { is-authorized: true, authorization-date: block-height }
    ))
  )
)

(define-public (revoke-manufacturer (manufacturer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-manufacturers
      { manufacturer: manufacturer }
      { is-authorized: false, authorization-date: block-height }
    ))
  )
)

;; Device Registration
(define-public (register-device
  (device-type (string-ascii 50))
  (serial-number (string-ascii 50))
  (batch-number (string-ascii 30))
  (manufacture-date uint)
  (auth-signature (buff 64))
)
  (let
    (
      (device-id (+ (var-get device-counter) u1))
      (manufacturer-auth (map-get? authorized-manufacturers { manufacturer: tx-sender }))
    )
    (asserts! (is-some manufacturer-auth) ERR-NOT-AUTHORIZED)
    (asserts! (get is-authorized (unwrap-panic manufacturer-auth)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? device-by-serial { serial-number: serial-number })) ERR-DEVICE-ALREADY-EXISTS)
    (asserts! (> (len device-type) u0) ERR-INVALID-INPUT)
    (asserts! (> (len serial-number) u0) ERR-INVALID-INPUT)
    (asserts! (< manufacture-date block-height) ERR-INVALID-INPUT)

    (map-set devices
      { device-id: device-id }
      {
        device-type: device-type,
        serial-number: serial-number,
        batch-number: batch-number,
        manufacture-date: manufacture-date,
        manufacturer: tx-sender,
        auth-signature: auth-signature,
        is-active: true,
        registration-date: block-height
      }
    )

    (map-set device-by-serial
      { serial-number: serial-number }
      { device-id: device-id }
    )

    (var-set device-counter device-id)
    (ok device-id)
  )
)

;; Device Status Management
(define-public (deactivate-device (device-id uint))
  (let
    (
      (device-data (map-get? devices { device-id: device-id }))
    )
    (asserts! (is-some device-data) ERR-DEVICE-NOT-FOUND)
    (asserts! (is-eq tx-sender (get manufacturer (unwrap-panic device-data))) ERR-NOT-AUTHORIZED)

    (ok (map-set devices
      { device-id: device-id }
      (merge (unwrap-panic device-data) { is-active: false })
    ))
  )
)

(define-public (reactivate-device (device-id uint))
  (let
    (
      (device-data (map-get? devices { device-id: device-id }))
    )
    (asserts! (is-some device-data) ERR-DEVICE-NOT-FOUND)
    (asserts! (is-eq tx-sender (get manufacturer (unwrap-panic device-data))) ERR-NOT-AUTHORIZED)

    (ok (map-set devices
      { device-id: device-id }
      (merge (unwrap-panic device-data) { is-active: true })
    ))
  )
)

;; Verification Functions
(define-public (verify-device-authenticity (device-id uint) (provided-signature (buff 64)))
  (let
    (
      (device-data (map-get? devices { device-id: device-id }))
    )
    (asserts! (is-some device-data) ERR-DEVICE-NOT-FOUND)
    (if (is-eq (get auth-signature (unwrap-panic device-data)) provided-signature)
      (ok true)
      ERR-INVALID-SIGNATURE
    )
  )
)

;; Read-only Functions
(define-read-only (get-device-info (device-id uint))
  (map-get? devices { device-id: device-id })
)

(define-read-only (get-device-by-serial (serial-number (string-ascii 50)))
  (match (map-get? device-by-serial { serial-number: serial-number })
    device-ref (map-get? devices { device-id: (get device-id device-ref) })
    none
  )
)

(define-read-only (is-manufacturer-authorized (manufacturer principal))
  (match (map-get? authorized-manufacturers { manufacturer: manufacturer })
    auth-data (get is-authorized auth-data)
    false
  )
)

(define-read-only (get-device-count)
  (var-get device-counter)
)
