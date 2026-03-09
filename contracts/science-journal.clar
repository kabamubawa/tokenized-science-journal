;; title: science-journal
;; version: 1.0.0
;; summary: Tokenized Open Access Science Journal - Reward authors for peer-reviewed publications
;; description: Manages research paper submissions, peer review workflow, and token distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-already-registered (err u101))
(define-constant err-not-registered (err u102))
(define-constant err-paper-not-found (err u103))
(define-constant err-invalid-paper-status (err u104))
(define-constant err-already-reviewed (err u105))
(define-constant err-cannot-review-own-paper (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-invalid-score (err u108))
(define-constant err-review-not-found (err u109))
(define-constant err-invalid-input (err u110))

(define-constant base-author-reward u1000)
(define-constant max-quality-bonus u500)
(define-constant reviewer-reward u50)
(define-constant min-approvals-required u2)
(define-constant max-score u100)

;; Token definition
(define-fungible-token research-token)

;; Data variables
(define-data-var paper-id-counter uint u0)
(define-data-var total-papers-published uint u0)
(define-data-var total-tokens-distributed uint u0)

;; Paper status types
(define-constant status-pending u1)
(define-constant status-under-review u2)
(define-constant status-published u3)
(define-constant status-rejected u4)

;; Author registration and tracking
(define-map authors
  principal
  {
    registered: bool,
    papers-submitted: uint,
    papers-published: uint,
    total-tokens-earned: uint,
    reputation-score: uint,
    registration-height: uint
  }
)

;; Reviewer registration and tracking
(define-map reviewers
  principal
  {
    registered: bool,
    expertise-domain: (string-ascii 50),
    papers-reviewed: uint,
    average-quality-score: uint,
    is-active: bool,
    registration-height: uint
  }
)

;; Paper submissions
(define-map papers
  uint
  {
    author: principal,
    title: (string-utf8 200),
    abstract: (string-utf8 500),
    ipfs-hash: (string-ascii 100),
    submission-height: uint,
    status: uint,
    approval-count: uint,
    rejection-count: uint,
    total-quality-score: uint,
    review-count: uint,
    citation-count: uint,
    tokens-awarded: uint
  }
)

;; Review assignments and submissions
(define-map reviews
  {paper-id: uint, reviewer: principal}
  {
    approved: bool,
    quality-score: uint,
    review-comment: (string-utf8 300),
    review-height: uint,
    has-reviewed: bool
  }
)

;; Track reviewer assignments per paper
(define-map paper-reviewers
  {paper-id: uint, index: uint}
  principal
)

;; Count reviewers assigned to each paper
(define-map paper-reviewer-count
  uint
  uint
)

;; Author pending rewards
(define-map author-pending-rewards
  principal
  uint
)

;; Public functions

;; Register as an author
(define-public (register-author)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? authors caller)) err-already-registered)
    (map-set authors caller {
      registered: true,
      papers-submitted: u0,
      papers-published: u0,
      total-tokens-earned: u0,
      reputation-score: u50,
      registration-height: stacks-block-height
    })
    (ok true)
  )
)

;; Register as a reviewer
(define-public (register-reviewer (expertise (string-ascii 50)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (> (len expertise) u0) err-invalid-input)
    (asserts! (is-none (map-get? reviewers caller)) err-already-registered)
    (map-set reviewers caller {
      registered: true,
      expertise-domain: expertise,
      papers-reviewed: u0,
      average-quality-score: u0,
      is-active: true,
      registration-height: stacks-block-height
    })
    (ok true)
  )
)

;; Submit a research paper
(define-public (submit-paper (title (string-utf8 200)) (abstract (string-utf8 500)) (ipfs-hash (string-ascii 100)))
  (let
    (
      (caller tx-sender)
      (author-data (unwrap! (map-get? authors caller) err-not-registered))
      (new-paper-id (+ (var-get paper-id-counter) u1))
    )
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (> (len abstract) u0) err-invalid-input)
    (asserts! (> (len ipfs-hash) u0) err-invalid-input)
    
    (map-set papers new-paper-id {
      author: caller,
      title: title,
      abstract: abstract,
      ipfs-hash: ipfs-hash,
      submission-height: stacks-block-height,
      status: status-pending,
      approval-count: u0,
      rejection-count: u0,
      total-quality-score: u0,
      review-count: u0,
      citation-count: u0,
      tokens-awarded: u0
    })
    
    (map-set authors caller (merge author-data {
      papers-submitted: (+ (get papers-submitted author-data) u1)
    }))
    
    (var-set paper-id-counter new-paper-id)
    (ok new-paper-id)
  )
)

