;; RecyFi Reward Tokens Contract
;; SIP-010 compliant token representing recycling rewards

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant TOKEN-NAME "RecyFi Token")
(define-constant TOKEN-SYMBOL "RCFI")
(define-constant TOKEN-DECIMALS u6) ;; 6 decimals for precision
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-INSUFFICIENT-BALANCE (err u202))
(define-constant ERR-INVALID-AMOUNT (err u203))
(define-constant ERR-INVALID-RECIPIENT (err u204))
(define-constant ERR-ALREADY-STAKED (err u205))
(define-constant ERR-NOT-STAKED (err u206))
(define-constant ERR-LOCK-PERIOD-ACTIVE (err u207))
(define-constant ERR-REWARD-POOL-EMPTY (err u208))
(define-constant ERR-INVALID-REWARD-RATE (err u209))

;; Data structures
(define-map token-balances
  { owner: principal }
  { balance: uint }
)

(define-map token-allowances
  { owner: principal, spender: principal }
  { allowance: uint }
)

(define-map staking-positions
  { staker: principal }
  {
    amount-staked: uint,
    stake-start-block: uint,
    last-reward-block: uint,
    accumulated-rewards: uint,
    lock-duration: uint
  }
)

(define-map redemption-history
  { redemption-id: uint }
  {
    redeemer: principal,
    amount-burned: uint,
    redemption-type: (string-ascii 50),
    redemption-value: uint,
    redeemed-at: uint,
    fulfilled: bool
  }
)

(define-map reward-milestones
  { milestone-id: uint }
  {
    recycling-threshold: uint,
    bonus-multiplier: uint,
    description: (string-ascii 200),
    is-active: bool
  }
)

;; Data variables
(define-data-var total-supply uint u0)
(define-data-var total-staked uint u0)
(define-data-var next-redemption-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var staking-reward-rate uint u100) ;; Reward per block per staked token
(define-data-var staking-enabled bool true)
(define-data-var min-stake-amount uint u1000000) ;; 1 RCFI minimum stake
(define-data-var base-lock-duration uint u1008) ;; ~1 week in blocks
(define-data-var reward-pool uint u0)
(define-data-var authorized-minter principal CONTRACT-OWNER)

;; SIP-010 Read-only functions

(define-read-only (get-name)
  (ok TOKEN-NAME)
)

(define-read-only (get-symbol)
  (ok TOKEN-SYMBOL)
)

(define-read-only (get-decimals)
  (ok TOKEN-DECIMALS)
)

(define-read-only (get-balance (account principal))
  (ok (default-to u0 (get balance (map-get? token-balances { owner: account }))))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-token-uri (token-id uint))
  (ok none)
)

;; Additional read-only functions

(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0 (get allowance (map-get? token-allowances { owner: owner, spender: spender }))))
)

(define-read-only (get-staking-position (staker principal))
  (map-get? staking-positions { staker: staker })
)

(define-read-only (get-redemption-record (redemption-id uint))
  (map-get? redemption-history { redemption-id: redemption-id })
)

(define-read-only (get-reward-milestone (milestone-id uint))
  (map-get? reward-milestones { milestone-id: milestone-id })
)

(define-read-only (calculate-staking-rewards (staker principal))
  (match (map-get? staking-positions { staker: staker })
    position-data
    (let
      (
        (blocks-staked (- stacks-block-height (get last-reward-block position-data)))
        (staked-amount (get amount-staked position-data))
        (reward-rate (var-get staking-reward-rate))
      )
      (ok (* blocks-staked staked-amount reward-rate))
    )
    (ok u0)
  )
)

(define-read-only (get-total-staked)
  (var-get total-staked)
)

(define-read-only (get-reward-pool)
  (var-get reward-pool)
)

(define-read-only (is-staking-enabled)
  (var-get staking-enabled)
)

;; Helper functions

