;; Tokenized Skill Endorsement Platform
;; A blockchain-based system for verifying and endorsing professional skills through credibility-based reputation tokens

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-proficiency (err u105))
(define-constant err-invalid-stake (err u106))
(define-constant err-already-endorsed (err u107))
(define-constant err-cannot-endorse-self (err u108))
(define-constant err-challenge-exists (err u109))
(define-constant err-no-challenge (err u110))
(define-constant err-challenge-period-active (err u111))
(define-constant err-challenge-period-expired (err u112))
(define-constant err-invalid-amount (err u113))

;; Token constants
(define-constant initial-reputation-tokens u1000)
(define-constant min-endorsement-stake u50)
(define-constant endorsement-reward u25)
(define-constant challenge-stake-required u100)
(define-constant slash-percentage u30)
(define-constant challenge-period-blocks u144) ;; ~24 hours

;; Data Variables
(define-data-var skill-id-nonce uint u0)
(define-data-var endorsement-id-nonce uint u0)
(define-data-var challenge-id-nonce uint u0)
(define-data-var platform-treasury uint u0)

;; Data Maps

;; User reputation and token balances
(define-map user-reputation
  principal
  {
    credibility-score: uint,
    reputation-tokens: uint,
    total-endorsements-given: uint,
    total-endorsements-received: uint,
    successful-challenges: uint,
    failed-challenges: uint,
    registration-block: uint
  }
)

;; Skill registry
(define-map skills
  uint ;; skill-id
  {
    owner: principal,
    skill-name: (string-ascii 100),
    skill-category: (string-ascii 50),
    skill-description: (string-utf8 500),
    proficiency-level: uint, ;; 1-10 scale
    endorsement-count: uint,
    total-staked: uint,
    weighted-score: uint,
    created-at: uint,
    is-active: bool
  }
)

;; User skills index
(define-map user-skills
  { user: principal, skill-id: uint }
  bool
)

;; Endorsement records
(define-map endorsements
  uint ;; endorsement-id
  {
    skill-id: uint,
    endorser: principal,
    skill-owner: principal,
    stake-amount: uint,
    endorsement-weight: uint,
    timestamp: uint,
    is-active: bool,
    is-challenged: bool
  }
)

;; Skill endorsement index
(define-map skill-endorsements
  { skill-id: uint, endorser: principal }
  uint ;; endorsement-id
)

;; Challenge records
(define-map challenges
  uint ;; challenge-id
  {
    endorsement-id: uint,
    challenger: principal,
    challenge-stake: uint,
    reason: (string-utf8 300),
    created-at: uint,
    resolution-block: uint,
    is-resolved: bool,
    is-successful: bool
  }
)

;; Endorsement challenge index
(define-map endorsement-challenges
  uint ;; endorsement-id
  uint ;; challenge-id
)

;; Read-only functions

(define-read-only (get-user-reputation (user principal))
  (ok (default-to
    {
      credibility-score: u100,
      reputation-tokens: u0,
      total-endorsements-given: u0,
      total-endorsements-received: u0,
      successful-challenges: u0,
      failed-challenges: u0,
      registration-block: u0
    }
    (map-get? user-reputation user)
  ))
)

(define-read-only (get-skill-details (skill-id uint))
  (ok (map-get? skills skill-id))
)

(define-read-only (get-endorsement-details (endorsement-id uint))
  (ok (map-get? endorsements endorsement-id))
)

(define-read-only (get-challenge-details (challenge-id uint))
  (ok (map-get? challenges challenge-id))
)

(define-read-only (get-user-skill-exists (user principal) (skill-id uint))
  (ok (default-to false (map-get? user-skills { user: user, skill-id: skill-id })))
)

(define-read-only (get-skill-endorsement-id (skill-id uint) (endorser principal))
  (ok (map-get? skill-endorsements { skill-id: skill-id, endorser: endorser }))
)

(define-read-only (get-endorsement-challenge-id (endorsement-id uint))
  (ok (map-get? endorsement-challenges endorsement-id))
)

(define-read-only (get-platform-treasury)
  (ok (var-get platform-treasury))
)

(define-read-only (calculate-endorsement-weight (endorser principal) (stake-amount uint))
  (let
    (
      (user-rep (unwrap! (map-get? user-reputation endorser) (ok u0)))
      (credibility (get credibility-score user-rep))
      (weight (/ (* stake-amount credibility) u100))
    )
    (ok weight)
  )
)

;; Private functions

