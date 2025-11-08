;; title: flake-detector
;; version: 1.0.0
;; summary: Detects flaky tests through statistical confidence scoring
;; description: Identifies non-deterministic test behavior by tracking execution patterns

;; Error constants
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT (err u104))
(define-constant ERR-UNAUTHORIZED (err u100))

;; Configuration constants
(define-constant MIN-EXEC u10)
(define-constant FLAKY-THRESH u70)
(define-constant MULT u100)
(define-constant MAX-NAME-LEN u100)

;; State variables
(define-data-var tests uint u0)
(define-data-var execs uint u0)
(define-data-var flaky-cnt uint u0)
(define-data-var admin principal tx-sender)

;; Test registry map
(define-map registry
  {id: uint}
  {
    nm: (string-ascii 100),
    own: principal,
    tot: uint,
    pass: uint,
    fail: uint,
    conf: uint,
    flaky: bool,
    at: uint
  }
)

;; Test execution records map
(define-map runs
  {id: uint, eid: uint}
  {
    res: bool,
    ts: uint,
    who: principal
  }
)

;; Flaky history map
(define-map flaky-history
  {id: uint, idx: uint}
  {
    detected: uint,
    confidence: uint
  }
)

;; User statistics map
(define-map user-stats
  {who: principal}
  {test-count: uint}
)

;; Public function: Register a new test
(define-public (register (nm (string-ascii 100)))
  (let
    (
      (nid (+ (var-get tests) u1))
      (caller tx-sender)
    )
    (map-set registry
      {id: nid}
      {
        nm: nm,
        own: caller,
        tot: u0,
        pass: u0,
        fail: u0,
        conf: u0,
        flaky: false,
        at: stacks-block-height
      }
    )
    (map-set user-stats
      {who: caller}
      {test-count: (+ (default-to u0 (get test-count (map-get? user-stats {who: caller}))) u1)}
    )
    (var-set tests nid)
    (ok nid)
  )
)

;; Public function: Record test execution
(define-public (record (id uint) (ok? bool))
  (let
    (
      (td (unwrap! (map-get? registry {id: id}) ERR-NOT-FOUND))
      (neid (+ (var-get execs) u1))
      (nt (+ (get tot td) u1))
      (np (if ok? (+ (get pass td) u1) (get pass td)))
      (nf (if (not ok?) (+ (get fail td) u1) (get fail td)))
    )
    (map-set runs
      {id: id, eid: neid}
      {res: ok?, ts: stacks-block-height, who: tx-sender}
    )
    (map-set registry
      {id: id}
      (merge td {tot: nt, pass: np, fail: nf})
    )
    (var-set execs neid)
    (if (>= nt MIN-EXEC)
      (calc id)
      (ok neid)
    )
  )
)

;; Public function: Calculate confidence score
(define-public (calc (id uint))
  (let
    (
      (td (unwrap! (map-get? registry {id: id}) ERR-NOT-FOUND))
      (t (get tot td))
      (p (get pass td))
      (f (get fail td))
    )
    (asserts! (>= t MIN-EXEC) ERR-INSUFFICIENT)
    (let
      (
        (flk
          (if (and (> p u0) (> f u0))
            (- MULT
              (if (>= p f)
                (/ (* (- p f) MULT) t)
                (/ (* (- f p) MULT) t)
              )
            )
            u0
          )
        )
      )
      (map-set registry
        {id: id}
        (merge td {conf: flk})
      )
      (begin
        (if (>= flk FLAKY-THRESH)
          (try! (mark id))
          false
        )
        (ok flk)
      )
    )
  )
)

;; Public function: Mark test as flaky
(define-public (mark (id uint))
  (let
    (
      (td (unwrap! (map-get? registry {id: id}) ERR-NOT-FOUND))
      (fc (var-get flaky-cnt))
    )
    (asserts! (not (get flaky td)) (ok true))
    (map-set registry
      {id: id}
      (merge td {flaky: true})
    )
    (map-set flaky-history
      {id: id, idx: (+ fc u1)}
      {detected: stacks-block-height, confidence: (get conf td)}
    )
    (var-set flaky-cnt (+ fc u1))
    (ok true)
  )
)

;; Read-only: Get test information
(define-read-only (info (id uint))
  (map-get? registry {id: id})
)

;; Read-only: Get execution details
(define-read-only (exec-info (id uint) (eid uint))
  (map-get? runs {id: id, eid: eid})
)

;; Read-only: Get global statistics
(define-read-only (stats)
  {
    tests: (var-get tests),
    execs: (var-get execs),
    flaky: (var-get flaky-cnt)
  }
)

;; Read-only: Check if test is flaky
(define-read-only (is-flaky (id uint))
  (match (map-get? registry {id: id})
    td (get flaky td)
    false
  )
)

;; Read-only: Get user statistics
(define-read-only (user-info (who principal))
  (default-to
    {test-count: u0}
    (map-get? user-stats {who: who})
  )
)

;; Read-only: Get flaky history
(define-read-only (flaky-hist (id uint) (idx uint))
  (map-get? flaky-history {id: id, idx: idx})
)