(define-private (get-balance-uint (account principal))
  (default-to u0 (get balance (map-get? token-balances { owner: account })))
)

(define-private (get-allowance-uint (owner principal) (spender principal))
  (default-to u0 (get allowance (map-get? token-allowances { owner: owner, spender: spender })))
)

;; Administrative functions

(define-public (set-authorized-minter (new-minter principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set authorized-minter new-minter)
    (ok true)
  )
)

(define-public (set-staking-reward-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> new-rate u0) ERR-INVALID-REWARD-RATE)
    (var-set staking-reward-rate new-rate)
    (ok true)
  )
)

(define-public (toggle-staking (enabled bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set staking-enabled enabled)
    (ok true)
  )
)

(define-public (add-to-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

(define-public (create-reward-milestone
  (recycling-threshold uint)
  (bonus-multiplier uint)
  (description (string-ascii 200))
)
  (let
    (
      (milestone-id (var-get next-milestone-id))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> recycling-threshold u0) ERR-INVALID-AMOUNT)
    (asserts! (> bonus-multiplier u0) ERR-INVALID-AMOUNT)
    
    (map-set reward-milestones
      { milestone-id: milestone-id }
      {
        recycling-threshold: recycling-threshold,
        bonus-multiplier: bonus-multiplier,
        description: description,
        is-active: true
      }
    )
    (var-set next-milestone-id (+ milestone-id u1))
    (ok milestone-id)
  )
)

;; Token functions

(define-public (mint-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get authorized-minter)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Update recipient balance
    (map-set token-balances
      { owner: recipient }
      { balance: (+ (get-balance-uint recipient) amount) }
    )
    
    ;; Update total supply
    (var-set total-supply (+ (var-get total-supply) amount))
    
    ;; Print mint event
    (print {
      type: "mint",
      recipient: recipient,
      amount: amount
    })
    
    (ok true)
  )
)

(define-public (transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34))))
  (begin
    (asserts! (or (is-eq tx-sender from) (>= (get-allowance-uint from tx-sender) amount)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get-balance-uint from) amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (not (is-eq from to)) ERR-INVALID-RECIPIENT)
    
    ;; Update balances
    (map-set token-balances
      { owner: from }
      { balance: (- (get-balance-uint from) amount) }
    )
    
    (map-set token-balances
      { owner: to }
      { balance: (+ (get-balance-uint to) amount) }
    )
    
    ;; Update allowance if spending on behalf
    (if (not (is-eq tx-sender from))
      (map-set token-allowances
        { owner: from, spender: tx-sender }
        { allowance: (- (get-allowance-uint from tx-sender) amount) }
      )
      true
    )
    
    ;; Print transfer event
    (print {
      type: "transfer",
      from: from,
      to: to,
      amount: amount,
      memo: memo
    })
    
    (ok true)
  )
)

(define-public (approve (spender principal) (amount uint))
  (begin
    (asserts! (not (is-eq tx-sender spender)) ERR-INVALID-RECIPIENT)
    
    (map-set token-allowances
      { owner: tx-sender, spender: spender }
      { allowance: amount }
    )
    
    (print {
      type: "approve",
      owner: tx-sender,
      spender: spender,
      amount: amount
    })
    
    (ok true)
  )
)

;; Staking functions

(define-public (stake-tokens (amount uint) (lock-duration uint))
  (let
    (
      (staker tx-sender)
      (current-balance (get-balance-uint staker))
    )
    (asserts! (var-get staking-enabled) ERR-UNAUTHORIZED)
    (asserts! (>= amount (var-get min-stake-amount)) ERR-INVALID-AMOUNT)
    (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-none (map-get? staking-positions { staker: staker })) ERR-ALREADY-STAKED)
    (asserts! (>= lock-duration (var-get base-lock-duration)) ERR-INVALID-AMOUNT)
    
    ;; Transfer tokens from balance to staking
    (map-set token-balances
      { owner: staker }
      { balance: (- current-balance amount) }
    )
    
    ;; Create staking position
    (map-set staking-positions
      { staker: staker }
      {
        amount-staked: amount,
        stake-start-block: stacks-block-height,
        last-reward-block: stacks-block-height,
        accumulated-rewards: u0,
        lock-duration: lock-duration
      }
    )
    
    ;; Update total staked
    (var-set total-staked (+ (var-get total-staked) amount))
    
    (print {
      type: "stake",
      staker: staker,
      amount: amount,
      lock-duration: lock-duration
    })
    
    (ok true)
  )
)

