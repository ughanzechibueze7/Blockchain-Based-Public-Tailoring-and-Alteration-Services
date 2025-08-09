;; Alteration Quality Standards Contract
;; Establishes standards for clothing alteration workmanship

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INVALID-INPUT (err u501))
(define-constant ERR-SERVICE-NOT-FOUND (err u502))
(define-constant ERR-ALREADY-RATED (err u503))
(define-constant ERR-INVALID-RATING (err u504))

;; Data Variables
(define-data-var service-counter uint u0)
(define-data-var minimum-quality-score uint u70)

;; Data Maps
(define-map quality-standards
  { standard-id: (string-ascii 20) }
  {
    category: (string-ascii 30),
    description: (string-ascii 200),
    minimum-score: uint,
    weight: uint,
    active: bool
  }
)

(define-map alteration-services
  { service-id: uint }
  {
    provider: principal,
    customer: principal,
    service-type: (string-ascii 30),
    description: (string-ascii 200),
    completed-at: uint,
    price: uint,
    status: (string-ascii 15)
  }
)

(define-map service-ratings
  { service-id: uint }
  {
    overall-rating: uint,
    quality-scores: (list 5 uint),
    customer-feedback: (string-ascii 300),
    rated-at: uint,
    meets-standards: bool
  }
)

(define-map provider-metrics
  { provider: principal }
  {
    total-services: uint,
    average-rating: uint,
    quality-violations: uint,
    certification-status: (string-ascii 15),
    last-review: uint
  }
)

(define-map quality-inspections
  { inspection-id: uint }
  {
    service-id: uint,
    inspector: principal,
    inspection-date: uint,
    quality-scores: (list 5 uint),
    violations: (list 3 (string-ascii 50)),
    passed: bool
  }
)

;; Read-only functions
(define-read-only (get-quality-standard (standard-id (string-ascii 20)))
  (map-get? quality-standards { standard-id: standard-id })
)

(define-read-only (get-service (service-id uint))
  (map-get? alteration-services { service-id: service-id })
)

(define-read-only (get-service-rating (service-id uint))
  (map-get? service-ratings { service-id: service-id })
)

(define-read-only (get-provider-metrics (provider principal))
  (map-get? provider-metrics { provider: provider })
)

(define-read-only (get-inspection (inspection-id uint))
  (map-get? quality-inspections { inspection-id: inspection-id })
)

(define-read-only (calculate-quality-score (scores (list 5 uint)))
  (let ((total (fold + scores u0))
        (count (len scores)))
    (if (> count u0)
      (/ total count)
      u0)
  )
)

;; Public functions
(define-public (create-quality-standard
  (standard-id (string-ascii 20))
  (category (string-ascii 30))
  (description (string-ascii 200))
  (minimum-score uint)
  (weight uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len standard-id) u0) ERR-INVALID-INPUT)
    (asserts! (> (len category) u0) ERR-INVALID-INPUT)
    (asserts! (and (>= minimum-score u1) (<= minimum-score u100)) ERR-INVALID-INPUT)
    (asserts! (and (>= weight u1) (<= weight u10)) ERR-INVALID-INPUT)

    (map-set quality-standards
      { standard-id: standard-id }
      {
        category: category,
        description: description,
        minimum-score: minimum-score,
        weight: weight,
        active: true
      }
    )

    (ok true)
  )
)

(define-public (register-service
  (customer principal)
  (service-type (string-ascii 30))
  (description (string-ascii 200))
  (price uint)
)
  (let ((service-id (+ (var-get service-counter) u1)))
    (asserts! (> (len service-type) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    (asserts! (> price u0) ERR-INVALID-INPUT)

    (map-set alteration-services
      { service-id: service-id }
      {
        provider: tx-sender,
        customer: customer,
        service-type: service-type,
        description: description,
        completed-at: block-height,
        price: price,
        status: "completed"
      }
    )

    (var-set service-counter service-id)
    (ok service-id)
  )
)

(define-public (rate-service
  (service-id uint)
  (overall-rating uint)
  (quality-scores (list 5 uint))
  (customer-feedback (string-ascii 300))
)
  (let ((service (unwrap! (map-get? alteration-services { service-id: service-id }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get customer service)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? service-ratings { service-id: service-id })) ERR-ALREADY-RATED)
    (asserts! (and (>= overall-rating u1) (<= overall-rating u5)) ERR-INVALID-RATING)

    (let ((avg-quality-score (calculate-quality-score quality-scores))
          (meets-standards (>= avg-quality-score (var-get minimum-quality-score))))

      (map-set service-ratings
        { service-id: service-id }
        {
          overall-rating: overall-rating,
          quality-scores: quality-scores,
          customer-feedback: customer-feedback,
          rated-at: block-height,
          meets-standards: meets-standards
        }
      )

      ;; Update provider metrics
      (let ((metrics (default-to
                       { total-services: u0, average-rating: u0, quality-violations: u0, certification-status: "active", last-review: u0 }
                       (map-get? provider-metrics { provider: (get provider service) }))))
        (let ((new-total (+ (get total-services metrics) u1))
              (new-avg (/ (+ (* (get average-rating metrics) (get total-services metrics)) overall-rating) new-total)))
          (map-set provider-metrics
            { provider: (get provider service) }
            (merge metrics {
              total-services: new-total,
              average-rating: new-avg,
              quality-violations: (if meets-standards
                                    (get quality-violations metrics)
                                    (+ (get quality-violations metrics) u1)),
              last-review: block-height
            })
          )
        )
      )

      (ok meets-standards)
    )
  )
)

(define-public (conduct-inspection
  (service-id uint)
  (quality-scores (list 5 uint))
  (violations (list 3 (string-ascii 50)))
)
  (let ((service (unwrap! (map-get? alteration-services { service-id: service-id }) ERR-SERVICE-NOT-FOUND))
        (inspection-id (+ service-id (* block-height u1000))))

    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (let ((avg-score (calculate-quality-score quality-scores))
          (passed (>= avg-score (var-get minimum-quality-score))))

      (map-set quality-inspections
        { inspection-id: inspection-id }
        {
          service-id: service-id,
          inspector: tx-sender,
          inspection-date: block-height,
          quality-scores: quality-scores,
          violations: violations,
          passed: passed
        }
      )

      (ok inspection-id)
    )
  )
)

(define-public (update-provider-certification (provider principal) (status (string-ascii 15)))
  (let ((metrics (default-to
                   { total-services: u0, average-rating: u0, quality-violations: u0, certification-status: "active", last-review: u0 }
                   (map-get? provider-metrics { provider: provider }))))

    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len status) u0) ERR-INVALID-INPUT)

    (map-set provider-metrics
      { provider: provider }
      (merge metrics {
        certification-status: status,
        last-review: block-height
      })
    )

    (ok true)
  )
)

(define-public (set-minimum-quality-score (new-score uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= new-score u1) (<= new-score u100)) ERR-INVALID-INPUT)
    (var-set minimum-quality-score new-score)
    (ok true)
  )
)

(define-public (deactivate-standard (standard-id (string-ascii 20)))
  (let ((standard (unwrap! (map-get? quality-standards { standard-id: standard-id }) ERR-INVALID-INPUT)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set quality-standards
      { standard-id: standard-id }
      (merge standard { active: false })
    )

    (ok true)
  )
)
