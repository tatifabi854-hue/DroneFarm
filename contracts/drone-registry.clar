;; Agricultural Drone Registry Smart Contract
;; Manages farm drone operations including registration, missions, and compliance

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-INVALID-INPUT (err u400))
(define-constant ERR-INSUFFICIENT-BALANCE (err u402))
(define-constant ERR-DRONE-BUSY (err u423))
(define-constant ERR-MISSION-COMPLETE (err u410))
(define-constant ERR-MAINTENANCE-REQUIRED (err u503))

;; Contract deployer
(define-constant CONTRACT-OWNER tx-sender)

;; Data variables
(define-data-var drone-id-counter uint u0)
(define-data-var mission-id-counter uint u0)
(define-data-var operator-id-counter uint u0)

;; Drone status constants
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-MAINTENANCE "maintenance")
(define-constant STATUS-RETIRED "retired")

;; Mission type constants
(define-constant MISSION-SPRAY "spray")
(define-constant MISSION-MONITOR "monitor")
(define-constant MISSION-SEED "seed")
(define-constant MISSION-HARVEST "harvest")

;; Drone data structure
(define-map drones uint {
    model: (string-ascii 50),
    description: (string-ascii 100),
    payload-capacity: uint,
    max-flight-time: uint,
    owner: principal,
    operator: (optional principal),
    farm-location: (string-ascii 100),
    status: (string-ascii 20),
    total-flight-hours: uint,
    maintenance-due: uint,
    registration-block: uint
})

;; Operator data structure
(define-map operators uint {
    operator-address: principal,
    certification-level: uint,
    experience-hours: uint,
    assigned-drones: (list 10 uint),
    active-missions: uint,
    total-missions: uint,
    safety-rating: uint
})

;; Mission data structure
(define-map missions uint {
    drone-id: uint,
    operator-id: uint,
    mission-type: (string-ascii 20),
    target-area: uint,
    estimated-duration: uint,
    actual-duration: (optional uint),
    area-covered: (optional uint),
    fuel-consumed: (optional uint),
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint),
    cost-estimate: uint,
    actual-cost: (optional uint)
})

;; Flight logs
(define-map flight-logs uint {
    mission-id: uint,
    flight-path: (string-ascii 200),
    weather-conditions: (string-ascii 50),
    altitude-avg: uint,
    speed-avg: uint,
    battery-consumption: uint,
    images-captured: uint,
    sensors-data: (string-ascii 100)
})

;; Maintenance records
(define-map maintenance-records uint {
    drone-id: uint,
    maintenance-type: (string-ascii 30),
    performed-by: principal,
    cost: uint,
    next-service: uint,
    notes: (string-ascii 200),
    timestamp: uint
})

;; Farm information
(define-map farms (string-ascii 100) {
    owner: principal,
    size-hectares: uint,
    crop-types: (list 5 (string-ascii 20)),
    coordinates: (string-ascii 50),
    active-drones: (list 20 uint),
    season-operations: uint
})

;; Registration fees (in microSTX)
(define-data-var drone-registration-fee uint u1000000) ;; 1 STX
(define-data-var operator-certification-fee uint u500000) ;; 0.5 STX
(define-data-var mission-fee-per-hectare uint u10000) ;; 0.01 STX per hectare

;; Helper functions
(define-private (get-next-drone-id)
    (let ((current-id (var-get drone-id-counter)))
        (var-set drone-id-counter (+ current-id u1))
        current-id))

(define-private (get-next-mission-id)
    (let ((current-id (var-get mission-id-counter)))
        (var-set mission-id-counter (+ current-id u1))
        current-id))

(define-private (get-next-operator-id)
    (let ((current-id (var-get operator-id-counter)))
        (var-set operator-id-counter (+ current-id u1))
        current-id))

;; Validation functions
(define-private (is-valid-status (status (string-ascii 20)))
    (or (is-eq status STATUS-ACTIVE)
        (or (is-eq status STATUS-MAINTENANCE)
            (is-eq status STATUS-RETIRED))))

(define-private (is-valid-mission-type (mission-type (string-ascii 20)))
    (or (is-eq mission-type MISSION-SPRAY)
        (or (is-eq mission-type MISSION-MONITOR)
            (or (is-eq mission-type MISSION-SEED)
                (is-eq mission-type MISSION-HARVEST)))))

