(in-package #:canvas-backend-svg/tests)

;;; 0.6.0 (canvas-protocol#80): horizontal bars, values at the ends of bars, lines at the values.

(defun ranking (&rest keys)
  (apply #'chart :bar :orientation :horizontal
         :series (list (series "done" '(("core-readability" . 67) ("wasm-3" . 38) ("x" . 0))))
         keys))

(defun stacked-ranking (&rest keys)
  (apply #'chart :stacked-bar :orientation :horizontal
         :series (list (series "done" '(("a" . 3) ("b" . 1))) (series "open" '(("a" . 2) ("b" . -1))))
         keys))

(defun rects (chart)
  "(x y width height) of the bars of CHART, those of the legend not."
  (loop for e in (elements-named (node chart) "rect")
        unless (attr e "data-series")
          collect (loop for name in '("x" "y" "width" "height") collect (parse-integer (attr e name)))))

(deftest horizontal-golden
  (ok (equal (q (s+ "<figure data-chart='bar'><svg id='chart-bar' viewBox='0 0 200 82' role='img'"
                    " aria-labelledby='chart-bar-title chart-bar-desc' fill='currentColor' font-family='sans-serif' font-size='12'>"
                    "<title id='chart-bar-title'>Bar chart</title>"
                    "<desc id='chart-bar-desc'>Bar chart of 1 series: s (1 bar).</desc>"
                    "<g><line x1='56' y1='16' x2='56' y2='42' stroke='currentColor' stroke-opacity='0.15'></line>"
                    "<line x1='120' y1='16' x2='120' y2='42' stroke='currentColor' stroke-opacity='0.15'></line>"
                    "<line x1='184' y1='16' x2='184' y2='42' stroke='currentColor' stroke-opacity='0.15'></line></g>"
                    "<g><line x1='56' y1='42' x2='184' y2='42' stroke='currentColor'></line>"
                    "<line x1='56' y1='42' x2='56' y2='48' stroke='currentColor'></line><text x='56' y='62' text-anchor='middle'>0</text>"
                    "<line x1='120' y1='42' x2='120' y2='48' stroke='currentColor'></line><text x='120' y='62' text-anchor='middle'>1</text>"
                    "<line x1='184' y1='42' x2='184' y2='48' stroke='currentColor'></line><text x='184' y='62' text-anchor='middle'>2</text></g>"
                    "<g><line x1='56' y1='42' x2='56' y2='16' stroke='currentColor'></line>"
                    "<line x1='50' y1='29' x2='56' y2='29' stroke='currentColor'></line><text x='47' y='33' text-anchor='end'>a</text></g>"
                    "<g data-series='1'><rect x='56' y='19' width='128' height='20' fill='currentColor'><title>a, 2</title></rect></g>"
                    "<g><text x='188' y='33' text-anchor='start'>2</text></g>"
                    "</svg></figure>"))
             (svg (chart :bar :orientation :horizontal :width 200 :value-labels t :value-lines t
                              :x-axis (axis :ticks '(0 1 2)) :series (list (series "s" '(("a" . 2)))))))))

(deftest horizontal-bars
  (destructuring-bind (first second third) (rects (ranking))
    (ok (= (first first) (first second) (first third)) "every bar starts at 0")
    (ok (< (second first) (second second) (second third)) "the first category is at the top")
    (ok (< (abs (- (/ (third first) (third second)) (/ 67 38))) 1/50) "in the ratio of the values")
    (ok (zerop (third third))))
  (testing "a stack goes on where the last bar ends"
    (destructuring-bind (done-a done-b open-a open-b) (rects (stacked-ranking))
      (ok (= (+ (first done-a) (third done-a)) (first open-a)))
      (ok (= (+ (first open-b) (third open-b)) (first done-b)))))
  (testing "series of a category lie below each other"
    (destructuring-bind (a b) (rects (chart :bar :orientation :horizontal
                                                 :series (list (series "a" '(("x" . 1))) (series "b" '(("x" . 1))))))
      (ok (= (+ (second a) (fourth a)) (second b)))))
  (ok (equal '("core-readability, 67" "wasm-3, 38" "x, 0") (tooltips (svg (ranking))))))

(deftest horizontal-names
  (let* ((long (make-string 80 :initial-element #\m))
         (html (svg (chart :bar :orientation :horizontal :width 400
                                :series (list (series "s" (list (cons "fix-schema-protocol" 1) (cons long 2))))))))
    (ok (contains ">fix-schema-protocol</text>" html) "read whole")
    (ok (contains (format nil "m…<title>~A</title></text>" long) html) "cut, with all of it as the tooltip")))

(deftest bar-value-labels
  (loop for keys in '(() (:orientation :horizontal))
        for chart = (apply #'chart :stacked-bar :value-labels t :width 300
                           :series (list (series "done" '(("a" . 3) ("b" . 1))) (series "open" '(("a" . 2) ("b" . -1))))
                           keys)
        for texts = (text-labels (svg chart))
        do (ok (search '("5" "1" "-1") texts :test #'equal) "the totals"))
  (ok (null (search '("67" "38") (text-labels (svg (ranking :value-labels t :height 70))) :test #'equal))
      "left out where they would lie on each other")
  (ok (contains ">67 %</text>" (svg (ranking :value-labels t :x-axis (axis :format "~D %"))))))

(deftest horizontal-hostile-text
  (let* ((chart (chart :stacked-bar :orientation :horizontal :title +hostile+ :value-labels t :value-lines t
                                    :x-axis (axis :label +hostile+ :format (lambda (v) (format nil "~D~A" v +hostile+)))
                                    :y-axis (axis :label +hostile+)
                                    :series (list (series +hostile+ (list (cons +hostile+ 1) (cons (s+ +hostile+ +hostile+ +hostile+ +hostile+) 2))))))
         (tree (node chart)))
    (ok (null (canvas:csp-violations tree)))
    (ok (null (elements-named tree "script")))
    (ok (not (contains "<script" (svg chart))))
    (ok (null (xml-named (document chart) "script")) "nor in the file")))

(deftest horizontal-document
  (let ((root (document (stacked-ranking :title "Work" :value-labels t :value-lines t))))
    (ok (subsetp '("a" "b" "5" "-1" "done" "open" "Work") (xtexts root "text") :test #'equal))
    (ok (= 1 (length (remove-duplicates (loop for e in (xml-named root "rect")
                                              when (equal "1" (xattr e "data-series")) collect (xattr e "color"))
                                        :test #'equal))))))
