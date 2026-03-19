;; MentorSig - Blockchain Educator Effectiveness Evaluation
;; Evaluates educator effectiveness through learner outcomes,
;; curriculum rigor, and knowledge-transfer metrics.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-UNAUTHORIZED          (err u103))
(define-constant ERR-INVALID-SCORE        (err u104))
(define-constant ERR-ALREADY-REVIEWED     (err u105))
(define-constant ERR-NOT-ENROLLED         (err u106))
(define-constant ERR-ALREADY-ENROLLED     (err u107))
(define-constant ERR-COURSE-INACTIVE      (err u108))
(define-constant ERR-NOT-COMPLETED        (err u109))
(define-constant ERR-INVALID-PARAM        (err u110))
(define-constant ERR-SELF-ACTION          (err u111))

;; Score bounds (0-100)
(define-constant MIN-SCORE u0)
(define-constant MAX-SCORE u100)

;; Weights for composite educator score (must sum to 100)
(define-constant WEIGHT-LEARNER-OUTCOMES  u40)
(define-constant WEIGHT-CURRICULUM-RIGOR  u35)
(define-constant WEIGHT-KNOWLEDGE-XFER    u25)

;; Minimum reviews required before a score is considered reliable
(define-constant MIN-REVIEWS-FOR-RELIABILITY u3)

;; Maximum curriculum modules per course
(define-constant MAX-MODULES u20)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var next-educator-id  uint u1)
(define-data-var next-course-id    uint u1)
(define-data-var next-learner-id   uint u1)
(define-data-var total-reviews     uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Educator registry
(define-map educators
  { educator-id: uint }
  {
    principal:          principal,
    name:               (string-ascii 64),
    bio:                (string-ascii 256),
    registered-at:      uint,
    is-active:          bool,
    total-courses:      uint,
    total-learners:     uint,
    total-completions:  uint,
    ;; Aggregated score components accumulated across all reviews
    sum-outcome-scores:    uint,
    sum-curriculum-scores: uint,
    sum-xfer-scores:       uint,
    review-count:          uint,
    ;; Composite score (0-100), updated on each review
    composite-score:       uint
  }
)

;; Reverse lookup: principal -> educator-id
(define-map principal-to-educator
  { principal: principal }
  { educator-id: uint }
)

;; Learner registry
(define-map learners
  { learner-id: uint }
  {
    principal:                principal,
    name:                     (string-ascii 64),
    registered-at:            uint,
    is-active:                bool,
    courses-enrolled:         uint,
    courses-completed:        uint,
    total-assessments-passed: uint
  }
)

;; Reverse lookup: principal -> learner-id
(define-map principal-to-learner
  { principal: principal }
  { learner-id: uint }
)

;; Course catalog
(define-map courses
  { course-id: uint }
  {
    educator-id:        uint,
    title:              (string-ascii 128),
    description:        (string-ascii 512),
    difficulty:         (string-ascii 16),
    module-count:       uint,
    created-at:         uint,
    is-active:          bool,
    enrolled-count:     uint,
    completion-count:   uint,
    ;; Curriculum rigor score set by an auditor after review (0-100)
    curriculum-score:   uint,
    curriculum-audited: bool
  }
)

;; Enrollment: tracks a learner's progress in a course
(define-map enrollments
  { course-id: uint, learner-id: uint }
  {
    enrolled-at:       uint,
    completed:         bool,
    completed-at:      uint,
    modules-completed: uint,
    ;; Assessment score (0-100) submitted on completion
    assessment-score:  uint,
    has-reviewed:      bool
  }
)

;; Learner review of an educator (submitted after course completion)
(define-map reviews
  { course-id: uint, learner-id: uint }
  {
    educator-id:          uint,
    submitted-at:         uint,
    ;; How well the educator transferred knowledge to the learner (0-100)
    knowledge-xfer-score: uint,
    ;; Whether learner achieved their learning objectives (0-100)
    outcome-score:        uint,
    feedback:             (string-ascii 512),
    verified:             bool
  }
)

;; Approved curriculum auditors
(define-map auditors
  { principal: principal }
  { approved-at: uint, is-active: bool }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-auditor (who principal))
  (match (map-get? auditors { principal: who })
    entry (get is-active entry)
    false
  )
)

(define-private (score-valid (score uint))
  (and (>= score MIN-SCORE) (<= score MAX-SCORE))
)

