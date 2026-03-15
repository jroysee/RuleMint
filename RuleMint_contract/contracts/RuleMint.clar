;; RuleMint - Workplace Policy Governance Contract
;; Governs workplace policy updates, employee handbook ratification,
;; and internal standards evolution on the Stacks blockchain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-PARAM         (err u103))
(define-constant ERR-VOTING-CLOSED         (err u104))
(define-constant ERR-VOTING-OPEN           (err u105))
(define-constant ERR-ALREADY-VOTED         (err u106))
(define-constant ERR-NOT-ELIGIBLE          (err u107))
(define-constant ERR-QUORUM-NOT-MET        (err u108))
(define-constant ERR-ALREADY-RATIFIED      (err u109))
(define-constant ERR-ALREADY-SUPERSEDED    (err u110))
(define-constant ERR-SELF-ACTION           (err u111))

;; Proposal status codes
(define-constant STATUS-DRAFT      u0)
(define-constant STATUS-ACTIVE     u1)
(define-constant STATUS-PASSED     u2)
(define-constant STATUS-FAILED     u3)
(define-constant STATUS-RATIFIED   u4)
(define-constant STATUS-SUPERSEDED u5)

;; Policy categories
(define-constant CATEGORY-HANDBOOK   u1)
(define-constant CATEGORY-CONDUCT    u2)
(define-constant CATEGORY-SAFETY     u3)
(define-constant CATEGORY-BENEFITS   u4)
(define-constant CATEGORY-STANDARDS  u5)

;; Voting parameters
(define-constant VOTING-PERIOD-BLOCKS     u1440)  ;; ~10 days at 10-min blocks
(define-constant MIN-QUORUM-PERCENT       u51)    ;; 51% of eligible voters must participate
(define-constant MIN-APPROVAL-PERCENT     u60)    ;; 60% approval required to pass

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var proposal-nonce       uint u0)
(define-data-var policy-nonce         uint u0)
(define-data-var total-employees      uint u0)
(define-data-var contract-paused      bool false)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Employee registry - tracks who is eligible to vote
(define-map employees
  { employee: principal }
  {
    name:          (string-ascii 64),
    department:    (string-ascii 32),
    enrolled-at:   uint,
    active:        bool,
    vote-weight:   uint     ;; default 1, may be elevated for managers/leads
  }
)

;; Administrators who can manage the system
(define-map admins
  { admin: principal }
  { added-at: uint }
)

;; Policy proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer:          principal,
    title:             (string-ascii 80),
    description:       (string-ascii 512),
    category:          uint,
    ipfs-hash:         (string-ascii 64),  ;; link to full policy document
    supersedes:        (optional uint),    ;; policy-id this replaces
    status:            uint,
    votes-for:         uint,
    votes-against:     uint,
    votes-abstain:     uint,
    total-weight-cast: uint,
    created-at:        uint,
    voting-start:      uint,
    voting-end:        uint,
    ratified-at:       (optional uint),
    ratified-by:       (optional principal)
  }
)

;; Tracks which employees have voted on which proposals
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    choice:     uint,   ;; 1=for, 2=against, 3=abstain
    weight:     uint,
    voted-at:   uint
  }
)

;; Ratified policies (canonical record)
(define-map policies
  { policy-id: uint }
  {
    proposal-id:   uint,
    title:         (string-ascii 80),
    category:      uint,
    ipfs-hash:     (string-ascii 64),
    effective-at:  uint,
    supersedes:    (optional uint),
    active:        bool
  }
)

;; Amendment history - tracks the chain of policy revisions
(define-map policy-amendments
  { policy-id: uint, amendment-index: uint }
  {
    previous-policy-id: uint,
    new-policy-id:      uint,
    ratified-at:        uint
  }
)

(define-map amendment-count
  { policy-id: uint }
  { count: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-admin (addr principal))
  (is-some (map-get? admins { admin: addr }))
)

(define-private (is-owner (addr principal))
  (is-eq addr CONTRACT-OWNER)
)

(define-private (is-authorized (addr principal))
  (or (is-owner addr) (is-admin addr))
)

(define-private (is-active-employee (addr principal))
  (match (map-get? employees { employee: addr })
    emp (get active emp)
    false
  )
)