;; Assign reviewer to a paper
(define-public (assign-reviewer (paper-id uint) (reviewer principal))
  (let
    (
      (caller tx-sender)
      (paper (unwrap! (map-get? papers paper-id) err-paper-not-found))
      (reviewer-data (unwrap! (map-get? reviewers reviewer) err-not-registered))
      (current-count (default-to u0 (map-get? paper-reviewer-count paper-id)))
    )
    (asserts! (is-eq caller (get author paper)) err-not-authorized)
    (asserts! (is-eq (get status paper) status-pending) err-invalid-paper-status)
    (asserts! (not (is-eq reviewer (get author paper))) err-cannot-review-own-paper)
    (asserts! (get is-active reviewer-data) err-not-authorized)
    
    (map-set paper-reviewers {paper-id: paper-id, index: current-count} reviewer)
    (map-set paper-reviewer-count paper-id (+ current-count u1))
    
    (map-set papers paper-id (merge paper {
      status: status-under-review
    }))
    
    (ok true)
  )
)

;; Submit a review for a paper
(define-public (submit-review (paper-id uint) (approved bool) (quality-score uint) (comment (string-utf8 300)))
  (let
    (
      (caller tx-sender)
      (paper (unwrap! (map-get? papers paper-id) err-paper-not-found))
      (reviewer-data (unwrap! (map-get? reviewers caller) err-not-registered))
      (existing-review (map-get? reviews {paper-id: paper-id, reviewer: caller}))
    )
    (asserts! (is-eq (get status paper) status-under-review) err-invalid-paper-status)
    (asserts! (not (is-eq caller (get author paper))) err-cannot-review-own-paper)
    (asserts! (<= quality-score max-score) err-invalid-score)
    (asserts! (is-none existing-review) err-already-reviewed)
    
    (map-set reviews {paper-id: paper-id, reviewer: caller} {
      approved: approved,
      quality-score: quality-score,
      review-comment: comment,
      review-height: stacks-block-height,
      has-reviewed: true
    })
    
    (let
      (
        (new-approval-count (if approved (+ (get approval-count paper) u1) (get approval-count paper)))
        (new-rejection-count (if approved (get rejection-count paper) (+ (get rejection-count paper) u1)))
        (new-review-count (+ (get review-count paper) u1))
        (new-total-score (+ (get total-quality-score paper) quality-score))
      )
      (map-set papers paper-id (merge paper {
        approval-count: new-approval-count,
        rejection-count: new-rejection-count,
        review-count: new-review-count,
        total-quality-score: new-total-score
      }))
      
      (map-set reviewers caller (merge reviewer-data {
        papers-reviewed: (+ (get papers-reviewed reviewer-data) u1)
      }))
      
      (try! (ft-mint? research-token reviewer-reward caller))
      
      (if (>= new-approval-count min-approvals-required)
        (publish-paper paper-id)
        (ok true)
      )
    )
  )
)

;; Internal function to publish a paper and distribute tokens
(define-private (publish-paper (paper-id uint))
  (let
    (
      (paper (unwrap! (map-get? papers paper-id) err-paper-not-found))
      (author (get author paper))
      (author-data (unwrap! (map-get? authors author) err-not-registered))
      (avg-quality (/ (get total-quality-score paper) (get review-count paper)))
      (quality-bonus (/ (* avg-quality max-quality-bonus) max-score))
      (total-reward (+ base-author-reward quality-bonus))
    )
    (map-set papers paper-id (merge paper {
      status: status-published,
      tokens-awarded: total-reward
    }))
    
    (map-set authors author (merge author-data {
      papers-published: (+ (get papers-published author-data) u1),
      total-tokens-earned: (+ (get total-tokens-earned author-data) total-reward),
      reputation-score: (+ (get reputation-score author-data) u10)
    }))
    
    (map-set author-pending-rewards author 
      (+ (default-to u0 (map-get? author-pending-rewards author)) total-reward)
    )
    
    (var-set total-papers-published (+ (var-get total-papers-published) u1))
    (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) total-reward))
    
    (ok true)
  )
)

