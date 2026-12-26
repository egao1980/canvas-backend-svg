(in-package #:canvas-backend-svg)

;;; Domains. All exact (rationals), so every implementation produces the same numbers. Floats
;;; go through %RAT first (see format.lisp). NICE-TICKS, LOG-TICKS and TIME-TICKS are
;;; canvas-protocol's, exported again from here (0.3.0, #8).
;;;
;;; How the renderer builds an axis domain (render.lisp uses these):
;;;   values = the chart's real values on that axis (see render.lisp per kind).
;;;   lo / hi = min / max of the values (NIL when none). An axis MIN replaces
;;;   lo and MAX replaces hi. When exactly one bound is given and then
;;;   lo >= hi (the bound lies on or beyond the data), the free side becomes
;;;   bound +/- d (d as in NICE-TICKS' widening; for :log bound*10 or bound/10;
;;;   for :time bound +/- 86400). lo = hi with no bound is left to the tick
;;;   function's own widening.
;;;   :linear -> NICE-TICKS lo hi; :log -> LOG-TICKS; :time -> TIME-TICKS.
;;;   Domain d0 = MIN if given else nice-lo; d1 = MAX if given else nice-hi.
;;;   Tick values = the computed ticks within [d0, d1]; when the axis has
;;;   explicit TICKS, those instead (through %RAT, duplicates removed, sorted
;;;   ascending, only those within [d0, d1]). For :log with no automatic tick
;;;   inside [d0, d1], the ticks are d0 and d1.

(defun %widen-d (v)
  "NICE-TICKS' widening distance for the single value V."
  (if (zerop v) 1 (/ (abs v) 10)))

;;; ---------------------------------------------------------------- axis domain

(defun %axis-domain (scale values amin amax &key exact)
  "The renderer's axis domain (header rules above).
-> (values d0 d1 automatic-ticks automatic-labeller). EXACT: the histogram's
x axis, [lo, hi] from MIN / MAX or the data, not niced (linear)."
  (let* ((vals (mapcar #'%rat values))
         (amin (and amin (%rat amin)))
         (amax (and amax (%rat amax)))
         (lo (or amin (and vals (reduce #'min vals))))
         (hi (or amax (and vals (reduce #'max vals)))))
    ;; Exactly one bound, on or beyond the data: widen the free side from it.
    (when (and (if amin (not amax) amax)
               (or (null lo) (null hi) (>= lo hi)))
      (let ((b (or amin amax))
            (up (and amin t)))
        (ecase (if exact :linear scale)
          (:linear (if up (setf hi (+ b (%widen-d b))) (setf lo (- b (%widen-d b)))))
          (:log (if up (setf hi (* b 10)) (setf lo (/ b 10))))
          (:time (if up (setf hi (+ b 86400)) (setf lo (max 0 (- b 86400))))))))
    (if exact
        (let ((lo (or lo 0))
              (hi (or hi 1)))
          (when (= lo hi)
            (setf lo (- lo 1/2) hi (+ hi 1/2)))
          (multiple-value-bind (ticks nice-lo nice-hi step) (nice-ticks lo hi)
            (declare (ignore nice-lo nice-hi))
            (values lo hi ticks (lambda (v) (format-tick v step)))))
        (ecase scale
          (:linear
           (multiple-value-bind (ticks nice-lo nice-hi step) (nice-ticks lo hi)
             (values (or amin nice-lo) (or amax nice-hi) ticks
                     (lambda (v) (format-tick v step)))))
          (:log
           (multiple-value-bind (ticks nice-lo nice-hi) (log-ticks lo hi)
             (values (or amin nice-lo) (or amax nice-hi) ticks #'format-log-tick)))
          (:time
           (multiple-value-bind (ticks nice-lo nice-hi unit)
               (time-ticks (and lo (max 0 (floor lo))) (and hi (max 0 (ceiling hi))))
             (values (or amin nice-lo) (or amax nice-hi) ticks
                     (lambda (v) (format-time-tick v unit)))))))))