(define-private (initialize-user (user principal))
  (if (is-none (map-get? user-reputation user))
    (map-set user-reputation user
      {
        credibility-score: u100,
        reputation-tokens: initial-reputation-tokens,
        total-endorsements-given: u0,
        total-endorsements-received: u0,
        successful-challenges: u0,
        failed-challenges: u0,
        registration-block: burn-block-height
      }
    )
    false
  )
)

(define-private (update-credibility-score (user principal) (adjustment int))
  (let
    (
      (current-rep (unwrap! (map-get? user-reputation user) false))
      (current-score (get credibility-score current-rep))
      (new-score (if (> adjustment 0)
                    (+ current-score (to-uint adjustment))
                    (if (> current-score (to-uint (* adjustment -1)))
                      (- current-score (to-uint (* adjustment -1)))
                      u1)
                  ))
    )
    (map-set user-reputation user
      (merge current-rep { credibility-score: new-score })
    )
  )
)

;; Public functions

(define-public (register-user)
  (begin
    (initialize-user tx-sender)
    (ok true)
  )
)

(define-public (register-skill
    (skill-name (string-ascii 100))
    (skill-category (string-ascii 50))
    (skill-description (string-utf8 500))
    (proficiency-level uint)
  )
  (let
    (
      (new-skill-id (+ (var-get skill-id-nonce) u1))
    )
    (asserts! (and (>= proficiency-level u1) (<= proficiency-level u10)) err-invalid-proficiency)
    (initialize-user tx-sender)
    (map-set skills new-skill-id
      {
        owner: tx-sender,
        skill-name: skill-name,
        skill-category: skill-category,
        skill-description: skill-description,
        proficiency-level: proficiency-level,
        endorsement-count: u0,
        total-staked: u0,
        weighted-score: u0,
        created-at: burn-block-height,
        is-active: true
      }
    )
    (map-set user-skills { user: tx-sender, skill-id: new-skill-id } true)
    (var-set skill-id-nonce new-skill-id)
    (ok new-skill-id)
  )
)

(define-public (endorse-skill (skill-id uint) (stake-amount uint))
  (let
    (
      (skill (unwrap! (map-get? skills skill-id) err-not-found))
      (skill-owner (get owner skill))
      (endorser-rep (unwrap! (map-get? user-reputation tx-sender) err-not-found))
      (owner-rep (unwrap! (map-get? user-reputation skill-owner) err-not-found))
      (endorser-tokens (get reputation-tokens endorser-rep))
      (endorsement-weight (unwrap! (calculate-endorsement-weight tx-sender stake-amount) err-invalid-stake))
      (new-endorsement-id (+ (var-get endorsement-id-nonce) u1))
      (existing-endorsement (map-get? skill-endorsements { skill-id: skill-id, endorser: tx-sender }))
    )
    (asserts! (is-eq (get is-active skill) true) err-not-found)
    (asserts! (not (is-eq tx-sender skill-owner)) err-cannot-endorse-self)
    (asserts! (>= stake-amount min-endorsement-stake) err-invalid-stake)
    (asserts! (>= endorser-tokens stake-amount) err-insufficient-balance)
    (asserts! (is-none existing-endorsement) err-already-endorsed)
    
    ;; Deduct stake from endorser
    (map-set user-reputation tx-sender
      (merge endorser-rep
        {
          reputation-tokens: (- endorser-tokens stake-amount),
          total-endorsements-given: (+ (get total-endorsements-given endorser-rep) u1)
        }
      )
    )
    
    ;; Update skill owner stats
    (map-set user-reputation skill-owner
      (merge owner-rep
        {
          total-endorsements-received: (+ (get total-endorsements-received owner-rep) u1)
        }
      )
    )
    
    ;; Create endorsement record
    (map-set endorsements new-endorsement-id
      {
        skill-id: skill-id,
        endorser: tx-sender,
        skill-owner: skill-owner,
        stake-amount: stake-amount,
        endorsement-weight: endorsement-weight,
        timestamp: burn-block-height,
        is-active: true,
        is-challenged: false
      }
    )
    
    ;; Update skill statistics
    (map-set skills skill-id
      (merge skill
        {
          endorsement-count: (+ (get endorsement-count skill) u1),
          total-staked: (+ (get total-staked skill) stake-amount),
          weighted-score: (+ (get weighted-score skill) endorsement-weight)
        }
      )
    )
    
    ;; Index endorsement
    (map-set skill-endorsements { skill-id: skill-id, endorser: tx-sender } new-endorsement-id)
    (var-set endorsement-id-nonce new-endorsement-id)
    
    ;; Reward endorser for participation
    (update-credibility-score tx-sender 5)
    (ok new-endorsement-id)
  )
)

