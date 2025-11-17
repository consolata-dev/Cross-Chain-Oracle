;; Cross-Relay Oracle - Decentralized Cross-Chain Oracle Aggregation Protocol
;; Version: 1.0.5

;; Constants
(define-constant contract-owner tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-REGISTERED (err u101))
(define-constant ERR-NOT-REGISTERED (err u102))
(define-constant ERR-INSUFFICIENT-STAKE (err u103))
(define-constant ERR-INVALID-PRICE (err u104))
(define-constant ERR-INVALID-CONFIDENCE (err u105))
(define-constant ERR-STALE-DATA (err u106))
(define-constant ERR-INSUFFICIENT-SUBMISSIONS (err u107))
(define-constant ERR-ALREADY-SUBMITTED (err u108))
(define-constant ERR-INVALID-CHAIN (err u109))
(define-constant ERR-PAUSED (err u110))
(define-constant ERR-INVALID-PARAMETERS (err u111))
(define-constant ERR-NO-DATA-AVAILABLE (err u112))
(define-constant ERR-SLASHING-FAILED (err u113))
(define-constant ERR-WITHDRAWAL-LOCKED (err u114))
(define-constant ERR-INVALID-ASSET (err u115))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u116))
(define-constant ERR-VOTING-CLOSED (err u117))
(define-constant ERR-ALREADY-VOTED (err u118))
(define-constant ERR-PROPOSAL-NOT-EXECUTED (err u119))
(define-constant ERR-TIMELOCK-ACTIVE (err u120))

(define-constant minimum-stake u1000000)
(define-constant minimum-oracles u3)
(define-constant maximum-age-blocks u144)
(define-constant minimum-confidence u80)
(define-constant slashing-percentage u10)
(define-constant withdrawal-lock-period u1440)
(define-constant base-reward u100000)
(define-constant proposal-voting-period u1008)
(define-constant timelock-period u288)
(define-constant max-confirmations u1000)
(define-constant max-deviation-limit u100)
(define-constant max-proposal-value u1000000000)

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-staked uint u0)
(define-data-var oracle-count uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var protocol-fee uint u1000)
(define-data-var proposal-counter uint u0)
(define-data-var temp-chain-id uint u0)
(define-data-var temp-asset (string-ascii 32) "")
(define-data-var temp-round uint u0)

;; Data Maps
(define-map oracles
    principal
    {
        stake: uint,
        reputation-score: uint,
        total-submissions: uint,
        accurate-submissions: uint,
        registered-at: uint,
        is-active: bool,
        last-submission: uint,
        pending-rewards: uint,
        unlock-height: uint
    }
)

(define-map price-feeds
    {chain-id: uint, asset: (string-ascii 32), round: uint}
    {
        price: uint,
        timestamp: uint,
        block-height: uint,
        submissions-count: uint,
        finalized: bool,
        confidence: uint
    }
)

(define-map oracle-submissions
    {chain-id: uint, asset: (string-ascii 32), round: uint, oracle: principal}
    {
        price: uint,
        timestamp: uint,
        confidence: uint,
        submitted-at: uint
    }
)

(define-map submission-tracking
    {chain-id: uint, asset: (string-ascii 32), round: uint}
    (list 50 principal)
)

(define-map current-round
    {chain-id: uint, asset: (string-ascii 32)}
    uint
)

(define-map chain-registry
    uint
    {
        name: (string-ascii 32),
        active: bool,
        min-confirmations: uint
    }
)

(define-map asset-registry
    (string-ascii 32)
    {
        active: bool,
        min-submissions: uint,
        max-deviation: uint
    }
)

(define-map governance-proposals
    uint
    {
        proposer: principal,
        proposal-type: (string-ascii 32),
        parameter: (string-ascii 32),
        new-value: uint,
        votes-for: uint,
        votes-against: uint,
        created-at: uint,
        voting-ends: uint,
        executed: bool,
        execution-time: uint
    }
)

(define-map votes
    {proposal-id: uint, voter: principal}
    {vote: bool, weight: uint}
)

;; Private Helper Functions
(define-private (min (a uint) (b uint))
    (if (< a b) a b)
)

(define-private (max (a uint) (b uint))
    (if (> a b) a b)
)

(define-private (is-outlier (price uint) (median uint) (max-deviation uint))
    (let (
        (deviation (if (> price median) (- price median) (- median price)))
        (deviation-percentage (if (> median u0) (/ (* deviation u100) median) u0))
    )
    (> deviation-percentage max-deviation))
)

