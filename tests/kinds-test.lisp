(in-package #:canvas-backend-svg/tests)

;;; 0.3.0: the kinds of canvas-protocol 0.16.0 (#9), worked out by hand.

(defun body (html)
  "HTML from the first series group on, with ' for the double quotes."
  (let ((html (substitute #\' #\" html)))
    (subseq html (search "<g data-series" html))))

(deftest golden-stacked-bar
  ;; X0 56, X1 156, YB 80, YT 40 (legend). Bands of 50, bars of 40 from +5.
  ;; y: values 2 5 4 -1 and 0, domain given as [-5, 5]: y = 60 - 4 v.
  (let ((chart (chart :stacked-bar :series (list (series "a" '(("x" . 2) ("y" . 4)))
                                                 (series "b" '(("x" . 3) ("y" . -1))))
                                   :y-axis (axis :min -5 :max 5) :width 172 :height 120)))
    (ok (string= (s+ "<g data-series='1'>"
                     "<rect x='61' y='52' width='40' height='8' fill='currentColor'><title>x, 2</title></rect>"
                     "<rect x='111' y='44' width='40' height='16' fill='currentColor'><title>y, 4</title></rect></g>"
                     "<g data-series='2'>"
                     "<rect x='61' y='40' width='40' height='12' fill='currentColor'><title>x, 3</title></rect>"
                     "<rect x='111' y='60' width='40' height='4' fill='currentColor'><title>y, -1</title></rect></g>"
                     "<g><rect data-series='1' x='56' y='6' width='10' height='10' fill='currentColor'></rect><text x='70' y='16'>a</text>"
                     "<rect data-series='2' x='93' y='6' width='10' height='10' fill='currentColor'></rect><text x='107' y='16'>b</text></g>"
                     "</svg></figure>")
                 (body (svg chart))))
    (ok (contains "Stacked bar chart of 2 series: a (2 bars), b (2 bars)." (svg chart)))))

(deftest golden-box
  ;; X0 56, X1 156, YB 136, YT 16, domain [0, 20]: y = 136 - 6 v. One band of 100, share 80,
  ;; box from 56 + 10 + 8 = 74 to 138, middle 106, caps 16 in.
  (let ((chart (chart :box :series (list (series "t" '(("x" 1 2 3 4 20))))
                           :y-axis (axis :min 0 :max 20) :width 172 :height 176)))
    (ok (string= (s+ "<g data-series='1'>"
                     "<g><title>x: median 3, box 2 to 4, whiskers 1 to 4</title>"
                     "<line x1='106' y1='130' x2='106' y2='124' stroke='currentColor' stroke-width='1'></line>"
                     "<line x1='90' y1='130' x2='122' y2='130' stroke='currentColor' stroke-width='1'></line>"
                     "<line x1='106' y1='112' x2='106' y2='112' stroke='currentColor' stroke-width='1'></line>"
                     "<line x1='90' y1='112' x2='122' y2='112' stroke='currentColor' stroke-width='1'></line>"
                     "<rect x='74' y='112' width='64' height='12' fill='currentColor' fill-opacity='0.25' stroke='currentColor'></rect>"
                     "<line x1='74' y1='118' x2='138' y2='118' stroke='currentColor' stroke-width='2'></line></g>"
                     "<circle cx='106' cy='16' r='3' fill='currentColor'><title>x, 20</title></circle></g>"
                     "</svg></figure>")
                 (body (svg chart))))
    (ok (contains "Box plot of 1 series: t (1 box)." (svg chart)))))

(deftest golden-heatmap
  ;; Left margin 17 + 7 * 7 = 66 ("morning"), X1 166, YT 40, YB 80: cells of 50 by 20.
  (let ((chart (chart :heatmap :series (list (series "h" '((("a" . "morning") . 0)
                                                           (("b" . "morning") . 5)
                                                           (("a" . "noon") . 10))))
                               :color-axis (axis :label "runs") :width 182 :height 120)))
    (ok (string= (s+ "<g data-series='1'>"
                     "<rect x='66' y='40' width='50' height='20' fill='#440154'><title>a, morning: 0</title></rect>"
                     "<rect x='116' y='40' width='50' height='20' fill='#21918C'><title>b, morning: 5</title></rect>"
                     "<rect x='66' y='60' width='50' height='20' fill='#FDE725'><title>a, noon: 10</title></rect></g>"
                     "<g><text x='66' y='16'>runs</text><text x='100' y='16'>0</text>"
                     "<rect x='113' y='6' width='10' height='10' fill='#440154'></rect>")
                 (let ((body (body (svg chart))))
                   (subseq body 0 (+ (search "</rect>" body :start2 (search ">0</text>" body)) 7)))))
    (ok (equal '("a" "b" "morning" "noon" "runs" "0" "10") (text-labels (svg chart))))
    (ok (contains "Heat map of 1 series: h (3 cells)." (svg chart)))))

(deftest new-kinds-are-safe
  (loop for (kind points) in '((:stacked-bar (("<b>" . 1))) (:box (("<b>" 1 2))) (:heatmap ((("<b>" . "<i>") . 1))))
        for full = (chart kind :series (list (series "<u>" points)) :legend t)
        for empty = (chart kind :series (list (series "none" '())) :legend t)
        do (ok (null (canvas:csp-violations (node full))))
           (ok (not (or (contains "<b>" (svg full)) (contains "<i>" (svg full)) (contains "<u>" (svg full)))))
           (ok (contains "<svg" (canvas:freeze (lambda () (node full)))))
           (ok (contains "</svg>" (svg empty)) "no points")))

(deftest series-labels-are-tooltips
  (loop for (kind points) in '((:stacked-bar (("x" . 1))) (:box (("x" 1 2))) (:heatmap ((("x" . "y") . 1))))
        do (ok (contains "<title>mine</title>"
                         (svg (chart kind :series (list (series "s" points :labels '("mine")))))))))

(deftest grid-with-shared-axes
  (let* ((canvas:*chart-backend* *svg-backend*)
         (grid (canvas:make-chart-grid
                (list (chart :line :title "one" :series (list (series "a" '((0 . 0) (1 . 1)))))
                      (chart :line :title "two" :series (list (series "b" '((0 . 0) (1 . 100))))))
                :share-y t))
         (html (canvas:to-html grid)))
    (ok (= 2 (occurrences "<svg" html)))
    (ok (= 2 (occurrences ">100</text>" html)) "both y axes reach 100")))