(define-private (get-vote-weight (addr principal))
  (match (map-get? employees { employee: addr })
    emp (get vote-weight emp)
    u0
  )
)

(define-private (valid-category (cat uint))
  (or
    (is-eq cat CATEGORY-HANDBOOK)
    (is-eq cat CATEGORY-CONDUCT)
    (is-eq cat CATEGORY-SAFETY)
    (is-eq cat CATEGORY-BENEFITS)
    (is-eq cat CATEGORY-STANDARDS)
  )
)

(define-private (next-proposal-id)
  (let ((nonce (var-get proposal-nonce)))
    (var-set proposal-nonce (+ nonce u1))
    nonce
  )
)

(define-private (next-policy-id)
  (let ((nonce (var-get policy-nonce)))
    (var-set policy-nonce (+ nonce u1))
    nonce
  )
)

(define-private (quorum-met (votes-cast uint))
  (let (
    (eligible  (var-get total-employees))
    (threshold (/ (* eligible MIN-QUORUM-PERCENT) u100))
  )
    (>= votes-cast threshold)
  )
)

(define-private (approval-met (for-votes uint) (total-cast uint))
  (if (is-eq total-cast u0)
    false
    (>= (* for-votes u100) (* total-cast MIN-APPROVAL-PERCENT))
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Add an administrator
(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq new-admin tx-sender)) ERR-SELF-ACTION)
    (asserts! (is-none (map-get? admins { admin: new-admin })) ERR-ALREADY-EXISTS)
    (map-set admins { admin: new-admin } { added-at: stacks-block-height })
    (ok true)
  )
)

;; Remove an administrator
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? admins { admin: admin })) ERR-NOT-FOUND)
    (map-delete admins { admin: admin })
    (ok true)
  )
)

;; Pause or unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; ============================================================
;; EMPLOYEE MANAGEMENT
;; ============================================================

;; Enroll an employee
(define-public (enroll-employee
  (employee   principal)
  (name       (string-ascii 64))
  (department (string-ascii 32))
  (weight     uint)
)
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? employees { employee: employee })) ERR-ALREADY-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (asserts! (and (>= weight u1) (<= weight u10)) ERR-INVALID-PARAM)
    (map-set employees
      { employee: employee }
      {
        name:        name,
        department:  department,
        enrolled-at: stacks-block-height,
        active:      true,
        vote-weight: weight
      }
    )
    (var-set total-employees (+ (var-get total-employees) u1))
    (ok true)
  )
)