(define-private (slash-oracle (oracle principal) (amount uint))
    (match (map-get? oracles oracle)
        oracle-data
            (let (
                (current-stake (get stake oracle-data))
                (slash-amount (min amount current-stake))
            )
            (begin
                (map-set oracles oracle 
                    (merge oracle-data {
                        stake: (- current-stake slash-amount),
                        reputation-score: (if (>= (get reputation-score oracle-data) u10) 
                            (- (get reputation-score oracle-data) u10) u0)
                    })
                )
                (var-set total-staked (- (var-get total-staked) slash-amount))
                true
            ))
        false
    )
)

(define-private (update-reputation (oracle principal) (accurate bool))
    (match (map-get? oracles oracle)
        oracle-data
            (let (
                (current-score (get reputation-score oracle-data))
                (new-score (if accurate 
                    (if (< current-score u100) (+ current-score u1) current-score)
                    (if (> current-score u0) (- current-score u2) u0)
                ))
            )
            (begin
                (map-set oracles oracle (merge oracle-data {reputation-score: new-score}))
                true
            ))
        false
    )
)

(define-private (distribute-rewards (oracle principal) (reward uint))
    (match (map-get? oracles oracle)
        oracle-data
            (begin
                (map-set oracles oracle 
                    (merge oracle-data {
                        pending-rewards: (+ (get pending-rewards oracle-data) reward)
                    })
                )
                true
            )
        false
    )
)

(define-private (validate-oracle (oracle principal))
    (match (map-get? oracles oracle)
        oracle-data (and (get is-active oracle-data) (>= (get stake oracle-data) minimum-stake))
        false
    )
)

(define-private (validate-chain (target-chain-id uint))
    (match (map-get? chain-registry target-chain-id)
        chain-data (get active chain-data)
        false
    )
)

(define-private (validate-asset (target-asset (string-ascii 32)))
    (match (map-get? asset-registry target-asset)
        asset-data (get active asset-data)
        false
    )
)

(define-private (calculate-simple-average (prices (list 50 uint)))
    (let (
        (sum (fold + prices u0))
        (count (len prices))
    )
    (if (> count u0)
        (/ sum count)
        u0
    ))
)

(define-private (calculate-average-confidence-from-list (confidences (list 50 uint)))
    (let (
        (total (fold + confidences u0))
        (count (len confidences))
    )
    (if (> count u0) (/ total count) u0))
)

(define-private (collect-prices-helper (oracle principal) (acc (list 50 uint)))
    (match (map-get? oracle-submissions {
        chain-id: (var-get temp-chain-id), 
        asset: (var-get temp-asset), 
        round: (var-get temp-round), 
        oracle: oracle
    })
        submission (unwrap-panic (as-max-len? (append acc (get price submission)) u50))
        acc
    )
)

(define-private (collect-confidences-helper (oracle principal) (acc (list 50 uint)))
    (match (map-get? oracle-submissions {
        chain-id: (var-get temp-chain-id), 
        asset: (var-get temp-asset), 
        round: (var-get temp-round), 
        oracle: oracle
    })
        submission (unwrap-panic (as-max-len? (append acc (get confidence submission)) u50))
        acc
    )
)

(define-private (process-single-submission (oracle principal) (context {chain: uint, asset: (string-ascii 32), round: uint, median: uint}))
    (match (map-get? oracle-submissions {
            chain-id: (get chain context), 
            asset: (get asset context), 
            round: (get round context), 
            oracle: oracle
        })
        data 
            (let (
                (is-accurate (not (is-outlier (get price data) (get median context) u20)))
                (reward (if is-accurate base-reward u0))
            )
            (begin
                (update-reputation oracle is-accurate)
                (if is-accurate
                    (distribute-rewards oracle reward)
                    (slash-oracle oracle (/ minimum-stake u10))
                )
                context
            ))
        context
    )
)

