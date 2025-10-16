
;; Content Ownership Manager Contract
;; Manages content ownership, timestamps, and access control

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-DOES-NOT-EXIST (err u102))
(define-constant ERR-INVALID-ACCESS-LEVEL (err u103))

;; Data Variables
(define-map content-registry
  { content-hash: (buff 32) }
  {
    owner: principal,
    timestamp: uint,
    title: (string-utf8 256),
    description: (string-utf8 1024),
    content-type: (string-utf8 64),
    license-type: (string-utf8 64)
  }
)

(define-map content-access-rights
  { content-hash: (buff 32), user: principal }
  { access-level: uint }
)

(define-map user-content-list
  { user: principal }
  { content-hashes: (list 100 (buff 32)) }
)

;; Access Level Constants
(define-constant ACCESS-LEVEL-NONE u0)
(define-constant ACCESS-LEVEL-READ u1)
(define-constant ACCESS-LEVEL-COMMENT u2)
(define-constant ACCESS-LEVEL-SHARE u3)
(define-constant ACCESS-LEVEL-FULL u4)

;; Public Functions

;; Register new content
(define-public (register-content 
    (content-hash (buff 32))
    (title (string-utf8 256))
    (description (string-utf8 1024))
    (content-type (string-utf8 64))
    (license-type (string-utf8 64)))
  (let
    (
      (caller tx-sender)
      (existing-content (get owner (map-get? content-registry {content-hash: content-hash})))
    )
    (asserts! (is-none existing-content) ERR-ALREADY-EXISTS)
    
    ;; Store content details
    (map-set content-registry
      {content-hash: content-hash}
      {
        owner: caller,
        timestamp: u0,
        title: title,
        description: description,
        content-type: content-type,
        license-type: license-type
      }
    )
    
    ;; Add to user's content list
    (let
      (
        (user-contents (default-to {content-hashes: (list)} (map-get? user-content-list {user: caller})))
        (updated-hashes (unwrap! (as-max-len? (append (get content-hashes user-contents) content-hash) u100) ERR-ALREADY-EXISTS))
      )
      (map-set user-content-list
        {user: caller}
        {content-hashes: updated-hashes}
      )
    )
    
    ;; Grant full access to owner
    (map-set content-access-rights
      {content-hash: content-hash, user: caller}
      {access-level: ACCESS-LEVEL-FULL}
    )
    
    (ok true)
  )
)

;; Grant access to content
(define-public (grant-access
    (content-hash (buff 32))
    (user principal)
    (access-level uint))
  (let
    (
      (caller tx-sender)
      (content-data (map-get? content-registry {content-hash: content-hash}))
    )
    (asserts! (is-some content-data) ERR-DOES-NOT-EXIST)
    (asserts! (is-eq caller (get owner (unwrap! content-data ERR-DOES-NOT-EXIST))) ERR-NOT-AUTHORIZED)
    (asserts! (<= access-level ACCESS-LEVEL-FULL) ERR-INVALID-ACCESS-LEVEL)
    
    (map-set content-access-rights
      {content-hash: content-hash, user: user}
      {access-level: access-level}
    )
    
    (ok true)
  )
)

;; Revoke access to content
(define-public (revoke-access
    (content-hash (buff 32))
    (user principal))
  (let
    (
      (caller tx-sender)
      (content-data (map-get? content-registry {content-hash: content-hash}))
    )
    (asserts! (is-some content-data) ERR-DOES-NOT-EXIST)
    (asserts! (is-eq caller (get owner (unwrap! content-data ERR-DOES-NOT-EXIST))) ERR-NOT-AUTHORIZED)
    
    (map-set content-access-rights
      {content-hash: content-hash, user: user}
      {access-level: ACCESS-LEVEL-NONE}
    )
    
    (ok true)
  )
)

;; Transfer content ownership
(define-public (transfer-ownership
    (content-hash (buff 32))
    (new-owner principal))
  (let
    (
      (caller tx-sender)
      (content-data (map-get? content-registry {content-hash: content-hash}))
    )
    (asserts! (is-some content-data) ERR-DOES-NOT-EXIST)
    (asserts! (is-eq caller (get owner (unwrap! content-data ERR-DOES-NOT-EXIST))) ERR-NOT-AUTHORIZED)
    
    ;; Update content registry
    (map-set content-registry
      {content-hash: content-hash}
      (merge (unwrap! content-data ERR-DOES-NOT-EXIST) {owner: new-owner})
    )
    
    ;; Update access rights
    (map-set content-access-rights
      {content-hash: content-hash, user: caller}
      {access-level: ACCESS-LEVEL-NONE}
    )
    (map-set content-access-rights
      {content-hash: content-hash, user: new-owner}
      {access-level: ACCESS-LEVEL-FULL}
    )
    
    (ok true)
  )
)

;; Private Functions

;; Helper function for filtering content hash
(define-private (not-content-hash (compare-hash (buff 32)) (target-hash (buff 32)))
  (not (is-eq compare-hash target-hash))
)

;; Read Only Functions

;; Get content details
(define-read-only (get-content-details (content-hash (buff 32)))
  (map-get? content-registry {content-hash: content-hash})
)

;; Get user's access level for content
(define-read-only (get-access-level (content-hash (buff 32)) (user principal))
  (default-to 
    {access-level: ACCESS-LEVEL-NONE}
    (map-get? content-access-rights {content-hash: content-hash, user: user})
  )
)

;; Get user's content list
(define-read-only (get-user-content-list (user principal))
  (default-to 
    {content-hashes: (list)}
    (map-get? user-content-list {user: user})
  )
)

;; Check if user has specific access level or higher
(define-read-only (has-access-level (content-hash (buff 32)) (user principal) (required-level uint))
  (let
    (
      (current-access (get access-level (get-access-level content-hash user)))
    )
    (>= current-access required-level)
  ))

