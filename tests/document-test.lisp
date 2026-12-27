(in-package #:canvas-backend-svg/tests)

;;; CHART-DOCUMENT (0.5.0, #6): a chart as one SVG file that needs nothing else.

(defun document (chart &rest keys)
  "The root element of CHART's document, read by an XML parser."
  (xml-protocol:document-root-element (xml-protocol:decode (apply #'chart-document chart keys))))

(defun xml-elements (root)
  "ROOT and every element below it, in document order."
  (cons root (loop for child in (xml-protocol:xml-element-children root)
                   when (xml-protocol:xml-element-p child) append (xml-elements child))))

(defun xml-named (root name)
  (remove name (xml-elements root) :key #'xml-protocol:xml-element-local-name :test-not #'string=))

(defun xattr (element name)
  (xml-protocol:xml-attr element name))

(defun xtexts (root name)
  (mapcar #'xml-protocol:xml-element-text (xml-named root name)))

(defun colours (root)
  "The colour attributes of the elements that carry DATA-SERIES, without repeats."
  (remove-duplicates (loop for element in (xml-elements root)
                           when (xattr element "data-series") collect (xattr element "color"))
                     :test #'equal :from-end t))

(defun two-lines (&rest keys)
  (apply #'chart :line
         :series (list (series "a" '((0 . 0) (1 . 1))) (series "b" '((0 . 1) (1 . 0))))
         keys))

(defun more-kinds ()
  (list (chart :stacked-bar :title "Work" :series (list (series "a" '(("Mon" . 3) ("Tue" . 1)))
                                                        (series "b" '(("Mon" . 2) ("Tue" . -1)))))
        (chart :box :series (list (series "t" '(("a" 1 2 3 4 30) ("b" 2 3 5 8 9)))))
        (chart :heatmap :series (list (series "h" '((("x" . "y") . 1) (("x" . "z") . 2)))))
        ;; labels wider than their bands, so tilted
        (chart :bar :width 200
               :series (list (series "s" (loop for i below 9
                                               collect (cons (format nil "category ~D" i) i)))))))

(deftest document-stands-alone
  (dolist (scheme '(:light :dark :both))
    (dolist (chart (append (gallery) (more-kinds)))
      (let* ((text (chart-document chart :scheme scheme))
             (root (document chart :scheme scheme)))
        (ok (string= "svg" (xml-protocol:xml-element-local-name root)))
        (ok (every (lambda (e) (equal canvas:+svg-namespace+
                                      (xml-protocol:xml-element-namespace-uri e)))
                   (xml-elements root)))
        (ok (subsetp (remove-duplicates
                      (mapcar #'xml-protocol:xml-element-local-name (xml-elements root))
                      :test #'string=)
                     '("svg" "title" "desc" "style" "rect" "text" "g" "line" "circle" "polyline" "polygon")
                     :test #'string=))
        (ok (loop for e in (xml-elements root)
                  never (loop for a in (xml-protocol:xml-element-attributes e)
                              for name = (xml-protocol:xml-attribute-local-name a)
                              thereis (or (member name '("href" "style" "src") :test #'string=)
                                          (eql 0 (search "on" name))))))
        (ok (notany (lambda (css) (or (contains "url(" css) (contains "@import" css)))
                    (xtexts root "style")))
        (ok (= 1 (occurrences "http" text)) "the namespace is the only URL")))))

(deftest document-size-and-names
  (let ((root (document (two-lines :title "Sales" :description "By month." :width 400 :height 200))))
    (ok (equal "400" (xattr root "width")))
    (ok (equal "232" (xattr root "height")) "the title has its own 32 pixels")
    (ok (equal "0 0 400 232" (xattr root "viewBox")))
    (ok (equal "img" (xattr root "role")))
    (ok (equal "chart-sales-title chart-sales-desc" (xattr root "aria-labelledby")))
    (destructuring-bind (title desc &rest more)
        (remove-if-not #'xml-protocol:xml-element-p (xml-protocol:xml-element-children root))
      (declare (ignore more))
      (ok (equal "chart-sales-title" (xattr title "id")))
      (ok (equal "Sales" (xml-protocol:xml-element-text title)))
      (ok (equal "chart-sales-desc" (xattr desc "id")))
      (ok (equal "By month." (xml-protocol:xml-element-text desc))))
    (ok (equal "Sales" (first (xtexts root "text"))) "the title is drawn too"))
  (testing "without a title nothing is drawn for it, and the picture is still named"
    (let ((root (document (two-lines :width 400 :height 200) :id "plain")))
      (ok (equal "200" (xattr root "height")))
      (ok (equal "plain" (xattr root "id")))
      (ok (equal "Line chart" (first (xtexts root "title"))))
      (ok (not (member "Line chart" (xtexts root "text") :test #'string=)))))
  (testing "a long title is broken into lines"
    (let* ((title "Issues opened and closed in every repository of the stack since the start")
           (root (document (two-lines :title title :width 320 :height 200)))
           (lines (loop for text in (xml-named root "text")
                        when (equal "16" (xattr text "font-size"))
                          collect (xml-protocol:xml-element-text text))))
      (ok (< 1 (length lines)))
      (ok (equal title (format nil "~{~A~^ ~}" lines)))
      (ok (equal (princ-to-string (+ 200 8 (* 24 (length lines)))) (xattr root "height"))))))

(deftest document-schemes
  (flet ((surface (root) (find "c-surface" (xml-named root "rect")
                               :key (lambda (e) (xattr e "id")) :test #'equal)))
    (testing "one scheme: attributes only"
      (loop for (scheme bg fg) in '((:light "#ffffff" "#18181b") (:dark "#111114" "#ededf0"))
            for root = (document (two-lines) :id "c" :scheme scheme)
            do (ok (equal bg (xattr (surface root) "fill")))
               (ok (equal fg (xattr root "color")))
               (ok (equal '("#E69F00" "#56B4E9") (colours root)))
               (ok (null (xml-named root "style")))))
    (testing "both: light, and dark where the reader prefers it"
      (let* ((root (document (two-lines) :id "c"))
             (css (first (xtexts root "style"))))
        (ok (equal "#ffffff" (xattr (surface root) "fill")))
        (ok (eql 0 (search "@media (prefers-color-scheme: dark) {" css)))
        (ok (contains "#c { color: #ededf0; }" css))
        (ok (contains "#c-surface { fill: #111114; }" css))
        (ok (not (contains "data-series" css)) "these two colours are the same in both")))
    (testing "a palette colour that differs has a rule; more series than colours start again"
      (let* ((nine (nine-series-chart))
             (css (first (xtexts (document nine :id "c") "style"))))
        (ok (contains "#c [data-series=\"8\"] { color: #E6EDF3; }" css))
        (ok (= 1 (occurrences "data-series" css)))
        (ok (equal canvas:*chart-palette* (colours (document nine))))
        (ok (equal canvas:*chart-palette-dark* (colours (document nine :scheme :dark))))))
    (testing "a series' own colour stays in both"
      (let ((root (document (chart :line :series (list (series "own" '((0 . 0) (1 . 1)) :color "#123456"))
                                         :legend t))))
        (ok (null (colours root)) "no rule can reach it")
        (ok (< 1 (count "#123456" (xml-elements root)
                        :key (lambda (e) (xattr e "color")) :test #'equal)))))
    (testing "the theme's colours and font"
      (let* ((theme (canvas:derive-theme
                     canvas:*default-theme*
                     :tokens (list (canvas:make-theme-token :bg :color
                                                            (canvas:parse-theme-color "#fff8e7")
                                                            (canvas:parse-theme-color "#201a10"))
                                   (canvas:make-theme-token :font :font-family '("A \"b\" <c>" "serif")))))
             (root (document (two-lines) :id "c" :theme theme)))
        (ok (equal "#fff8e7" (xattr (surface root) "fill")))
        (ok (contains "#201a10" (first (xtexts root "style"))))
        (ok (equal (canvas:theme-css-value theme :font) (xattr root "font-family")))))))

(deftest document-hostile-text
  (let* ((bad (list +hostile+ "</text><script>" "]]>" "&lt;&#60;" "<!--" "</style></svg>"))
         (root (document (chart :bar :title +hostile+ :description "</desc><script>"
                                     :legend t :width 2000
                                     :x-axis (axis :label "</text>") :y-axis (axis :label "<a href='x'>")
                                     :series (list (series +hostile+ (loop for b in bad collect (cons b 1))))))))
    (ok (null (xml-named root "script")))
    (ok (null (xml-named root "a")))
    (ok (equal "</desc><script>" (first (xtexts root "desc"))))
    (ok (subsetp (list* +hostile+ "</text>" "<a href='x'>" bad) (xtexts root "text") :test #'string=)
        "every text is read back as it was given"))
  (testing "what XML cannot hold is replaced"
    (let ((root (document (chart :bar :series (list (series "s" (list (cons (format nil "a~Cb~Cc" (code-char 0) (code-char 27)) 1))))))))
      (ok (member (format nil "a~Cb~:*~Cc" (code-char #xFFFD)) (xtexts root "text") :test #'string=))))
  (testing "letters of any script stay"
    (let ((name (map 'string #'code-char '(#x416 #x20 #x65E5 #x1F600))))
      (ok (member name (xtexts (document (chart :bar :series (list (series "s" (list (cons name 1))))))
                               "text")
                  :test #'string=)))))

(deftest document-is-deterministic
  (dolist (make (list #'line-chart #'bar-chart #'nine-series-chart))
    (let* ((chart (funcall make))
           (inline (svg chart))
           (first (chart-document chart)))
      (ok (string= first (chart-document (funcall make))))
      (ok (string= inline (svg chart)) "the inline picture is as before"))))

(deftest document-refusals
  (ok (signals (chart-document (two-lines) :scheme :sepia) 'type-error))
  (ok (signals (chart-document (two-lines) :theme :default) 'type-error))
  (ok (signals (chart-document "chart") 'type-error))
  (ok (signals (chart-document (two-lines) :id "a b") 'canvas:canvas-error))
  (ok (signals (chart-document (chart :line :series (list (series "s" '((0 . 1)) :color "url(x)"))))
               'canvas:invalid-chart))
  (let ((canvas:*chart-palette* '("red}</style>")))
    (ok (signals (chart-document (two-lines)) 'canvas:canvas-error))))