;; Recalculate and persist the weighted composite score for an educator.
;; composite = (avg-outcome * WEIGHT-OUTCOMES
;;            + avg-curriculum * WEIGHT-CURRICULUM
;;            + avg-xfer * WEIGHT-KNOWLEDGE-XFER) / 100
(define-private (recalculate-composite (educator-id uint))
  (match (map-get? educators { educator-id: educator-id })
    educator
      (let
        (
          (rc      (get review-count educator))
          (safe-rc (if (> rc u0) rc u1))
          (avg-outcome    (/ (get sum-outcome-scores educator)    safe-rc))
          (avg-curriculum (/ (get sum-curriculum-scores educator) safe-rc))
          (avg-xfer       (/ (get sum-xfer-scores educator)       safe-rc))
          (composite
            (/
              (+
                (* avg-outcome    WEIGHT-LEARNER-OUTCOMES)
                (* avg-curriculum WEIGHT-CURRICULUM-RIGOR)
                (* avg-xfer       WEIGHT-KNOWLEDGE-XFER)
              )
              u100
            )
          )
        )
        (map-set educators { educator-id: educator-id }
          (merge educator { composite-score: composite })
        )
        composite
      )
    u0
  )
)

;; ============================================================
;; Admin Functions
;; ============================================================

;; Approve or revoke a curriculum auditor
(define-public (set-auditor (auditor-principal principal) (active bool))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (map-set auditors { principal: auditor-principal }
      { approved-at: stacks-block-height, is-active: active }
    )
    (ok true)
  )
)