(define-public (challenge-endorsement (endorsement-id uint) (reason (string-utf8 300)))
  (let
    (
      (endorsement (unwrap! (map-get? endorsements endorsement-id) err-not-found))
      (challenger-rep (unwrap! (map-get? user-reputation tx-sender) err-not-found))
      (challenger-tokens (get reputation-tokens challenger-rep))
      (new-challenge-id (+ (var-get challenge-id-nonce) u1))
      (existing-challenge (map-get? endorsement-challenges endorsement-id))
    )
    (asserts! (is-eq (get is-active endorsement) true) err-not-found)
    (asserts! (is-eq (get is-challenged endorsement) false) err-challenge-exists)
    (asserts! (is-none existing-challenge) err-challenge-exists)
    (asserts! (>= challenger-tokens challenge-stake-required) err-insufficient-balance)
    
    ;; Deduct challenge stake
    (map-set user-reputation tx-sender
      (merge challenger-rep
        {
          reputation-tokens: (- challenger-tokens challenge-stake-required)
        }
      )
    )
    
    ;; Create challenge record
    (map-set challenges new-challenge-id
      {
        endorsement-id: endorsement-id,
        challenger: tx-sender,
        challenge-stake: challenge-stake-required,
        reason: reason,
        created-at: burn-block-height,
        resolution-block: (+ burn-block-height challenge-period-blocks),
        is-resolved: false,
        is-successful: false
      }
    )
    
    ;; Mark endorsement as challenged
    (map-set endorsements endorsement-id
      (merge endorsement { is-challenged: true })
    )
    
    ;; Index challenge
    (map-set endorsement-challenges endorsement-id new-challenge-id)
    (var-set challenge-id-nonce new-challenge-id)
    (ok new-challenge-id)
  )
)

(define-public (resolve-challenge-success (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges challenge-id) err-not-found))
      (endorsement-id (get endorsement-id challenge))
      (endorsement (unwrap! (map-get? endorsements endorsement-id) err-not-found))
      (skill-id (get skill-id endorsement))
      (skill (unwrap! (map-get? skills skill-id) err-not-found))
      (endorser (get endorser endorsement))
      (challenger (get challenger challenge))
      (stake-amount (get stake-amount endorsement))
      (challenge-stake (get challenge-stake challenge))
      (endorser-rep (unwrap! (map-get? user-reputation endorser) err-not-found))
      (challenger-rep (unwrap! (map-get? user-reputation challenger) err-not-found))
      (slash-amount (/ (* stake-amount slash-percentage) u100))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender challenger)) err-unauthorized)
    (asserts! (is-eq (get is-resolved challenge) false) err-challenge-exists)
    (asserts! (>= burn-block-height (get resolution-block challenge)) err-challenge-period-active)
    
    ;; Return challenge stake to challenger plus reward
    (map-set user-reputation challenger
      (merge challenger-rep
        {
          reputation-tokens: (+ (+ (get reputation-tokens challenger-rep) challenge-stake) slash-amount),
          successful-challenges: (+ (get successful-challenges challenger-rep) u1)
        }
      )
    )
    
    ;; Slash endorser stake
    (map-set user-reputation endorser
      (merge endorser-rep
        {
          reputation-tokens: (if (>= (get reputation-tokens endorser-rep) (- stake-amount slash-amount))
                               (- (+ (get reputation-tokens endorser-rep) stake-amount) slash-amount)
                               u0)
        }
      )
    )
    
    ;; Update credibility scores
    (update-credibility-score endorser -10)
    (update-credibility-score challenger 15)
    
    ;; Deactivate endorsement
    (map-set endorsements endorsement-id
      (merge endorsement { is-active: false })
    )
    
    ;; Update skill statistics
    (map-set skills skill-id
      (merge skill
        {
          endorsement-count: (if (> (get endorsement-count skill) u0)
                               (- (get endorsement-count skill) u1)
                               u0),
          total-staked: (if (>= (get total-staked skill) stake-amount)
                          (- (get total-staked skill) stake-amount)
                          u0),
          weighted-score: (if (>= (get weighted-score skill) (get endorsement-weight endorsement))
                            (- (get weighted-score skill) (get endorsement-weight endorsement))
                            u0)
        }
      )
    )
    
    ;; Mark challenge as resolved
    (map-set challenges challenge-id
      (merge challenge { is-resolved: true, is-successful: true })
    )
    
    ;; Add remainder to treasury
    (var-set platform-treasury (+ (var-get platform-treasury) (- stake-amount slash-amount)))
    (ok true)
  )
)

