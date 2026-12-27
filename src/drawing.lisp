(in-package #:canvas-backend-svg)

;;; A draw list as inline SVG (0.7.0, #16): the backend that CANVAS:DRAWING-NODE draws with.
;;;
;;; What a draw list holds is data. The writer builds html-protocol elements and never markup: the
;;; serializer escapes, here nothing does. The names of elements and attributes are the ones in this
;;; file. A colour is written from its numbers, a font name from its letters, an address comes only
;;; from IMAGE-HREF and is checked (%IMAGE-ADDRESS). There is no style and no script.
;;;
;;; The state: an operation that moves or clips changes a matrix and a clip here, and each shape goes
;;; into the <g> of the matrix and the clip it has. A clip is a <clipPath> in the coordinates of the
;;; whole drawing, inside of the clip before it. Only a layer is a <g> around what is in it.

(defclass svg-drawing-backend (canvas:drawing-backend)
  ((image-href :initarg :image-href :initform nil :reader %image-href)
   (addresses :initform (make-hash-table :test 'eq) :reader %addresses
              :documentation "source of an image -> its address, asked for once a drawing."))
  (:documentation "Draws a draw list as one inline <svg>, a unit a CSS pixel. Lines of text break
where a fixed measurer breaks them, and the browser's font draws them."))

(defun make-svg-drawing-backend ()
  "A backend for drawings, as *SVG-DRAWING-BACKEND* is one."
  (make-instance 'svg-drawing-backend))

(defvar *svg-drawing-backend* (make-svg-drawing-backend)
  "The shared backend of drawings.")

(unless canvas:*drawing-backend*
  (setf canvas:*drawing-backend* *svg-drawing-backend*))

;;; ---- what cannot be drawn ----

(defun %raster-data-p (address)
  "ADDRESS is a data: URL of a picture that holds no markup."
  (some (lambda (type)
          (let ((start (format nil "data:image/~A;base64," type)))
            (and (eql (length start) (mismatch start address :test #'char-equal))
                 (every (lambda (c) (or (%ascii-letter-p c) (%ascii-digit-p c) (find c "+/=")))
                        (subseq address (length start))))))
        '("png" "jpeg" "gif" "webp" "avif")))

(defun %image-address (address)
  "ADDRESS when it is a place on the page's own server or the data of a picture, else CANVAS-ERROR."
  (unless (and (stringp address)
               (or (%raster-data-p address)
                   (and (notany (lambda (c) (or (char<= c #\Space) (char= c #\\) (char= c (code-char 127))))
                                address)
                        (not (eql 2 (mismatch "//" address)))
                        (not (find #\: address :end (position-if (lambda (c) (find c "/?#")) address))))))
    (error 'canvas:canvas-error
           :message (format nil "the address of an image is a path on the page's server or a data: URL of a PNG, JPEG, GIF, WebP or AVIF: ~S"
                            address)))
  address)

(defun %address-of (backend source)
  "The address of the image SOURCE, or NIL when there is none."
  (multiple-value-bind (address known) (gethash source (%addresses backend))
    (if known
        address
        (setf (gethash source (%addresses backend))
              (let ((address (and (%image-href backend) (funcall (%image-href backend) source))))
                (and address (%image-address address)))))))

(defmethod canvas:renderer-unsupported-features ((backend svg-drawing-backend))
  (unless (%image-href backend) (list :image)))

(defmethod canvas:renderer-operation-unsupported-feature ((backend svg-drawing-backend) operation)
  (case (first operation)
    (:image (unless (%address-of backend (second operation)) :image))
    ;; the measurer cannot break such a text into lines
    (:text (when (eq :rtl (getf (fifth operation) :direction)) :text))
    (t (call-next-method))))

;;; ---- numbers, elements, matrices ----

(defun %decimal (x)
  "X with at most seven places, and no more than it needs."
  (if (integerp x)
      (format nil "~D" x)
      (let ((scaled (round (* x 10000000))))
        (multiple-value-bind (whole rest) (truncate (abs scaled) 10000000)
          (if (zerop rest)
              (format nil "~:[~;-~]~D" (minusp scaled) whole)
              (format nil "~:[~;-~]~D.~A" (minusp scaled) whole
                      (string-right-trim "0" (format nil "~7,'0D" rest))))))))

(defun %decimals (numbers)
  (format nil "~{~A~^ ~}" (mapcar #'%decimal numbers)))

(defun %node (name attributes &rest children)
  "An element. ATTRIBUTES: name, value, ...; a number is written as one, one that is NIL is left out."
  (html-protocol:make-html-element
   name
   :attributes (loop for (attribute value) on attributes by #'cddr
                     when value
                       collect (cons attribute (if (numberp value) (%decimal value) value)))
   :children children))

(defparameter +identity+ '(1 0 0 1 0 0))

(defun %matrix-times (m n)
  "The matrix that does N and then M. (a b c d e f): x' = a x + c y + e, y' = b x + d y + f."
  (destructuring-bind (a b c d e f) m
    (destructuring-bind (g h i j k l) n
      (list (+ (* a g) (* c h)) (+ (* b g) (* d h)) (+ (* a i) (* c j)) (+ (* b i) (* d j))
            (+ (* a k) (* c l) e) (+ (* b k) (* d l) f)))))

(defun %cosine-sine (degrees)
  "The two, exact at the quarter turns."
  (multiple-value-bind (quarters rest) (round (rational degrees) 90)
    (multiple-value-bind (cosine sine)
        (if (zerop rest)
            (values 1 0)
            (let ((angle (* pi (/ rest 180)))) (values (cos angle) (sin angle))))
      (ecase (mod quarters 4)
        (0 (values cosine sine))
        (1 (values (- sine) cosine))
        (2 (values (- cosine) (- sine)))
        (3 (values sine (- cosine)))))))

(defun %operation-matrix (operation)
  "The matrix of an operation that moves what follows it, or NIL."
  (destructuring-bind (kind &rest parts) operation
    (case kind
      (:translate (list 1 0 0 1 (first parts) (second parts)))
      (:scale (list (first parts) 0 0 (second parts) 0 0))
      (:rotate (multiple-value-bind (cosine sine) (%cosine-sine (first parts))
                 (list cosine sine (- sine) cosine 0 0)))
      (:transform parts))))

(defun %transform (matrix)
  "The attribute transform of MATRIX, or NIL when it changes nothing."
  (cond ((every #'= matrix +identity+) nil)
        ((every #'= (subseq matrix 0 4) +identity+)
         (format nil "translate(~A)" (%decimals (nthcdr 4 matrix))))
        (t (format nil "matrix(~A)" (%decimals matrix)))))

;;; ---- shapes ----

(defun %arc-segments (arc at)
  "-> (values text end) of the path segment ARC: a line from AT to its start, unless it is there,
and curves of a quarter turn or less."
  (destructuring-bind (x y width height start sweep) (rest arc)
    (let* ((rx (/ width 2)) (ry (/ height 2))
           ;; more turns draw nothing new, but whether they are odd counts for a rule
           (sweep (if (< (abs sweep) 1080)
                      sweep
                      (* (signum sweep) (+ 360 (mod (rational (abs sweep)) 720)))))
           (pieces (max 1 (ceiling (abs sweep) 90))))
      (flet ((point (i)
               (multiple-value-bind (cosine sine) (%cosine-sine (+ (rational start) (* (rational sweep) (/ i pieces))))
                 (%decimals (list (+ x rx (* rx cosine)) (+ y ry (* ry sine)))))))
        (values (format nil "~:[L~A~;~*~]~:[~{~A~}~;~]"
                        (equal at (point 0)) (point 0) (zerop sweep)
                        (loop for i from 1 to pieces
                              collect (format nil "A~A 0 0 ~D ~A" (%decimals (list rx ry))
                                              (if (plusp sweep) 1 0) (point i))))
                (point pieces))))))

(defun %path-data (segments)
  "The attribute d of the path SEGMENTS."
  (let ((at nil) (start nil))
    (with-output-to-string (out)
      (dolist (segment segments)
        (destructuring-bind (kind &rest numbers) segment
          (ecase kind
            (:close (write-char #\Z out) (setf at start))
            (:arc (multiple-value-bind (text end) (%arc-segments segment at)
                    (write-string text out)
                    (setf at end)))
            ((:move :line :quad :cubic)
             (write-char (ecase kind (:move #\M) (:line #\L) (:quad #\Q) (:cubic #\C)) out)
             (write-string (%decimals numbers) out)
             (setf at (%decimals (last numbers 2)))
             (when (eq kind :move) (setf start at)))))))))

(defun %rounded-segments (x y width height radii)
  "The outline of a box with RADII, which shrink together, as in CSS, when a side has no room."
  (destructuring-bind (tl tr br bl) radii
    (let ((shrink (flet ((fit (side a b) (if (< side (+ a b)) (/ side (+ a b)) 1)))
                    (min (fit width tl tr) (fit width bl br) (fit height tl bl) (fit height tr br)))))
      (flet ((corner (radius cx cy start)
               (let ((r (* shrink radius)))
                 (if (zerop r)
                     (list :line cx cy)
                     ;; CX, CY: the corner of the box; the oval's box lies inside
                     (list :arc (if (= cx x) x (- cx (* 2 r))) (if (= cy y) y (- cy (* 2 r)))
                           (* 2 r) (* 2 r) start 90)))))
        (let ((right (+ x width)) (bottom (+ y height)))
          (list (list :move (+ x (* shrink tl)) y)
                (corner tr right y 270) (corner br right bottom 0)
                (corner bl x bottom 90) (corner tl x y 180)
                '(:close)))))))

(defun %shape (shape strokep)
  "-> (values name attributes) of the element that has the outline of SHAPE, an operation. SVG
draws no line around a box without a width or a height, so with STROKEP that is a path."
  (destructuring-bind (kind &rest parts) shape
    (flet ((path (segments &optional rule)
             (values "path" (list "d" (%path-data segments) :rule (when (eq rule :evenodd) "evenodd"))))
           (flat-p () (and strokep (or (zerop (third parts)) (zerop (fourth parts))))))
      (ecase kind
        ((:rect :clip-rect)
         (destructuring-bind (x y width height &rest rest) parts
           (declare (ignore rest))
           (if (flat-p)
               (path `((:move ,x ,y) (:line ,(+ x width) ,(+ y height)) (:close)))
               (values "rect" (list "x" x "y" y "width" width "height" height)))))
        ((:rounded-rect :clip-rounded-rect)
         (destructuring-bind (x y width height radii &rest rest) parts
           (declare (ignore rest))
           (path (%rounded-segments x y width height radii))))
        (:oval
         (destructuring-bind (x y width height &rest rest) parts
           (declare (ignore rest))
           (if (flat-p)
               (path `((:move ,x ,y) (:line ,(+ x width) ,(+ y height)) (:close)))
               (values "ellipse" (list "cx" (+ x (/ width 2)) "cy" (+ y (/ height 2))
                                       "rx" (/ width 2) "ry" (/ height 2))))))
        (:line (destructuring-bind (x0 y0 x1 y1 &rest rest) parts
                 (declare (ignore rest))
                 (values "line" (list "x1" x0 "y1" y0 "x2" x1 "y2" y1))))
        ((:path :clip-path) (path (first parts) (second parts)))))))

;;; ---- what is written once and used by its id ----

(defstruct (%drawing (:constructor %make-drawing (backend prefix)))
  "One drawing at work. DEFINITIONS: what is in <defs>, newest first; IDS: its content -> its id."
  backend prefix (definitions '()) (ids (make-hash-table :test 'equal)))

(defun %reference (drawing key maker)
  "The id in DRAWING of what KEY describes; MAKER, called with a new id, makes the element."
  (or (gethash key (%drawing-ids drawing))
      (let ((id (format nil "~A-~D" (%drawing-prefix drawing)
                        (1+ (hash-table-count (%drawing-ids drawing))))))
        (push (funcall maker id) (%drawing-definitions drawing))
        (setf (gethash key (%drawing-ids drawing)) id))))

(defun %url (id) (and id (format nil "url(#~A)" id)))

(defun %content-id (draw-list)
  "The beginning of the ids of DRAW-LIST when the caller gives none: it comes from what is drawn."
  (let ((hash 14695981039))
    (labels ((mix (number)
               (setf hash (ldb (byte 60 0) (+ (* (logxor hash number) 1099511628211) (ash hash -29)))))
             (walk (value)
               (typecase value
                 (cons (mix 1) (loop while (consp value) do (walk (pop value))) (mix 2))
                 ((or number symbol string) (mix (sxhash value)))
                 ;; an image's source, an object of the application
                 (t (mix 3)))))
      (walk draw-list))
    (format nil "drawing-~(~36R~)" hash)))

;;; ---- paints ----

(defun %color-text (color)
  "-> (values text opacity) of a draw colour, OPACITY NIL when nothing shows through."
  (destructuring-bind (red green blue alpha) (rest color)
    (values (format nil "#~(~2,'0X~2,'0X~2,'0X~)" red green blue) (unless (= alpha 1) alpha))))

(defun %gradient (drawing source)
  "The id of the gradient SOURCE."
  (%reference
   drawing source
   (lambda (id)
     (destructuring-bind (kind &rest parts) source
       (apply #'%node
              (if (eq kind :linear-gradient) "linearGradient" "radialGradient")
              (list* "id" id "gradientUnits" "userSpaceOnUse"
                     (loop for name in (if (eq kind :linear-gradient) '("x1" "y1" "x2" "y2") '("cx" "cy" "r"))
                           for number in parts
                           collect name collect number))
              (loop for (offset color) in (first (last parts))
                    collect (multiple-value-bind (text opacity) (%color-text color)
                              (%node "stop" (list "offset" offset "stop-color" text "stop-opacity" opacity)))))))))

(defun %source-attributes (drawing name source)
  "The attributes that fill or stroke (NAME) with SOURCE."
  (if (eq :rgba (first source))
      (multiple-value-bind (text opacity) (%color-text source)
        (list name text (if (string= name "fill") "fill-opacity" "stroke-opacity") opacity))
      (list name (%url (%gradient drawing source)))))

(defun %paint-attributes (drawing paint)
  (destructuring-bind (kind source &key width cap join miter-limit dashes dash-offset &allow-other-keys) paint
    (if (eq kind :fill)
        (%source-attributes drawing "fill" source)
        (append (list "fill" "none")
                (%source-attributes drawing "stroke" source)
                (list "stroke-width" width
                      "stroke-linecap" (ecase cap (:butt nil) (:round "round") (:square "square"))
                      "stroke-linejoin" (ecase join (:miter nil) (:round "round") (:bevel "bevel"))
                      "stroke-miterlimit" (unless (= miter-limit 4) miter-limit)
                      "stroke-dasharray" (and dashes (%decimals dashes))
                      "stroke-dashoffset" (unless (or (null dashes) (zerop dash-offset)) dash-offset))))))

(defun %blur (drawing shape blur)
  "The id of the filter that blurs SHAPE, an operation with its paint, or NIL when it draws nothing."
  (let ((box (canvas:draw-list-bounds (list shape))))
    (when box
      (destructuring-bind (x y width height) box
        (let* ((room (* 3 blur))
               (region (list (- x room) (- y room) (+ width (* 2 room)) (+ height (* 2 room)))))
          (%reference
           drawing (list* :blur blur region)
           (lambda (id)
             (%node "filter" (append (list "id" id "filterUnits" "userSpaceOnUse")
                                     (mapcan #'list (list "x" "y" "width" "height") region)
                                     (list "color-interpolation-filters" "sRGB"))
                    (%node "feGaussianBlur" (list "stdDeviation" blur))))))))))

(defun %painted (drawing shape paint)
  "The nodes of the operation SHAPE with PAINT, its own."
  (let ((blur (getf (cddr paint) :blur 0)))
    (multiple-value-bind (name attributes) (%shape shape (eq :stroke (first paint)))
      (let ((filter (when (plusp blur) (%blur drawing shape blur)))
            (rule (getf attributes :rule)))
        (when (or filter (zerop blur))
          (remf attributes :rule)
          (list (%node name (append attributes (%paint-attributes drawing paint)
                                    (list "fill-rule" (when (eq :fill (first paint)) rule)
                                          "filter" (%url filter))))))))))

;;; ---- texts and images ----

(defun %font-families (families)
  "The attribute font-family: of a name the letters, digits, spaces, dots, dashes and underscores."
  (flet ((name (family)
           (let ((name (string-trim " " (remove-if-not (lambda (c) (or (alphanumericp c) (find c " -_."))) family))))
             (cond ((string= "" name) nil)
                   ((member name '("serif" "sans-serif" "monospace" "cursive" "fantasy" "system-ui"
                                   "ui-serif" "ui-sans-serif" "ui-monospace" "ui-rounded")
                            :test #'string-equal)
                    (string-downcase name))
                   (t (format nil "\"~A\"" name))))))
    (format nil "~{~A~^, ~}" (or (remove nil (mapcar #'name families)) '("sans-serif")))))

(defun %line-text (string start end)
  "The part of STRING that a line shows: no line end, no spaces after it."
  (string-right-trim " " (substitute-if #\Space (lambda (c) (or (< (char-code c) 32) (= (char-code c) 127)))
                                        (subseq string start end))))

(defun %text-nodes (drawing operation)
  "One <text> a line, held where the style aligns it, so that a font of another width stays there."
  (destructuring-bind (string x y style width) (rest operation)
    (destructuring-bind (&key families size weight slant color decoration align ellipsis locale &allow-other-keys) style
      (let ((common (append (list "font-size" size
                                  "font-family" (%font-families families)
                                  "font-weight" (unless (= weight 400) weight)
                                  "font-style" (when (eq slant :italic) "italic")
                                  "text-anchor" (case align (:center "middle") ((:end :right) "end"))
                                  "text-decoration" (and decoration (format nil "~(~{~A~^ ~}~)" decoration))
                                  "lang" (and locale
                                              (every (lambda (c) (or (%ascii-letter-p c) (%ascii-digit-p c) (char= c #\-)))
                                                     locale)
                                              locale))
                            (%source-attributes drawing "fill" color))))
        (canvas:with-text-layout (layout (canvas:renderer-measurer (%drawing-backend drawing)) string style width)
          (loop for (line . more) on (canvas:text-layout-lines layout)
                for text = (destructuring-bind (&key start end &allow-other-keys) line
                             (format nil "~A~@[~A~]" (%line-text string start end)
                                     (when (and ellipsis (null more) (< end (length string)))
                                       (%line-text ellipsis 0 (length ellipsis)))))
                unless (string= "" text)
                  collect (destructuring-bind (&key ((:x left)) ((:width line-width)) baseline &allow-other-keys) line
                            (%node "text"
                                   (list* "x" (+ x left (case align
                                                          (:center (/ line-width 2))
                                                          ((:end :right) line-width)
                                                          (t 0)))
                                          "y" (+ y baseline)
                                          "xml:space" (when (or (char= #\Space (char text 0)) (search "  " text)) "preserve")
                                          common)
                                   (make-instance 'html-protocol:html-text :data text)))))))))

(defun %image-node (drawing operation)
  (destructuring-bind (source x y width height &optional part) (rest operation)
    (let ((address (%address-of (%drawing-backend drawing) source))
          (place (list "x" x "y" y "width" width "height" height)))
      (if part
          (%node "svg" (append place (list "viewBox" (%decimals part) "preserveAspectRatio" "none"))
                 (%node "image" (list "href" address)))
          (%node "image" (append (list "href" address) place (list "preserveAspectRatio" "none")))))))

;;; ---- the drawing ----

(defun %clip (drawing outer matrix operation)
  "The id of the clip that is OPERATION, under MATRIX, inside of the clip OUTER, an id or NIL."
  (%reference
   drawing (list :clip outer matrix operation)
   (lambda (id)
     (multiple-value-bind (name attributes) (%shape operation nil)
       (let ((rule (getf attributes :rule)))
         (remf attributes :rule)
         (%node "clipPath" (list "id" id "clip-path" (%url outer))
                (%node name (list* "transform" (%transform matrix)
                                   (append attributes (list "clip-rule" rule))))))))))

(defun %groups (placed)
  "The nodes of PLACED, a list of (clip matrix . nodes): neighbours that share a clip, and in it
those that share a matrix, are in one <g>."
  (labels ((runs (items key)
             (let ((runs '()))
               (dolist (item items (nreverse (mapcar #'reverse runs)))
                 (if (and runs (equal (funcall key item) (funcall key (first (first runs)))))
                     (push item (first runs))
                     (push (list item) runs)))))
           (group (name value nodes)
             (if value (list (apply #'%node "g" (list name value) nodes)) nodes)))
    (loop for clipped in (runs placed #'first)
          append (group "clip-path" (%url (first (first clipped)))
                        (loop for moved in (runs clipped #'second)
                              append (group "transform" (%transform (second (first moved)))
                                            (loop for item in moved append (cddr item))))))))

(defun %draw (drawing operations)
  "The nodes of OPERATIONS, a resolved draw list."
  (let ((matrix +identity+) (clip nil)
        (placed '())
        ;; what a restore goes back to: (matrix clip) and, of a layer, its opacity and what was placed
        (saved '()))
    (flet ((place (nodes &optional (matrix matrix))
             (when nodes (push (list* clip matrix nodes) placed))))
      (dolist (operation operations (%groups (nreverse placed)))
        (destructuring-bind (kind &rest parts) operation
          (ecase kind
            (:save (push (list matrix clip) saved))
            (:layer (push (list matrix clip (first parts) placed) saved)
             (setf placed '()))
            (:restore
             (destructuring-bind (old-matrix old-clip &optional opacity (before nil layerp)) (pop saved)
               (setf matrix old-matrix clip old-clip)
               (when layerp
                 (let ((nodes (%groups (nreverse placed))))
                   (setf placed before)
                   (when nodes
                     (push (list nil +identity+ (apply #'%node "g" (list "opacity" opacity) nodes)) placed))))))
            ((:translate :scale :rotate :transform)
             (setf matrix (%matrix-times matrix (%operation-matrix operation))))
            ((:clip-rect :clip-rounded-rect :clip-path)
             (setf clip (%clip drawing clip matrix operation)))
            (:text (place (%text-nodes drawing operation)))
            (:image (place (list (%image-node drawing operation))))
            (:shadow
             (destructuring-bind (shape color blur dx dy) parts
               (let ((paint (canvas:make-fill-paint color :blur blur)))
                 (place (%painted drawing (append shape (list paint)) paint)
                        (%matrix-times matrix (list 1 0 0 1 dx dy))))))
            ((:rect :rounded-rect :oval :line :path)
             (place (%painted drawing operation (first (last operation)))))))))))

(defmethod canvas:render-drawing ((backend svg-drawing-backend) draw-list &key width height id image-href)
  (unless (or (null id) (%id-p id))
    (error 'canvas:canvas-error :message (format nil "invalid drawing id ~S" id)))
  ;; the images of this one drawing
  (let* ((backend (make-instance (class-of backend) :image-href image-href))
         (operations (canvas:resolve-draw-list backend draw-list))
         (drawing (%make-drawing backend (or id (%content-id draw-list))))
         (nodes (%draw drawing operations))
         (definitions (reverse (%drawing-definitions drawing))))
    (apply #'%node "svg"
           (list "data-drawing" "" "width" (or width "100%") "height" (or height 0) "display" "block")
           (if definitions (cons (apply #'%node "defs" '() definitions) nodes) nodes))))
