(in-package #:canvas-backend-svg/tests)

;;; 0.6.0 (#13): no tick label is cut at an edge of the picture.

(defun tick-texts (chart)
  "(string anchor x) of every level text of CHART's picture, without the legend."
  (loop for e in (elements-named (node chart) "text")
        unless (or (attr e "transform") (null (attr e "text-anchor")))
          collect (list (canvas:to-html (stack-html:html-element-children e))
                        (attr e "text-anchor") (parse-integer (attr e "x")))))

(defun dates-chart (&rest keys)
  (apply #'chart :line :width 480 :height 260 :x-axis (axis :scale :time)
         :series (list (series "open" (loop for n from 0 to 14 collect (cons (+ (ut 2026 12 1) (* n 86400)) n))))
         keys))

(deftest last-label-is-inside
  (let ((dates (remove-if-not (lambda (text) (contains "2026-" (first text))) (tick-texts (dates-chart)))))
    (ok (equal '("2026-12-21" "end" 478) (first (last dates))))
    (ok (equal '("2026-12-14" "middle" 328) (first (last dates 2))) "the others stay"))
  (testing "a label with room is where it was"
    (ok (member '("10" "middle" 624)
                (tick-texts (chart :line :series (list (series "s" '((0 . 0) (10 . 1))))))
                :test #'equal))))

(deftest first-label-is-inside
  (let ((texts (tick-texts (chart :line :x-axis (axis :format (lambda (v) (format nil "value number ~D of ten" v)))
                                        :series (list (series "s" '((0 . 0) (10 . 1))))))))
    (ok (member '("value number 0 of ten" "start" 2) texts :test #'equal))
    (ok (member '("value number 10 of ten" "end" 638) texts :test #'equal))))

(deftest wide-value-labels-have-room
  (flet ((left (chart)                    ; where the labels of the y axis end
           (loop for (nil anchor x) in (tick-texts chart) when (equal anchor "end") minimize x))
         (values-to (n &rest keys)
           (apply #'chart :bar :series (list (series "s" (list (cons "a" n)))) keys)))
    (ok (= 47 (left (values-to 8))))
    (ok (= 47 (left (values-to 8000000 :y-axis (axis :format "~D")))) "seven digits fit as they did")
    (let ((nine (left (values-to 800000000 :y-axis (axis :format "~D")))))
      (ok (<= 60 nine 66) "nine digits push the plot to the right"))
    (testing "beside the axis' own label"
      (ok (= 63 (left (values-to 800000 :y-axis (axis :label "items" :format "~D")))))
      (ok (<= 80 (left (values-to 800000000 :y-axis (axis :label "items" :format "~D")))) "clear of the label"))
    (testing "not more than half of the picture"
      (ok (<= (left (values-to 8 :width 200 :y-axis (axis :format (lambda (v) (format nil "~D ~A" v (make-string 80 :initial-element #\x))))))
              100)))))

(deftest long-category-names-stay-inside
  (dolist (name (list "a" "canvas-backend-svg" (make-string 60 :initial-element #\m)))
    (let ((chart (chart :bar :width 320
                             :series (list (series "s" (loop for i below 6 collect (cons (format nil "~A~D" name i) i)))))))
      (loop for e in (elements-named (node chart) "text")
            for transform = (attr e "transform")
            when (and transform (eql 0 (search "translate(" transform)))
              do (let ((x (parse-integer transform :start 10 :junk-allowed t))
                       (text (stack-html:html-text-data (first (stack-html:html-element-children e)))))
                   ;; 7 pixels a character at 45 degrees
                   (ok (<= (* 5 (length text)) x)))))))