;; Public Functions - Oracle Management
(define-public (register-oracle (stake-amount uint))
    (let (
        (sender tx-sender)
    )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (is-none (map-get? oracles sender)) ERR-ALREADY-REGISTERED)
    (asserts! (>= stake-amount minimum-stake) ERR-INSUFFICIENT-STAKE)
    (try! (stx-transfer? stake-amount sender (as-contract tx-sender)))
    (map-set oracles sender {
        stake: stake-amount,
        reputation-score: u50,
        total-submissions: u0,
        accurate-submissions: u0,
        registered-at: stacks-block-height,
        is-active: true,
        last-submission: u0,
        pending-rewards: u0,
        unlock-height: u0
    })
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (var-set total-staked (+ (var-get total-staked) stake-amount))
    (ok true))
)

(define-public (add-stake (additional-stake uint))
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-REGISTERED))
    )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> additional-stake u0) ERR-INVALID-PARAMETERS)
    (try! (stx-transfer? additional-stake sender (as-contract tx-sender)))
    (map-set oracles sender (merge oracle-data {
        stake: (+ (get stake oracle-data) additional-stake)
    }))
    (var-set total-staked (+ (var-get total-staked) additional-stake))
    (ok true))
)

(define-public (initiate-withdrawal)
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-REGISTERED))
    )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (map-set oracles sender (merge oracle-data {
        is-active: false,
        unlock-height: (+ stacks-block-height withdrawal-lock-period)
    }))
    (ok true))
)

(define-public (withdraw-stake)
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-REGISTERED))
        (stake-amount (get stake oracle-data))
        (unlock-height (get unlock-height oracle-data))
    )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> unlock-height u0) ERR-WITHDRAWAL-LOCKED)
    (asserts! (>= stacks-block-height unlock-height) ERR-WITHDRAWAL-LOCKED)
    (try! (as-contract (stx-transfer? stake-amount tx-sender sender)))
    (map-delete oracles sender)
    (var-set oracle-count (- (var-get oracle-count) u1))
    (var-set total-staked (- (var-get total-staked) stake-amount))
    (ok stake-amount))
)

;; Public Functions - Price Submission
(define-public (submit-price-data 
    (target-chain-id uint) 
    (target-asset (string-ascii 32)) 
    (submitted-price uint) 
    (submitted-confidence uint) 
    (submitted-timestamp uint))
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-REGISTERED))
        (round (default-to u0 (map-get? current-round {chain-id: target-chain-id, asset: target-asset})))
        (new-round (+ round u1))
        (submission-key {chain-id: target-chain-id, asset: target-asset, round: new-round, oracle: sender})
        (feed-key {chain-id: target-chain-id, asset: target-asset, round: new-round})
        (submitters (default-to (list) (map-get? submission-tracking {chain-id: target-chain-id, asset: target-asset, round: new-round})))
    )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (get is-active oracle-data) ERR-NOT-AUTHORIZED)
    (asserts! (validate-chain target-chain-id) ERR-INVALID-CHAIN)
    (asserts! (validate-asset target-asset) ERR-INVALID-ASSET)
    (asserts! (> submitted-price u0) ERR-INVALID-PRICE)
    (asserts! (and (>= submitted-confidence u0) (<= submitted-confidence u100)) ERR-INVALID-CONFIDENCE)
    (asserts! (is-none (map-get? oracle-submissions submission-key)) ERR-ALREADY-SUBMITTED)
    (asserts! (> submitted-timestamp u0) ERR-INVALID-PARAMETERS)
    (map-set oracle-submissions submission-key {
        price: submitted-price,
        timestamp: submitted-timestamp,
        confidence: submitted-confidence,
        submitted-at: stacks-block-height
    })
    (map-set submission-tracking {chain-id: target-chain-id, asset: target-asset, round: new-round}
        (unwrap-panic (as-max-len? (append submitters sender) u50)))
    (let (
        (current-feed (default-to 
            {price: u0, timestamp: u0, block-height: u0, submissions-count: u0, finalized: false, confidence: u0}
            (map-get? price-feeds feed-key)))
        (new-count (+ (get submissions-count current-feed) u1))
    )
    (map-set price-feeds feed-key (merge current-feed {submissions-count: new-count}))
    (map-set oracles sender (merge oracle-data {
        total-submissions: (+ (get total-submissions oracle-data) u1),
        last-submission: stacks-block-height
    }))
    (if (>= new-count minimum-oracles)
        (finalize-price-feed target-chain-id target-asset new-round)
        (ok u0)
    )))
)