;; Public functions

;; Register a new agricultural drone
(define-public (register-drone 
    (model (string-ascii 50))
    (description (string-ascii 100))
    (payload-capacity uint)
    (max-flight-time uint)
    (farm-location (string-ascii 100)))
    (let ((drone-id (get-next-drone-id))
          (registration-fee (var-get drone-registration-fee)))
        (asserts! (> payload-capacity u0) ERR-INVALID-INPUT)
        (asserts! (> max-flight-time u0) ERR-INVALID-INPUT)
        (try! (stx-transfer? registration-fee tx-sender CONTRACT-OWNER))
        (map-set drones drone-id {
            model: model,
            description: description,
            payload-capacity: payload-capacity,
            max-flight-time: max-flight-time,
            owner: tx-sender,
            operator: none,
            farm-location: farm-location,
            status: STATUS-ACTIVE,
            total-flight-hours: u0,
            maintenance-due: (+ stacks-block-height u4320), ;; ~30 days
            registration-block: stacks-block-height
        })
        (ok drone-id)))

;; Register drone operator
(define-public (register-operator (certification-level uint))
    (let ((operator-id (get-next-operator-id))
          (cert-fee (var-get operator-certification-fee)))
        (asserts! (and (>= certification-level u1) (<= certification-level u5)) ERR-INVALID-INPUT)
        (try! (stx-transfer? cert-fee tx-sender CONTRACT-OWNER))
        (map-set operators operator-id {
            operator-address: tx-sender,
            certification-level: certification-level,
            experience-hours: u0,
            assigned-drones: (list),
            active-missions: u0,
            total-missions: u0,
            safety-rating: u100
        })
        (ok operator-id)))

;; Assign operator to drone
(define-public (assign-operator (drone-id uint) (operator-id uint))
    (let ((drone-data (unwrap! (map-get? drones drone-id) ERR-NOT-FOUND))
          (operator-data (unwrap! (map-get? operators operator-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner drone-data)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status drone-data) STATUS-ACTIVE) ERR-DRONE-BUSY)
        (map-set drones drone-id (merge drone-data { operator: (some (get operator-address operator-data)) }))
        (ok true)))

;; Create new mission
(define-public (create-mission 
    (drone-id uint)
    (mission-type (string-ascii 20))
    (target-area uint)
    (estimated-duration uint))
    (let ((drone-data (unwrap! (map-get? drones drone-id) ERR-NOT-FOUND))
          (mission-id (get-next-mission-id))
          (mission-cost (* target-area (var-get mission-fee-per-hectare))))
        (asserts! (is-valid-mission-type mission-type) ERR-INVALID-INPUT)
        (asserts! (is-eq (get status drone-data) STATUS-ACTIVE) ERR-DRONE-BUSY)
        (asserts! (is-some (get operator drone-data)) ERR-UNAUTHORIZED)
        (asserts! (> target-area u0) ERR-INVALID-INPUT)
        (try! (stx-transfer? mission-cost tx-sender CONTRACT-OWNER))
        (map-set missions mission-id {
            drone-id: drone-id,
            operator-id: u0, ;; Will be updated when operator accepts
            mission-type: mission-type,
            target-area: target-area,
            estimated-duration: estimated-duration,
            actual-duration: none,
            area-covered: none,
            fuel-consumed: none,
            status: "planned",
            created-at: stacks-block-height,
            completed-at: none,
            cost-estimate: mission-cost,
            actual-cost: none
        })
        (ok mission-id)))