;; Claim accumulated author rewards
(define-public (claim-author-rewards)
  (let
    (
      (caller tx-sender)
      (author-data (unwrap! (map-get? authors caller) err-not-registered))
      (pending-amount (default-to u0 (map-get? author-pending-rewards caller)))
    )
    (asserts! (> pending-amount u0) err-insufficient-balance)
    
    (try! (ft-mint? research-token pending-amount caller))
    (map-set author-pending-rewards caller u0)
    
    (ok pending-amount)
  )
)

;; Add citation to a published paper
(define-public (add-citation (paper-id uint))
  (let
    (
      (paper (unwrap! (map-get? papers paper-id) err-paper-not-found))
    )
    (asserts! (is-eq (get status paper) status-published) err-invalid-paper-status)
    
    (map-set papers paper-id (merge paper {
      citation-count: (+ (get citation-count paper) u1)
    }))
    
    (ok true)
  )
)

;; Deactivate reviewer account
(define-public (deactivate-reviewer)
  (let
    (
      (caller tx-sender)
      (reviewer-data (unwrap! (map-get? reviewers caller) err-not-registered))
    )
    (map-set reviewers caller (merge reviewer-data {
      is-active: false
    }))
    (ok true)
  )
)

;; Reactivate reviewer account
(define-public (reactivate-reviewer)
  (let
    (
      (caller tx-sender)
      (reviewer-data (unwrap! (map-get? reviewers caller) err-not-registered))
    )
    (map-set reviewers caller (merge reviewer-data {
      is-active: true
    }))
    (ok true)
  )
)

;; Read-only functions

;; Get author information
(define-read-only (get-author-info (author principal))
  (ok (map-get? authors author))
)

;; Get reviewer information
(define-read-only (get-reviewer-info (reviewer principal))
  (ok (map-get? reviewers reviewer))
)

;; Get paper details
(define-read-only (get-paper-details (paper-id uint))
  (ok (map-get? papers paper-id))
)

;; Get review details
(define-read-only (get-review-details (paper-id uint) (reviewer principal))
  (ok (map-get? reviews {paper-id: paper-id, reviewer: reviewer}))
)

;; Get pending rewards for author
(define-read-only (get-pending-rewards (author principal))
  (ok (default-to u0 (map-get? author-pending-rewards author)))
)

;; Get token balance
(define-read-only (get-token-balance (account principal))
  (ok (ft-get-balance research-token account))
)

;; Get total papers published
(define-read-only (get-total-papers-published)
  (ok (var-get total-papers-published))
)

;; Get total tokens distributed
(define-read-only (get-total-tokens-distributed)
  (ok (var-get total-tokens-distributed))
)

;; Get current paper ID counter
(define-read-only (get-paper-count)
  (ok (var-get paper-id-counter))
)

;; Get reviewer count for a paper
(define-read-only (get-paper-reviewer-count (paper-id uint))
  (ok (default-to u0 (map-get? paper-reviewer-count paper-id)))
)

;; Get assigned reviewer by index
(define-read-only (get-paper-reviewer (paper-id uint) (index uint))
  (ok (map-get? paper-reviewers {paper-id: paper-id, index: index}))
)

;; Check if paper is published
(define-read-only (is-paper-published (paper-id uint))
  (match (map-get? papers paper-id)
    paper (ok (is-eq (get status paper) status-published))
    (ok false)
  )
)

;; Get average quality score for a paper
(define-read-only (get-paper-avg-quality (paper-id uint))
  (match (map-get? papers paper-id)
    paper 
      (if (> (get review-count paper) u0)
        (ok (some (/ (get total-quality-score paper) (get review-count paper))))
        (ok none)
      )
    (ok none)
  )
)

;; Token name and symbol read-only functions
(define-read-only (get-token-name)
  (ok "Research Token")
)

(define-read-only (get-token-symbol)
  (ok "RSRCH")
)

(define-read-only (get-decimals)
  (ok u6)
)