(define-public (finalize-price-feed (target-chain-id uint) (target-asset (string-ascii 32)) (target-round uint))
    (let (
        (feed-key {chain-id: target-chain-id, asset: target-asset, round: target-round})
        (feed-data (unwrap! (map-get? price-feeds feed-key) ERR-NO-DATA-AVAILABLE))
        (submitters (unwrap! (map-get? submission-tracking {chain-id: target-chain-id, asset: target-asset, round: target-round}) ERR-NO-DATA-AVAILABLE))
    )
    (asserts! (not (get finalized feed-data)) ERR-INVALID-PARAMETERS)
    (asserts! (>= (get submissions-count feed-data) minimum-oracles) ERR-INSUFFICIENT-SUBMISSIONS)
    (asserts! (validate-chain target-chain-id) ERR-INVALID-CHAIN)
    (asserts! (validate-asset target-asset) ERR-INVALID-ASSET)
    (asserts! (> target-round u0) ERR-INVALID-PARAMETERS)
    (var-set temp-chain-id target-chain-id)
    (var-set temp-asset target-asset)
    (var-set temp-round target-round)
    (let (
        (prices (fold collect-prices-helper submitters (list)))
        (confidences (fold collect-confidences-helper submitters (list)))
        (average-price (calculate-simple-average prices))
        (avg-confidence (calculate-average-confidence-from-list confidences))
    )
    (map-set price-feeds feed-key (merge feed-data {
        price: average-price,
        timestamp: stacks-block-height,
        block-height: stacks-block-height,
        finalized: true,
        confidence: avg-confidence
    }))
    (map-set current-round {chain-id: target-chain-id, asset: target-asset} target-round)
    (fold process-single-submission submitters {chain: target-chain-id, asset: target-asset, round: target-round, median: average-price})
    (ok average-price)))
)

;; Public Functions - Data Consumption
(define-read-only (get-latest-price (target-chain-id uint) (target-asset (string-ascii 32)))
    (let (
        (round (default-to u0 (map-get? current-round {chain-id: target-chain-id, asset: target-asset})))
        (feed-data (map-get? price-feeds {chain-id: target-chain-id, asset: target-asset, round: round}))
    )
    (ok feed-data))
)

(define-read-only (get-price-with-validation 
    (target-chain-id uint) 
    (target-asset (string-ascii 32)) 
    (max-age uint) 
    (min-confidence-threshold uint))
    (let (
        (round (default-to u0 (map-get? current-round {chain-id: target-chain-id, asset: target-asset})))
        (feed-data (unwrap! (map-get? price-feeds {chain-id: target-chain-id, asset: target-asset, round: round}) ERR-NO-DATA-AVAILABLE))
    )
    (asserts! (get finalized feed-data) ERR-NO-DATA-AVAILABLE)
    (asserts! (<= (- stacks-block-height (get block-height feed-data)) max-age) ERR-STALE-DATA)
    (asserts! (>= (get confidence feed-data) min-confidence-threshold) ERR-INVALID-CONFIDENCE)
    (ok feed-data))
)

(define-read-only (get-oracle-info (oracle principal))
    (ok (map-get? oracles oracle))
)

(define-read-only (get-price-history (target-chain-id uint) (target-asset (string-ascii 32)) (target-round uint))
    (ok (map-get? price-feeds {chain-id: target-chain-id, asset: target-asset, round: target-round}))
)

;; Public Functions - Governance
(define-public (create-proposal 
    (prop-type (string-ascii 32))
    (prop-parameter (string-ascii 32))
    (prop-value uint))
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-AUTHORIZED))
        (proposal-id (+ (var-get proposal-counter) u1))
        (validated-value (begin
            (asserts! (<= prop-value max-proposal-value) ERR-INVALID-PARAMETERS)
            prop-value
        ))
    )
    (asserts! (>= (get stake oracle-data) minimum-stake) ERR-NOT-AUTHORIZED)
    (asserts! (> (len prop-type) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len prop-parameter) u0) ERR-INVALID-PARAMETERS)
    (map-set governance-proposals proposal-id {
        proposer: sender,
        proposal-type: prop-type,
        parameter: prop-parameter,
        new-value: validated-value,
        votes-for: u0,
        votes-against: u0,
        created-at: stacks-block-height,
        voting-ends: (+ stacks-block-height proposal-voting-period),
        executed: false,
        execution-time: u0
    })
    (var-set proposal-counter proposal-id)
    (ok proposal-id))
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-AUTHORIZED))
        (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
        (vote-weight (get stake oracle-data))
    )
    (asserts! (< stacks-block-height (get voting-ends proposal)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? votes {proposal-id: proposal-id, voter: sender})) ERR-ALREADY-VOTED)
    (map-set votes {proposal-id: proposal-id, voter: sender} {vote: vote-for, weight: vote-weight})
    (map-set governance-proposals proposal-id (merge proposal {
        votes-for: (if vote-for (+ (get votes-for proposal) vote-weight) (get votes-for proposal)),
        votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) vote-weight))
    }))
    (ok true))
)

