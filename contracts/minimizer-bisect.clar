;; title: minimizer-bisect
;; version: 1.0.0
;; summary: Minimizes flaky test cases through bisection algorithms
;; description: Shrinks reproduction steps and pinpoints root causes via binary search

;; Error constants
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-RANGE (err u204))
(define-constant ERR-UNAUTH (err u200))
(define-constant ERR-COMPLETED (err u203))

;; Status constants
(define-constant IN-PROG u1)
(define-constant DONE u2)
(define-constant FAILED u3)

;; Configuration constants
(define-constant MAX-SZ u1000)
(define-constant MIN-SZ u1)
(define-constant MULT u100)
(define-constant MAX-DEPTH u20)

;; State variables
(define-data-var bis uint u0)
(define-data-var steps uint u0)
(define-data-var succ uint u0)
(define-data-var root-causes uint u0)

;; Bisection sessions map
(define-map sess
  {sid: uint}
  {
    nm: (string-ascii 100),
    who: principal,
    orig: uint,
    min: uint,
    stat: uint,
    start: uint,
    end: uint,
    iter: uint
  }
)

;; Bisection steps map
(define-map stp
  {sid: uint, stid: uint}
  {
    l: uint,
    r: uint,
    res: bool,
    ts: uint
  }
)

;; Analysis reports map
(define-map rep
  {sid: uint}
  {
    iter: uint,
    red: uint,
    time: uint
  }
)

;; Root causes map
(define-map causes
  {sid: uint, cid: uint}
  {
    desc: (string-ascii 200),
    conf: uint,
    found-at: uint
  }
)

;; User session count map
(define-map user-sessions
  {who: principal}
  {count: uint}
)

;; Private function: Calculate reduction percentage
(define-private (reduce (o uint) (r uint))
  (if (> o u0)
    (/ (* (- o r) MULT) o)
    u0
  )
)

;; Private function: Calculate midpoint
(define-private (midpoint (l uint) (r uint))
  (/ (+ l r) u2)
)

;; Public function: Initialize bisection session
(define-public (init (nm (string-ascii 100)) (sz uint))
  (let
    (
      (nid (+ (var-get bis) u1))
      (caller tx-sender)
    )
    (asserts! (and (>= sz MIN-SZ) (<= sz MAX-SZ)) ERR-RANGE)
    (map-set sess
      {sid: nid}
      {
        nm: nm,
        who: caller,
        orig: sz,
        min: sz,
        stat: IN-PROG,
        start: stacks-block-height,
        end: u0,
        iter: u0
      }
    )
    (map-set user-sessions
      {who: caller}
      {count: (+ (default-to u0 (get count (map-get? user-sessions {who: caller}))) u1)}
    )
    (var-set bis nid)
    (ok nid)
  )
)

;; Public function: Record bisection step
(define-public (step (sid uint) (l uint) (r uint) (res bool))
  (let
    (
      (sd (unwrap! (map-get? sess {sid: sid}) ERR-NOT-FOUND))
      (nstid (+ (var-get steps) u1))
      (nmin (if (and res (< l (get min sd))) l (get min sd)))
    )
    (asserts! (is-eq (get stat sd) IN-PROG) ERR-COMPLETED)
    (map-set stp
      {sid: sid, stid: nstid}
      {l: l, r: r, res: res, ts: stacks-block-height}
    )
    (map-set sess
      {sid: sid}
      (merge sd {min: nmin, iter: (+ (get iter sd) u1)})
    )
    (var-set steps nstid)
    (ok nstid)
  )
)

;; Public function: Complete bisection session
(define-public (complete (sid uint))
  (let
    (
      (sd (unwrap! (map-get? sess {sid: sid}) ERR-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get who sd)) ERR-UNAUTH)
    (asserts! (is-eq (get stat sd) IN-PROG) ERR-COMPLETED)
    (map-set sess
      {sid: sid}
      (merge sd {stat: DONE, end: stacks-block-height})
    )
    (var-set succ (+ (var-get succ) u1))
    (ok true)
  )
)

;; Public function: Record root cause
(define-public (add-cause (sid uint) (desc (string-ascii 200)) (conf uint))
  (let
    (
      (sd (unwrap! (map-get? sess {sid: sid}) ERR-NOT-FOUND))
      (ncid (+ (var-get root-causes) u1))
    )
    (map-set causes
      {sid: sid, cid: ncid}
      {desc: desc, conf: conf, found-at: stacks-block-height}
    )
    (var-set root-causes ncid)
    (ok ncid)
  )
)

;; Public function: Generate analysis report
(define-public (analyze (sid uint))
  (let
    (
      (sd (unwrap! (map-get? sess {sid: sid}) ERR-NOT-FOUND))
      (tm (- stacks-block-height (get start sd)))
      (rd (reduce (get orig sd) (get min sd)))
    )
    (map-set rep
      {sid: sid}
      {iter: (get iter sd), red: rd, time: tm}
    )
    (ok true)
  )
)

;; Read-only: Get session information
(define-read-only (sess-info (sid uint))
  (map-get? sess {sid: sid})
)

;; Read-only: Get step details
(define-read-only (step-info (sid uint) (stid uint))
  (map-get? stp {sid: sid, stid: stid})
)

;; Read-only: Get analysis report
(define-read-only (report (sid uint))
  (map-get? rep {sid: sid})
)

;; Read-only: Get root cause
(define-read-only (cause-info (sid uint) (cid uint))
  (map-get? causes {sid: sid, cid: cid})
)

;; Read-only: Get bisection statistics
(define-read-only (bis-stats)
  {
    bis: (var-get bis),
    steps: (var-get steps),
    succ: (var-get succ),
    causes: (var-get root-causes)
  }
)

;; Read-only: Check if session is active
(define-read-only (active (sid uint))
  (match (map-get? sess {sid: sid})
    sd (is-eq (get stat sd) IN-PROG)
    false
  )
)

;; Read-only: Get user session count
(define-read-only (user-info (who principal))
  (default-to
    {count: u0}
    (map-get? user-sessions {who: who})
  )
)

;; Read-only: Get session progress
(define-read-only (progress (sid uint))
  (match (map-get? sess {sid: sid})
    sd (some (reduce (get orig sd) (get min sd)))
    none
  )
)
