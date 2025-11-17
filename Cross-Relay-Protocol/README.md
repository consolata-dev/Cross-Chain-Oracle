# Cross-Relay Oracle

A decentralized cross-chain oracle aggregation protocol for the Stacks blockchain that enables secure, reliable price feed data across multiple blockchain networks.

Version: 1.0.5

## Overview

Cross-Relay Oracle is a decentralized oracle network that aggregates price data from multiple oracle providers across different blockchain networks. The protocol implements a stake-based reputation system, slashing mechanisms, and governance features to ensure data accuracy and reliability.

## Key Features

### Oracle Network Management
- Stake-based registration system with minimum stake requirements
- Reputation scoring system that rewards accurate submissions
- Slashing mechanism for inaccurate or malicious data submissions
- Withdrawal lock period for security

### Cross-Chain Price Feeds
- Support for multiple blockchain networks through chain registry
- Asset registry for managing supported price feeds
- Round-based price aggregation from multiple oracle sources
- Confidence scoring for submitted data
- Data staleness validation

### Governance System
- Proposal creation and voting mechanism
- Stake-weighted voting power
- Timelock period for proposal execution
- Parameter adjustment through governance

### Security Features
- Emergency pause functionality
- Input validation and assertion checks
- Slashing for outlier submissions
- Withdrawal lock periods

## Architecture

### Core Components

**Oracle Management**
- Registration requires minimum stake of 1,000,000 units
- Oracles maintain reputation scores (0-100)
- Active status required for price submissions
- Reward distribution based on accuracy

**Price Feed Aggregation**
- Minimum 3 oracle submissions required per round
- Simple average calculation for price consensus
- Confidence scoring across submissions
- Maximum age validation (144 blocks default)

**Reputation System**
- Starting reputation: 50
- Accurate submission: +1 (max 100)
- Inaccurate submission: -2
- Slashing applied for outliers exceeding 20% deviation

## Constants and Parameters

### Stake and Requirements
- `minimum-stake`: 1,000,000
- `minimum-oracles`: 3
- `minimum-confidence`: 80

### Time Periods
- `maximum-age-blocks`: 144
- `withdrawal-lock-period`: 1,440 blocks
- `proposal-voting-period`: 1,008 blocks
- `timelock-period`: 288 blocks

### Economic Parameters
- `base-reward`: 100,000
- `slashing-percentage`: 10%
- `protocol-fee`: 1,000

### Limits
- `max-confirmations`: 1,000
- `max-deviation-limit`: 100%
- `max-proposal-value`: 1,000,000,000

## Usage Guide

### For Oracle Operators

**1. Register as an Oracle**
```clarity
(contract-call? .cross-relay-oracle register-oracle u1000000)
```

**2. Add Additional Stake**
```clarity
(contract-call? .cross-relay-oracle add-stake u500000)
```

**3. Submit Price Data**
```clarity
(contract-call? .cross-relay-oracle submit-price-data 
    u1              ;; chain-id
    "BTC-USD"       ;; asset
    u45000000000    ;; price
    u95             ;; confidence
    u1234567890)    ;; timestamp
```

**4. Claim Accumulated Rewards**
```clarity
(contract-call? .cross-relay-oracle claim-rewards)
```

**5. Initiate Withdrawal**
```clarity
(contract-call? .cross-relay-oracle initiate-withdrawal)
```

**6. Complete Withdrawal (after lock period)**
```clarity
(contract-call? .cross-relay-oracle withdraw-stake)
```

### For Data Consumers

**1. Get Latest Price**
```clarity
(contract-call? .cross-relay-oracle get-latest-price u1 "BTC-USD")
```

**2. Get Price with Validation**
```clarity
(contract-call? .cross-relay-oracle get-price-with-validation 
    u1          ;; chain-id
    "BTC-USD"   ;; asset
    u144        ;; max-age
    u80)        ;; min-confidence
```

**3. Get Oracle Information**
```clarity
(contract-call? .cross-relay-oracle get-oracle-info 'SP...)
```

**4. Get Price History**
```clarity
(contract-call? .cross-relay-oracle get-price-history u1 "BTC-USD" u5)
```

### For Governance Participants

**1. Create a Proposal**
```clarity
(contract-call? .cross-relay-oracle create-proposal 
    "parameter"         ;; proposal-type
    "minimum-stake"     ;; parameter
    u2000000)           ;; new-value
```

**2. Vote on Proposal**
```clarity
(contract-call? .cross-relay-oracle vote-on-proposal u1 true)
```

**3. Execute Proposal (contract owner only)**
```clarity
(contract-call? .cross-relay-oracle execute-proposal u1)
```

### For Contract Owner

**1. Register Supported Chain**
```clarity
(contract-call? .cross-relay-oracle register-chain 
    u1              ;; chain-id
    "ethereum"      ;; name
    u12)            ;; min-confirmations
```

**2. Register Supported Asset**
```clarity
(contract-call? .cross-relay-oracle register-asset 
    "BTC-USD"   ;; asset
    u3          ;; min-submissions
    u20)        ;; max-deviation
```

**3. Toggle Chain Status**
```clarity
(contract-call? .cross-relay-oracle toggle-chain u1 false)
```

**4. Toggle Asset Status**
```clarity
(contract-call? .cross-relay-oracle toggle-asset "BTC-USD" false)
```

**5. Emergency Controls**
```clarity
(contract-call? .cross-relay-oracle pause-contract)
(contract-call? .cross-relay-oracle unpause-contract)
```

## Data Structures

### Oracle Record
```clarity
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
```

### Price Feed Record
```clarity
{
    price: uint,
    timestamp: uint,
    block-height: uint,
    submissions-count: uint,
    finalized: bool,
    confidence: uint
}
```

### Governance Proposal
```clarity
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
```

## Error Codes

| Code | Error | Description |
|------|-------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller not authorized for this operation |
| u101 | ERR-ALREADY-REGISTERED | Oracle already registered |
| u102 | ERR-NOT-REGISTERED | Oracle not registered |
| u103 | ERR-INSUFFICIENT-STAKE | Stake amount below minimum |
| u104 | ERR-INVALID-PRICE | Invalid price value |
| u105 | ERR-INVALID-CONFIDENCE | Confidence score out of range |
| u106 | ERR-STALE-DATA | Data exceeds maximum age |
| u107 | ERR-INSUFFICIENT-SUBMISSIONS | Not enough oracle submissions |
| u108 | ERR-ALREADY-SUBMITTED | Oracle already submitted for this round |
| u109 | ERR-INVALID-CHAIN | Chain not registered or inactive |
| u110 | ERR-PAUSED | Contract is paused |
| u111 | ERR-INVALID-PARAMETERS | Invalid function parameters |
| u112 | ERR-NO-DATA-AVAILABLE | No price data available |
| u113 | ERR-SLASHING-FAILED | Slashing operation failed |
| u114 | ERR-WITHDRAWAL-LOCKED | Withdrawal still locked |
| u115 | ERR-INVALID-ASSET | Asset not registered or inactive |
| u116 | ERR-PROPOSAL-NOT-FOUND | Proposal does not exist |
| u117 | ERR-VOTING-CLOSED | Voting period has ended |
| u118 | ERR-ALREADY-VOTED | Voter already voted on proposal |
| u119 | ERR-PROPOSAL-NOT-EXECUTED | Proposal execution error |
| u120 | ERR-TIMELOCK-ACTIVE | Timelock period not elapsed |