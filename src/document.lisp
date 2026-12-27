(in-package #:canvas-backend-svg)

;;; A chart as one SVG file (0.5.0, #6).
;;;
;;; The picture is the <svg> of RENDER-CHART, not a second drawing. What a page would add is put
;;; in: the namespace, a size, the surface, the theme's font and colours, and the title, which a
;;; page has as the <figcaption>, drawn above the chart (the file is that much higher).
;;;
;;; Colours are presentation attributes, so a program without CSS shows the light picture. For
;;; :BOTH a <style> with one @media rule changes them where the reader prefers a dark scheme; its
;;; selectors start with the chart's id, so a file pasted into a page styles nothing else. A series
;;; with a colour of its own has no DATA-SERIES here: no rule reaches it, as PALETTE-CSS has it.
;;;
;;; xml-protocol writes the text: well-formed and escaped by construction. A character that XML
;;; cannot hold, such as an escape in a label, becomes U+FFFD.

(defun %palette-colour (number scheme)
  "The colour of DATA-SERIES NUMBER (from 1) in SCHEME."
  (let* ((palette (if (eq scheme :dark) canvas:*chart-palette-dark* canvas:*chart-palette*))
         (colour (nth (mod (1- number) (length palette)) palette)))
    (unless (and (stringp colour) (%colour-p colour))
      (error 'canvas:canvas-error
             :message (format nil "palette colour ~S is not #rgb, #rrggbb or a lowercase name"
                              colour)))
    colour))

(defun %standalone-attributes (attributes scheme)
  "ATTRIBUTES of an element of the inline picture, with the palette's colour for its DATA-SERIES."
  (let ((number (cdr (assoc "data-series" attributes :test #'string=))))
    (cond ((null number) attributes)
          ((assoc "color" attributes :test #'string=)
           (remove "data-series" attributes :key #'car :test #'string=))
          (t (append attributes
                     (list (cons "color" (%palette-colour (parse-integer number) scheme))))))))

(defun %standalone-node (node scheme)
  "NODE of the inline picture as an XML node."
  (if (stack-html:html-text-p node)
      (stack-html:html-text-data node)
      (apply #'xml-protocol:make-xml-element
             (stack-html:html-element-name node)
             (%standalone-attributes (stack-html:html-element-attributes node) scheme)
             (loop for child in (stack-html:html-element-children node)
                   collect (%standalone-node child scheme)))))

(defun %dark-css (chart id theme)
  "The rule that turns the light picture of CHART dark."
  (with-output-to-string (css)
    (flet ((rule (selector property value)
             (format css " #~A~A { ~A: ~A; }" id selector property value))
           (token (name) (canvas:theme-css-value theme name :scheme :dark)))
      (write-string "@media (prefers-color-scheme: dark) {" css)
      (rule "" "color" (token :fg))
      (rule "-surface" "fill" (token :bg))
      (loop for number from 1 to (min (length (canvas:chart-series chart))
                                      (length canvas:*chart-palette*))
            for dark = (%palette-colour number :dark)
            unless (string-equal dark (%palette-colour number :light))
              do (rule (format nil " [data-series=\"~D\"]" number) "color" dark))
      (write-string " }" css))))

(defun %drawn-title (title width)
  "-> (values text-elements height): TITLE in lines that fit WIDTH, centred."
  (canvas:with-text-layout (layout (canvas:make-fixed-measurer :advance 3/5) title
                                   (canvas:make-text-style :size 16)
                                   (max 16 (- width 32)))
    (values (loop for line in (canvas:text-layout-lines layout)
                  collect (xml-protocol:make-xml-element
                           "text"
                           (list (cons "x" (princ-to-string (%round (/ width 2))))
                                 (cons "y" (princ-to-string (%round (+ 8 (getf line :baseline)))))
                                 (cons "text-anchor" "middle")
                                 (cons "font-size" "16")
                                 (cons "font-weight" "bold"))
                           (string-trim '(#\Space #\Newline #\Return)
                                        (subseq title (getf line :start) (getf line :end)))))
            (%round (+ 8 (canvas:text-layout-height layout))))))

(defun chart-document (chart &key id (theme canvas:*default-theme*) (scheme :both))
  "CHART as the text of one SVG file that needs no page: a string, to be written as UTF-8.

ID is as for RENDER-CHART. THEME gives the surface, the text colour and the font; the series have
the colours of CANVAS:*CHART-PALETTE* and *CHART-PALETTE-DARK*. SCHEME is :LIGHT, :DARK or :BOTH:
light, and dark for a reader who prefers it. The same arguments give the same string.

There is no script, no link and no reference to another file. A THEME or SCHEME of another type is
a TYPE-ERROR, a chart that cannot be drawn CANVAS:INVALID-CHART."
  (check-type chart canvas:chart)
  (check-type theme canvas:theme)
  (check-type scheme (member :light :dark :both))
  (let* ((drawn (if (eq scheme :dark) :dark :light))
         (id (or id (chart-id chart)))
         (figure (canvas:render-chart *svg-backend* chart :id id))
         (svg (find "svg" (stack-html:html-element-children figure)
                    :key #'stack-html:html-element-name :test #'string=))
         (width (canvas:chart-width chart))
         (title (canvas:chart-title chart)))
    (multiple-value-bind (title-lines shift) (if title (%drawn-title title width) (values '() 0))
      (destructuring-bind (name description &rest marks)
          (loop for child in (stack-html:html-element-children svg)
                collect (%standalone-node child drawn))
        (let* ((height (princ-to-string (+ shift (canvas:chart-height chart))))
               (width (princ-to-string width))
               (attributes
                 (list* (cons "xmlns" canvas:+svg-namespace+)
                        (cons "width" width)
                        (cons "height" height)
                        (cons "color" (canvas:theme-css-value theme :fg :scheme drawn))
                        (loop for (key . value) in (stack-html:html-element-attributes svg)
                              collect (cons key
                                            (cond ((string= key "viewBox")
                                                   (format nil "0 0 ~A ~A" width height))
                                                  ((string= key "font-family")
                                                   (canvas:theme-css-value theme :font))
                                                  (t value))))))
               (root (apply #'xml-protocol:make-xml-element "svg" attributes
                            (append
                             (list name description)
                             (when (eq scheme :both)
                               (list (xml-protocol:make-xml-element
                                      "style" '() (%dark-css chart id theme))))
                             (list (xml-protocol:make-xml-element
                                    "rect"
                                    (list (cons "id" (concatenate 'string id "-surface"))
                                          (cons "width" width)
                                          (cons "height" height)
                                          (cons "fill" (canvas:theme-css-value
                                                        theme :bg :scheme drawn)))))
                             title-lines
                             (if title
                                 (list (apply #'xml-protocol:make-xml-element
                                              "g"
                                              (list (cons "transform"
                                                          (format nil "translate(0,~D)" shift)))
                                              marks))
                                 marks)))))
          (handler-bind ((xml-protocol:xml-illegal-character-error
                           (lambda (condition)
                             (use-value (string (code-char #xFFFD)) condition))))
            (xml-protocol:encode root)))))))
