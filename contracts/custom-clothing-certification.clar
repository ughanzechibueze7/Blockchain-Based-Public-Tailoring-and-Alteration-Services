;; Custom Clothing Certification Contract
;; Manages licenses for businesses making custom suits and formal wear

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-ALREADY-CERTIFIED (err u401))
(define-constant ERR-NOT-CERTIFIED (err u402))
(define-constant ERR-INVALID-INPUT (err u403))
(define-constant ERR-CERTIFICATION-EXPIRED (err u404))

;; Data Variables
(define-data-var certification-fee uint u2000000) ;; 2 STX in microSTX
(define-data-var certification-duration uint u31536000) ;; 1 year in seconds
(define-data-var certification-counter uint u0)

;; Data Maps
(define-map custom-certifications
  { business: principal }
  {
    certification-id: uint,
    business-name: (string-ascii 50),
    specializations: (list 10 (string-ascii 30)),
    certification-level: (string-ascii 20),
    issued-at: uint,
    expires-at: uint,
    status: (string-ascii 10)
  }
)

(define-map certification-portfolio
  { business: principal, item-id: uint }
  {
    item-type: (string-ascii 30),
    description: (string-ascii 200),
    price-range: (string-ascii 20),
    completion-time: uint,
    materials-used: (list 5 (string-ascii 30))
  }
)

(define-map customer-orders
  { order-id: uint }
  {
    business: principal,
    customer: principal,
    item-type: (string-ascii 30),
    specifications: (string-ascii 300),
    agreed-price: uint,
    delivery-date: uint,
    status: (string-ascii 15)
  }
)

(define-map business-ratings
  { business: principal }
  {
    total-orders: uint,
    completed-orders: uint,
    average-rating: uint,
    total-revenue: uint
  }
)

;; Read-only functions
(define-read-only (get-certification (business principal))
  (map-get? custom-certifications { business: business })
)

(define-read-only (is-certified (business principal))
  (match (map-get? custom-certifications { business: business })
    cert (and
           (is-eq (get status cert) "active")
           (> (get expires-at cert) block-height))
    false
  )
)

(define-read-only (get-portfolio-item (business principal) (item-id uint))
  (map-get? certification-portfolio { business: business, item-id: item-id })
)

(define-read-only (get-order (order-id uint))
  (map-get? customer-orders { order-id: order-id })
)

(define-read-only (get-business-ratings (business principal))
  (map-get? business-ratings { business: business })
)

;; Public functions
(define-public (apply-for-certification
  (business-name (string-ascii 50))
  (specializations (list 10 (string-ascii 30)))
  (certification-level (string-ascii 20))
)
  (let ((cert-id (+ (var-get certification-counter) u1)))
    (asserts! (is-none (map-get? custom-certifications { business: tx-sender })) ERR-ALREADY-CERTIFIED)
    (asserts! (> (len business-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len certification-level) u0) ERR-INVALID-INPUT)

    (let ((current-time block-height)
          (expiry-time (+ block-height (var-get certification-duration))))

      (map-set custom-certifications
        { business: tx-sender }
        {
          certification-id: cert-id,
          business-name: business-name,
          specializations: specializations,
          certification-level: certification-level,
          issued-at: current-time,
          expires-at: expiry-time,
          status: "pending"
        }
      )

      (var-set certification-counter cert-id)
      (ok cert-id)
    )
  )
)

(define-public (approve-certification (business principal))
  (let ((cert (unwrap! (map-get? custom-certifications { business: business }) ERR-NOT-CERTIFIED)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status cert) "pending") ERR-NOT-CERTIFIED)

    (map-set custom-certifications
      { business: business }
      (merge cert { status: "active" })
    )

    ;; Initialize business ratings
    (map-set business-ratings
      { business: business }
      {
        total-orders: u0,
        completed-orders: u0,
        average-rating: u0,
        total-revenue: u0
      }
    )

    (ok true)
  )
)

(define-public (add-portfolio-item
  (item-id uint)
  (item-type (string-ascii 30))
  (description (string-ascii 200))
  (price-range (string-ascii 20))
  (completion-time uint)
  (materials-used (list 5 (string-ascii 30)))
)
  (begin
    (asserts! (is-certified tx-sender) ERR-NOT-CERTIFIED)
    (asserts! (> (len item-type) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    (asserts! (> completion-time u0) ERR-INVALID-INPUT)

    (map-set certification-portfolio
      { business: tx-sender, item-id: item-id }
      {
        item-type: item-type,
        description: description,
        price-range: price-range,
        completion-time: completion-time,
        materials-used: materials-used
      }
    )

    (ok true)
  )
)

(define-public (create-order
  (business principal)
  (item-type (string-ascii 30))
  (specifications (string-ascii 300))
  (agreed-price uint)
  (delivery-date uint)
)
  (let ((order-id (+ block-height (* agreed-price u100))))
    (asserts! (is-certified business) ERR-NOT-CERTIFIED)
    (asserts! (> (len item-type) u0) ERR-INVALID-INPUT)
    (asserts! (> agreed-price u0) ERR-INVALID-INPUT)
    (asserts! (> delivery-date block-height) ERR-INVALID-INPUT)

    (map-set customer-orders
      { order-id: order-id }
      {
        business: business,
        customer: tx-sender,
        item-type: item-type,
        specifications: specifications,
        agreed-price: agreed-price,
        delivery-date: delivery-date,
        status: "confirmed"
      }
    )

    ;; Update business metrics
    (let ((ratings (default-to
                     { total-orders: u0, completed-orders: u0, average-rating: u0, total-revenue: u0 }
                     (map-get? business-ratings { business: business }))))
      (map-set business-ratings
        { business: business }
        (merge ratings { total-orders: (+ (get total-orders ratings) u1) })
      )
    )

    (ok order-id)
  )
)

(define-public (complete-order (order-id uint))
  (let ((order (unwrap! (map-get? customer-orders { order-id: order-id }) ERR-INVALID-INPUT)))
    (asserts! (is-eq tx-sender (get business order)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status order) "confirmed") ERR-INVALID-INPUT)

    (map-set customer-orders
      { order-id: order-id }
      (merge order { status: "completed" })
    )

    ;; Update business metrics
    (let ((ratings (default-to
                     { total-orders: u0, completed-orders: u0, average-rating: u0, total-revenue: u0 }
                     (map-get? business-ratings { business: (get business order) }))))
      (map-set business-ratings
        { business: (get business order) }
        (merge ratings {
          completed-orders: (+ (get completed-orders ratings) u1),
          total-revenue: (+ (get total-revenue ratings) (get agreed-price order))
        })
      )
    )

    (ok true)
  )
)

(define-public (renew-certification)
  (let ((cert (unwrap! (map-get? custom-certifications { business: tx-sender }) ERR-NOT-CERTIFIED)))
    (asserts! (is-eq (get status cert) "active") ERR-NOT-CERTIFIED)

    (let ((new-expiry (+ block-height (var-get certification-duration))))
      (map-set custom-certifications
        { business: tx-sender }
        (merge cert { expires-at: new-expiry })
      )

      (ok true)
    )
  )
)

;; Admin functions
(define-public (set-certification-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> new-fee u0) ERR-INVALID-INPUT)
    (var-set certification-fee new-fee)
    (ok true)
  )
)

(define-public (suspend-certification (business principal))
  (let ((cert (unwrap! (map-get? custom-certifications { business: business }) ERR-NOT-CERTIFIED)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set custom-certifications
      { business: business }
      (merge cert { status: "suspended" })
    )

    (ok true)
  )
)

;; No updates found in the provided updates section.