;; Log flight operation
(define-public (log-flight 
    (mission-id uint)
    (area-covered uint)
    (actual-duration uint)
    (fuel-consumed uint))
    (let ((mission-data (unwrap! (map-get? missions mission-id) ERR-NOT-FOUND))
          (drone-data (unwrap! (map-get? drones (get drone-id mission-data)) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (unwrap! (get operator drone-data) ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status mission-data) "planned") ERR-MISSION-COMPLETE)
        (map-set missions mission-id (merge mission-data {
            actual-duration: (some actual-duration),
            area-covered: (some area-covered),
            fuel-consumed: (some fuel-consumed),
            status: "completed",
            completed-at: (some stacks-block-height),
            actual-cost: (some (* area-covered (var-get mission-fee-per-hectare)))
        }))
        ;; Update drone flight hours
        (map-set drones (get drone-id mission-data) 
            (merge drone-data { 
                total-flight-hours: (+ (get total-flight-hours drone-data) actual-duration)
            }))
        (ok true)))

;; Schedule maintenance
(define-public (schedule-maintenance 
    (drone-id uint)
    (maintenance-type (string-ascii 30))
    (cost uint))
    (let ((drone-data (unwrap! (map-get? drones drone-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner drone-data)) ERR-UNAUTHORIZED)
        (map-set drones drone-id (merge drone-data { 
            status: STATUS-MAINTENANCE,
            maintenance-due: (+ stacks-block-height u4320)
        }))
        (map-set maintenance-records drone-id {
            drone-id: drone-id,
            maintenance-type: maintenance-type,
            performed-by: tx-sender,
            cost: cost,
            next-service: (+ stacks-block-height u4320),
            notes: "Scheduled maintenance",
            timestamp: stacks-block-height
        })
        (ok true)))

;; Complete maintenance
(define-public (complete-maintenance (drone-id uint))
    (let ((drone-data (unwrap! (map-get? drones drone-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner drone-data)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status drone-data) STATUS-MAINTENANCE) ERR-INVALID-INPUT)
        (map-set drones drone-id (merge drone-data { 
            status: STATUS-ACTIVE,
            maintenance-due: (+ stacks-block-height u4320)
        }))
        (ok true)))

;; Register farm
(define-public (register-farm 
    (farm-name (string-ascii 100))
    (size-hectares uint)
    (crop-types (list 5 (string-ascii 20)))
    (coordinates (string-ascii 50)))
    (begin
        (asserts! (> size-hectares u0) ERR-INVALID-INPUT)
        (map-set farms farm-name {
            owner: tx-sender,
            size-hectares: size-hectares,
            crop-types: crop-types,
            coordinates: coordinates,
            active-drones: (list),
            season-operations: u0
        })
        (ok true)))

;; Update drone status
(define-public (update-drone-status (drone-id uint) (new-status (string-ascii 20)))
    (let ((drone-data (unwrap! (map-get? drones drone-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner drone-data)) ERR-UNAUTHORIZED)
        (asserts! (is-valid-status new-status) ERR-INVALID-INPUT)
        (map-set drones drone-id (merge drone-data { status: new-status }))
        (ok true)))

;; Read-only functions

;; Get drone information
(define-read-only (get-drone (drone-id uint))
    (map-get? drones drone-id))

;; Get mission information
(define-read-only (get-mission (mission-id uint))
    (map-get? missions mission-id))

;; Get operator information
(define-read-only (get-operator (operator-id uint))
    (map-get? operators operator-id))

;; Get farm information
(define-read-only (get-farm (farm-name (string-ascii 100)))
    (map-get? farms farm-name))

;; Get maintenance record
(define-read-only (get-maintenance-record (drone-id uint))
    (map-get? maintenance-records drone-id))

;; Get current registration fee
(define-read-only (get-registration-fee)
    (var-get drone-registration-fee))

;; Get current counters
(define-read-only (get-counters)
    {
        drone-count: (var-get drone-id-counter),
        mission-count: (var-get mission-id-counter),
        operator-count: (var-get operator-id-counter)
    })

;; Check if drone needs maintenance
(define-read-only (needs-maintenance (drone-id uint))
    (match (map-get? drones drone-id)
        drone-data (>= stacks-block-height (get maintenance-due drone-data))
        false))

;; Administrative functions (only contract owner)

;; Update registration fee
(define-public (set-registration-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set drone-registration-fee new-fee)
        (ok true)))

;; Emergency pause (retire all active drones)
(define-public (emergency-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        ;; This would require iteration over all drones in a real implementation
        (ok true)))

;; Contract initialization
(begin
    (var-set drone-id-counter u1)
    (var-set mission-id-counter u1)
    (var-set operator-id-counter u1))

;; title: drone-registry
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