(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get voting-ends proposal)) ERR-VOTING-CLOSED)
    (asserts! (not (get executed proposal)) ERR-PROPOSAL-NOT-EXECUTED)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR-INVALID-PARAMETERS)
    (asserts! (>= stacks-block-height (+ (get voting-ends proposal) timelock-period)) ERR-TIMELOCK-ACTIVE)
    (map-set governance-proposals proposal-id (merge proposal {
        executed: true,
        execution-time: stacks-block-height
    }))
    (ok true))
)

;; Public Functions - Registry Management
(define-public (register-chain (target-chain-id uint) (chain-name (string-ascii 32)) (min-conf uint))
    (let (
        (validated-conf (begin
            (asserts! (<= min-conf max-confirmations) ERR-INVALID-PARAMETERS)
            min-conf
        ))
    )
    (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> target-chain-id u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len chain-name) u0) ERR-INVALID-PARAMETERS)
    (map-set chain-registry target-chain-id {
        name: chain-name,
        active: true,
        min-confirmations: validated-conf
    })
    (ok true))
)

(define-public (register-asset (target-asset (string-ascii 32)) (min-subs uint) (max-dev uint))
    (let (
        (validated-dev (begin
            (asserts! (<= max-dev max-deviation-limit) ERR-INVALID-PARAMETERS)
            max-dev
        ))
    )
    (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len target-asset) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> min-subs u0) ERR-INVALID-PARAMETERS)
    (map-set asset-registry target-asset {
        active: true,
        min-submissions: min-subs,
        max-deviation: validated-dev
    })
    (ok true))
)

(define-public (toggle-chain (target-chain-id uint) (is-active bool))
    (let (
        (chain-data (unwrap! (map-get? chain-registry target-chain-id) ERR-INVALID-CHAIN))
    )
    (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> target-chain-id u0) ERR-INVALID-PARAMETERS)
    (map-set chain-registry target-chain-id (merge chain-data {active: is-active}))
    (ok true))
)

(define-public (toggle-asset (target-asset (string-ascii 32)) (is-active bool))
    (let (
        (asset-data (unwrap! (map-get? asset-registry target-asset) ERR-INVALID-ASSET))
    )
    (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len target-asset) u0) ERR-INVALID-PARAMETERS)
    (map-set asset-registry target-asset (merge asset-data {active: is-active}))
    (ok true))
)

;; Public Functions - Emergency Controls
(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
        (var-set contract-paused true)
        (ok true))
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender contract-owner) ERR-NOT-AUTHORIZED)
        (var-set contract-paused false)
        (ok true))
)

(define-public (claim-rewards)
    (let (
        (sender tx-sender)
        (oracle-data (unwrap! (map-get? oracles sender) ERR-NOT-REGISTERED))
        (rewards (get pending-rewards oracle-data))
    )
    (asserts! (> rewards u0) ERR-INVALID-PARAMETERS)
    (try! (as-contract (stx-transfer? rewards tx-sender sender)))
    (map-set oracles sender (merge oracle-data {pending-rewards: u0}))
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) rewards))
    (ok rewards))
)

;; Read-Only Functions - Statistics
(define-read-only (get-protocol-stats)
    (ok {
        total-staked: (var-get total-staked),
        oracle-count: (var-get oracle-count),
        total-rewards-distributed: (var-get total-rewards-distributed),
        contract-paused: (var-get contract-paused),
        protocol-fee: (var-get protocol-fee)
    })
)

(define-read-only (get-chain-info (target-chain-id uint))
    (ok (map-get? chain-registry target-chain-id))
)

(define-read-only (get-asset-info (target-asset (string-ascii 32)))
    (ok (map-get? asset-registry target-asset))
)

(define-read-only (get-proposal (proposal-id uint))
    (ok (map-get? governance-proposals proposal-id))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (ok (map-get? votes {proposal-id: proposal-id, voter: voter}))
)