(define-public (claim-staking-rewards)
  (match (map-get? staking-positions { staker: tx-sender })
    position-data
    (let
      (
        (pending-rewards (unwrap-panic (calculate-staking-rewards tx-sender)))
        (total-rewards (+ (get accumulated-rewards position-data) pending-rewards))
      )
      (asserts! (> total-rewards u0) ERR-INVALID-AMOUNT)
      (asserts! (>= (var-get reward-pool) total-rewards) ERR-REWARD-POOL-EMPTY)
      
      ;; Update staking position
      (map-set staking-positions
        { staker: tx-sender }
        (merge position-data 
          {
            last-reward-block: stacks-block-height,
            accumulated-rewards: u0
          }
        )
      )
      
      ;; Transfer rewards to user balance
      (map-set token-balances
        { owner: tx-sender }
        { balance: (+ (get-balance-uint tx-sender) total-rewards) }
      )
      
      ;; Update reward pool
      (var-set reward-pool (- (var-get reward-pool) total-rewards))
      
      (print {
        type: "claim-rewards",
        staker: tx-sender,
        amount: total-rewards
      })
      
      (ok total-rewards)
    )
    ERR-NOT-STAKED
  )
)

(define-public (unstake-tokens)
  (match (map-get? staking-positions { staker: tx-sender })
    position-data
    (let
      (
        (staked-amount (get amount-staked position-data))
        (lock-end-block (+ (get stake-start-block position-data) (get lock-duration position-data)))
      )
      (asserts! (>= stacks-block-height lock-end-block) ERR-LOCK-PERIOD-ACTIVE)
      
      ;; Return staked tokens to balance
      (map-set token-balances
        { owner: tx-sender }
        { balance: (+ (get-balance-uint tx-sender) staked-amount) }
      )
      
      ;; Remove staking position
      (map-delete staking-positions { staker: tx-sender })
      
      ;; Update total staked
      (var-set total-staked (- (var-get total-staked) staked-amount))
      
      (print {
        type: "unstake",
        staker: tx-sender,
        amount: staked-amount
      })
      
      (ok staked-amount)
    )
    ERR-NOT-STAKED
  )
)

;; Redemption functions

(define-public (redeem-tokens 
  (amount uint)
  (redemption-type (string-ascii 50))
  (redemption-value uint)
)
  (let
    (
      (redemption-id (var-get next-redemption-id))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get-balance-uint tx-sender) amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> redemption-value u0) ERR-INVALID-AMOUNT)
    
    ;; Burn tokens from user balance
    (map-set token-balances
      { owner: tx-sender }
      { balance: (- (get-balance-uint tx-sender) amount) }
    )
    
    ;; Update total supply
    (var-set total-supply (- (var-get total-supply) amount))
    
    ;; Record redemption
    (map-set redemption-history
      { redemption-id: redemption-id }
      {
        redeemer: tx-sender,
        amount-burned: amount,
        redemption-type: redemption-type,
        redemption-value: redemption-value,
        redeemed-at: stacks-block-height,
        fulfilled: false
      }
    )
    
    (var-set next-redemption-id (+ redemption-id u1))
    
    (print {
      type: "redeem",
      redeemer: tx-sender,
      amount: amount,
      redemption-type: redemption-type,
      redemption-id: redemption-id
    })
    
    (ok redemption-id)
  )
)


