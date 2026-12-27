(defpackage #:canvas-backend-svg
  (:use #:cl)
  (:nicknames #:stack-canvas-svg)
  ;; canvas-protocol's since 0.3.0 (#8)
  (:import-from #:canvas-protocol
                #:nice-ticks #:log-ticks #:time-ticks
                #:format-number #:format-tick #:format-log-tick #:format-time-tick #:format-time)
  (:export
   ;; backend + registration
   #:svg-backend #:make-svg-backend #:*svg-backend*
   #:chart-id
   ;; a file of its own (0.5.0)
   #:chart-document
   ;; ticks
   #:nice-ticks #:log-ticks #:time-ticks
   ;; labels
   #:format-number #:format-tick #:format-log-tick #:format-time-tick #:format-time
   ;; theming
   #:palette-css
   #:svg-drawing-backend
   #:make-svg-drawing-backend
   #:*svg-drawing-backend*))

(in-package #:canvas-backend-svg)