;; Owner can verify a learner review to flag it as trusted
(define-public (verify-review (course-id uint) (learner-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? reviews { course-id: course-id, learner-id: learner-id })
      review
        (begin
          (map-set reviews { course-id: course-id, learner-id: learner-id }
            (merge review { verified: true })
          )
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Owner can deactivate or reactivate an educator
(define-public (set-educator-active (educator-id uint) (active bool))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? educators { educator-id: educator-id })
      educator
        (begin
          (map-set educators { educator-id: educator-id }
            (merge educator { is-active: active })
          )
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Educator Registration
;; ============================================================

(define-public (register-educator (name (string-ascii 64)) (bio (string-ascii 256)))
  (let
    (
      (caller tx-sender)
      (eid    (var-get next-educator-id))
    )
    (asserts! (is-none (map-get? principal-to-educator { principal: caller })) ERR-ALREADY-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (map-set educators { educator-id: eid }
      {
        principal:             caller,
        name:                  name,
        bio:                   bio,
        registered-at:         stacks-block-height,
        is-active:             true,
        total-courses:         u0,
        total-learners:        u0,
        total-completions:     u0,
        sum-outcome-scores:    u0,
        sum-curriculum-scores: u0,
        sum-xfer-scores:       u0,
        review-count:          u0,
        composite-score:       u0
      }
    )
    (map-set principal-to-educator { principal: caller } { educator-id: eid })
    (var-set next-educator-id (+ eid u1))
    (ok eid)
  )
)

(define-public (update-educator-bio (bio (string-ascii 256)))
  (let ((caller tx-sender))
    (match (map-get? principal-to-educator { principal: caller })
      lookup
        (let ((eid (get educator-id lookup)))
          (match (map-get? educators { educator-id: eid })
            educator
              (begin
                (map-set educators { educator-id: eid }
                  (merge educator { bio: bio })
                )
                (ok true)
              )
            ERR-NOT-FOUND
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Learner Registration
;; ============================================================

(define-public (register-learner (name (string-ascii 64)))
  (let
    (
      (caller tx-sender)
      (lid    (var-get next-learner-id))
    )
    (asserts! (is-none (map-get? principal-to-learner { principal: caller })) ERR-ALREADY-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (map-set learners { learner-id: lid }
      {
        principal:                caller,
        name:                     name,
        registered-at:            stacks-block-height,
        is-active:                true,
        courses-enrolled:         u0,
        courses-completed:        u0,
        total-assessments-passed: u0
      }
    )
    (map-set principal-to-learner { principal: caller } { learner-id: lid })
    (var-set next-learner-id (+ lid u1))
    (ok lid)
  )
)

;; ============================================================
;; Course Management
;; ============================================================

(define-public (create-course
    (title        (string-ascii 128))
    (description  (string-ascii 512))
    (difficulty   (string-ascii 16))
    (module-count uint)
  )
  (let
    (
      (caller tx-sender)
      (cid    (var-get next-course-id))
    )
    (asserts! (> (len title) u0)           ERR-INVALID-PARAM)
    (asserts! (> module-count u0)          ERR-INVALID-PARAM)
    (asserts! (<= module-count MAX-MODULES) ERR-INVALID-PARAM)
    (match (map-get? principal-to-educator { principal: caller })
      lookup
        (let ((eid (get educator-id lookup)))
          (match (map-get? educators { educator-id: eid })
            educator
              (begin
                (asserts! (get is-active educator) ERR-COURSE-INACTIVE)
                (map-set courses { course-id: cid }
                  {
                    educator-id:        eid,
                    title:              title,
                    description:        description,
                    difficulty:         difficulty,
                    module-count:       module-count,
                    created-at:         stacks-block-height,
                    is-active:          true,
                    enrolled-count:     u0,
                    completion-count:   u0,
                    curriculum-score:   u0,
                    curriculum-audited: false
                  }
                )
                (map-set educators { educator-id: eid }
                  (merge educator { total-courses: (+ (get total-courses educator) u1) })
                )
                (var-set next-course-id (+ cid u1))
                (ok cid)
              )
            ERR-NOT-FOUND
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; Educator can activate or deactivate their own course
(define-public (set-course-active (course-id uint) (active bool))
  (let ((caller tx-sender))
    (match (map-get? courses { course-id: course-id })
      course
        (begin
          (match (map-get? educators { educator-id: (get educator-id course) })
            educator
              (asserts! (is-eq (get principal educator) caller) ERR-UNAUTHORIZED)
            (asserts! false ERR-NOT-FOUND)
          )
          (map-set courses { course-id: course-id }
            (merge course { is-active: active })
          )
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Auditors assign a curriculum rigor score after reviewing course materials
(define-public (audit-curriculum (course-id uint) (curriculum-score uint))
  (let ((caller tx-sender))
    (asserts! (or (is-owner) (is-auditor caller)) ERR-UNAUTHORIZED)
    (asserts! (score-valid curriculum-score) ERR-INVALID-SCORE)
    (match (map-get? courses { course-id: course-id })
      course
        (begin
          (map-set courses { course-id: course-id }
            (merge course
              {
                curriculum-score:   curriculum-score,
                curriculum-audited: true
              }
            )
          )
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Enrollment
;; ============================================================

(define-public (enroll (course-id uint))
  (let ((caller tx-sender))
    (match (map-get? principal-to-learner { principal: caller })
      learner-lookup
        (let ((lid (get learner-id learner-lookup)))
          (match (map-get? courses { course-id: course-id })
            course
              (begin
                (asserts! (get is-active course) ERR-COURSE-INACTIVE)
                (asserts!
                  (is-none (map-get? enrollments { course-id: course-id, learner-id: lid }))
                  ERR-ALREADY-ENROLLED
                )
                ;; Prevent an educator from enrolling in their own course
                (match (map-get? principal-to-educator { principal: caller })
                  ed-lookup
                    (asserts!
                      (not (is-eq (get educator-id ed-lookup) (get educator-id course)))
                      ERR-SELF-ACTION
                    )
                  true
                )
                (map-set enrollments { course-id: course-id, learner-id: lid }
                  {
                    enrolled-at:       stacks-block-height,
                    completed:         false,
                    completed-at:      u0,
                    modules-completed: u0,
                    assessment-score:  u0,
                    has-reviewed:      false
                  }
                )
                (match (map-get? learners { learner-id: lid })
                  learner
                    (map-set learners { learner-id: lid }
                      (merge learner
                        { courses-enrolled: (+ (get courses-enrolled learner) u1) }
                      )
                    )
                  false
                )
                (let ((eid (get educator-id course)))
                  (match (map-get? educators { educator-id: eid })
                    educator
                      (map-set educators { educator-id: eid }
                        (merge educator
                          { total-learners: (+ (get total-learners educator) u1) }
                        )
                      )
                    false
                  )
                )
                (map-set courses { course-id: course-id }
                  (merge course
                    { enrolled-count: (+ (get enrolled-count course) u1) }
                  )
                )
                (ok lid)
              )
            ERR-NOT-FOUND
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Progress Tracking
;; ============================================================

;; Learner records how many modules they have completed so far
(define-public (update-progress (course-id uint) (modules-completed uint))
  (let ((caller tx-sender))
    (match (map-get? principal-to-learner { principal: caller })
      learner-lookup
        (let ((lid (get learner-id learner-lookup)))
          (match (map-get? enrollments { course-id: course-id, learner-id: lid })
            enrollment
              (begin
                (asserts! (not (get completed enrollment)) ERR-ALREADY-EXISTS)
                (match (map-get? courses { course-id: course-id })
                  course
                    (begin
                      (asserts!
                        (<= modules-completed (get module-count course))
                        ERR-INVALID-PARAM
                      )
                      (map-set enrollments { course-id: course-id, learner-id: lid }
                        (merge enrollment { modules-completed: modules-completed })
                      )
                      (ok true)
                    )
                  ERR-NOT-FOUND
                )
              )
            ERR-NOT-ENROLLED
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; Learner marks a course complete and submits their final assessment score
(define-public (complete-course (course-id uint) (assessment-score uint))
  (let ((caller tx-sender))
    (asserts! (score-valid assessment-score) ERR-INVALID-SCORE)
    (match (map-get? principal-to-learner { principal: caller })
      learner-lookup
        (let ((lid (get learner-id learner-lookup)))
          (match (map-get? enrollments { course-id: course-id, learner-id: lid })
            enrollment
              (begin
                (asserts! (not (get completed enrollment)) ERR-ALREADY-EXISTS)
                (match (map-get? courses { course-id: course-id })
                  course
                    (begin
                      ;; All modules must be completed before the course can be marked done
                      (asserts!
                        (is-eq (get modules-completed enrollment) (get module-count course))
                        ERR-INVALID-PARAM
                      )
                      (map-set enrollments { course-id: course-id, learner-id: lid }
                        (merge enrollment
                          {
                            completed:        true,
                            completed-at:     stacks-block-height,
                            assessment-score: assessment-score
                          }
                        )
                      )
                      (match (map-get? learners { learner-id: lid })
                        learner
                          (map-set learners { learner-id: lid }
                            (merge learner
                              {
                                courses-completed:
                                  (+ (get courses-completed learner) u1),
                                total-assessments-passed:
                                  (+ (get total-assessments-passed learner) u1)
                              }
                            )
                          )
                        false
                      )
                      (map-set courses { course-id: course-id }
                        (merge course
                          { completion-count: (+ (get completion-count course) u1) }
                        )
                      )
                      (let ((eid (get educator-id course)))
                        (match (map-get? educators { educator-id: eid })
                          educator
                            (map-set educators { educator-id: eid }
                              (merge educator
                                { total-completions: (+ (get total-completions educator) u1) }
                              )
                            )
                          false
                        )
                      )
                      (ok true)
                    )
                  ERR-NOT-FOUND
                )
              )
            ERR-NOT-ENROLLED
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Review Submission
;; ============================================================

;; Learner submits an effectiveness review after completing the course.
;; outcome-score        - degree to which learning objectives were met (0-100)
;; knowledge-xfer-score - clarity and effectiveness of instruction (0-100)
(define-public (submit-review
    (course-id            uint)
    (outcome-score        uint)
    (knowledge-xfer-score uint)
    (feedback             (string-ascii 512))
  )
  (let ((caller tx-sender))
    (asserts! (score-valid outcome-score)        ERR-INVALID-SCORE)
    (asserts! (score-valid knowledge-xfer-score) ERR-INVALID-SCORE)
    (match (map-get? principal-to-learner { principal: caller })
      learner-lookup
        (let ((lid (get learner-id learner-lookup)))
          (match (map-get? enrollments { course-id: course-id, learner-id: lid })
            enrollment
              (begin
                (asserts! (get completed enrollment)          ERR-NOT-COMPLETED)
                (asserts! (not (get has-reviewed enrollment)) ERR-ALREADY-REVIEWED)
                (match (map-get? courses { course-id: course-id })
                  course
                    (let
                      (
                        (eid              (get educator-id course))
                        (curriculum-score (get curriculum-score course))
                      )
                      (match (map-get? educators { educator-id: eid })
                        educator
                          (begin
                            (map-set reviews { course-id: course-id, learner-id: lid }
                              {
                                educator-id:          eid,
                                submitted-at:         stacks-block-height,
                                knowledge-xfer-score: knowledge-xfer-score,
                                outcome-score:        outcome-score,
                                feedback:             feedback,
                                verified:             false
                              }
                            )
                            (map-set enrollments { course-id: course-id, learner-id: lid }
                              (merge enrollment { has-reviewed: true })
                            )
                            ;; Accumulate into educator score totals
                            (map-set educators { educator-id: eid }
                              (merge educator
                                {
                                  sum-outcome-scores:
                                    (+ (get sum-outcome-scores educator) outcome-score),
                                  sum-curriculum-scores:
                                    (+ (get sum-curriculum-scores educator) curriculum-score),
                                  sum-xfer-scores:
                                    (+ (get sum-xfer-scores educator) knowledge-xfer-score),
                                  review-count:
                                    (+ (get review-count educator) u1)
                                }
                              )
                            )
                            (var-set total-reviews (+ (var-get total-reviews) u1))
                            ;; Recompute and store composite score
                            (ok (recalculate-composite eid))
                          )
                        ERR-NOT-FOUND
                      )
                    )
                  ERR-NOT-FOUND
                )
              )
            ERR-NOT-ENROLLED
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

(define-read-only (get-educator (educator-id uint))
  (map-get? educators { educator-id: educator-id })
)

(define-read-only (get-educator-by-principal (who principal))
  (match (map-get? principal-to-educator { principal: who })
    lookup (map-get? educators { educator-id: (get educator-id lookup) })
    none
  )
)

(define-read-only (get-learner (learner-id uint))
  (map-get? learners { learner-id: learner-id })
)

(define-read-only (get-learner-by-principal (who principal))
  (match (map-get? principal-to-learner { principal: who })
    lookup (map-get? learners { learner-id: (get learner-id lookup) })
    none
  )
)

(define-read-only (get-course (course-id uint))
  (map-get? courses { course-id: course-id })
)

(define-read-only (get-enrollment (course-id uint) (learner-id uint))
  (map-get? enrollments { course-id: course-id, learner-id: learner-id })
)

(define-read-only (get-review (course-id uint) (learner-id uint))
  (map-get? reviews { course-id: course-id, learner-id: learner-id })
)

;; Returns a full effectiveness breakdown for an educator.
;; Includes per-pillar averages, composite score, and throughput stats.
(define-read-only (get-educator-effectiveness (educator-id uint))
  (match (map-get? educators { educator-id: educator-id })
    educator
      (let
        (
          (rc       (get review-count educator))
          (safe-rc  (if (> rc u0) rc u1))
          (reliable (>= rc MIN-REVIEWS-FOR-RELIABILITY))
          (avg-outcome    (/ (get sum-outcome-scores educator)    safe-rc))
          (avg-curriculum (/ (get sum-curriculum-scores educator) safe-rc))
          (avg-xfer       (/ (get sum-xfer-scores educator)       safe-rc))
          (tl (get total-learners educator))
          (tc (get total-completions educator))
        )
        (some
          {
            educator-id:           educator-id,
            name:                  (get name educator),
            composite-score:       (get composite-score educator),
            avg-outcome-score:     avg-outcome,
            avg-curriculum-score:  avg-curriculum,
            avg-knowledge-xfer:    avg-xfer,
            review-count:          rc,
            is-reliable:           reliable,
            total-learners:        tl,
            total-completions:     tc,
            completion-rate:       (if (> tl u0) (/ (* tc u100) tl) u0)
          }
        )
      )
    none
  )
)

;; Returns throughput and curriculum metrics for a course
(define-read-only (get-course-metrics (course-id uint))
  (match (map-get? courses { course-id: course-id })
    course
      (let
        (
          (ec (get enrolled-count course))
          (cc (get completion-count course))
        )
        (some
          {
            course-id:          course-id,
            title:              (get title course),
            difficulty:         (get difficulty course),
            module-count:       (get module-count course),
            enrolled-count:     ec,
            completion-count:   cc,
            completion-rate:    (if (> ec u0) (/ (* cc u100) ec) u0),
            curriculum-score:   (get curriculum-score course),
            curriculum-audited: (get curriculum-audited course),
            is-active:          (get is-active course)
          }
        )
      )
    none
  )
)

;; Check whether a principal is an approved auditor
(define-read-only (is-approved-auditor (who principal))
  (is-auditor who)
)

;; Global platform statistics
(define-read-only (get-platform-stats)
  {
    total-educators: (- (var-get next-educator-id) u1),
    total-learners:  (- (var-get next-learner-id)  u1),
    total-courses:   (- (var-get next-course-id)   u1),
    total-reviews:   (var-get total-reviews)
  }
)
