# MentorSig

MentorSig is a Clarity smart contract deployed on the Stacks blockchain that evaluates blockchain educator effectiveness through a structured, on-chain framework. It measures educator performance across three pillars: learner outcomes, curriculum rigor, and knowledge-transfer quality. All data — registrations, enrollments, progress, reviews, and composite scores — is stored transparently on-chain.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Scoring Model](#scoring-model)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Educator Functions](#educator-functions)
  - [Learner Functions](#learner-functions)
  - [Course Management](#course-management)
  - [Enrollment and Progress](#enrollment-and-progress)
  - [Review Submission](#review-submission)
  - [Read-Only Functions](#read-only-functions)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Contract Constants](#contract-constants)

---

## Features

- Educator registration and profile management with on-chain bios and activity status
- Course creation with configurable difficulty levels and modular structure
- Structured learner enrollment with self-action prevention (educators cannot enroll in their own courses)
- Module-level progress tracking that gates course completion
- Post-completion review system that captures outcome scores and knowledge-transfer scores
- Curriculum rigor auditing by owner-approved auditors
- Weighted composite scoring for each educator, recalculated automatically on every review
- Owner-controlled review verification to flag trusted reviews
- Platform-wide statistics aggregated in a single read-only call
- Completion rate metrics per course and per educator

---

## Architecture Overview

The contract maintains five primary data maps and one auditor registry:

| Map | Key | Description |
|---|---|---|
| `educators` | `educator-id` | Educator profiles, aggregate score accumulators, and composite scores |
| `principal-to-educator` | `principal` | Reverse lookup from Stacks principal to educator ID |
| `learners` | `learner-id` | Learner profiles and cumulative statistics |
| `principal-to-learner` | `principal` | Reverse lookup from Stacks principal to learner ID |
| `courses` | `course-id` | Course catalog including curriculum audit results |
| `enrollments` | `course-id, learner-id` | Per-learner progress, completion status, assessment scores, and review flags |
| `reviews` | `course-id, learner-id` | Individual learner reviews with scores and optional feedback |
| `auditors` | `principal` | Approved curriculum auditors and their active status |

Auto-incrementing data variables (`next-educator-id`, `next-course-id`, `next-learner-id`) generate unique IDs for each entity.

---

## Scoring Model

Each educator's effectiveness is represented by a single composite score between 0 and 100, derived from three weighted pillars:

| Pillar | Source | Weight |
|---|---|---|
| Learner Outcomes | Reviewer-submitted `outcome-score` | 40% |
| Curriculum Rigor | Auditor-assigned `curriculum-score` | 35% |
| Knowledge Transfer | Reviewer-submitted `knowledge-xfer-score` | 25% |

The composite is computed as:

```
composite = (avg_outcome * 40 + avg_curriculum * 35 + avg_xfer * 25) / 100
```

The score is recalculated and persisted every time a learner submits a review. A score is considered statistically reliable only after at least **3 reviews** have been submitted (`MIN-REVIEWS-FOR-RELIABILITY`).

---

## Error Codes

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the contract owner |
| `ERR-NOT-FOUND` | `u101` | Requested record does not exist |
| `ERR-ALREADY-EXISTS` | `u102` | Record already exists or course already completed |
| `ERR-UNAUTHORIZED` | `u103` | Caller lacks permission for this action |
| `ERR-INVALID-SCORE` | `u104` | Score is outside the 0-100 range |
| `ERR-ALREADY-REVIEWED` | `u105` | Learner has already submitted a review for this course |
| `ERR-NOT-ENROLLED` | `u106` | Learner is not enrolled in the specified course |
| `ERR-ALREADY-ENROLLED` | `u107` | Learner is already enrolled in the specified course |
| `ERR-COURSE-INACTIVE` | `u108` | Course or educator is inactive |
| `ERR-NOT-COMPLETED` | `u109` | Course must be completed before this action |
| `ERR-INVALID-PARAM` | `u110` | A parameter value is out of range or empty |
| `ERR-SELF-ACTION` | `u111` | An educator attempted to enroll in their own course |

---

## Contract Functions

### Admin Functions

#### `set-auditor`

```clarity
(define-public (set-auditor (auditor-principal principal) (active bool)))
```

Approves or revokes a curriculum auditor. Only the contract owner may call this function. Setting `active` to `true` grants auditing rights; `false` revokes them.

| Parameter | Type | Description |
|---|---|---|
| `auditor-principal` | `principal` | The Stacks address to approve or revoke |
| `active` | `bool` | `true` to approve, `false` to revoke |

Returns `(ok true)` on success.

---

#### `verify-review`

```clarity
(define-public (verify-review (course-id uint) (learner-id uint)))
```

Marks a submitted review as verified and trusted. Only the contract owner may call this. Verified reviews are flagged in the `reviews` map but are treated identically to unverified reviews in score computation.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the course the review belongs to |
| `learner-id` | `uint` | The ID of the learner who submitted the review |

Returns `(ok true)` on success, `ERR-NOT-FOUND` if no review exists.

---

#### `set-educator-active`

```clarity
(define-public (set-educator-active (educator-id uint) (active bool)))
```

Activates or deactivates an educator account. Only the contract owner may call this. Deactivated educators cannot have new courses enrolled in.

| Parameter | Type | Description |
|---|---|---|
| `educator-id` | `uint` | The numeric ID of the educator |
| `active` | `bool` | `true` to activate, `false` to deactivate |

Returns `(ok true)` on success, `ERR-NOT-FOUND` if the educator does not exist.

---

### Educator Functions

#### `register-educator`

```clarity
(define-public (register-educator (name (string-ascii 64)) (bio (string-ascii 256))))
```

Registers the transaction sender as an educator. Each principal may only register once. Returns the newly assigned educator ID.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Display name for the educator (non-empty) |
| `bio` | `string-ascii 256` | Short biography or credentials |

Returns `(ok uint)` with the new educator ID on success.

---

#### `update-educator-bio`

```clarity
(define-public (update-educator-bio (bio (string-ascii 256))))
```

Allows a registered educator to update their biography. The caller must already be registered as an educator.

| Parameter | Type | Description |
|---|---|---|
| `bio` | `string-ascii 256` | Updated biography text |

Returns `(ok true)` on success.

---

### Learner Functions

#### `register-learner`

```clarity
(define-public (register-learner (name (string-ascii 64))))
```

Registers the transaction sender as a learner. Each principal may only register once. Returns the newly assigned learner ID.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Display name for the learner (non-empty) |

Returns `(ok uint)` with the new learner ID on success.

---

### Course Management

#### `create-course`

```clarity
(define-public (create-course
  (title       (string-ascii 128))
  (description (string-ascii 512))
  (difficulty  (string-ascii 16))
  (module-count uint)))
```

Creates a new course in the catalog. The caller must be a registered and active educator. Module count must be between 1 and 20 (inclusive).

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 128` | Course title (non-empty) |
| `description` | `string-ascii 512` | Course description |
| `difficulty` | `string-ascii 16` | Difficulty label, e.g. `"beginner"`, `"advanced"` |
| `module-count` | `uint` | Number of modules in the course (1-20) |

Returns `(ok uint)` with the new course ID on success.

---

#### `set-course-active`

```clarity
(define-public (set-course-active (course-id uint) (active bool)))
```

Activates or deactivates a course. Only the educator who owns the course may call this function.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the course to update |
| `active` | `bool` | `true` to activate, `false` to deactivate |

Returns `(ok true)` on success.

---

#### `audit-curriculum`

```clarity
(define-public (audit-curriculum (course-id uint) (curriculum-score uint)))
```

Assigns a curriculum rigor score to a course after reviewing its materials. Callable by the contract owner or any approved auditor. The score must be in the 0-100 range. This score is incorporated into the educator's composite score the next time a learner submits a review.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the course being audited |
| `curriculum-score` | `uint` | Rigor score between 0 and 100 |

Returns `(ok true)` on success.

---

### Enrollment and Progress

#### `enroll`

```clarity
(define-public (enroll (course-id uint)))
```

Enrolls the calling learner in a course. The course must be active. A learner cannot enroll in the same course twice, and an educator cannot enroll in their own course.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the course to enroll in |

Returns `(ok uint)` with the learner's ID on success.

---

#### `update-progress`

```clarity
(define-public (update-progress (course-id uint) (modules-completed uint)))
```

Records how many modules the learner has completed. The value may only increase up to the course's total module count. Cannot be called after the course has already been marked complete.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the enrolled course |
| `modules-completed` | `uint` | Number of modules completed so far |

Returns `(ok true)` on success.

---

#### `complete-course`

```clarity
(define-public (complete-course (course-id uint) (assessment-score uint)))
```

Marks a course as complete for the calling learner. All modules must be completed (via `update-progress`) before this call succeeds. The learner submits their final assessment score (0-100) at the time of completion.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the course to complete |
| `assessment-score` | `uint` | Final assessment score between 0 and 100 |

Returns `(ok true)` on success.

---

### Review Submission

#### `submit-review`

```clarity
(define-public (submit-review
  (course-id            uint)
  (outcome-score        uint)
  (knowledge-xfer-score uint)
  (feedback             (string-ascii 512))))
```

Submits a learner effectiveness review for the educator of the specified course. The learner must have completed the course and must not have already submitted a review for it. Both scores must be in the 0-100 range.

Upon submission, the educator's score accumulators are updated and the composite score is recalculated immediately.

| Parameter | Type | Description |
|---|---|---|
| `course-id` | `uint` | The ID of the completed course |
| `outcome-score` | `uint` | Degree to which learning objectives were met (0-100) |
| `knowledge-xfer-score` | `uint` | Clarity and effectiveness of instruction (0-100) |
| `feedback` | `string-ascii 512` | Optional qualitative feedback |

Returns `(ok uint)` with the updated composite score on success.

---

### Read-Only Functions

#### `get-educator`

```clarity
(define-read-only (get-educator (educator-id uint)))
```

Returns the full educator record for the given ID, or `none` if not found.

---

#### `get-educator-by-principal`

```clarity
(define-read-only (get-educator-by-principal (who principal)))
```

Returns the full educator record for the given Stacks principal, or `none` if not registered.

---

#### `get-learner`

```clarity
(define-read-only (get-learner (learner-id uint)))
```

Returns the full learner record for the given ID, or `none` if not found.

---

#### `get-learner-by-principal`

```clarity
(define-read-only (get-learner-by-principal (who principal)))
```

Returns the full learner record for the given Stacks principal, or `none` if not registered.

---

#### `get-course`

```clarity
(define-read-only (get-course (course-id uint)))
```

Returns the full course record for the given ID, or `none` if not found.

---

#### `get-enrollment`

```clarity
(define-read-only (get-enrollment (course-id uint) (learner-id uint)))
```

Returns the enrollment record for a specific learner and course, or `none` if not enrolled.

---

#### `get-review`

```clarity
(define-read-only (get-review (course-id uint) (learner-id uint)))
```

Returns the review submitted by a specific learner for a specific course, or `none` if no review exists.

---

#### `get-educator-effectiveness`

```clarity
(define-read-only (get-educator-effectiveness (educator-id uint)))
```

Returns a comprehensive effectiveness breakdown for an educator:

| Field | Description |
|---|---|
| `educator-id` | Numeric educator ID |
| `name` | Educator display name |
| `composite-score` | Weighted composite score (0-100) |
| `avg-outcome-score` | Average learner outcome score |
| `avg-curriculum-score` | Average curriculum rigor score |
| `avg-knowledge-xfer` | Average knowledge-transfer score |
| `review-count` | Total number of reviews received |
| `is-reliable` | `true` if at least 3 reviews have been submitted |
| `total-learners` | Total enrolled learners across all courses |
| `total-completions` | Total course completions across all courses |
| `completion-rate` | Percentage of enrolled learners who completed a course |

---

#### `get-course-metrics`

```clarity
(define-read-only (get-course-metrics (course-id uint)))
```

Returns throughput and curriculum statistics for a course:

| Field | Description |
|---|---|
| `course-id` | Numeric course ID |
| `title` | Course title |
| `difficulty` | Difficulty label |
| `module-count` | Total number of modules |
| `enrolled-count` | Total learners enrolled |
| `completion-count` | Total learners who completed the course |
| `completion-rate` | Percentage of enrollees who completed the course |
| `curriculum-score` | Auditor-assigned curriculum rigor score |
| `curriculum-audited` | Whether the curriculum has been audited |
| `is-active` | Whether the course is currently active |

---

#### `is-approved-auditor`

```clarity
(define-read-only (is-approved-auditor (who principal)))
```

Returns `true` if the given principal is an approved and active curriculum auditor, `false` otherwise.

---

#### `get-platform-stats`

```clarity
(define-read-only (get-platform-stats))
```

Returns aggregate platform-wide statistics:

| Field | Description |
|---|---|
| `total-educators` | Total registered educators |
| `total-learners` | Total registered learners |
| `total-courses` | Total courses created |
| `total-reviews` | Total reviews submitted across the platform |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- A Stacks wallet with STX for mainnet or testnet deployment

### Clone and Initialize

```bash
git clone https://github.com/your-org/mentorsig.git
cd mentorsig
clarinet check
```

### Project Structure

```
mentorsig/
├── contracts/
│   └── mentorsig.clar
├── tests/
│   └── mentorsig.test.ts
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
└── Clarinet.toml
```

### Add the Contract to Clarinet.toml

If the contract is not already registered, add the following entry under `[contracts]` in `Clarinet.toml`:

```toml
[contracts.mentorsig]
path = "contracts/mentorsig.clar"
clarity_version = 3
epoch = "3.0"
```

---

## Running Tests

Start the local Clarinet console to interact with the contract manually:

```bash
clarinet console
```

Run the full automated test suite:

```bash
clarinet test
```

Run a specific test file:

```bash
clarinet test tests/mentorsig.test.ts
```

### Example Console Interactions

```clarity
;; Register as an educator
(contract-call? .mentorsig register-educator "Alice" "Blockchain educator with 5 years experience")

;; Create a course
(contract-call? .mentorsig create-course "Intro to Clarity" "Learn Clarity smart contract development" "beginner" u8)

;; Register as a learner (switch to a different address in console)
(contract-call? .mentorsig register-learner "Bob")

;; Enroll in course ID 1
(contract-call? .mentorsig enroll u1)

;; Update progress to 8 of 8 modules
(contract-call? .mentorsig update-progress u1 u8)

;; Complete the course with an assessment score of 85
(contract-call? .mentorsig complete-course u1 u85)

;; Submit a review
(contract-call? .mentorsig submit-review u1 u90 u88 "Excellent instructor, concepts were clear.")

;; Query educator effectiveness
(contract-call? .mentorsig get-educator-effectiveness u1)
```

---

## Deployment

### Testnet Deployment

1. Configure your testnet deployer account in `settings/Testnet.toml`.

2. Fund the deployer address using the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Deploy the contract:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Verify the deployment on the [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet) by searching for the deployer address.

### Mainnet Deployment

1. Configure your mainnet deployer account in `settings/Mainnet.toml`. Ensure the account holds sufficient STX to cover deployment fees.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `deployments/` before proceeding.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Confirm the contract is live on the [Hiro Explorer (Mainnet)](https://explorer.hiro.so/).

### Post-Deployment Setup

After deployment, the contract owner should complete the following initial configuration:

1. Approve at least one curriculum auditor:

```clarity
(contract-call? .mentorsig set-auditor 'SP_AUDITOR_ADDRESS true)
```

2. Confirm the auditor is active:

```clarity
(contract-call? .mentorsig is-approved-auditor 'SP_AUDITOR_ADDRESS)
```

3. Verify platform stats to confirm a clean deployment:

```clarity
(contract-call? .mentorsig get-platform-stats)
```

Expected initial output:

```
{total-educators: u0, total-learners: u0, total-courses: u0, total-reviews: u0}
```

---

## Contract Constants

| Constant | Value | Description |
|---|---|---|
| `MIN-SCORE` | `u0` | Minimum valid score |
| `MAX-SCORE` | `u100` | Maximum valid score |
| `WEIGHT-LEARNER-OUTCOMES` | `u40` | Weight applied to outcome scores in composite calculation |
| `WEIGHT-CURRICULUM-RIGOR` | `u35` | Weight applied to curriculum scores in composite calculation |
| `WEIGHT-KNOWLEDGE-XFER` | `u25` | Weight applied to knowledge-transfer scores in composite calculation |
| `MIN-REVIEWS-FOR-RELIABILITY` | `u3` | Minimum reviews before a composite score is flagged as reliable |
| `MAX-MODULES` | `u20` | Maximum number of modules allowed per course |