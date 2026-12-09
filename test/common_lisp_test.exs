defmodule CommonLispTest do
  use ExUnit.Case, async: false

  describe "special forms and syntax" do
    test "quote and ' syntax" do
      assert ExLisp.eval("(quote (1 2 3))") == [1, 2, 3]
      assert ExLisp.eval("'(1 2 3)") == [1, 2, 3]
      assert ExLisp.eval("'a") == :a
      assert ExLisp.eval("'(a b c)") == [:a, :b, :c]
      assert ExLisp.eval("'()") == []
      assert ExLisp.eval("nil") == nil
      assert ExLisp.eval("t") == :t
    end

    test "if, when, unless" do
      assert ExLisp.eval("(if t 1 2)") == 1
      assert ExLisp.eval("(if nil 1 2)") == 2
      assert ExLisp.eval("(if (= 1 1) (+ 10 20) 0)") == 30
      assert ExLisp.eval("(if (= 1 2) 10)") == nil

      assert ExLisp.eval("(when t 10)") == 10
      assert ExLisp.eval("(when nil 10)") == nil
      assert ExLisp.eval("(when t (+ 1 2) (* 3 4))") == 12

      assert ExLisp.eval("(unless nil 20)") == 20
      assert ExLisp.eval("(unless t 20)") == nil
      assert ExLisp.eval("(unless nil (+ 1 2) (* 3 4))") == 12
    end

    test "cond" do
      code = """
      (cond
        ((= 1 2) "no")
        ((= 2 2) "yes")
        (t "fallback"))
      """

      assert ExLisp.eval(code) == "yes"

      fallback = """
      (cond
        ((= 1 2) "no")
        (t "fallback"))
      """

      assert ExLisp.eval(fallback) == "fallback"
    end

    test "let and let*" do
      assert ExLisp.eval("(let ((x 10) (y 20)) (+ x y))") == 30

      # let is parallel binding
      parallel = """
      (let ((x 1))
        (let ((x 2) (y x))
          (+ x y)))
      """

      assert ExLisp.eval(parallel) == 3

      # let* is sequential binding
      sequential = """
      (let* ((x 2) (y (+ x 3)))
        (* x y))
      """

      assert ExLisp.eval(sequential) == 10
    end

    test "progn, prog1, prog2" do
      assert ExLisp.eval("(progn 1 2 3)") == 3
      assert ExLisp.eval("(prog1 1 2 3)") == 1
      assert ExLisp.eval("(prog2 1 2 3)") == 2

      assert ExLisp.eval("(multiple-value-list (prog1 (values 1 2) 3))") == [1, 2]
      assert ExLisp.eval("(multiple-value-list (prog2 0 (values 1 2) 3))") == [1, 2]
    end

    test "and, or" do
      assert ExLisp.eval("(and)") == :t
      assert ExLisp.eval("(and 1 2 3)") == 3
      assert ExLisp.eval("(and 1 nil 3)") == nil

      assert ExLisp.eval("(or)") == nil
      assert ExLisp.eval("(or nil 2 3)") == 2
      assert ExLisp.eval("(or nil nil)") == nil
      assert ExLisp.eval("(multiple-value-list (and (values nil 2) 3))") == [nil, 2]
      assert ExLisp.eval("(multiple-value-list (or (values 1 2) 3))") == [1, 2]
    end

    test "cond preserves multiple values from a bodyless true clause" do
      assert ExLisp.eval("(multiple-value-list (cond ((values t 9))))") == [:t, 9]
    end

    test "load-time-value preserves multiple values" do
      assert ExLisp.eval("(multiple-value-list (load-time-value (values 1 2)))") == [1, 2]
    end

    test "malformed special forms signal program errors" do
      result =
        ExLisp.eval("""
        (list
          (handler-case (quote) (program-error () :quote-error))
          (handler-case (if) (program-error () :if-error))
          (handler-case (prog1) (program-error () :prog1-error))
          (handler-case (let 1 2) (program-error () :let-error))
          (handler-case (defun) (program-error () :defun-error))
          (handler-case (block) (program-error () :block-error))
          (handler-case (return-from) (program-error () :return-from-error))
          (handler-case (catch) (program-error () :catch-error))
          (handler-case (the integer) (program-error () :the-error)))
        """)

      assert result == [
               :quote_error,
               :if_error,
               :prog1_error,
               :let_error,
               :defun_error,
               :block_error,
               :return_from_error,
               :catch_error,
               :the_error
             ]
    end

    test "lambda and funcall and apply" do
      assert ExLisp.eval("((lambda (x y) (+ x y)) 3 4)") == 7
      assert ExLisp.eval("(funcall (lambda (x) (* x x)) 5)") == 25
      assert ExLisp.eval("(funcall #'+ 1 2 3)") == 6
      assert ExLisp.eval("(apply #'+ '(1 2 3 4))") == 10
      assert ExLisp.eval("(apply #'+ 1 2 '(3 4))") == 10
    end

    test "setq and setf" do
      ExLisp.eval("(setq my-var 100)")
      assert ExLisp.eval("my-var") == 100
      ExLisp.eval("(setf my-var 200)")
      assert ExLisp.eval("my-var") == 200
    end

    test "flet and labels" do
      flet_code = """
      (flet ((f (n) (+ n 10)))
        (f 5))
      """

      assert ExLisp.eval(flet_code) == 15

      flet_multi = """
      (flet ((f (n) (+ n 10))
             (g (n) (* n 2)))
        (+ (f 5) (g 5)))
      """

      assert ExLisp.eval(flet_multi) == 25

      labels_rec = """
      (labels ((fact (n)
                 (if (<= n 1)
                     1
                     (* n (fact (- n 1))))))
        (fact 5))
      """

      assert ExLisp.eval(labels_rec) == 120

      labels_mutual = """
      (labels ((my-even (n)
                 (if (= n 0)
                     t
                     (my-odd (- n 1))))
               (my-odd (n)
                 (if (= n 0)
                     nil
                     (my-even (- n 1)))))
        (my-even 10))
      """

      assert ExLisp.eval(labels_mutual) == :t

      flet_closure = """
      (let ((x 100))
        (flet ((f (n) (+ n x)))
          (f 5)))
      """

      assert ExLisp.eval(flet_closure) == 105

      flet_funcall = """
      (flet ((add10 (n) (+ n 10)))
        (funcall #'add10 5))
      """

      assert ExLisp.eval(flet_funcall) == 15
    end

    test "defmacro, backquote, and macroexpand" do
      ExLisp.eval("""
      (defmacro my-when (test &body body)
        `(if ,test (progn ,@body)))
      """)

      assert ExLisp.eval("(my-when (= 1 1) (+ 10 20))") == 30
      assert ExLisp.eval("(my-when (= 1 2) (+ 10 20))") == nil

      ExLisp.eval("""
      (defmacro my-unless (test &body body)
        `(if (not ,test) (progn ,@body)))
      """)

      assert ExLisp.eval("(my-unless (= 1 2) 42)") == 42
      assert ExLisp.eval("(my-unless (= 1 1) 42)") == nil

      # macroexpand-1 & macroexpand
      assert ExLisp.eval("(macroexpand-1 '(my-when (= x 1) (+ x 2)))") == [
               :if,
               [:=, :x, 1],
               [:progn, [:+, :x, 2]]
             ]

      assert ExLisp.eval("(macroexpand '(my-when (= x 1) (+ x 2)))") == [
               :if,
               [:=, :x, 1],
               [:progn, [:+, :x, 2]]
             ]

      # macro-function
      assert ExLisp.eval("(if (macro-function 'my-when) 'yes 'no)") == :yes
      assert ExLisp.eval("(if (macro-function 'not-a-macro) 'yes 'no)") == :no

      # gensym in macro
      ExLisp.eval("""
      (defmacro square-macro (x)
        (let ((g (gensym)))
          `(let ((,g ,x))
             (* ,g ,g))))
      """)

      assert ExLisp.eval("(square-macro 6)") == 36

      # &optional with default and supplied-p
      ExLisp.eval("""
      (defmacro opt-macro (a &optional (b 10 b-p))
        `(list ,a ,b ,b-p))
      """)

      assert ExLisp.eval("(opt-macro 1)") == [1, 10, nil]
      assert ExLisp.eval("(opt-macro 1 2)") == [1, 2, :t]

      # &key with default and supplied-p
      ExLisp.eval("""
      (defmacro key-macro (a &key (b 10 b-p))
        `(list ,a ,b ,b-p))
      """)

      assert ExLisp.eval("(key-macro 1)") == [1, 10, nil]
      assert ExLisp.eval("(key-macro 1 :b 2)") == [1, 2, :t]

      # macro with multiple evaluations of argument with side effect
      ExLisp.eval("(defmacro dbl (x) (list '+ x x))")
      ExLisp.eval("(defparameter a1 2)")
      assert ExLisp.eval("(dbl (incf a1))") == 7

      # &whole
      ExLisp.eval("""
      (defmacro whole-macro (&whole form a b)
        `(list ',form ,a ,b))
      """)

      assert ExLisp.eval("(whole-macro 10 20)") == [[:whole_macro, 10, 20], 10, 20]

      # nested destructuring
      ExLisp.eval("""
      (defmacro destruct-macro (((a b) c) &body body)
        `(list ,a ,b ,c (progn ,@body)))
      """)

      assert ExLisp.eval("(destruct-macro ((1 2) 3) 4 5)") == [1, 2, 3, 5]

      # macrolet
      macrolet_code = """
      (macrolet ((add-five (x) `(+ ,x 5)))
        (add-five 10))
      """

      assert ExLisp.eval(macrolet_code) == 15

      # symbol-macrolet
      sym_macrolet_code = """
      (symbol-macrolet ((pi-approx 3.14))
        (* 2 pi-approx))
      """

      assert ExLisp.eval(sym_macrolet_code) == 6.28
    end

    test "defconstant and defun" do
      ExLisp.eval("(defconstant +my-const+ 42)")
      assert ExLisp.eval("+my-const+") == 42

      ExLisp.eval("(defun square (x) (* x x))")
      assert ExLisp.eval("(square 6)") == 36
    end

    test "dotimes and dolist" do
      dotimes_code = """
      (progn
        (setq sum 0)
        (dotimes (i 5 sum)
          (setq sum (+ sum i))))
      """

      assert ExLisp.eval(dotimes_code) == 10

      dolist_code = """
      (progn
        (setq total 0)
        (dolist (item '(10 20 30) total)
          (setq total (+ total item))))
      """

      assert ExLisp.eval(dolist_code) == 60
    end

    test "extended loop facility" do
      assert ExLisp.eval("(loop for i below 5 sum i)") == 10
      assert ExLisp.eval("(loop for i from 1 to 5 collect i)") == [1, 2, 3, 4, 5]
      assert ExLisp.eval("(loop for i from 0 to 10 by 2 collect i)") == [0, 2, 4, 6, 8, 10]
      assert ExLisp.eval("(loop for i from 5 downto 1 collect i)") == [5, 4, 3, 2, 1]
      assert ExLisp.eval("(loop for x in '(10 20 30) sum x)") == 60
      assert ExLisp.eval("(loop for x in '(a b c) collect x)") == [:a, :b, :c]
      assert ExLisp.eval("(loop for x on '(a b c) collect x)") == [[:a, :b, :c], [:b, :c], [:c]]
      assert ExLisp.eval("(loop repeat 3 collect 'hello)") == [:hello, :hello, :hello]
      assert ExLisp.eval("(loop for i from 1 to 10 when (oddp i) collect i)") == [1, 3, 5, 7, 9]
      assert ExLisp.eval("(loop for i from 1 to 10 count (oddp i))") == 5
      assert ExLisp.eval("(loop for i in '(3 1 4 1 5 9 2 6) maximize i)") == 9
      assert ExLisp.eval("(loop for i in '(3 1 4 1 5 9 2 6) minimize i)") == 1
      assert ExLisp.eval("(loop for i from 1 to 10 while (< i 5) collect i)") == [1, 2, 3, 4]
      assert ExLisp.eval("(loop for i in '(2 4 6) always (evenp i))") == :t
      assert ExLisp.eval("(loop for i in '(2 3 6) always (evenp i))") == nil
      assert ExLisp.eval("(loop for i in '(1 2 3) thereis (if (evenp i) i))") == 2
      assert ExLisp.eval("(loop with a = 10 for i from 1 to 3 collect (+ a i))") == [11, 12, 13]
      assert ExLisp.eval("(loop (return 42))") == 42
    end
  end

  describe "Common Lisp arithmetic functions" do
    test "1+, 1-" do
      assert ExLisp.eval("(1+ 5)") == 6
      assert ExLisp.eval("(1- 5)") == 4
    end

    test "mod and rem" do
      assert ExLisp.eval("(mod 10 3)") == 1
      assert ExLisp.eval("(rem 10 3)") == 1
      assert ExLisp.eval("(mod -10 3)") == 2
      assert ExLisp.eval("(rem -10 3)") == -1
    end

    test "predicates: zerop, plusp, minusp, evenp, oddp" do
      assert ExLisp.eval("(zerop 0)") == :t
      assert ExLisp.eval("(zerop 1)") == nil
      assert ExLisp.eval("(plusp 5)") == :t
      assert ExLisp.eval("(plusp -5)") == nil
      assert ExLisp.eval("(minusp -5)") == :t
      assert ExLisp.eval("(minusp 5)") == nil
      assert ExLisp.eval("(evenp 4)") == :t
      assert ExLisp.eval("(evenp 5)") == nil
      assert ExLisp.eval("(oddp 5)") == :t
      assert ExLisp.eval("(oddp 4)") == nil
    end

    test "abs, min, max" do
      assert ExLisp.eval("(abs -42)") == 42
      assert ExLisp.eval("(min 3 1 4 1 5)") == 1
      assert ExLisp.eval("(max 3 1 4 1 5)") == 5
    end

    test "floor, ceiling, round, truncate" do
      assert ExLisp.eval("(floor 3.7)") == 3
      assert ExLisp.eval("(ceiling 3.2)") == 4
      assert ExLisp.eval("(round 3.6)") == 4
      assert ExLisp.eval("(round 3.2)") == 3
      assert ExLisp.eval("(truncate -3.7)") == -3
    end

    test "sqrt, expt" do
      assert ExLisp.eval("(sqrt 16)") == 4.0
      assert ExLisp.eval("(expt 2 3)") == 8
    end
  end

  describe "Common Lisp predicates and comparisons" do
    test "=, /=, <, <=, >, >=" do
      assert ExLisp.eval("(= 5 5)") == :t
      assert ExLisp.eval("(= 5 6)") == nil
      assert ExLisp.eval("(/= 5 6)") == :t
      assert ExLisp.eval("(/= 5 5)") == nil
      assert ExLisp.eval("(/= 1 2 3 4)") == :t
      assert ExLisp.eval("(/= 1 2 1 4)") == nil
      assert ExLisp.eval("(/= 1 1.0 2)") == nil
      assert ExLisp.eval("(< 1 2 3)") == :t
      assert ExLisp.eval("(< 1 3 2)") == nil
      assert ExLisp.eval("(<= 1 2 2 3)") == :t
      assert ExLisp.eval("(> 3 2 1)") == :t
      assert ExLisp.eval("(>= 3 3 2 1)") == :t
    end

    test "equal, eql, eq, equalp" do
      assert ExLisp.eval("(equal '(1 2) '(1 2))") == :t
      assert ExLisp.eval("(equal \"abc\" \"abc\")") == :t
      assert ExLisp.eval("(eql 42 42)") == :t
      assert ExLisp.eval("(eq 'a 'a)") == :t
      assert ExLisp.eval("(eq (copy-seq \"fresh\") (copy-seq \"fresh\"))") == nil
      assert ExLisp.eval("(eql (string-downcase \"FRESH\") (string-downcase \"FRESH\"))") == nil
      assert ExLisp.eval("(equal #(1 2 3) #(1 2 3))") == nil
      assert ExLisp.eval("(equalp \"ABC\" \"abc\")") == :t
      assert ExLisp.eval("(equalp #\\A #\\a)") == :t
      assert ExLisp.eval("(equalp '(a . 1) '(A . 1))") == :t

      assert ExLisp.eval("""
             (let* ((source (make-array 3 :initial-contents "AbC" :element-type 'base-char))
                    (view (make-array 3 :displaced-to source :displaced-index-offset 0)))
               (equalp "abc" view))
             """) == :t

      assert ExLisp.eval("""
             (progn
               (defstruct equality-record a b)
               (equalp (make-equality-record :a 1 :b #\\a)
                 (make-equality-record :a 1.0 :b #\\A)))
             """) == :t

      assert ExLisp.eval("""
             (let ((left (make-hash-table :test #'equalp))
                  (right (make-hash-table :test 'equalp)))
              (setf (gethash #\\a left) "lower")
              (setf (gethash #\\A right) "LOWER")
              (equalp left right))
             """) == :t
    end

    test "function namespace supports macros and setf function names" do
      assert ExLisp.eval("(fboundp 'defun)") == :t
      assert ExLisp.eval("(fboundp 'internal-time-units-per-second)") == nil
      assert ExLisp.eval("(eq 'cl:handler-bind 'handler-bind)") == :t

      assert ExLisp.eval("""
             (let* ((name (gensym))
                    (function-name (list 'setf name)))
               (setf (fdefinition function-name) (fdefinition 'cons))
               (eval `(setf (,name 'a) 'b)))
             """) == [:b | :a]

      assert ExLisp.eval("""
             (let ((name (gensym)))
               (eval `(defmacro ,name () nil))
               (list (fboundp name)
                     (eq (fmakunbound name) name)
                     (fboundp name)))
             """) == [:t, :t, nil]
    end

    test "type predicates: null, not, atom, consp, listp, numberp, integerp, floatp, stringp, symbolp, functionp" do
      assert ExLisp.eval("(null nil)") == :t
      assert ExLisp.eval("(null '())") == :t
      assert ExLisp.eval("(null '(1))") == nil
      assert ExLisp.eval("(not nil)") == :t
      assert ExLisp.eval("(not t)") == nil

      assert ExLisp.eval("(atom 42)") == :t
      assert ExLisp.eval("(atom 'a)") == :t
      assert ExLisp.eval("(atom '(1 2))") == nil

      assert ExLisp.eval("(consp '(1 2))") == :t
      assert ExLisp.eval("(consp '())") == nil

      assert ExLisp.eval("(listp '(1 2))") == :t
      assert ExLisp.eval("(listp '())") == :t
      assert ExLisp.eval("(listp 42)") == nil

      assert ExLisp.eval("(numberp 42)") == :t
      assert ExLisp.eval("(numberp 3.14)") == :t
      assert ExLisp.eval("(integerp 42)") == :t
      assert ExLisp.eval("(integerp 3.14)") == nil
      assert ExLisp.eval("(floatp 3.14)") == :t

      assert ExLisp.eval("(stringp \"hello\")") == :t
      assert ExLisp.eval("(stringp 42)") == nil

      assert ExLisp.eval("(symbolp 'foo)") == :t
      assert ExLisp.eval("(symbolp 42)") == nil

      assert ExLisp.eval("(functionp (lambda (x) x))") == :t
    end
  end

  describe "Common Lisp list functions" do
    test "car, cdr, cxr" do
      assert ExLisp.eval("(car '(1 2 3))") == 1
      assert ExLisp.eval("(cdr '(1 2 3))") == [2, 3]
      assert ExLisp.eval("(caar '((1 2) 3))") == 1
      assert ExLisp.eval("(cadr '(1 2 3))") == 2
      assert ExLisp.eval("(cdar '((1 2) 3))") == [2]
      assert ExLisp.eval("(cddr '(1 2 3))") == [3]
    end

    test "positional access: first through tenth, rest, last, nth, nthcdr" do
      assert ExLisp.eval("(first '(a b c d e f g h i j))") == :a
      assert ExLisp.eval("(second '(a b c d e f g h i j))") == :b
      assert ExLisp.eval("(third '(a b c d e f g h i j))") == :c
      assert ExLisp.eval("(fourth '(a b c d e f g h i j))") == :d
      assert ExLisp.eval("(fifth '(a b c d e f g h i j))") == :e
      assert ExLisp.eval("(sixth '(a b c d e f g h i j))") == :f
      assert ExLisp.eval("(seventh '(a b c d e f g h i j))") == :g
      assert ExLisp.eval("(eighth '(a b c d e f g h i j))") == :h
      assert ExLisp.eval("(ninth '(a b c d e f g h i j))") == :i
      assert ExLisp.eval("(tenth '(a b c d e f g h i j))") == :j

      assert ExLisp.eval("(rest '(1 2 3))") == [2, 3]
      assert ExLisp.eval("(last '(1 2 3))") == [3]
      assert ExLisp.eval("(nth 2 '(a b c d))") == :c
      assert ExLisp.eval("(nthcdr 2 '(a b c d))") == [:c, :d]
    end

    test "list construction and manipulation: list, list*, append, reverse, length" do
      assert ExLisp.eval("(list 1 2 3)") == [1, 2, 3]
      assert ExLisp.eval("(list* 1 2 '(3 4))") == [1, 2, 3, 4]
      assert ExLisp.eval("(append '(1 2) '(3 4))") == [1, 2, 3, 4]
      assert ExLisp.eval("(append '(1 2) nil '(3 4))") == [1, 2, 3, 4]
      assert ExLisp.eval("(reverse '(1 2 3))") == [3, 2, 1]
      assert ExLisp.eval("(length '(1 2 3 4))") == 4
    end

    test "member, assoc, rassoc, subst" do
      assert ExLisp.eval("(member 2 '(1 2 3))") == [2, 3]
      assert ExLisp.eval("(member 4 '(1 2 3))") == nil

      assert ExLisp.eval("(assoc 'b '((a 1) (b 2) (c 3)))") == [:b, 2]
      assert ExLisp.eval("(assoc 'z '((a 1) (b 2)))") == nil

      assert ExLisp.eval("(rassoc 2 '((a . 1) (b . 2) (c . 3)))") == [:b | 2]

      assert ExLisp.eval("(subst 0 1 '(1 (2 1) 3))") == [0, [2, 0], 3]
      assert ExLisp.eval("(copy-list '(1 2 3))") == [1, 2, 3]
      assert ExLisp.eval("(copy-tree '((1 2) 3))") == [[1, 2], 3]
      assert ExLisp.eval("(butlast '(1 2 3 4) 1)") == [1, 2, 3]
    end

    test "higher-order list functions: mapcar, mapc, remove-if, count-if, find-if, position-if, every, some" do
      assert ExLisp.eval("(mapcar (lambda (x) (* x 2)) '(1 2 3))") == [2, 4, 6]
      assert ExLisp.eval("(mapcar #'+ '(1 2 3) '(4 5 6))") == [5, 7, 9]

      assert ExLisp.eval("(remove 2 '(1 2 3 2 4))") == [1, 3, 4]
      assert ExLisp.eval("(remove-if #'evenp '(1 2 3 4 5))") == [1, 3, 5]
      assert ExLisp.eval("(remove-if-not #'evenp '(1 2 3 4 5))") == [2, 4]

      assert ExLisp.eval("(count 2 '(1 2 3 2 4))") == 2
      assert ExLisp.eval("(count-if #'evenp '(1 2 3 4 5))") == 2

      assert ExLisp.eval("(find 3 '(1 2 3 4))") == 3
      assert ExLisp.eval("(find-if #'evenp '(1 3 4 5))") == 4

      assert ExLisp.eval("(position 3 '(1 2 3 4))") == 2
      assert ExLisp.eval("(position-if #'evenp '(1 3 4 5))") == 2

      assert ExLisp.eval("(every #'evenp '(2 4 6))") == :t
      assert ExLisp.eval("(every #'evenp '(2 3 6))") == nil
      assert ExLisp.eval("(some #'evenp '(1 3 4 5))") == :t
      assert ExLisp.eval("(some #'evenp '(1 3 5))") == nil
      assert ExLisp.eval("(notevery #'evenp '(2 3 6))") == :t
      assert ExLisp.eval("(notany #'evenp '(1 3 5))") == :t
    end
  end

  describe "Common Lisp strings and characters" do
    test "string comparison and manipulation" do
      assert ExLisp.eval("(string= \"foo\" \"foo\")") == :t
      assert ExLisp.eval("(string= \"foo\" \"bar\")") == nil
      assert ExLisp.eval("(string/= \"foo\" \"bar\")") == 0
      assert ExLisp.eval("(string< \"abc\" \"def\")") == 0
      assert ExLisp.eval("(string-equal \"ABC\" \"abc\")") == :t

      assert ExLisp.eval("(string-upcase \"hello\")") == "HELLO"
      assert ExLisp.eval("(string-downcase \"HELLO\")") == "hello"
      assert ExLisp.eval("(string-capitalize \"hello world\")") == "Hello World"
      assert ExLisp.eval("(string-trim \" \" \"  hello  \")") == "hello"

      assert ExLisp.eval("(concatenate 'string \"foo\" \"bar\")") == "foobar"
      assert ExLisp.eval("(subseq \"hello world\" 0 5)") == "hello"
      assert ExLisp.eval("(char \"hello\" 1)") == ExLisp.Character.new(?e)
    end

    test "character operations" do
      assert ExLisp.eval("(char= (char \"a\" 0) (char \"a\" 0))") == :t
      assert ExLisp.eval("(char-equal (char \"A\" 0) (char \"a\" 0))") == :t
      assert ExLisp.eval("(char-code (char \"A\" 0))") == 65
      assert ExLisp.eval("(code-char 65)") == ExLisp.Character.new(65)
      assert ExLisp.eval("(alpha-char-p (char \"a\" 0))") == :t
      assert ExLisp.eval("(digit-char-p (char \"5\" 0))") == 5
      assert ExLisp.eval("(alphanumericp (char \"x\" 0))") == :t
    end
  end

  describe "Common Lisp format and IO" do
    test "format to string" do
      assert ExLisp.eval("(format nil \"Hello, ~a!\" \"world\")") == "Hello, world!"
      assert ExLisp.eval("(format nil \"~d + ~d = ~d\" 1 2 3)") == "1 + 2 = 3"
      assert ExLisp.eval("(format nil \"~s\" \"quoted\")") == "\"quoted\""
      assert ExLisp.eval("(format nil \"~%line1~%line2\")") == "\nline1\nline2"
    end

    test "format extended directives" do
      # Iteration and escape (~{ ~} and ~^, ~:^)
      assert ExLisp.eval(~S'(format nil "~{~a~^, ~}" (list 1 2 3))') == "1, 2, 3"
      assert ExLisp.eval(~S'(format nil "~@{~a~^; ~}" 10 20 30)') == "10; 20; 30"

      assert ExLisp.eval(~S'(format nil "~:{~a=~a~:^, ~}" (list (list "a" 1) (list "b" 2)))') ==
               "a=1, b=2"

      # Conditionals (~[ ~])
      assert ExLisp.eval(~S'(format nil "~[zero~;one~;two~:;other~]" 1)') == "one"
      assert ExLisp.eval(~S'(format nil "~[zero~;one~;two~:;other~]" 9)') == "other"
      assert ExLisp.eval(~S'(format nil "~:[no~;yes~]" t)') == "yes"
      assert ExLisp.eval(~S'(format nil "~:[no~;yes~]" nil)') == "no"
      assert ExLisp.eval(~S'(format nil "~@[val is ~a~]" "test")') == "val is test"

      # Radix / Numbers / Roman (~R, ~:D, ~P)
      assert ExLisp.eval(~S'(format nil "~r" 4)') == "four"
      assert ExLisp.eval(~S'(format nil "~:r" 4)') == "fourth"
      assert ExLisp.eval(~S'(format nil "~@r" 14)') == "XIV"
      assert ExLisp.eval(~S'(format nil "~:d" 1000000)') == "1,000,000"
      assert ExLisp.eval(~S'(format nil "~d dog~:p" 1)') == "1 dog"
      assert ExLisp.eval(~S'(format nil "~d dog~:p" 3)') == "3 dogs"

      # Case conversion (~( ~))
      assert ExLisp.eval(~S'(format nil "~(~a~)" "HELLO WORLD")') == "hello world"
      assert ExLisp.eval(~S'(format nil "~:(~a~)" "hello world")') == "Hello World"
      assert ExLisp.eval(~S'(format nil "~@(~a~)" "hello world")') == "Hello world"

      # Indirection (~?) and arg jump (~*)
      assert ExLisp.eval(~S'(format nil "~? is ~a" "<~a>" (list 42) "answer")') ==
               "<42> is answer"

      assert ExLisp.eval(~S'(format nil "~a ~*~a" 1 2 3)') == "1 3"

      # Justification (~< ~>)
      assert ExLisp.eval(~S'(format nil "~10<foo~>")') == "foo       "
      assert ExLisp.eval(~S'(format nil "~10@<foo~>")') == "       foo"
      assert ExLisp.eval(~S'(format nil "~10:@<foo~>")') == "   foo    "
      assert ExLisp.eval(~S'(format nil "~10<foo~;bar~>")') == "foo    bar"
      assert ExLisp.eval(~S'(format nil "~10:<foo~;bar~>")') == "  foo  bar"
      assert ExLisp.eval(~S'(format nil "~10@<foo~;bar~>")') == "foo  bar  "
      assert ExLisp.eval(~S'(format nil "~12:@<foo~;bar~>")') == "  foo  bar  "
    end

    test "write-line, write-string, and write-char" do
      import ExUnit.CaptureIO

      assert capture_io(fn ->
               assert ExLisp.eval("(write-line \"Hello world!\")") == "Hello world!"
             end) == "Hello world!\n"

      assert capture_io(fn ->
               assert ExLisp.eval("(write-string \"Hello world!\")") == "Hello world!"
             end) == "Hello world!"

      assert capture_io(fn ->
               assert ExLisp.eval("(write-char (code-char 65))") == ExLisp.Character.new(65)
             end) == "A"

      assert_raise RuntimeError, fn ->
        ExLisp.eval("(write-line 123)")
      end

      assert_raise RuntimeError, fn ->
        ExLisp.eval("(write-string 123)")
      end
    end

    test "read, write-to-string, and file IO with with-open-file" do
      assert ExLisp.eval("(read \"(+ 1 2)\")") == [:+, 1, 2]
      assert ExLisp.eval("(write-to-string '(1 2 3))") == "(1 2 3)"

      tmp_path =
        Path.join(System.tmp_dir!(), "exlisp_io_test_#{System.unique_integer([:positive])}.txt")

      write_code = """
      (with-open-file (s "#{tmp_path}" :direction :output)
        (write-line "hello file" s)
        (write-line "second line" s))
      """

      ExLisp.eval(write_code)

      read_code = """
      (with-open-file (s "#{tmp_path}" :direction :input)
        (list (read-line s) (read-line s)))
      """

      assert ExLisp.eval(read_code) == ["hello file", "second line"]

      File.rm(tmp_path)
    end
  end

  describe "Common Lisp Collections (Hash Tables, Arrays, Vectors)" do
    test "hash tables" do
      code = """
      (let ((ht (make-hash-table)))
        (setf (gethash :a ht) 100)
        (setf (gethash :b ht) 200)
        (list (hash-table-p ht)
              (hash-table-count ht)
              (gethash :a ht)
              (gethash :c ht 999)
              (remhash :a ht)
              (hash-table-count ht)
              (gethash :a ht)))
      """

      assert ExLisp.eval(code) == [:t, 2, 100, 999, :t, 1, nil]
    end

    test "vectors and arrays" do
      code = """
      (let ((v (vector 10 20 30))
            (arr (make-array '(2 3) :initial-element 0)))
        (setf (svref v 1) 99)
        (setf (aref arr 0 2) 77)
        (list (vectorp v)
              (arrayp arr)
              (svref v 1)
              (aref arr 0 2)
              (array-dimensions arr)
              (array-dimension arr 1)
              (array-rank arr)
              (array-total-size arr)
              (array-in-bounds-p arr 0 2)
              (array-in-bounds-p arr 2 0)))
      """

      assert ExLisp.eval(code) == [:t, :t, 99, 77, [2, 3], 3, 2, 6, :t, nil]
    end

    test "multi-dimensional row-major indexing and setf" do
      code = """
      (let ((arr (make-array '(2 3) :initial-contents '((1 2 3) (4 5 6)))))
        (let ((idx (array-row-major-index arr 1 1))
              (val1 (row-major-aref arr 4)))
          (setf (row-major-aref arr 4) 99)
          (list idx val1 (aref arr 1 1) (row-major-aref arr 4))))
      """

      assert ExLisp.eval(code) == [4, 5, 99, 99]
    end

    test "rank-zero arrays and strings follow array semantics" do
      code = """
      (let* ((scalar (make-array nil :initial-element 'x))
             (s (copy-seq "abcd"))
             (adjustable (make-array '(2) :adjustable t)))
        (setf (aref scalar) 'z)
        (setf (aref s 0) #\\z)
        (adjust-array adjustable '(5))
        (list (arrayp s)
              (vectorp s)
              (array-rank scalar)
              (array-dimensions scalar)
              (array-total-size scalar)
              (aref scalar)
              s
              (array-dimension s 0)
              (array-dimensions adjustable)))
      """

      assert ExLisp.eval(code) == [:t, :t, 0, [], 1, :z, "zbcd", 4, [5]]
    end

    test "adjust-array preserves identity and multidimensional contents by subscript" do
      code = """
      (let ((adjustable (make-array '(2 3)
                                    :adjustable t
                                    :initial-contents '((a b c) (d e f))))
            (plain (make-array '(2 3)
                               :initial-contents '((a b c) (d e f)))))
        (let ((same (adjust-array adjustable '(3 2) :initial-element 'x))
              (fresh (adjust-array plain '(3 2) :initial-element 'x)))
          (list (eq same adjustable)
                (eq fresh plain)
                (array-dimensions adjustable)
                (aref same 0 1)
                (aref same 1 1)
                (aref same 2 1)
                (array-dimensions plain)
                (aref fresh 1 1))))
      """

      assert ExLisp.eval(code) == [:t, nil, [3, 2], :b, :e, :x, [2, 3], :e]
    end

    test "reader array literals stay values through macros and quote" do
      code = """
      (progn
        (defmacro keyword-probe (form) `(progn ,form))
        (let ((a (make-array 2))
              (initial-element 'wrong))
          (list
            (equal (car '(#*101)) #*101)
            (keyword-probe
              (list (arrayp a)
                    (make-list 1 :initial-element 0))))))
      """

      assert ExLisp.eval(code) == [:t, [:t, [0]]]
    end

    test "vector fill-pointer, adjustable and vector-push-extend" do
      code = """
      (let ((v (make-array 2 :fill-pointer 0 :adjustable t)))
        (vector-push 10 v)
        (vector-push 20 v)
        (vector-push-extend 30 v 5)
        (list (fill-pointer v)
              (array-has-fill-pointer-p v)
              (adjustable-array-p v)
              (svref v 0)
              (svref v 1)
              (svref v 2)
              (vector-pop v)
              (fill-pointer v)))
      """

      assert ExLisp.eval(code) == [3, :t, :t, 10, 20, 30, 30, 2]
    end

    test "vector-push-extend updates displaced storage or detaches when full" do
      code = """
      (let* ((source (make-array 6 :initial-element nil))
             (partial (make-array 4 :displaced-to source
                                    :displaced-index-offset 2
                                    :adjustable t
                                    :fill-pointer 1))
             (empty (make-array 0 :displaced-to source
                                   :displaced-index-offset 2
                                   :adjustable t
                                   :fill-pointer 0)))
        (vector-push-extend :partial partial)
        (vector-push-extend :detached empty 3)
        (list (aref source 3)
              (fill-pointer partial)
              (array-displacement empty)
              (array-dimension empty 0)
              (aref empty 0)))
      """

      assert ExLisp.eval(code) == [:partial, 2, nil, 3, :detached]
    end

    test "bit vectors and bit array operations" do
      code = """
      (let ((b1 (make-array 4 :element-type 'bit :initial-contents '(1 0 1 0)))
            (b2 (make-array 4 :element-type 'bit :initial-contents '(1 1 0 0))))
        (let ((band (bit-and b1 b2))
              (bior (bit-ior b1 b2))
              (bxor (bit-xor b1 b2))
              (bnot (bit-not b1)))
          (list (bit-vector-p b1)
                (list (aref band 0) (aref band 1) (aref band 2) (aref band 3))
                (list (aref bior 0) (aref bior 1) (aref bior 2) (aref bior 3))
                (list (aref bxor 0) (aref bxor 1) (aref bxor 2) (aref bxor 3))
                (list (aref bnot 0) (aref bnot 1) (aref bnot 2) (aref bnot 3)))))
      """

      assert ExLisp.eval(code) == [
               :t,
               [1, 0, 0, 0],
               [1, 1, 1, 0],
               [0, 1, 1, 0],
               [0, 1, 0, 1]
             ]
    end

    test "array displacement and element type" do
      code = """
      (let* ((source (make-array 6 :initial-contents '(10 20 30 40 50 60)))
             (disp (make-array '(2 2) :displaced-to source :displaced-index-offset 2)))
        (list (aref disp 0 0)
              (aref disp 1 1)
              (array-element-type source)
              (multiple-value-list (array-displacement disp))))
      """

      res = ExLisp.eval(code)
      assert Enum.take(res, 3) == [30, 60, :t]
      # multiple values returned
      assert match?([{:array, _, _}, 2], List.last(res))
    end
  end

  describe "Common Lisp Iteration & Control (loop, block, return-from, do, tagbody, unwind-protect)" do
    test "block and return-from" do
      code = """
      (block my-block
        (let ((x 10))
          (when (= x 10)
            (return-from my-block 42))
          99))
      """

      assert ExLisp.eval(code) == 42
    end

    test "defun with early return-from" do
      code = """
      (defun test-early-ret (n)
        (when (< n 0)
          (return-from test-early-ret :negative))
        (* n 2))
      """

      ExLisp.eval(code)
      assert ExLisp.eval("(test-early-ret -5)") == :negative
      assert ExLisp.eval("(test-early-ret 5)") == 10
    end

    test "loop with return" do
      code = """
      (progn
        (defparameter *loop_i* 0)
        (defparameter *loop_sum* 0)
        (loop
          (setf *loop_sum* (+ *loop_sum* *loop_i*))
          (setf *loop_i* (+ *loop_i* 1))
          (when (> *loop_i* 5)
            (return *loop_sum*))))
      """

      assert ExLisp.eval(code) == 15
    end

    test "unwind-protect" do
      code = """
      (progn
        (defparameter *cleanup* nil)
        (unwind-protect
          (+ 1 2)
          (setf *cleanup* :done))
        *cleanup*)
      """

      assert ExLisp.eval(code) == :done
      assert ExLisp.eval("(unwind-protect (* 3 4) nil)") == 12
    end

    test "do loop" do
      code = """
      (do ((i 0 (+ i 1))
           (acc 0 (+ acc i)))
          ((> i 4) acc))
      """

      assert ExLisp.eval(code) == 10
    end

    test "tagbody and go" do
      code = """
      (progn
        (defparameter *tagbody_acc* 0)
        (defparameter *tagbody_i* 0)
        (tagbody
          start
            (setf *tagbody_acc* (+ *tagbody_acc* *tagbody_i*))
            (setf *tagbody_i* (+ *tagbody_i* 1))
            (when (<= *tagbody_i* 3)
              (go start)))
        *tagbody_acc*)
      """

      assert ExLisp.eval(code) == 6

      code_skip = """
      (let ((x 0))
        (tagbody
          (setq x 1)
          (go a)
          (setq x 2)
          a)
        x)
      """

      assert ExLisp.eval(code_skip) == 1
    end
  end

  describe "Common Lisp Structures and CLOS (defstruct, defclass, defmethod, slot-value)" do
    test "defstruct, make-<struct>, accessors, setf, and predicate" do
      code = """
      (progn
        (defstruct person name (age 0))
        (let ((p (make-person :name "Alice" :age 30)))
          (setf (person-name p) "Bob")
          (list (person-p p)
                (person-name p)
                (person-age p))))
      """

      assert ExLisp.eval(code) == [:t, "Bob", 30]
    end

    test "make-instance, slot-value, setf, and slot-boundp" do
      code = """
      (progn
        (defclass point () (x y))
        (let ((pt (make-instance 'point :x 10 :y 20)))
          (setf (slot-value pt :x) 100)
          (list (slot-value pt :x)
                (slot-value pt :y)
                (slot-boundp pt :x)
                (slot-boundp pt :z))))
      """

      assert ExLisp.eval(code) == [100, 20, :t, nil]
    end

    test "defgeneric and defmethod" do
      code = """
      (progn
        (defgeneric greet (obj))
        (defmethod greet (name) (format nil "Hello, ~a!" name))
        (greet "World"))
      """

      assert ExLisp.eval(code) == "Hello, World!"
    end

    test "defmethod keyword parameters do not participate in dispatch arity" do
      assert ExLisp.eval("""
             (progn
               (defgeneric describe-item (item &key prefix))
               (defmethod describe-item ((item integer) &key (prefix "n"))
                 (format nil "~a~a" prefix item))
               (describe-item 7 :prefix "item-"))
             """) == "item-7"
    end

    test "defstruct custom constructors support positional arguments" do
      assert ExLisp.eval("""
             (progn
               (defstruct (point
                            (:constructor make-point-at (x y))
                            (:constructor make-origin nil))
                 (x 0)
                 (y 0))
               (let ((p (make-point-at 3 4))
                     (o (make-origin)))
                 (list (point-x p) (point-y p) (point-x o) (point-y o))))
             """) == [3, 4, 0, 0]
    end

    test "defstruct defaults are evaluated only for omitted slots" do
      assert ExLisp.eval("""
             (progn
               (defstruct (required-pair
                           (:constructor make-required-pair (left right)))
                 (left (error "left is required"))
                 (right (error "right is required")))
               (let ((pair (make-required-pair 1 2)))
                 (list (required-pair-left pair)
                       (required-pair-right pair))))
             """) == [1, 2]
    end

    test "defstruct conc-name controls generated accessors" do
      assert ExLisp.eval("""
             (progn
               (defstruct (endpoint (:conc-name endpoint-of-))
                 host)
               (endpoint-of-host (make-endpoint :host "example.test")))
             """) == "example.test"
    end

    test "defstruct constructor option without a name uses the default constructor" do
      assert ExLisp.eval("""
             (progn
               (defstruct (container (:constructor)) value)
               (container-value (make-container :value 7)))
             """) == 7
    end

    test "CLOS class inheritance, slot initform, initarg, and accessors" do
      code = """
      (progn
        (defclass vehicle ()
          ((speed :accessor vehicle-speed :initarg :speed :initform 0)))

        (defclass car (vehicle)
          ((wheels :reader car-wheels :initform 4)
           (model :accessor car-model :initarg :model :initform "Generic")))

        (let ((c (make-instance 'car :speed 60 :model "Sedan")))
          (setf (vehicle-speed c) 100)
          (list (vehicle-speed c)
                (car-wheels c)
                (car-model c)
                (typep c 'car)
                (typep c 'vehicle)
                (if (subtypep 'car 'vehicle) t nil)
                (class-of c))))
      """

      assert ExLisp.eval(code) == [100, 4, "Sedan", :t, :t, :t, :car]
    end

    test "CLOS method combination: :before, :after, :around, and primary" do
      code = """
      (progn
        (defparameter *trace-log* '())
        (defgeneric process-data (obj))

        (defmethod process-data ((x integer))
          (setf *trace-log* (cons "primary-integer" *trace-log*))
          (* x 2))

        (defmethod process-data :before ((x integer))
          (setf *trace-log* (cons "before-integer" *trace-log*)))

        (defmethod process-data :after ((x integer))
          (setf *trace-log* (cons "after-integer" *trace-log*)))

        (defmethod process-data :around ((x integer))
          (setf *trace-log* (cons "around-enter" *trace-log*))
          (let ((res (call-next-method)))
            (setf *trace-log* (cons "around-exit" *trace-log*))
            (+ res 100)))

        (let ((val (process-data 10)))
          (list val (reverse *trace-log*))))
      """

      assert ExLisp.eval(code) == [
               120,
               [
                 "around-enter",
                 "before-integer",
                 "primary-integer",
                 "after-integer",
                 "around-exit"
               ]
             ]
    end

    test "CLOS call-next-method in class hierarchy and next-method-p" do
      code = """
      (progn
        (defclass animal () ())
        (defclass dog (animal) ())

        (defgeneric speak (obj))

        (defmethod speak ((a animal))
          (list "animal" (next-method-p)))

        (defmethod speak ((d dog))
          (cons "dog" (call-next-method)))

        (let ((d (make-instance 'dog))
              (a (make-instance 'animal)))
          (list (speak d) (speak a))))
      """

      assert ExLisp.eval(code) == [["dog", "animal", nil], ["animal", nil]]
    end

    test "CLOS (eql ...) specializers" do
      code = """
      (progn
        (defgeneric handle-event (event-type data))
        (defmethod handle-event ((type (eql :start)) data)
          (format nil "Starting with ~a" data))
        (defmethod handle-event ((type (eql :stop)) data)
          (format nil "Stopping: ~a" data))
        (defmethod handle-event (type data)
          (format nil "Unknown event ~a: ~a" type data))

        (list (handle-event :start "Engine")
              (handle-event :stop "All")
              (handle-event :other 42)))
      """

      assert ExLisp.eval(code) == [
               "Starting with Engine",
               "Stopping: All",
               "Unknown event OTHER: 42"
             ]
    end

    test "CLOS multiple inheritance and slot existence / makunbound / reflection" do
      code = """
      (progn
        (defclass base-a () ((slot-a :initarg :a :initform "A")))
        (defclass base-b () ((slot-b :initarg :b :initform "B")))
        (defclass child (base-a base-b) ((slot-c :initarg :c :initform "C")))

        (let ((obj (make-instance 'child :a "CustomA")))
          (list (slot-value obj 'slot-a)
                (slot-value obj 'slot-b)
                (slot-value obj 'slot-c)
                (slot-exists-p obj 'slot-a)
                (slot-exists-p obj 'slot-z)
                (slot-boundp obj 'slot-a)
                (progn
                  (slot-makunbound obj 'slot-a)
                  (slot-boundp obj 'slot-a))
                (class-name (find-class 'child)))))
      """

      assert ExLisp.eval(code) == ["CustomA", "B", "C", :t, nil, :t, nil, :child]
    end

    test "CLOS multi-argument dispatch" do
      code = """
      (progn
        (defclass shape () ())
        (defclass circle (shape) ())
        (defclass square (shape) ())

        (defgeneric collide (s1 s2))

        (defmethod collide ((c1 circle) (c2 circle))
          "circle-circle")

        (defmethod collide ((c circle) (s square))
          "circle-square")

        (defmethod collide ((s square) (c circle))
          "square-circle")

        (defmethod collide ((s1 shape) (s2 shape))
          "generic-shapes")

        (let ((c (make-instance 'circle))
              (s (make-instance 'square)))
          (list (collide c c)
                (collide c s)
                (collide s c)
                (collide s s))))
      """

      assert ExLisp.eval(code) == [
               "circle-circle",
               "circle-square",
               "square-circle",
               "generic-shapes"
             ]
    end
  end

  describe "Common Lisp Conditions & Error Handling (handler-case, ignore-errors, warn)" do
    test "ignore-errors" do
      assert ExLisp.eval("(ignore-errors (+ 1 2))") == 3
      assert ExLisp.eval("(ignore-errors (/ 1 0))") == nil
    end

    test "handler-case" do
      code = """
      (handler-case
        (/ 1 0)
        (error (c) :handled-error))
      """

      assert ExLisp.eval(code) == :handled_error

      code_no_err = """
      (handler-case
        (+ 10 20)
        (error (c) :not-called))
      """

      assert ExLisp.eval(code_no_err) == 30
    end

    test "warn" do
      import ExUnit.CaptureIO

      assert capture_io(:stderr, fn ->
               assert ExLisp.eval("(warn \"Something is wrong ~a\" 123)") == nil
             end) =~ "WARNING: Something is wrong 123"
    end

    test "define-condition and custom conditions" do
      code = """
      (progn
        (define-condition my-calc-error (error)
          ((val :initarg :val :accessor my-val))
          (:report (lambda (c s) (format s "Calculation failed with val ~a" (my-val c)))))
        (handler-case
          (error 'my-calc-error :val 42)
          (my-calc-error (c) (my-val c))))
      """

      assert ExLisp.eval(code) == 42
    end

    test "restart-case and invoke-restart" do
      code = """
      (defun divide (x y)
        (restart-case (/ x y)
          (return-zero () 0)
          (use-val (v) v)))
      """

      ExLisp.eval(code)

      handle_zero = """
      (handler-bind ((error (lambda (c) (invoke-restart 'return-zero))))
        (divide 10 0))
      """

      assert ExLisp.eval(handle_zero) == 0

      handle_custom = """
      (handler-bind ((error (lambda (c) (invoke-restart 'use-val 99))))
        (divide 10 0))
      """

      assert ExLisp.eval(handle_custom) == 99
    end

    test "cerror and continue restart" do
      code = """
      (handler-bind ((error (lambda (c) (invoke-restart 'continue))))
        (cerror "Ignore and proceed" "Division alert")
        :resumed)
      """

      assert ExLisp.eval(code) == :resumed
    end
  end

  describe "Common Lisp Symbols & Packages (gensym, symbol-name, get, setf get, intern, defpackage)" do
    test "gensym and symbol-name" do
      sym = ExLisp.eval("(gensym \"VAR\")")
      assert is_atom(sym)
      assert String.starts_with?(Atom.to_string(sym), "var")

      assert ExLisp.eval("(symbol-name 'hello)") == "HELLO"
      assert ExLisp.eval("(package-name (symbol-package 'hello))") == "COMMON-LISP-USER"
    end

    test "symbol-value and set" do
      ExLisp.eval("(defparameter *sym_val_test* 123)")
      assert ExLisp.eval("(symbol-value '*sym_val_test*)") == 123
      ExLisp.eval("(set '*sym_val_test* 456)")
      assert ExLisp.eval("*sym_val_test*") == 456
    end

    test "boundp, make-symbol, copy-symbol, special-operator-p, symbol-plist" do
      assert ExLisp.eval("(boundp 't)") == :t
      assert ExLisp.eval("(boundp nil)") == :t
      assert ExLisp.eval("(boundp :foo)") == :t
      assert ExLisp.eval("(boundp '#:unbound_sym)") == nil

      assert ExLisp.eval("(symbolp (make-symbol \"my-uninterned\"))") == :t
      assert ExLisp.eval("(symbol-name (make-symbol \"my-uninterned\"))") == "my-uninterned"
      assert ExLisp.eval("(eq (make-symbol \"A\") (make-symbol \"A\"))") == nil

      assert ExLisp.eval("(special-operator-p 'if)") == :t
      assert ExLisp.eval("(special-operator-p 'let)") == :t
      assert ExLisp.eval("(special-operator-p 'let*)") == :t
      assert ExLisp.eval("(special-operator-p 'cons)") == nil

      code = """
      (let ((s (copy-symbol 'my-base-sym t)))
        (setf (symbol-plist s) '(a 1 b 2))
        (list (symbolp s) (symbol-plist s) (get s 'a)))
      """

      assert ExLisp.eval(code) == [:t, [:a, 1, :b, 2], 1]
    end

    test "property lists (get, setf get, remprop)" do
      code = """
      (progn
        (setf (get 'my-sym :doc) "Documentation string")
        (setf (get 'my-sym :score) 95)
        (list (get 'my-sym :doc)
              (get 'my-sym :score)
              (get 'my-sym :unknown :default-val)
              (remprop 'my-sym :doc)
              (get 'my-sym :doc)))
      """

      assert ExLisp.eval(code) == ["Documentation string", 95, :default_val, :t, nil]
    end

    test "intern, find-symbol, defpackage, in-package" do
      assert ExLisp.eval("(intern \"MY-NEW-SYM\")") == :my_new_sym
      assert ExLisp.eval("(find-symbol \"MY-NEW-SYM\")") == :my_new_sym

      assert ExLisp.eval("(package-name (defpackage :my-pkg (:use :cl) (:export :my-func)))") ==
               "MY-PKG"

      assert ExLisp.eval("(package-name (in-package :my-pkg))") == "MY-PKG"
      assert ExLisp.eval("(package-name (find-package :my-pkg))") == "MY-PKG"
      assert ExLisp.eval("(packagep (find-package :my-pkg))") == :t
    end

    test "defpackage with export, use-package, and package-use-list" do
      code = """
      (progn
        (defpackage :math-pkg
          (:use :cl)
          (:export :calc-add :calc-sub)
          (:nicknames :mp))
        (list
          (package-name (find-package :mp))
          (export 'math-pkg::extra-sym :math-pkg)
          (multiple-value-list (find-symbol "CALC-ADD" :math-pkg))))
      """

      res = ExLisp.eval(code)
      assert hd(res) == "MATH-PKG"
      assert List.last(res) == [:calc_add, :external]
    end

    test "shadow, import, and unexport" do
      code = """
      (progn
        (defpackage :shadow-test-pkg
          (:use :cl)
          (:shadow :my-shadow-sym))
        (shadow 'another-sym :shadow-test-pkg)
        (package-shadowing-symbols :shadow-test-pkg))
      """

      shadows = ExLisp.eval(code)
      assert :my_shadow_sym in shadows
      assert :another_sym in shadows
    end
  end

  describe "Common Lisp Bitwise & Numerical Operations (Step 7)" do
    test "logand, logior, logxor, lognot" do
      assert ExLisp.eval("(logand)") == -1
      assert ExLisp.eval("(logand 12 10)") == 8
      assert ExLisp.eval("(logand 15 14 6)") == 6

      assert ExLisp.eval("(logior)") == 0
      assert ExLisp.eval("(logior 12 10)") == 14
      assert ExLisp.eval("(logior 1 2 4 8)") == 15

      assert ExLisp.eval("(logxor)") == 0
      assert ExLisp.eval("(logxor 12 10)") == 6
      assert ExLisp.eval("(logxor 12 10 6)") == 0

      assert ExLisp.eval("(lognot 0)") == -1
      assert ExLisp.eval("(lognot -1)") == 0
      assert ExLisp.eval("(lognot 5)") == -6
    end

    test "extended boolean bitwise operations" do
      assert ExLisp.eval("(logeqv)") == -1
      assert ExLisp.eval("(logeqv 12 10)") == ExLisp.eval("(lognot (logxor 12 10))")
      assert ExLisp.eval("(lognand 12 10)") == ExLisp.eval("(lognot (logand 12 10))")
      assert ExLisp.eval("(lognor 12 10)") == ExLisp.eval("(lognot (logior 12 10))")
      assert ExLisp.eval("(logandc1 12 10)") == ExLisp.eval("(logand (lognot 12) 10)")
      assert ExLisp.eval("(logandc2 12 10)") == ExLisp.eval("(logand 12 (lognot 10))")
      assert ExLisp.eval("(logorc1 12 10)") == ExLisp.eval("(logior (lognot 12) 10)")
      assert ExLisp.eval("(logorc2 12 10)") == ExLisp.eval("(logior 12 (lognot 10))")
    end

    test "ash (arithmetic shift)" do
      assert ExLisp.eval("(ash 16 1)") == 32
      assert ExLisp.eval("(ash 16 2)") == 64
      assert ExLisp.eval("(ash 16 -1)") == 8
      assert ExLisp.eval("(ash 16 -2)") == 4
      assert ExLisp.eval("(ash -16 -1)") == -8
      assert ExLisp.eval("(ash 16 0)") == 16
    end

    test "logbitp, logcount, integer-length" do
      assert ExLisp.eval("(logbitp 0 1)") == :t
      assert ExLisp.eval("(logbitp 1 1)") == nil
      assert ExLisp.eval("(logbitp 3 8)") == :t
      assert ExLisp.eval("(logbitp 2 8)") == nil

      assert ExLisp.eval("(logcount 0)") == 0
      assert ExLisp.eval("(logcount 7)") == 3
      assert ExLisp.eval("(logcount 15)") == 4
      assert ExLisp.eval("(logcount -1)") == 0
      assert ExLisp.eval("(logcount -8)") == 3

      assert ExLisp.eval("(integer-length 0)") == 0
      assert ExLisp.eval("(integer-length 1)") == 1
      assert ExLisp.eval("(integer-length 7)") == 3
      assert ExLisp.eval("(integer-length 8)") == 4
      assert ExLisp.eval("(integer-length -1)") == 0
      assert ExLisp.eval("(integer-length -9)") == 4
    end

    test "isqrt" do
      assert ExLisp.eval("(isqrt 0)") == 0
      assert ExLisp.eval("(isqrt 1)") == 1
      assert ExLisp.eval("(isqrt 4)") == 2
      assert ExLisp.eval("(isqrt 9)") == 3
      assert ExLisp.eval("(isqrt 15)") == 3
      assert ExLisp.eval("(isqrt 16)") == 4
      assert ExLisp.eval("(isqrt 100)") == 10
      assert ExLisp.eval("(isqrt 1000000000000)") == 1_000_000
    end

    test "byte, ldb, dpb, setf ldb" do
      assert ExLisp.eval("(byte 4 2)") == {:byte, 4, 2}
      assert ExLisp.eval("(ldb (byte 4 2) #b11010110)") == 5
      assert ExLisp.eval("(dpb 0 (byte 4 2) #b11010110)") == 194

      code = """
      (progn
        (defparameter *ldb_x* 0)
        (setf (ldb (byte 4 0) *ldb_x*) 5)
        (setf (ldb (byte 4 4) *ldb_x*) 3)
        *ldb_x*)
      """

      # (3 << 4) | 5 = 48 | 5 = 53
      assert ExLisp.eval(code) == 53
    end
  end

  describe "Elixir and Erlang Interop" do
    test "calls Elixir module functions" do
      ExLisp.eval("(defparameter interop-argument 0)")

      assert ExLisp.eval("(Enum.map '(1 2 3) (lambda (x) (* x 10)))") == [10, 20, 30]

      assert ExLisp.eval(
               "(Enum.map '(1 2 3) (lambda (interop-argument) (* interop-argument 10)))"
             ) == [10, 20, 30]

      assert ExLisp.eval("(String.upcase \"elixir\")") == "ELIXIR"
      assert ExLisp.eval("(Path.join \"foo\" \"bar\")") == "foo/bar"
    end

    test "calls Erlang module functions" do
      assert ExLisp.eval("(:math.sqrt 25)") == 5.0
      assert ExLisp.eval("(:erlang.integer_to_list 42)") == ~c"42"
    end
  end

  describe "Common Lisp Rational Numbers & Fractions" do
    test "division (/) produces reduced ratios or integers" do
      assert ExLisp.eval("(/ 4 6)") == ExLisp.Ratio.new(2, 3)
      assert ExLisp.eval("(/ 6 2)") == 3
      assert ExLisp.eval("(/ 4)") == ExLisp.Ratio.new(1, 4)
      assert ExLisp.eval("(/ -4)") == ExLisp.Ratio.new(-1, 4)
      assert ExLisp.eval("(/ -4 6)") == ExLisp.Ratio.new(-2, 3)
      assert ExLisp.eval("(/ 4 -6)") == ExLisp.Ratio.new(-2, 3)
      assert ExLisp.eval("(/ -4 -6)") == ExLisp.Ratio.new(2, 3)
      assert ExLisp.eval("(/ 4 6 2)") == ExLisp.Ratio.new(1, 3)
      assert ExLisp.eval("(/ 4.0 6)") == 4.0 / 6
    end

    test "parses ratio literals" do
      assert ExLisp.eval("2/3") == ExLisp.Ratio.new(2, 3)
      assert ExLisp.eval("4/6") == ExLisp.Ratio.new(2, 3)
      assert ExLisp.eval("-2/3") == ExLisp.Ratio.new(-2, 3)
      assert ExLisp.eval("+1/2") == ExLisp.Ratio.new(1, 2)
      assert ExLisp.eval("6/3") == 2
      assert ExLisp.eval("'2/3") == ExLisp.Ratio.new(2, 3)

      assert ExLisp.eval("'(1/2 2/3 3/4)") == [
               ExLisp.Ratio.new(1, 2),
               ExLisp.Ratio.new(2, 3),
               ExLisp.Ratio.new(3, 4)
             ]
    end

    test "arithmetic operations (+, -, *, /) with ratios" do
      assert ExLisp.eval("(+ 1/2 1/3)") == ExLisp.Ratio.new(5, 6)
      assert ExLisp.eval("(+ 1/2 1/2)") == 1
      assert ExLisp.eval("(+ 1/2 1)") == ExLisp.Ratio.new(3, 2)
      assert ExLisp.eval("(+ 1/2 0.5)") == 1.0

      assert ExLisp.eval("(- 1 1/3)") == ExLisp.Ratio.new(2, 3)
      assert ExLisp.eval("(- 2/3)") == ExLisp.Ratio.new(-2, 3)
      assert ExLisp.eval("(- 1/2 1/3)") == ExLisp.Ratio.new(1, 6)

      assert ExLisp.eval("(* 2/3 3/4)") == ExLisp.Ratio.new(1, 2)
      assert ExLisp.eval("(* 2/3 3)") == 2
      assert ExLisp.eval("(* 2/3 0)") == 0

      assert ExLisp.eval("(/ 2/3 4/5)") == ExLisp.Ratio.new(5, 6)
      assert ExLisp.eval("(1+ 2/3)") == ExLisp.Ratio.new(5, 3)
      assert ExLisp.eval("(1- 2/3)") == ExLisp.Ratio.new(-1, 3)
      assert ExLisp.eval("(abs -2/3)") == ExLisp.Ratio.new(2, 3)
    end

    test "numeric comparisons (=, /=, <, <=, >, >=, min, max)" do
      assert ExLisp.eval("(= 2/3 4/6)") == :t
      assert ExLisp.eval("(= 1/2 0.5)") == :t
      assert ExLisp.eval("(/= 1/2 1/3)") == :t
      assert ExLisp.eval("(< 1/3 1/2)") == :t
      assert ExLisp.eval("(<= 1/3 1/3)") == :t
      assert ExLisp.eval("(> 1/2 1/3)") == :t
      assert ExLisp.eval("(>= 1/2 1/2)") == :t
      assert ExLisp.eval("(min 1/3 1/2)") == ExLisp.Ratio.new(1, 3)
      assert ExLisp.eval("(max 1/3 1/2)") == ExLisp.Ratio.new(1, 2)
    end

    test "predicates and accessors (numberp, rationalp, numerator, denominator, etc.)" do
      assert ExLisp.eval("(numberp 2/3)") == :t
      assert ExLisp.eval("(rationalp 2/3)") == :t
      assert ExLisp.eval("(rationalp 5)") == :t
      assert ExLisp.eval("(integerp 2/3)") == nil
      assert ExLisp.eval("(floatp 2/3)") == nil
      assert ExLisp.eval("(numerator 2/3)") == 2
      assert ExLisp.eval("(denominator 2/3)") == 3
      assert ExLisp.eval("(numerator 5)") == 5
      assert ExLisp.eval("(denominator 5)") == 1
      assert ExLisp.eval("(zerop 2/3)") == nil
      assert ExLisp.eval("(plusp 2/3)") == :t
      assert ExLisp.eval("(minusp -2/3)") == :t
    end

    test "expt, rounding, and equality functions" do
      assert ExLisp.eval("(expt 2/3 2)") == ExLisp.Ratio.new(4, 9)
      assert ExLisp.eval("(expt 2/3 -2)") == ExLisp.Ratio.new(9, 4)
      assert ExLisp.eval("(expt 2/3 0)") == 1

      assert ExLisp.eval("(floor 5/3)") == 1
      assert ExLisp.eval("(ceiling 5/3)") == 2
      assert ExLisp.eval("(round 5/3)") == 2
      assert ExLisp.eval("(truncate 5/3)") == 1

      assert ExLisp.eval("(eql 2/3 2/3)") == :t
      assert ExLisp.eval("(eql 2/3 4/6)") == :t
      assert ExLisp.eval("(equal 2/3 2/3)") == :t
      assert ExLisp.eval("(equalp 1/2 0.5)") == :t
    end

    test "formatting and string output" do
      assert inspect(ExLisp.eval("(/ 4 6)")) == "2/3"
      assert inspect(ExLisp.eval_repl("(/ 4 6)")) == "2/3"
      assert ExLisp.eval(~s{(format nil "~a" (/ 4 6))}) == "2/3"
      assert ExLisp.eval(~s{(format nil "~s" (/ 4 6))}) == "2/3"
      assert ExLisp.eval(~s{(format nil "~d" (/ 4 6))}) == "2/3"
      assert ExLisp.eval("(write-to-string (/ 4 6))") == "2/3"
    end
  end

  describe "Common Lisp Readtables (*readtable*, copy-readtable, set-macro-character, etc.)" do
    test "copy-readtable and readtablep" do
      code = """
      (let ((rt (copy-readtable)))
        (list (readtablep rt)
              (readtablep nil)
              (readtable-case rt)))
      """

      assert ExLisp.eval(code) == [:t, nil, :upcase]
    end

    test "set-macro-character and get-macro-character" do
      code = """
      (let ((rt (copy-readtable)))
        (set-macro-character #\\$ (lambda (stream char) '(dollar)) nil rt)
        (let ((fn-and-flag (multiple-value-list (get-macro-character #\\$ rt)))
              (paren-info (multiple-value-list (get-macro-character #\\( rt))))
          (list (functionp (first fn-and-flag))
                (second fn-and-flag)
                (functionp (first paren-info))
                (second paren-info))))
      """

      assert ExLisp.eval(code) == [:t, nil, :t, nil]
    end

    test "dispatch macro characters" do
      code = """
      (let ((rt (copy-readtable)))
        (make-dispatch-macro-character #\\? t rt)
        (set-dispatch-macro-character #\\? #\\! (lambda (s c n) '(exclamation)) rt)
        (let ((handler (get-dispatch-macro-character #\\? #\\! rt)))
          (list (functionp handler)
                (get-dispatch-macro-character #\\? #\\z rt))))
      """

      assert ExLisp.eval(code) == [:t, nil]
    end

    test "set-syntax-from-char" do
      code = """
      (let ((rt (copy-readtable)))
        (set-syntax-from-char #\\! #\\; rt)
        (let ((semi-info (multiple-value-list (get-macro-character #\\; rt)))
              (bang-info (multiple-value-list (get-macro-character #\\! rt))))
          (list (functionp (first semi-info))
                (functionp (first bang-info)))))
      """

      assert ExLisp.eval(code) == [:t, :t]
    end
  end

  describe "SBCL quit and exit functions" do
    @tag timeout: 300_000
    test "sb-ext:quit and quit exit with expected status codes" do
      ebin_args = :code.get_path() |> Enum.flat_map(&["-pa", to_string(&1)])

      cases = [
        {"(sb-ext:quit)", 0},
        {"(sb-ext:quit :unix-status 42)", 42},
        {"(sb-ext:quit :code 7)", 7},
        {"(sb-ext::quit :unix-status 10)", 10},
        {"(quit 15)", 15},
        {"(exit :code 99)", 99},
        {"(sb-ext:exit :code 3 :abort t)", 3}
      ]

      cases
      |> Task.async_stream(
        fn {expr, expected_status} ->
          {_, status} = System.cmd("elixir", ebin_args ++ ["-e", ~s{ExLisp.eval("#{expr}")}])
          assert status == expected_status
        end,
        max_concurrency: 7,
        timeout: 30_000
      )
      |> Stream.run()
    end
  end
end