;; Update an existing employee record
(define-public (update-employee
  (employee   principal)
  (name       (string-ascii 64))
  (department (string-ascii 32))
  (weight     uint)
)
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? employees { employee: employee })) ERR-NOT-FOUND)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (asserts! (and (>= weight u1) (<= weight u10)) ERR-INVALID-PARAM)
    (match (map-get? employees { employee: employee })
      emp
      (begin
        (map-set employees
          { employee: employee }
          (merge emp {
            name:        name,
            department:  department,
            vote-weight: weight
          })
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Deactivate an employee (they can no longer vote)
(define-public (deactivate-employee (employee principal))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? employees { employee: employee })
      emp
      (begin
        (asserts! (get active emp) ERR-NOT-FOUND)
        (map-set employees
          { employee: employee }
          (merge emp { active: false })
        )
        (var-set total-employees (- (var-get total-employees) u1))
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Reactivate an employee
(define-public (reactivate-employee (employee principal))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? employees { employee: employee })
      emp
      (begin
        (asserts! (not (get active emp)) ERR-ALREADY-EXISTS)
        (map-set employees
          { employee: employee }
          (merge emp { active: true })
        )
        (var-set total-employees (+ (var-get total-employees) u1))
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; PROPOSAL LIFECYCLE
;; ============================================================

;; Submit a new policy proposal (any active employee or admin may propose)
(define-public (submit-proposal
  (title        (string-ascii 80))
  (description  (string-ascii 512))
  (category     uint)
  (ipfs-hash    (string-ascii 64))
  (supersedes   (optional uint))
)
  (let ((proposal-id (next-proposal-id)))
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts!
      (or (is-active-employee tx-sender) (is-authorized tx-sender))
      ERR-NOT-ELIGIBLE
    )
    (asserts! (> (len title) u0) ERR-INVALID-PARAM)
    (asserts! (> (len description) u0) ERR-INVALID-PARAM)
    (asserts! (> (len ipfs-hash) u0) ERR-INVALID-PARAM)
    (asserts! (valid-category category) ERR-INVALID-PARAM)
    ;; If supersedes is set, verify the referenced policy exists and is active
    (match supersedes
      sid
      (asserts!
        (match (map-get? policies { policy-id: sid })
          pol (get active pol)
          false
        )
        ERR-NOT-FOUND
      )
      true
    )
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer:          tx-sender,
        title:             title,
        description:       description,
        category:          category,
        ipfs-hash:         ipfs-hash,
        supersedes:        supersedes,
        status:            STATUS-DRAFT,
        votes-for:         u0,
        votes-against:     u0,
        votes-abstain:     u0,
        total-weight-cast: u0,
        created-at:        stacks-block-height,
        voting-start:      u0,
        voting-end:        u0,
        ratified-at:       none,
        ratified-by:       none
      }
    )
    (ok proposal-id)
  )
)

;; Open a draft proposal for voting (admins only)
(define-public (open-voting (proposal-id uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
      (begin
        (asserts! (is-eq (get status proposal) STATUS-DRAFT) ERR-VOTING-OPEN)
        (let (
          (start stacks-block-height)
          (end   (+ stacks-block-height VOTING-PERIOD-BLOCKS))
        )
          (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal {
              status:       STATUS-ACTIVE,
              voting-start: start,
              voting-end:   end
            })
          )
          (ok true)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Cast a vote on an active proposal
;; choice: 1 = for, 2 = against, 3 = abstain
(define-public (cast-vote (proposal-id uint) (choice uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-active-employee tx-sender) ERR-NOT-ELIGIBLE)
    (asserts! (or (is-eq choice u1) (is-eq choice u2) (is-eq choice u3)) ERR-INVALID-PARAM)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
      (begin
        (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-VOTING-CLOSED)
        (asserts! (<= stacks-block-height (get voting-end proposal)) ERR-VOTING-CLOSED)
        (let ((weight (get-vote-weight tx-sender)))
          (asserts! (> weight u0) ERR-NOT-ELIGIBLE)
          ;; Record the vote
          (map-set votes
            { proposal-id: proposal-id, voter: tx-sender }
            {
              choice:   choice,
              weight:   weight,
              voted-at: stacks-block-height
            }
          )
          ;; Update proposal tally
          (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal {
              votes-for:
                (if (is-eq choice u1)
                  (+ (get votes-for proposal) weight)
                  (get votes-for proposal)
                ),
              votes-against:
                (if (is-eq choice u2)
                  (+ (get votes-against proposal) weight)
                  (get votes-against proposal)
                ),
              votes-abstain:
                (if (is-eq choice u3)
                  (+ (get votes-abstain proposal) weight)
                  (get votes-abstain proposal)
                ),
              total-weight-cast: (+ (get total-weight-cast proposal) weight)
            })
          )
          (ok true)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Finalize a proposal after voting has closed - determines pass or fail
(define-public (finalize-proposal (proposal-id uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
      (begin
        (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-VOTING-CLOSED)
        (asserts! (> stacks-block-height (get voting-end proposal)) ERR-VOTING-OPEN)
        (let (
          (total-cast  (get total-weight-cast proposal))
          (for-votes   (get votes-for proposal))
          (new-status
            (if
              (and
                (quorum-met total-cast)
                (approval-met for-votes total-cast)
              )
              STATUS-PASSED
              STATUS-FAILED
            )
          )
        )
          (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal { status: new-status })
          )
          (ok new-status)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; RATIFICATION
;; ============================================================

;; Ratify a passed proposal - creates an official policy record
(define-public (ratify-proposal (proposal-id uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
      (begin
        (asserts! (is-eq (get status proposal) STATUS-PASSED) ERR-VOTING-CLOSED)
        (let ((policy-id (next-policy-id)))
          ;; Handle policy supersession
          (match (get supersedes proposal)
            old-id
            (begin
              (match (map-get? policies { policy-id: old-id })
                old-pol
                (begin
                  ;; Mark old policy as superseded/inactive
                  (map-set policies
                    { policy-id: old-id }
                    (merge old-pol { active: false })
                  )
                  ;; Record amendment chain entry
                  (let (
                    (amend-idx
                      (match (map-get? amendment-count { policy-id: old-id })
                        ac (get count ac)
                        u0
                      )
                    )
                  )
                    (map-set policy-amendments
                      { policy-id: old-id, amendment-index: amend-idx }
                      {
                        previous-policy-id: old-id,
                        new-policy-id:      policy-id,
                        ratified-at:        stacks-block-height
                      }
                    )
                    (map-set amendment-count
                      { policy-id: old-id }
                      { count: (+ amend-idx u1) }
                    )
                  )
                )
                true
              )
            )
            true
          )
          ;; Create the new canonical policy record
          (map-set policies
            { policy-id: policy-id }
            {
              proposal-id:  proposal-id,
              title:        (get title proposal),
              category:     (get category proposal),
              ipfs-hash:    (get ipfs-hash proposal),
              effective-at: stacks-block-height,
              supersedes:   (get supersedes proposal),
              active:       true
            }
          )
          ;; Update proposal status to ratified
          (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal {
              status:      STATUS-RATIFIED,
              ratified-at: (some stacks-block-height),
              ratified-by: (some tx-sender)
            })
          )
          (ok policy-id)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; EMERGENCY FUNCTIONS
;; ============================================================

;; Emergency rescind of an active policy (owner only, with reason)
(define-public (rescind-policy
  (policy-id  uint)
  (reason     (string-ascii 256))
)
  (begin
    (asserts! (is-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len reason) u0) ERR-INVALID-PARAM)
    (match (map-get? policies { policy-id: policy-id })
      pol
      (begin
        (asserts! (get active pol) ERR-ALREADY-SUPERSEDED)
        (map-set policies
          { policy-id: policy-id }
          (merge pol { active: false })
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Cancel a draft or active proposal (admin or original proposer)
(define-public (cancel-proposal (proposal-id uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
      (begin
        (asserts!
          (or
            (is-authorized tx-sender)
            (is-eq (get proposer proposal) tx-sender)
          )
          ERR-NOT-AUTHORIZED
        )
        (asserts!
          (or
            (is-eq (get status proposal) STATUS-DRAFT)
            (is-eq (get status proposal) STATUS-ACTIVE)
          )
          ERR-VOTING-CLOSED
        )
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { status: STATUS-FAILED })
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

(define-read-only (get-employee (employee principal))
  (map-get? employees { employee: employee })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-amendment (policy-id uint) (amendment-index uint))
  (map-get? policy-amendments { policy-id: policy-id, amendment-index: amendment-index })
)

(define-read-only (get-amendment-count (policy-id uint))
  (default-to
    { count: u0 }
    (map-get? amendment-count { policy-id: policy-id })
  )
)

(define-read-only (get-total-employees)
  (var-get total-employees)
)

(define-read-only (get-proposal-count)
  (var-get proposal-nonce)
)

(define-read-only (get-policy-count)
  (var-get policy-nonce)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (check-admin (addr principal))
  (is-some (map-get? admins { admin: addr }))
)

(define-read-only (voting-active? (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
    (and
      (is-eq (get status proposal) STATUS-ACTIVE)
      (<= stacks-block-height (get voting-end proposal))
    )
    false
  )
)

(define-read-only (get-proposal-result (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
    (let (
      (total-cast (get total-weight-cast proposal))
      (for-votes  (get votes-for proposal))
    )
      (ok {
        status:            (get status proposal),
        votes-for:         for-votes,
        votes-against:     (get votes-against proposal),
        votes-abstain:     (get votes-abstain proposal),
        total-weight-cast: total-cast,
        quorum-met:        (quorum-met total-cast),
        approval-met:      (approval-met for-votes total-cast)
      })
    )
    ERR-NOT-FOUND
  )
)

(define-read-only (get-blocks-remaining (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
    (if (is-eq (get status proposal) STATUS-ACTIVE)
      (if (> (get voting-end proposal) stacks-block-height)
        (ok (- (get voting-end proposal) stacks-block-height))
        (ok u0)
      )
      ERR-VOTING-CLOSED
    )
    ERR-NOT-FOUND
  )
)

;; ============================================================
;; CONTRACT INITIALIZATION
;; ============================================================

;; Register the contract deployer as the first admin
(map-set admins { admin: CONTRACT-OWNER } { added-at: stacks-block-height })
