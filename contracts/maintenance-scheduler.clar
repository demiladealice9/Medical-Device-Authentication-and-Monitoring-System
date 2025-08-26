;; Maintenance Scheduler Contract
;; Handles predictive maintenance scheduling and tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-SCHEDULE-NOT-FOUND (err u401))
(define-constant ERR-INVALID-INPUT (err u402))
(define-constant ERR-INVALID-PRIORITY (err u403))
(define-constant ERR-SCHEDULE-CONFLICT (err u404))

;; Data Variables
(define-data-var schedule-counter uint u0)

;; Data Maps
(define-map maintenance-schedules
  { schedule-id: uint }
  {
    device-id: uint,
    maintenance-type: (string-ascii 30),
    priority: uint,
    scheduled-date: uint,
    estimated-duration: uint,
    assigned-technician: (optional principal),
    status: (string-ascii 20),
    created-by: principal,
    creation-date: uint,
    completion-date: (optional uint),
    notes: (optional (string-ascii 200))
  }
)

(define-map device-maintenance
  { device-id: uint }
  {
    total-schedules: uint,
    pending-schedules: uint,
    last-maintenance: (optional uint),
    next-scheduled: (optional uint)
  }
)

(define-map technician-schedules
  { technician: principal, date: uint }
  { schedule-count: uint, total-duration: uint }
)

(define-map authorized-schedulers
  { scheduler: principal }
  { is-authorized: bool, authorization-date: uint }
)

;; Authorization Functions
(define-public (authorize-scheduler (scheduler principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-schedulers
      { scheduler: scheduler }
      { is-authorized: true, authorization-date: block-height }
    ))
  )
)

;; Maintenance Scheduling
(define-public (schedule-maintenance
  (device-id uint)
  (maintenance-type (string-ascii 30))
  (priority uint)
  (scheduled-date uint)
  (estimated-duration uint)
  (assigned-technician (optional principal))
)
  (let
    (
      (schedule-id (+ (var-get schedule-counter) u1))
      (scheduler-auth (map-get? authorized-schedulers { scheduler: tx-sender }))
      (current-maintenance (map-get? device-maintenance { device-id: device-id }))
    )
    (asserts! (is-some scheduler-auth) ERR-NOT-AUTHORIZED)
    (asserts! (get is-authorized (unwrap-panic scheduler-auth)) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= priority u1) (<= priority u5)) ERR-INVALID-PRIORITY)
    (asserts! (> (len maintenance-type) u0) ERR-INVALID-INPUT)
    (asserts! (> scheduled-date block-height) ERR-INVALID-INPUT)
    (asserts! (> estimated-duration u0) ERR-INVALID-INPUT)

    ;; Check for technician availability if assigned
    (if (is-some assigned-technician)
      (let
        (
          (tech-schedule (map-get? technician-schedules
            { technician: (unwrap-panic assigned-technician), date: scheduled-date }))
        )
        (if (is-some tech-schedule)
          (asserts! (< (+ (get total-duration (unwrap-panic tech-schedule)) estimated-duration) u480) ERR-SCHEDULE-CONFLICT)
          true
        )
      )
      true
    )

    (map-set maintenance-schedules
      { schedule-id: schedule-id }
      {
        device-id: device-id,
        maintenance-type: maintenance-type,
        priority: priority,
        scheduled-date: scheduled-date,
        estimated-duration: estimated-duration,
        assigned-technician: assigned-technician,
        status: "scheduled",
        created-by: tx-sender,
        creation-date: block-height,
        completion-date: none,
        notes: none
      }
    )

    ;; Update device maintenance tracking
    (map-set device-maintenance
      { device-id: device-id }
      {
        total-schedules: (if (is-some current-maintenance)
          (+ (get total-schedules (unwrap-panic current-maintenance)) u1)
          u1
        ),
        pending-schedules: (if (is-some current-maintenance)
          (+ (get pending-schedules (unwrap-panic current-maintenance)) u1)
          u1
        ),
        last-maintenance: (if (is-some current-maintenance)
          (get last-maintenance (unwrap-panic current-maintenance))
          none
        ),
        next-scheduled: (some scheduled-date)
      }
    )

    ;; Update technician schedule if assigned
    (if (is-some assigned-technician)
      (let
        (
          (tech (unwrap-panic assigned-technician))
          (current-tech-schedule (map-get? technician-schedules { technician: tech, date: scheduled-date }))
        )
        (map-set technician-schedules
          { technician: tech, date: scheduled-date }
          {
            schedule-count: (if (is-some current-tech-schedule)
              (+ (get schedule-count (unwrap-panic current-tech-schedule)) u1)
              u1
            ),
            total-duration: (if (is-some current-tech-schedule)
              (+ (get total-duration (unwrap-panic current-tech-schedule)) estimated-duration)
              estimated-duration
            )
          }
        )
      )
      true
    )

    (var-set schedule-counter schedule-id)
    (ok schedule-id)
  )
)

;; Maintenance Completion
(define-public (complete-maintenance
  (schedule-id uint)
  (completion-notes (string-ascii 200))
)
  (let
    (
      (schedule-data (map-get? maintenance-schedules { schedule-id: schedule-id }))
      (device-id (get device-id (unwrap-panic schedule-data)))
      (current-maintenance (map-get? device-maintenance { device-id: device-id }))
    )
    (asserts! (is-some schedule-data) ERR-SCHEDULE-NOT-FOUND)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status (unwrap-panic schedule-data)) "scheduled") ERR-INVALID-INPUT)
    (asserts! (> (len completion-notes) u0) ERR-INVALID-INPUT)

    (map-set maintenance-schedules
      { schedule-id: schedule-id }
      (merge (unwrap-panic schedule-data) {
        status: "completed",
        completion-date: (some block-height),
        notes: (some completion-notes)
      })
    )

    ;; Update device maintenance tracking
    (if (is-some current-maintenance)
      (map-set device-maintenance
        { device-id: device-id }
        (merge (unwrap-panic current-maintenance) {
          pending-schedules: (- (get pending-schedules (unwrap-panic current-maintenance)) u1),
          last-maintenance: (some block-height)
        })
      )
      true
    )

    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-maintenance-schedule (schedule-id uint))
  (map-get? maintenance-schedules { schedule-id: schedule-id })
)

(define-read-only (get-device-maintenance-info (device-id uint))
  (map-get? device-maintenance { device-id: device-id })
)

(define-read-only (get-technician-schedule (technician principal) (date uint))
  (map-get? technician-schedules { technician: technician, date: date })
)

(define-read-only (get-schedule-count)
  (var-get schedule-counter)
)

(define-read-only (is-scheduler-authorized (scheduler principal))
  (match (map-get? authorized-schedulers { scheduler: scheduler })
    auth-data (get is-authorized auth-data)
    false
  )
)
