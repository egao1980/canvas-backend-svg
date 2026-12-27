(defpackage #:canvas-backend-svg/browser-tests
  (:use #:cl #:rove #:canvas-backend-svg))

(in-package #:canvas-backend-svg/browser-tests)

;;; What a browser makes of a drawing (0.7.0, #16), in headless Chrome or Edge: the conformance
;;; suite of canvas-protocol, and the numbers of a large drawing.

(defvar *browser*)

(defun js (control &rest arguments)
  (stack-browser:eval-js *browser* (apply #'format nil control arguments)))

(defmacro with-page (() &body body)
  "BODY with a headless browser on an empty white page without a margin."
  `(stack-browser:with-browser (*browser* :timeout 30)
     (stack-browser:navigate *browser* "about:blank")
     (js "document.body.style.cssText = 'margin:0;background:#fff'; true")
     ,@body))

(defun picture-address (description)
  "The data: URL of the picture DESCRIPTION, (:width w :height h :pixels ((r g b a) ...))."
  (destructuring-bind (&key width height pixels) description
    (js "(() => { const c = document.createElement('canvas'); c.width = ~D; c.height = ~D; const x = c.getContext('2d'); const d = x.createImageData(~D, ~D); d.data.set([~{~D~^,~}]); x.putImageData(d, 0, 0); return c.toDataURL('image/png'); })()"
        width height width height (loop for pixel in pixels append pixel))))

(defun show (draw-list width height)
  (js "document.body.innerHTML = ~S; Promise.all([...document.querySelectorAll('image')].map(i => i.decode ? i.decode() : 0)).then(() => true)"
      (canvas:to-html (canvas:drawing-node draw-list :width width :height height
                                                     :image-href #'identity :backend *svg-drawing-backend*))))

(defun drawn-pixels (draw-list width height)
  "DRAW-LIST in the page: a function of x and y -> red, green, blue and alpha."
  (show draw-list width height)
  (let* ((image (stack-image:decode-image
                 (stack-browser:screenshot *browser* :clip (list :x 0 :y 0 :width width :height height :scale 1))))
         (pixels (stack-image:image-pixels image))
         (across (stack-image:image-width image))
         (size (ecase (stack-image:image-format image) (:rgb 3) (:rgba 4))))
    (lambda (x y)
      (let ((at (* size (+ x (* y across)))))
        (values (aref pixels at) (aref pixels (+ at 1)) (aref pixels (+ at 2)) 255)))))

(defun known-p (failure)
  "FAILURE is one that the README names: the browser's font is not as wide as the measurer says, and
the browser smooths a part of an image with the pixels beside the part."
  (case (getf failure :case)
    (:text (member (getf (getf failure :probe) :about)
                   '("O: the right side" "O O: a gap where the space is") :test #'equal))
    (:image-source-rect (every (lambda (refusal) (<= (getf refusal :value) 8)) (getf failure :refusals)))))

(deftest drawing-conforms
  (with-page ()
    (let* ((cases (canvas:draw-conformance-cases
                   :measurer (canvas:renderer-measurer *svg-drawing-backend*) :image #'picture-address))
           (failures (remove-if #'known-p (canvas:run-draw-conformance #'drawn-pixels :cases cases))))
      (dolist (case cases)
        (let ((name (getf case :name)))
          (ok (null (find name failures :key (lambda (failure) (getf failure :case))))
              (format nil "~(~A~)" name)))))))

(deftest drawing-in-less-room
  (with-page ()
    (let ((markup (canvas:to-html (canvas:drawing-node (list (canvas:draw-rect 10 10 20 20 '(:rgba 255 0 0 1))
                                                             (canvas:draw-rect 200 10 20 20 '(:rgba 0 0 255 1)))
                                                       :height 40 :backend *svg-drawing-backend*))))
      (js "document.body.innerHTML = '<div style=\"width:100px\">' + ~S + '</div>'; true" markup)
      (ok (equal "100 40" (js "(() => { const r = document.querySelector('svg').getBoundingClientRect(); return r.width + ' ' + r.height; })()"))
          "it takes the width there is")
      (ok (equal "10 20" (js "(() => { const r = document.querySelector('rect').getBoundingClientRect(); return r.x + ' ' + r.width; })()"))
          "and is cut, not made smaller"))))
