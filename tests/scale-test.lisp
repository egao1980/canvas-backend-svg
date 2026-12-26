(in-package #:canvas-backend-svg/tests)

;;; Log and time scales, axis bounds, explicit ticks, axis FORMAT.

(defpackage #:canvas-backend-svg/tests/both
  (:documentation "A user of both packages: loading this file fails on a name conflict (#8).")
  (:use #:canvas-protocol #:canvas-backend-svg))

(deftest log-scale-chart
  ;; y values 1..1000 -> LOG-TICKS 1 1000 -> decades 1 10 100 1000, evenly spaced.
  ;; Plot YB 60, YT 16 (H 100): decade k at 60 - 44 k / 3 -> 60 45 31 16.
  (let* ((c (chart :scatter :series (list (series "s" '((1 . 1) (2 . 10) (3 . 100) (4 . 1000))))
                            :y-axis (axis :scale :log) :x-axis (axis :ticks '(1 4))
                            :width 160 :height 100))
         (html (svg c)))
    (ok (equal (text-labels html) '("1" "4" "1" "10" "100" "1000")))
    (ok (contains (q "<text x='47' y='64' text-anchor='end'>1</text>") html))
    (ok (contains (q "<text x='47' y='49' text-anchor='end'>10</text>") html))
    (ok (contains (q "<text x='47' y='35' text-anchor='end'>100</text>") html))
    (ok (contains (q "<text x='47' y='20' text-anchor='end'>1000</text>") html))
    (ok (contains (q "cy='31'") html) "the point at 100 sits on its decade")
    (ok (equal (tooltips html) '("1, 1" "2, 10" "3, 100" "4, 1000")))))

(deftest time-scale-chart
  (let* ((t0 (ut 2026 1 1))
         (c (chart :line :series (list (series "t" (list (cons t0 5) (cons (+ t0 (* 3 86400)) 7))))
                         :x-axis (axis :scale :time)))
         (html (svg c)))
    (ok (equal (subseq (text-labels html) 0 4)
               '("2026-01-01" "2026-01-02" "2026-01-03" "2026-01-04")))
    (ok (equal (tooltips html) '("2026-01-01 00:00:00, 5" "2026-01-04 00:00:00, 7")))))

(deftest axis-bounds-honoured
  ;; MIN/MAX given: the domain is exactly [0, 100]; ticks from NICE-TICKS 0 100.
  (let* ((c (chart :line :series (list (series "a" '((0 . 10) (1 . 20) (2 . 150))))
                         :y-axis (axis :min 0 :max 100)
                         :x-axis (axis :ticks '(0 2))
                         :width 160 :height 100))
         (html (svg c)))
    (ok (equal (text-labels html) '("0" "2" "0" "20" "40" "60" "80" "100")))
    ;; YB 60, YT 16: 150 is clamped to the top.
    (ok (contains (q "points='56,56 100,51 144,16'") html)))
  ;; Only MIN: the other side is niced from the data.
  (let ((html (svg (chart :scatter :series (list (series "a" '((0 . 3) (1 . 7))))
                                   :y-axis (axis :min 1)))))
    (ok (equal (last (text-labels html) 4) '("2" "4" "6" "8")))))

(deftest explicit-ticks
  (let ((html (svg (chart :scatter :series (list (series "a" '((0 . 0) (10 . 10))))
                                   :x-axis (axis :ticks '(10 0 2.5d0 5 5 99))
                                   :y-axis (axis :ticks '(1/3))))))
    ;; Sorted, de-duplicated, outside-the-domain dropped, FORMAT-NUMBER labels.
    (ok (equal (text-labels html) '("0" "2.5" "5" "10" "0.333333")))))

(deftest axis-format
  (let ((html (svg (chart :scatter :series (list (series "a" '((0 . 0) (10 . 10))))
                                   :x-axis (axis :ticks '(0 10) :format "~D%")
                                   :y-axis (axis :ticks '(0 10)
                                                 :format (lambda (v) (format nil "<~D>" v)))))))
    (ok (equal (text-labels html) '("0%" "10%" "&lt;0&gt;" "&lt;10&gt;")))
    (ok (equal (tooltips html) '("0%, &lt;0&gt;" "10%, &lt;10&gt;")) "tooltips use FORMAT too"))
  (ok (signals (svg (chart :scatter :series (list (series "a" '((0 . 0))))
                                    :x-axis (axis :format (lambda (v) v))))
               'canvas:canvas-error)))
