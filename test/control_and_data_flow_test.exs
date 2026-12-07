defmodule ExLisp.ControlAndDataFlowTest do
  use ExUnit.Case, async: false

  test "defconstant is recognized as a constant binding" do
    assert ExLisp.eval("""
           (progn
             (defconstant ansi-probe-constant 17 "constant documentation")
             (list (constantp 'ansi-probe-constant)
                   (documentation 'ansi-probe-constant 'variable)))
           """) == [:t, "constant documentation"]
  end

  test "typecase predicates do not signal for unrelated values" do
    assert ExLisp.eval("""
           (typecase 42
             (standard-char :bad)
             (generic-function :bad)
             (otherwise :good))
           """) == :good
  end

  test "defsetf expands and mutates nested places" do
    assert ExLisp.eval("""
           (progn
             (defun ansi-place (sequence) (car sequence))
             (define-setf-expander ansi-place (place)
               (let ((store (gensym))
                     (temp (gensym)))
                 (values
                   (list temp)
                   (list place)
                   (list store)
                   `(progn (rplaca ,temp ,store) ,store)
                   `(ansi-place ,temp))))
             (let ((root (list (list 1))))
               (list (setf (ansi-place (ansi-place root)) 2)
                     root)))
           """) == [2, [[2]]]
  end

  test "psetf and shiftf preserve multiple-value places" do
    assert ExLisp.eval("""
           (let ((a nil) (b nil) (x 1) (y 2))
             (psetf (values a b) (values x y))
             (list a b
                   (shiftf (values a b) (floor 10 3))
                   a b))
           """) == [1, 2, 1, 3, 1]
  end

  test "setf supports values, the, and apply places" do
    assert ExLisp.eval("""
           (let ((left nil) (right nil))
             (setf (values left right) (values 1 2))
             (list left right))
           """) == [1, 2]

    assert ExLisp.eval("""
           (let ((items (vector 0 0)))
             (setf (the integer (aref items 0)) 7)
             (setf (apply #'aref items '(1)) 8)
             (list (aref items 0) (aref items 1)))
           """) == [7, 8]
  end

  test "setf nested values returns exactly the place count" do
    assert ExLisp.eval("""
           (let (a b c d e f)
             (multiple-value-list
               (setf (values a (values b c) (values d) (values e f))
                     (values 0 1 2 3 4 5 6))))
           """) == [0, 1, 2, 3]
  end

  test "constantp recognizes self-evaluating runtime objects" do
    assert ExLisp.eval("(constantp (make-array 2))") == :t
    assert ExLisp.eval("(constantp *standard-input*)") == :t
  end

  test "progv hides variables with no supplied value" do
    assert ExLisp.eval("""
           (let ((x 0))
             (declare (special x))
             (list
               (progv '(x) () (boundp 'x))
               (progv '(x) () (setq x 1))
               x))
           """) == [nil, 1, 0]
  end

  test "macro expansion uses the primary expansion value" do
    assert ExLisp.eval("""
           (progn
             (defmacro primary-value-macro ()
               (values t :ignored))
             (primary-value-macro))
           """) == :t
  end

  test "destructuring-bind with nested lists and patterns" do
    assert ExLisp.eval("(destructuring-bind (a b c) '(1 2 3) (+ a b c))") == 6

    assert ExLisp.eval("(destructuring-bind (a (b c) d) '(1 (2 3) 4) (list a b c d))") == [
             1,
             2,
             3,
             4
           ]

    assert ExLisp.eval("(destructuring-bind ((x . y) . w) '((a b) c) (list x y w))") == [
             :a,
             [:b],
             [:c]
           ]

    assert ExLisp.eval("(destructuring-bind (w (&whole x y z)) '(1 (a b)) (list w x y z))") == [
             1,
             [:a, :b],
             :a,
             :b
           ]

    assert ExLisp.eval("(destructuring-bind (&whole (a . b) c . d) '(1 . 2) (list a b c d))") == [
             1,
             2,
             1,
             2
           ]
  end

  test "multiple values: multiple-value-bind, multiple-value-list, multiple-value-setq, nth-value, multiple-value-prog1" do
    assert ExLisp.eval("(multiple-value-bind (x y z) (values 1 2 3) (list x y z))") == [1, 2, 3]
    assert ExLisp.eval("(multiple-value-bind (x y) 42 (list x y))") == [42, nil]

    assert ExLisp.eval("(multiple-value-list (values 'a 'b 'c))") == [:a, :b, :c]
    assert ExLisp.eval("(multiple-value-list 10)") == [10]

    code_mv_setq = """
    (let (x y)
      (multiple-value-setq (x y) (values 100 200))
      (list x y))
    """

    assert ExLisp.eval(code_mv_setq) == [100, 200]

    assert ExLisp.eval("""
           (let ((i 0) (x (list nil)))
             (symbol-macrolet ((y (car (progn (incf i) x))))
               (multiple-value-setq (y) i))
             x)
           """) == [1]

    assert ExLisp.eval("(nth-value 0 (values 10 20 30))") == 10
    assert ExLisp.eval("(nth-value 1 (values 10 20 30))") == 20
    assert ExLisp.eval("(nth-value 2 (values 10 20 30))") == 30

    assert ExLisp.eval("(multiple-value-list (multiple-value-prog1 (values 1 2) (+ 10 20)))") == [
             1,
             2
           ]

    assert ExLisp.eval("(multiple-value-prog1 (values 1 2) (+ 10 20))") == 1
  end

  test "catch and throw" do
    code_catch = """
    (catch 'done
      (let ((x 1))
        (throw 'done 42)
        999))
    """

    assert ExLisp.eval(code_catch) == 42

    code_nested_catch = """
    (catch 'outer
      (catch 'inner
        (throw 'outer :escaped)
        :inner-result)
      :outer-fallback)
    """

    assert ExLisp.eval(code_nested_catch) == :escaped
  end

  test "ignore-errors does not intercept non-local control transfers" do
    code = """
    (catch 'target
      (ignore-errors
        (throw 'target 42))
      99)
    """

    assert ExLisp.eval(code) == 42
    assert ExLisp.eval("(ignore-errors (error \"expected\"))") == nil
  end

  test "eval-when executes only in the requested situation" do
    assert ExLisp.eval("(eval-when (:execute) (+ 40 2))") == 42
    assert ExLisp.eval("(eval-when () (error \"must not run\"))") == nil
    assert ExLisp.eval("(eval-when (:compile-toplevel) (error \"must not run\"))") == nil
  end

  test "progv dynamic binding" do
    ExLisp.eval("(defparameter *test-dyn-var* 10)")

    code_progv = """
    (progv '(*test-dyn-var*) '(99)
      *test-dyn-var*)
    """

    assert ExLisp.eval(code_progv) == 99
    assert ExLisp.eval("*test-dyn-var*") == 10
  end

  test "psetq, psetf, rotatef, shiftf" do
    code_psetq = """
    (let ((a 1) (b 2))
      (psetq a b b a)
      (list a b))
    """

    assert ExLisp.eval(code_psetq) == [2, 1]

    code_rotatef = """
    (let ((a 1) (b 2) (c 3))
      (rotatef a b c)
      (list a b c))
    """

    assert ExLisp.eval(code_rotatef) == [2, 3, 1]

    code_shiftf = """
    (let ((a 1) (b 2) (c 3))
      (let ((old (shiftf a b c 99)))
        (list old a b c)))
    """

    assert ExLisp.eval(code_shiftf) == [1, 2, 3, 99]
  end

  test "functions keep mutable parameters lexically bound" do
    ExLisp.eval("""
    (defun mutate-test-parameters (first second third)
      (setq first (+ first second))
      (incf third first)
      third)
    """)

    assert ExLisp.eval("(mutate-test-parameters 1 2 3)") == 6
    assert ExLisp.eval("(boundp 'first)") == nil
  end

  test "structured function symbols are not treated as bound variables" do
    ExLisp.Env.put_var(:fill_pointer, :leaked)
    ExLisp.Env.register_keyword(:fill_pointer)
    ExLisp.Package.remember_symbol_package(:fill_pointer, "KEYWORD")

    on_exit(fn ->
      ExLisp.Env.delete_var(:fill_pointer)
      ExLisp.Env.unregister_keywords([:fill_pointer])
      Process.delete({:exlisp_symbol_package, :fill_pointer})
    end)

    assert ExLisp.Builtins.boundp(ExLisp.Symbol.new("FILL-POINTER")) == nil
    assert ExLisp.Builtins.boundp(:fill_pointer) == nil
  end

  test "symbol-function, fdefinition, fmakunbound, makunbound, boundp, fboundp" do
    ExLisp.eval("(defun test-dyn-fun (x) (* x 3))")
    assert ExLisp.eval("(fboundp 'test-dyn-fun)") == :t
    assert ExLisp.eval("(funcall (symbol-function 'test-dyn-fun) 4)") == 12

    ExLisp.eval("(setf (symbol-function 'test-alias) (symbol-function 'test-dyn-fun))")
    assert ExLisp.eval("(test-alias 5)") == 15

    ExLisp.eval("(fmakunbound 'test-dyn-fun)")
    assert ExLisp.eval("(fboundp 'test-dyn-fun)") == nil

    ExLisp.eval("(defparameter *dyn-b* 55)")
    assert ExLisp.eval("(boundp '*dyn-b*)") == :t
    ExLisp.eval("(makunbound '*dyn-b*)")
    assert ExLisp.eval("(boundp '*dyn-b*)") == nil
  end

  test "tagbody and go with symbols and integers" do
    code_tagbody = """
    (let ((acc '()))
      (tagbody
         (setq acc (cons 1 acc))
         (go 3)
       2
         (setq acc (cons 2 acc))
         (go end)
       3
         (setq acc (cons 3 acc))
         (go 2)
       end)
      (reverse acc))
    """

    assert ExLisp.eval(code_tagbody) == [1, 3, 2]
  end

  test "prog and prog* basic and flow control" do
    code_prog = """
    (prog ((x 1) (acc 0))
     loop
      (setq acc (+ acc x))
      (setq x (1+ x))
      (if (<= x 5)
          (go loop))
      (return acc))
    """

    assert ExLisp.eval(code_prog) == 15

    code_prog_star = """
    (prog* ((x 2) (y (* x 3)))
      (return (+ x y)))
    """

    assert ExLisp.eval(code_prog_star) == 8
  end
end