(define-public (resolve-challenge-failed (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges challenge-id) err-not-found))
      (endorsement-id (get endorsement-id challenge))
      (endorsement (unwrap! (map-get? endorsements endorsement-id) err-not-found))
      (endorser (get endorser endorsement))
      (challenger (get challenger challenge))
      (challenge-stake (get challenge-stake challenge))
      (endorser-rep (unwrap! (map-get? user-reputation endorser) err-not-found))
      (challenger-rep (unwrap! (map-get? user-reputation challenger) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender endorser)) err-unauthorized)
    (asserts! (is-eq (get is-resolved challenge) false) err-challenge-exists)
    (asserts! (>= burn-block-height (get resolution-block challenge)) err-challenge-period-active)
    
    ;; Reward endorser with challenge stake
    (map-set user-reputation endorser
      (merge endorser-rep
        {
          reputation-tokens: (+ (get reputation-tokens endorser-rep) challenge-stake)
        }
      )
    )
    
    ;; Update challenger stats
    (map-set user-reputation challenger
      (merge challenger-rep
        {
          failed-challenges: (+ (get failed-challenges challenger-rep) u1)
        }
      )
    )
    
    ;; Update credibility scores
    (update-credibility-score endorser 10)
    (update-credibility-score challenger -10)
    
    ;; Unmark endorsement as challenged
    (map-set endorsements endorsement-id
      (merge endorsement { is-challenged: false })
    )
    
    ;; Mark challenge as resolved
    (map-set challenges challenge-id
      (merge challenge { is-resolved: true, is-successful: false })
    )
    
    (ok true)
  )
)

(define-public (withdraw-endorsement (endorsement-id uint))
  (let
    (
      (endorsement (unwrap! (map-get? endorsements endorsement-id) err-not-found))
      (skill-id (get skill-id endorsement))
      (skill (unwrap! (map-get? skills skill-id) err-not-found))
      (endorser (get endorser endorsement))
      (stake-amount (get stake-amount endorsement))
      (endorser-rep (unwrap! (map-get? user-reputation endorser) err-not-found))
    )
    (asserts! (is-eq tx-sender endorser) err-unauthorized)
    (asserts! (is-eq (get is-active endorsement) true) err-not-found)
    (asserts! (is-eq (get is-challenged endorsement) false) err-challenge-exists)
    
    ;; Return stake to endorser
    (map-set user-reputation endorser
      (merge endorser-rep
        {
          reputation-tokens: (+ (get reputation-tokens endorser-rep) stake-amount)
        }
      )
    )
    
    ;; Deactivate endorsement
    (map-set endorsements endorsement-id
      (merge endorsement { is-active: false })
    )
    
    ;; Update skill statistics
    (map-set skills skill-id
      (merge skill
        {
          endorsement-count: (if (> (get endorsement-count skill) u0)
                               (- (get endorsement-count skill) u1)
                               u0),
          total-staked: (if (>= (get total-staked skill) stake-amount)
                          (- (get total-staked skill) stake-amount)
                          u0),
          weighted-score: (if (>= (get weighted-score skill) (get endorsement-weight endorsement))
                            (- (get weighted-score skill) (get endorsement-weight endorsement))
                            u0)
        }
      )
    )
    
    (ok true)
  )
)

(define-public (deactivate-skill (skill-id uint))
  (let
    (
      (skill (unwrap! (map-get? skills skill-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner skill)) err-unauthorized)
    (asserts! (is-eq (get is-active skill) true) err-not-found)
    
    (map-set skills skill-id
      (merge skill { is-active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-skill (skill-id uint))
  (let
    (
      (skill (unwrap! (map-get? skills skill-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner skill)) err-unauthorized)
    (asserts! (is-eq (get is-active skill) false) err-invalid-amount)
    
    (map-set skills skill-id
      (merge skill { is-active: true })
    )
    (ok true)
  )
)

(define-public (transfer-reputation-tokens (recipient principal) (amount uint))
  (let
    (
      (sender-rep (unwrap! (map-get? user-reputation tx-sender) err-not-found))
      (sender-tokens (get reputation-tokens sender-rep))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= sender-tokens amount) err-insufficient-balance)
    
    (initialize-user recipient)
    (let
      (
        (recipient-rep (unwrap! (map-get? user-reputation recipient) err-not-found))
      )
      ;; Deduct from sender
      (map-set user-reputation tx-sender
        (merge sender-rep
          {
            reputation-tokens: (- sender-tokens amount)
          }
        )
      )
      
      ;; Add to recipient
      (map-set user-reputation recipient
        (merge recipient-rep
          {
            reputation-tokens: (+ (get reputation-tokens recipient-rep) amount)
          }
        )
      )
      (ok true)
    )
  )
)

;; title: skill-endorsement-platform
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

