(in-package #:canvas-backend-svg/tests)

;;; 0.2.0: per-series marks and markers (egao1980/canvas-protocol#24).

(defun wave (n)
  (loop for i below n collect (cons i (sin (/ i 50d0)))))

(defun golden-box-chart (&rest series-args)
  "The line golden's geometry (pixels 72,64 128,16 184,40) with SERIES-ARGS."
  (chart :line :title "Temps"
               :series (list (apply #'series "a" '((0 . 0) (5 . 10) (10 . 5)) series-args))
               :x-axis (axis :label "Day" :ticks '(0 10))
               :y-axis (axis :label "C" :ticks '(0 10))
               :width 200 :height 120))

(deftest issue-24-dense-line-has-no-circles
  (let* ((c (chart :line :series (list (series "s" (wave 2000)))))
         (html (svg c))
         (n (node c)))
    (ok (zerop (occurrences "<circle" html)) "no <circle> with :auto above the limit")
    (ok (= 1 (length (elements-named n "polyline"))) "one polyline")
    (ok (contains "stroke-width='2'><title>s</title></polyline>" (substitute #\' #\" html))
        "the markerless polyline carries the series name")
    (ok (zerop (occurrences "<circle" (svg (chart :line :series (list (series "s" (wave 50) :markers nil)))))))
    (ok (= 2000 (occurrences "<circle" (svg (chart :line :series (list (series "s" (wave 2000) :markers t)))))))))

(deftest defaults-unchanged
  (ok (string= +line-golden+ (svg (golden-box-chart))) "golden as before")
  (ok (string= +line-golden+ (svg (golden-box-chart :mark :line))) ":mark :line = line chart default")
  (ok (string= +line-golden+ (svg (golden-box-chart :markers t))) ":auto under the limit = T")
  (let ((c (chart :line :series (list (series "s" (wave 100))))))
    (ok (= 100 (occurrences "<circle" (svg c))) "100 points keep their markers"))
  (let ((*print-pretty* nil))
    (ok (string= (svg (chart :line :series (list (series "s" (wave 2000)))))
                 (svg (chart :line :series (list (series "s" (wave 2000))))))
        "deterministic")))

(deftest step-and-area-marks
  (let ((html (svg (golden-box-chart :mark :step))))
    (ok (contains (q "<polyline points='72,64 128,64 128,16 184,16 184,40'") html) "step-after")
    (ok (= 3 (occurrences "r='3'" (substitute #\' #\" html)))))
  (let ((html (substitute #\' #\" (svg (golden-box-chart :mark :area :markers nil)))))
    (ok (contains "<polygon points='72,64 72,64 128,16 184,40 184,64' fill='currentColor' fill-opacity='0.25' stroke='none'></polygon>" html))
    (ok (contains "<polyline points='72,64 128,16 184,40'" html))
    (ok (zerop (occurrences "<circle" html)))))

(deftest scatter-with-fit-line
  (let* ((c (chart :scatter :series (list (series "obs" '((0 . 1) (1 . 3) (2 . 2) (3 . 4)))
                                          (series "fit" '((0 . 1) (3 . 4)) :mark :line :markers nil))))
         (html (substitute #\' #\" (svg c))))
    (ok (contains "<figure data-chart='scatter'>" html))
    (ok (= 4 (occurrences "r='4' fill='currentColor'><title>" html)) "scatter points")
    (ok (zerop (occurrences "r='3'" html)) "no markers on the fit")
    (ok (= 1 (occurrences "<polyline" html)))
    (ok (contains "obs (4 points), fit (2 points)." html))
    ;; legend: scatter circle swatch, then a line swatch without marker
    (ok (contains "<circle data-series='1' cx='61' cy='11' r='4' fill='currentColor'></circle><text x='70' y='16'>obs</text>" html))
    (ok (contains "<line data-series='2' x1='107' y1='11' x2='117' y2='11' stroke='currentColor' stroke-width='2'></line><text x='121' y='16'>fit</text>" html))
    (ok (null (canvas:csp-violations (node c))))))

(deftest histogram-with-density-overlay
  (let* ((c (chart :histogram :bins 4
                              :series (list (series "values" '(0 1 1 2 2 2 3 4))
                                            (series "density" '((-1 . 9) (0 . 1) (2 . 3) (4 . 1) (5 . 9))
                                                    :mark :line :markers nil))))
         (n (node c))
         (html (substitute #\' #\" (svg c))))
    (ok (contains "<figure data-chart='histogram'>" html))
    (ok (= 4 (occurrences "fill='currentColor'><title>" html)) "4 bins, overlay without markers")
    (let ((poly (first (elements-named n "polyline"))))
      (ok poly)
      (ok (= 3 (length (uiop:split-string (attr poly "points") :separator " ")))
          "overlay points outside [lo, hi] dropped"))
    (ok (contains "values (8 values), density (5 points)." html))
    (ok (contains "<rect data-series='1'" html) "binned series keeps its rect swatch")
    (ok (contains "<line data-series='2'" html) "overlay line swatch")
    (ok (null (canvas:csp-violations n)))))

(deftest histogram-as-step-with-density
  ;; The issue's other shape: a precomputed step histogram plus a density line.
  (let* ((c (chart :line :series (list (series "counts" '((0 . 1) (1 . 3) (2 . 2) (3 . 2)) :mark :step)
                                       (series "density" (wave 200) :mark :line))))
         (html (svg c)))
    (ok (= 2 (occurrences "<polyline" html)))
    (ok (= 4 (occurrences "r=\"3\" fill=\"currentColor\"><title>" html))
        "step markers only (density has 200 > limit)")
    (ok (= 2 (occurrences "<line data-series" html)) "two line swatches")))

(deftest legend-swatches
  (let ((html (substitute #\' #\" (svg (chart :line :series (list (series "a" '((0 . 1) (1 . 2)))
                                                                  (series "b" '((0 . 2) (1 . 1)) :mark :area)))))))
    (ok (contains "<line data-series='1' x1='56' y1='11' x2='66' y2='11' stroke='currentColor' stroke-width='2'></line><circle data-series='1' cx='61' cy='11' r='3' fill='currentColor'></circle><text" html)
        "line swatch with marker")
    (ok (contains "<rect data-series='2' x='93' y='6' width='10' height='10' fill='currentColor' fill-opacity='0.25'></rect><line data-series='2' x1='93' y1='6' x2='103' y2='6' stroke='currentColor' stroke-width='2'></line><text" html)
        "area swatch")))

(deftest mark-bad-arguments
  (ok (signals (series "a" '((0 . 1)) :mark :bar) 'type-error))
  (ok (signals (series "a" '((0 . 1)) :markers :maybe) 'type-error))
  (ok (signals (chart :bar :series (list (series "b" '(("x" . 1)) :mark :line))) 'canvas:invalid-chart))
  (ok (signals (chart :histogram :series (list (series "d" '(1 2) :mark :line))) 'canvas:invalid-chart)))

(deftest marks-freeze-and-render
  (let ((c (chart :scatter :series (list (series "o" '((0 . 1) (1 . 2)))
                                         (series "f" '((0 . 1) (1 . 2)) :mark :area)))))
    (ok (null (canvas:csp-violations (node c))))
    (ok (string= (svg c) (svg c)))))
