(in-package #:canvas-backend-svg/tests)

;;; A draw list as SVG (0.7.0, #16): the markup. The pixels are in drawing-browser-test.lisp.

(defparameter *red* '(:rgba 255 0 0 1))
(defparameter *half* '(:rgba 0 0 255 1/2))

(defun drawn (operations &rest keys)
  "The text of OPERATIONS drawn 40 by 30 (or by KEYS), with the ids of the drawing \"d\"."
  (canvas:to-html (apply #'canvas:drawing-node operations
                         (append keys (list :width 40 :height 30 :id "d" :backend *svg-drawing-backend*)))))

(defun inside (operations &rest keys)
  "DRAWN without the root element."
  (let ((text (apply #'drawn operations keys)))
    (subseq text (1+ (position #\> text)) (search "</svg>" text :from-end t))))

(deftest drawing-registers
  (ok (eq *svg-drawing-backend* canvas:*drawing-backend*) "loading the library is enough")
  (ok (typep *svg-drawing-backend* 'canvas:drawing-backend))
  (ok (equal '(:image) (canvas:renderer-unsupported-features *svg-drawing-backend*)))
  (ok (typep (canvas:renderer-measurer *svg-drawing-backend*) 'canvas:text-measurer)))

(deftest drawing-root
  (ok (equal "<svg data-drawing=\"\" width=\"40\" height=\"30\" display=\"block\"></svg>" (drawn '())))
  (ok (search " width=\"100%\" height=\"0\""
              (canvas:to-html (canvas:drawing-node '() :backend *svg-drawing-backend*)))
      "no width: the width there is")
  (ok (null (search "viewBox" (drawn (list (canvas:draw-rect 0 0 1 1 *red*)))))
      "a unit is a pixel, whatever room there is"))

(deftest-parametrize drawing-markup
    ((operations expected)
     :ids ("rect" "half" "stroke" "stroke-keys" "dashes" "oval" "line" "path" "evenodd" "numbers"
           "transform" "nested-transform" "restored" "grouped" "layer" "text" "text-style" "spaces" "shadow")
     ((list (canvas:draw-rect 1 2 3 4 *red*)) "<rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect>")
     ((list (canvas:draw-rect 1 2 3 4 *half*))
      "<rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#0000ff\" fill-opacity=\"0.5\"></rect>")
     ((list (canvas:draw-rect 1 2 3 4 (canvas:make-stroke-paint *red*)))
      "<rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"none\" stroke=\"#ff0000\" stroke-width=\"1\"></rect>")
     ((list (canvas:draw-line 0 0 5 5 (canvas:make-stroke-paint *red* :width 3 :cap :round :join :bevel)))
      "<line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\" fill=\"none\" stroke=\"#ff0000\" stroke-width=\"3\" stroke-linecap=\"round\" stroke-linejoin=\"bevel\"></line>")
     ((list (canvas:draw-line 0 0 5 5 (canvas:make-stroke-paint *half* :dashes '(4 2) :dash-offset 1 :miter-limit 2)))
      "<line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\" fill=\"none\" stroke=\"#0000ff\" stroke-opacity=\"0.5\" stroke-width=\"1\" stroke-miterlimit=\"2\" stroke-dasharray=\"4 2\" stroke-dashoffset=\"1\"></line>")
     ((list (canvas:draw-oval 0 0 10 20 *red*)) "<ellipse cx=\"5\" cy=\"10\" rx=\"5\" ry=\"10\" fill=\"#ff0000\"></ellipse>")
     ((list (canvas:draw-line 0 0 5 5 *red*))
      "<line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\" fill=\"none\" stroke=\"#ff0000\" stroke-width=\"1\"></line>")
     ((list (canvas:draw-path '((:move 0 0) (:line 1 2) (:quad 1 2 3 4) (:cubic 1 2 3 4 5 6) (:close)) *red*))
      "<path d=\"M0 0L1 2Q1 2 3 4C1 2 3 4 5 6Z\" fill=\"#ff0000\"></path>")
     ((list (canvas:draw-path '((:move 10 5) (:arc 0 0 10 10 0 90)) *red* :fill-rule :evenodd))
      "<path d=\"M10 5A5 5 0 0 1 5 10\" fill=\"#ff0000\" fill-rule=\"evenodd\"></path>")
     ((list (canvas:draw-rect 1/3 -2.5d0 1000000 1/100000 *red*))
      "<rect x=\"0.3333333\" y=\"-2.5\" width=\"1000000\" height=\"0.00001\" fill=\"#ff0000\"></rect>")
     ((list (canvas:draw-translate 5 6) (canvas:draw-rect 1 2 3 4 *red*))
      "<g transform=\"translate(5 6)\"><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect></g>")
     ((list (canvas:draw-translate 5 6) (canvas:draw-scale 2) (canvas:draw-rect 1 2 3 4 *red*))
      "<g transform=\"matrix(2 0 0 2 5 6)\"><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect></g>")
     ((list (canvas:draw-save) (canvas:draw-translate 5 6) (canvas:draw-restore) (canvas:draw-rect 1 2 3 4 *red*))
      "<rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect>")
     ((list (canvas:draw-translate 5 6) (canvas:draw-line 0 0 1 1 *red*) (canvas:draw-line 1 1 2 2 *red*))
      "<g transform=\"translate(5 6)\"><line x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\" fill=\"none\" stroke=\"#ff0000\" stroke-width=\"1\"></line><line x1=\"1\" y1=\"1\" x2=\"2\" y2=\"2\" fill=\"none\" stroke=\"#ff0000\" stroke-width=\"1\"></line></g>")
     ((list (canvas:draw-layer 1/2) (canvas:draw-rect 1 2 3 4 *red*) (canvas:draw-restore))
      "<g opacity=\"0.5\"><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect></g>")
     ((list (canvas:draw-text "abc" 1 2 (canvas:make-text-style :size 10)))
      "<text x=\"1\" y=\"12\" font-size=\"10\" font-family=\"sans-serif\" fill=\"#000000\">abc</text>")
     ((list (canvas:draw-text "abc" 0 0 (canvas:make-text-style
                                         :size 10 :weight 700 :slant :italic :families '("Segoe UI" "serif")
                                         :decoration '(:underline :line-through) :align :center :color *half*)
                              :width 100))
      "<text x=\"50\" y=\"10\" font-size=\"10\" font-family=\"&quot;Segoe UI&quot;, serif\" font-weight=\"700\" font-style=\"italic\" text-anchor=\"middle\" text-decoration=\"underline line-through\" fill=\"#0000ff\" fill-opacity=\"0.5\">abc</text>")
     ((list (canvas:draw-text "a  b" 0 0 (canvas:make-text-style :size 10)))
      "<text x=\"0\" y=\"10\" xml:space=\"preserve\" font-size=\"10\" font-family=\"sans-serif\" fill=\"#000000\">a  b</text>")
     ((list (canvas:draw-shadow '(:rect 1 2 3 4) *red* :dx 5 :dy 6))
      "<g transform=\"translate(5 6)\"><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect></g>"))
  (ok (equal expected (inside operations)) (format nil "~A" (inside operations))))

(deftest drawing-lines-of-text
  (let ((style (canvas:make-text-style :size 10)))
    (ok (equal '("ab" "cd")
               (let ((text (inside (list (canvas:draw-text "ab cd" 0 0 style :width 10)))))
                 (loop for start = (search "\">" text) then (search "\">" text :start2 (1+ start))
                       while start
                       collect (subseq text (+ 2 start) (search "</text>" text :start2 start)))))
        "one element a line, broken where the measurer breaks it")
    (ok (search ">ab…</text>"
                (inside (list (canvas:draw-text "ab cd" 0 0 (canvas:make-text-style :size 10 :max-lines 1 :ellipsis "…")
                                                :width 10))))
        "what is left out is marked")
    (ok (equal "" (inside (list (canvas:draw-text "" 0 0 style)))))))

(deftest drawing-definitions
  (let* ((stops '((0 (:rgba 255 0 0 1)) (1 (:rgba 0 0 255 1/2))))
         (linear (canvas:make-linear-gradient 0 0 10 0 stops))
         (text (inside (list (canvas:draw-rect 0 0 10 10 linear) (canvas:draw-rect 5 5 10 10 linear)
                             (canvas:draw-oval 0 0 10 10 (canvas:make-radial-gradient 5 5 5 stops))))))
    (ok (search "<defs><linearGradient id=\"d-1\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"0\" x2=\"10\" y2=\"0\"><stop offset=\"0\" stop-color=\"#ff0000\"></stop><stop offset=\"1\" stop-color=\"#0000ff\" stop-opacity=\"0.5\"></stop></linearGradient><radialGradient id=\"d-2\" gradientUnits=\"userSpaceOnUse\" cx=\"5\" cy=\"5\" r=\"5\">" text)
        "a gradient used twice is there once")
    (ok (search "fill=\"url(#d-1)\"" text))
    (ok (search "fill=\"url(#d-2)\"" text)))
  (let ((text (inside (list (canvas:draw-clip-rect 0 0 9 9) (canvas:draw-translate 1 1) (canvas:draw-clip-rect 2 2 3 3)
                            (canvas:draw-rect 0 0 50 50 *red*)))))
    (ok (equal "<defs><clipPath id=\"d-1\"><rect x=\"0\" y=\"0\" width=\"9\" height=\"9\"></rect></clipPath><clipPath id=\"d-2\" clip-path=\"url(#d-1)\"><rect transform=\"translate(1 1)\" x=\"2\" y=\"2\" width=\"3\" height=\"3\"></rect></clipPath></defs><g clip-path=\"url(#d-2)\"><g transform=\"translate(1 1)\"><rect x=\"0\" y=\"0\" width=\"50\" height=\"50\" fill=\"#ff0000\"></rect></g></g>"
               text)
        "a clip in a clip"))
  (ok (search "<filter id=\"d-1\" filterUnits=\"userSpaceOnUse\" x=\"-6\" y=\"-6\" width=\"22\" height=\"22\" color-interpolation-filters=\"sRGB\"><feGaussianBlur stdDeviation=\"2\"></feGaussianBlur></filter>"
              (inside (list (canvas:draw-rect 0 0 10 10 (canvas:make-fill-paint *red* :blur 2)))))
      "a blur has the room it needs"))

(deftest drawing-ids
  (let ((list (list (canvas:draw-clip-rect 0 0 9 9) (canvas:draw-rect 0 0 50 50 *red*)))
        (other (list (canvas:draw-clip-rect 0 0 8 8) (canvas:draw-rect 0 0 50 50 *red*))))
    (flet ((id-of (text) (let ((start (search "id=\"" text))) (subseq text (+ 4 start) (position #\" text :start (+ 4 start)))))
           (page (list) (canvas:to-html (canvas:drawing-node list :width 9 :height 9 :backend *svg-drawing-backend*))))
      (ok (equal "ui-7-1" (id-of (drawn list :id "ui-7"))))
      (ok (string/= (id-of (page list)) (id-of (page other))) "without an id, drawings that differ have ids that differ")
      (ok (equal (page list) (page list)) "and the same drawing the same")))
  (ok (signals (drawn '() :id "a b") 'canvas:canvas-error))
  (ok (signals (drawn '() :id "\"><script>") 'canvas:canvas-error)))

(deftest drawing-images
  (let ((list (list (canvas:draw-image "a.png" 1 2 30 40))))
    (ok (signals (drawn list) 'canvas:unsupported-draw-operation) "no function, no image")
    (ok (signals (drawn list :image-href (constantly nil)) 'canvas:unsupported-draw-operation)
        "nor for a source the function does not know")
    (ok (equal "<image href=\"/x/a.png\" x=\"1\" y=\"2\" width=\"30\" height=\"40\" preserveAspectRatio=\"none\"></image>"
               (inside list :image-href (lambda (source) (format nil "/x/~A" source)))))
    (ok (search "<svg x=\"1\" y=\"2\" width=\"30\" height=\"40\" viewBox=\"2 0 2 2\" preserveAspectRatio=\"none\"><image href=\"/x\"></image></svg>"
                (inside (list (canvas:draw-image "a" 1 2 30 40 :source-rect '(2 0 2 2))) :image-href (constantly "/x")))
        "a part of it")
    (ok (search "href=\"data:image/png;base64,iVBO=\"" (inside list :image-href (constantly "data:image/png;base64,iVBO=")))
        "the picture itself")
    (dolist (url (list "http://example.org/a.png" "//example.org/a.png" "/\\example.org/a" "javascript:alert(1)"
                       "data:image/svg+xml,<svg/>" "data:text/html;base64,aaaa" " https://example.org/"
                       (format nil "/~C/example.org/a" #\Tab) 5))
      (ok (signals (drawn list :image-href (constantly url)) 'canvas:canvas-error)
          (format nil "~S is refused" url)))))

(deftest drawing-restarts
  (let ((list (list (canvas:draw-image "a" 1 2 3 4) (canvas:draw-rect 1 2 3 4 *red*))))
    (flet ((with-restart (name)
             (handler-bind ((canvas:unsupported-draw-operation name))
               (inside list))))
      (ok (equal "<rect x=\"1\" y=\"2\" width=\"3\" height=\"4\" fill=\"#ff0000\"></rect>" (with-restart #'canvas:skip-operation)))
      (ok (search "fill=\"none\"" (with-restart #'canvas:use-placeholder)) "a frame in its place")))
  (ok (signals (drawn (list (canvas:draw-text "abc" 0 0 (canvas:make-text-style :direction :rtl))))
               'canvas:unsupported-draw-operation)
      "the measurer knows no text from right to left"))

;;; ---- texts from elsewhere ----

(defparameter +bad-text+ "\"><script>alert(1)</script><a href='https://example.org'>&amp;]]>")

(defparameter +drawing-elements+
  '("svg" "defs" "g" "rect" "ellipse" "line" "path" "text" "image" "lineargradient" "radialgradient" "stop"
    "clippath" "filter" "fegaussianblur"))

(defun all-elements (node)
  (when (html-protocol:html-element-p node)
    (cons node (mapcan #'all-elements (copy-list (html-protocol:html-element-children node))))))

(deftest drawing-texts-are-text
  (let* ((list (list (canvas:draw-text +bad-text+ 0 0 (canvas:make-text-style :families (list +bad-text+ "url(https://example.org)" "a;}\\")))
                     (canvas:draw-text "x" 0 0 (canvas:make-text-style :locale +bad-text+ :max-lines 1 :ellipsis +bad-text+) :width 1)
                     (canvas:draw-image +bad-text+ 0 0 1 1)))
         (node (canvas:drawing-node list :width 9 :height 9 :id "d" :image-href (constantly "/a?b=\"><script>")
                                         :backend *svg-drawing-backend*))
         (text (canvas:to-html node)))
    (ok (null (search "<script" text)))
    (ok (null (search "<a " text)))
    (ok (search "&lt;script" text) "it is shown as it is")
    (ok (null (search "url(" text)) "no address in a font name")
    (ok (null (search "\\" text)))
    (ok (null (canvas:csp-violations node)))
    (dolist (element (all-elements node))
      (ok (member (html-protocol:html-element-name element) +drawing-elements+ :test #'string-equal))
      (ok (notany (lambda (attribute)
                    (or (string-equal "style" (car attribute)) (eql 0 (search "on" (car attribute) :test #'char-equal))))
                  (html-protocol:html-element-attributes element))))))

(deftest drawing-is-the-same-every-time
  (let ((cases (canvas:draw-conformance-cases :image (constantly "a"))))
    (dolist (case cases)
      (flet ((once () (canvas:to-html (canvas:drawing-node (getf case :draw-list) :width 9 :height 9
                                                           :image-href (constantly "/a") :backend *svg-drawing-backend*))))
        (ok (equal (once) (once)) (format nil "~(~A~)" (getf case :name)))))))
