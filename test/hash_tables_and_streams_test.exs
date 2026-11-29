defmodule HashTablesAndStreamsTest do
  use ExUnit.Case

  test "sxhash returns non-negative integer" do
    h1 = ExLisp.eval("(sxhash 123)")
    h2 = ExLisp.eval("(sxhash \"hello\")")
    h3 = ExLisp.eval("(sxhash 'foo)")
    h4 = ExLisp.eval("(sxhash '(1 2 3))")

    assert is_integer(h1) and h1 >= 0
    assert is_integer(h2) and h2 >= 0
    assert is_integer(h3) and h3 >= 0
    assert is_integer(h4) and h4 >= 0
    assert ExLisp.eval("(sxhash \"hello\")") == h2
  end

  test "gethash multiple values support" do
    code = """
    (let ((ht (make-hash-table)))
      (setf (gethash :a ht) 100)
      (multiple-value-bind (val present-p) (gethash :a ht)
        (multiple-value-bind (val2 present2-p) (gethash :b ht)
          (list val present-p val2 present2-p))))
    """

    assert ExLisp.eval(code) == [100, :t, nil, nil]
  end

  test "hash tables honor their comparison test" do
    assert ExLisp.eval("""
           (let ((table (make-hash-table :test 'equalp)))
             (setf (gethash 0.0 table) :positive)
             (setf (gethash -0.0 table) :negative)
             (list (hash-table-count table)
                   (gethash 0.0 table)
                   (gethash -0.0 table)))
           """) == [1, :negative, :negative]

    assert ExLisp.eval("""
           (let ((table (make-hash-table :test #'equal)))
             (eq (hash-table-test table) 'equal))
           """) == :t
  end

  test "sxhash canonicalizes similar strings, bit vectors, and symbols" do
    assert ExLisp.eval("""
           (let ((string "abc")
                 (character-vector
                   (make-array 5 :element-type 'character
                                  :fill-pointer 3
                                  :initial-contents "abcde")))
             (= (sxhash string) (sxhash character-vector)))
           """) == :t

    assert ExLisp.eval("""
           (= (sxhash #*010)
              (sxhash (make-array 5 :element-type 'bit
                                   :fill-pointer 3
                                   :initial-contents #*01010)))
           """) == :t

    assert ExLisp.eval("""
           (= (sxhash (make-symbol "UNCHANGED-HASH"))
              (sxhash (make-symbol "UNCHANGED-HASH")))
           """) == :t
  end

  test "with-hash-table-iterator handles exhaustion and local macro expansion" do
    assert ExLisp.eval("""
           (with-hash-table-iterator (next (make-hash-table))
             (declare (optimize))
             (next))
           """) == nil

    assert ExLisp.eval("""
           (with-hash-table-iterator (next (make-hash-table))
             (macrolet ((expanded-p
                          (&environment environment)
                         (if (equal (macroexpand '(next) environment)
                                    '(next))
                             nil
                             t)))
               (expanded-p)))
           """) == :t

    assert ExLisp.eval("""
           (let* ((keys '("a" "b" "c"))
                  (table (make-hash-table :test #'eq)))
             (loop for key in keys
                   for value from 0
                   do (setf (gethash key table) value))
             (with-hash-table-iterator (next table)
               (loop
                 (multiple-value-bind (present key value) (next)
                   (unless present (return t))
                   (assert (= value (position key keys :test #'eq)))))))
           """) == :t
  end

  test "make-string-input-stream and reading" do
    code = """
    (let ((s (make-string-input-stream "123 456")))
      (unwind-protect
        (list (read s) (read s))
        (close s)))
    """

    assert ExLisp.eval(code) == [123, 456]
  end

  test "make-string-output-stream and writing" do
    code = """
    (let ((s (make-string-output-stream)))
      (unwind-protect
        (progn
          (format s "Hello ~A, count: ~D" "World" 42)
          (get-output-stream-string s))
        (close s)))
    """

    assert ExLisp.eval(code) == "Hello World, count: 42"
  end

  test "with-input-from-string macro" do
    code = """
    (with-input-from-string (s "hello 42 (1 2)")
      (list (read s) (read s) (read s)))
    """

    assert ExLisp.eval(code) == [:hello, 42, [1, 2]]
  end

  test "with-output-to-string macro" do
    code = """
    (with-output-to-string (s)
      (format s "Item ~A = ~D" "A" 10)
      (format s "; Item ~A = ~D" "B" 20))
    """

    assert ExLisp.eval(code) == "Item A = 10; Item B = 20"
  end

  test "file-position tracks and updates file streams" do
    path = Path.join(System.tmp_dir!(), "exlisp-position-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm(path) end)

    stream = ExLisp.Stream.open(path, [:direction, :output])

    assert ExLisp.Stream.file_position(stream) == 0
    assert ExLisp.Stream.write_string("abc", stream) == "abc"
    assert ExLisp.Stream.file_position(stream) == 3
    assert ExLisp.Stream.file_position(stream, 1) == :t
    assert ExLisp.Stream.file_position(stream) == 1
    assert ExLisp.Stream.close(stream) == :t
  end

  test "open-stream-p reflects the device state after close" do
    stream = ExLisp.Stream.make_string_output_stream()

    assert ExLisp.Stream.open_stream_p(stream) == :t
    assert ExLisp.Stream.close(stream) == :t
    assert ExLisp.Stream.open_stream_p(stream) == nil
  end

  test "Gray Streams protocol preserves standard stream operations" do
    ExLisp.GrayStreamsCompat.install()

    assert ExLisp.eval("""
           (let ((stream (make-string-input-stream "abc")))
             (list (open-stream-p stream)
                   (stream-element-type stream)))
           """) == [:t, :character]
  end
end
