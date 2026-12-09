defmodule ExLisp.Builtins do
  @moduledoc """
  Implementation module for Common Lisp (SBCL-compliant) built-in functions and predicates.
  """

  import Kernel,
    except: [
      apply: 2,
      length: 1,
      min: 2,
      max: 2,
      round: 1,
      floor: 1,
      ceil: 1,
      abs: 1,
      trunc: 1,
      rem: 2,
      send: 2,
      spawn: 1,
      spawn: 3,
      byte_size: 1
    ]

  import Bitwise

  # --- Boolean / nil handling ---

  @doc """
  Determines the truthiness in Lisp.
  nil, :nil, false, and [] are false; everything else is true.
  """
  def truthy?([:_values_, [first | _]]), do: truthy?(first)
  def truthy?([:_values_, []]), do: false
  def truthy?([:_values_ | _]), do: false

  def truthy?(val) do
    val != nil and val != false and val != []
  end

  defp row_major_aref_with_type(
         {:array, _dims, tid} = arr,
         idx,
         element_type
       )
       when is_integer(idx) do
    case :ets.lookup(tid, idx) do
      [{^idx, val}] ->
        val = decode_array_value(tid, val)

        if is_integer(val),
          do: normalize_array_value_for_type(val, element_type),
          else: val

      [] ->
        case get_array_displacement(tid) do
          {target, offset} ->
            row_major_aref(target, offset + idx)

          nil ->
            case :ets.lookup(tid, :__init__) do
              [{:__init__, default}] -> decode_array_value(tid, default)
              [] -> arr |> array_initial_element()
            end
        end
    end
  end

  defp array_initial_element({:array, _dims, tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{initial_element: default}}] -> default
      _ -> nil
    end
  end

  defp encode_array_value(_tid, value) when not is_list(value), do: value
  defp encode_array_value(_tid, []), do: []

  defp encode_array_value(tid, value) do
    ref = make_ref()
    Process.put({:exlisp_array_identity, tid, ref}, value)
    {:__exlisp_array_identity__, ref}
  end

  defp decode_array_value(tid, {:__exlisp_array_identity__, ref}) do
    Process.get({:exlisp_array_identity, tid, ref})
  end

  defp decode_array_value(_tid, value), do: value

  defp eql_hashable?(value) when is_atom(value) or is_number(value), do: true
  defp eql_hashable?(%ExLisp.Character{}), do: true
  defp eql_hashable?(%ExLisp.Ratio{}), do: true
  defp eql_hashable?({:complex, _real, _imaginary}), do: true
  defp eql_hashable?(_value), do: false

  defp stable_binary_copy(binary) do
    binary
    |> :binary.copy(2)
    |> :binary.part(0, Kernel.byte_size(binary))
  end

  defp list_elt([value | _tail], 0), do: {:ok, value}
  defp list_elt([], _index), do: :end
  defp list_elt([_value | tail], index) when index > 0, do: list_elt(tail, index - 1)
  defp list_elt(_list, _index), do: :error

  @doc """
  Converts an Elixir boolean into a Lisp boolean (:t or nil).
  """
  def lisp_bool(true), do: :t
  def lisp_bool(false), do: nil

  def lisp_bool(val) do
    if truthy?(val), do: :t, else: nil
  end

  @variadic_builtins MapSet.new([
                       :r,
                       :v,
                       :append,
                       :values,
                       :map,
                       :every,
                       :some,
                       :notany,
                       :notevery,
                       :position,
                       :position_if,
                       :position_if_not,
                       :find,
                       :find_if,
                       :find_if_not,
                       :count,
                       :count_if,
                       :count_if_not,
                       :string_upcase,
                       :string_downcase,
                       :string_capitalize,
                       :nstring_upcase,
                       :nstring_downcase,
                       :nstring_capitalize,
                       :string_trim,
                       :string_left_trim,
                       :string_right_trim,
                       :remove,
                       :remove_if,
                       :remove_if_not,
                       :remove_duplicates,
                       :delete_duplicates,
                       :substitute,
                       :substitute_if,
                       :substitute_if_not,
                       :mismatch,
                       :fill,
                       :replace,
                       :char_eq,
                       :char_neq,
                       :char_lt,
                       :char_lte,
                       :char_gt,
                       :char_gte,
                       :char_equal,
                       :char_not_equal,
                       :char_lessp,
                       :char_greaterp,
                       :char_not_greaterp,
                       :char_not_lessp,
                       :string_not_greaterp,
                       :string_not_lessp,
                       :string_eq,
                       :string_neq,
                       :string_lt,
                       :string_lte,
                       :string_gt,
                       :string_gte,
                       :string_equal,
                       :string_not_equal,
                       :string_lessp,
                       :string_greaterp,
                       :union,
                       :nunion,
                       :intersection,
                       :nintersection,
                       :set_difference,
                       :nset_difference,
                       :set_exclusive_or,
                       :nset_exclusive_or,
                       :subsetp,
                       :member,
                       :member_if,
                       :member_if_not,
                       :assoc,
                       :assoc_if,
                       :assoc_if_not,
                       :rassoc,
                       :rassoc_if,
                       :rassoc_if_not,
                       :adjoin,
                       :subst,
                       :nsubst,
                       :subst_if,
                       :nsubst_if,
                       :subst_if_not,
                       :nsubst_if_not,
                       :sublis,
                       :nsublis,
                       :tree_equal,
                       :pairlis,
                       :copy_list,
                       :copy_alist,
                       :copy_tree,
                       :revappend,
                       :nreconc,
                       :nconc,
                       :tailp,
                       :ldiff,
                       :last,
                       :butlast,
                       :nbutlast,
                       :getf,
                       :remf,
                       :get_properties,
                       :mapc,
                       :mapcar,
                       :mapcan,
                       :maplist,
                       :mapl,
                       :mapcon,
                       :make_list,
                       :make_sequence,
                       :concatenate,
                       :search,
                       :map_into,
                       :reduce,
                       :merge,
                       :delete,
                       :delete_if,
                       :delete_if_not,
                       :nsubstitute,
                       :nsubstitute_if,
                       :nsubstitute_if_not,
                       :subseq,
                       :sort,
                       :stable_sort,
                       :elt,
                       :array_row_major_index,
                       :bit,
                       :sbit,
                       :bit_and,
                       :bit_ior,
                       :bit_xor,
                       :bit_eqv,
                       :bit_nand,
                       :bit_nor,
                       :bit_andc1,
                       :bit_andc2,
                       :bit_orc1,
                       :bit_orc2,
                       :compile,
                       :export,
                       :rename_package,
                       :use_package,
                       :shadow,
                       :shadowing_import,
                       :import,
                       :unintern,
                       :readtable_case,
                       :constantly,
                       :cerror,
                       :signal,
                       :make_echo_stream,
                       :make_synonym_stream,
                       :open_stream_p,
                       :input_stream_p,
                       :output_stream_p,
                       :interactive_stream_p,
                       :stream_element_type,
                       :fill_pointer,
                       :finish_output,
                       :force_output,
                       :clear_output,
                       :clear_input,
                       :provide,
                       :require,
                       :read,
                       :parse_integer,
                       :read_from_string,
                       :read_line,
                       :peek_char,
                       :open,
                       :write_sequence,
                       :write_string,
                       :write_line,
                       :make_string,
                       :make_string_output_stream,
                       :make_broadcast_stream,
                       :make_concatenated_stream,
                       :make_condition,
                       :make_package,
                       :make_hash_table,
                       :make_pathname,
                       :make_instance,
                       :invoke_restart,
                       :read_sequence,
                       :adjust_array,
                       :make_array,
                       :vector,
                       :aref,
                       :copy_symbol,
                       :special_operator_p,
                       :logand,
                       :logior,
                       :logxor,
                       :logeqv,
                       :quickload,
                       :system_apropos,
                       :where_is_system,
                       :hex_install,
                       :hex_search,
                       :hex_info,
                       :hex_where_is_package,
                       :format,
                       :array_in_bounds_p,
                       :vector_push,
                       :vector_push_extend,
                       :make_mutex,
                       :make_thread,
                       :make_semaphore,
                       :wait_on_semaphore,
                       :try_semaphore,
                       :signal_semaphore,
                       :run_program,
                       :sb_posix_setenv,
                       :asdf_find_system,
                       :quit
                     ])

  def unwrap_mv_primary(value), do: ExLisp.Runtime.unwrap_mv_primary(value)

  defp normalize_raw_args(value), do: ExLisp.Runtime.normalize_raw_args(value)

  # --- Higher-order function invocation helper ---

  @doc """
  Invokes a function object or function name symbol with the given arguments list.
  """
  def invoke_fn(fn_val, args), do: ExLisp.Runtime.invoke_fn(fn_val, args)

  defp apply_key(nil, elem), do: elem
  defp apply_key(key_fn, elem), do: invoke_fn(key_fn, [elem])

  def funcall(fn_val, args) when is_list(args), do: ExLisp.Runtime.funcall(fn_val, args)
  def funcall(fn_val, a), do: ExLisp.Runtime.funcall(fn_val, a)
  def funcall(fn_val, a, b), do: ExLisp.Runtime.funcall(fn_val, a, b)
  def funcall(fn_val, a, b, c), do: ExLisp.Runtime.funcall(fn_val, a, b, c)

  def apply(fn_val, args) when is_list(args), do: ExLisp.Runtime.apply(fn_val, args)

  def identity(x), do: x

  def constantly(args) when is_list(args) do
    case args do
      [val] -> constantly(val)
      _ -> ExLisp.Condition.error(:program_error, "CONSTANTLY requires one argument")
    end
  end

  def constantly(val) do
    %ExLisp.Closure{
      fun: fn _raw_args -> val end,
      name: :constantly,
      variadic: true
    }
  end

  def constantly, do: ExLisp.Condition.error(:program_error, "CONSTANTLY requires one argument")

  def constantly(_, _),
    do: ExLisp.Condition.error(:program_error, "CONSTANTLY requires one argument")

  def complement(pred) do
    unless function_designator?(pred) do
      ExLisp.Condition.error(:type_error, datum: pred, expected_type: :function)
    end

    %ExLisp.Closure{
      fun: fn raw_args ->
        try do
          res = invoke_fn(pred, raw_args)
          if truthy?(res), do: nil, else: :t
        rescue
          error in [ArgumentError, FunctionClauseError] ->
            ExLisp.Condition.error(
              :program_error,
              format_control:
                "Invalid arguments to complemented function: #{Exception.message(error)}"
            )
        end
      end,
      name: :complement,
      variadic: true
    }
  end

  def complement do
    ExLisp.Condition.error(:program_error, "COMPLEMENT requires one function")
  end

  def complement(_pred, _extra) do
    ExLisp.Condition.error(:program_error, "COMPLEMENT requires one function")
  end

  defp function_designator?(:standard_io), do: false
  defp function_designator?(value) when is_function(value) or is_atom(value), do: true
  defp function_designator?(%ExLisp.Symbol{}), do: true
  defp function_designator?(%ExLisp.Closure{}), do: true
  defp function_designator?(_), do: false

  def values(), do: [:_values_, []]
  def values(args) when is_list(args), do: [:_values_, Enum.map(args, &unwrap_mv_primary/1)]
  def values(a), do: [:_values_, [unwrap_mv_primary(a)]]
  def values(a, b), do: [:_values_, [unwrap_mv_primary(a), unwrap_mv_primary(b)]]

  def values(a, b, c),
    do: [:_values_, [unwrap_mv_primary(a), unwrap_mv_primary(b), unwrap_mv_primary(c)]]

  def values_list(list) when is_list(list) do
    if proper_list?(list) do
      [:_values_, list]
    else
      ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
    end
  end

  def values_list(nil), do: [:_values_, []]

  def values_list(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  defp proper_list?([]), do: true
  defp proper_list?([_head, :., _tail]), do: false
  defp proper_list?([_ | nil]), do: true
  defp proper_list?([_ | tail]) when is_list(tail), do: proper_list?(tail)
  defp proper_list?([_ | _]), do: false
  defp proper_list?(_), do: false

  @doc """
  Dispatches and executes a built-in function.
  """
  def dispatch_builtin(:+, [a, b]) when is_number(a) and is_number(b), do: a + b
  def dispatch_builtin(:-, [a, b]) when is_number(a) and is_number(b), do: a - b
  def dispatch_builtin(:*, [a, b]) when is_number(a) and is_number(b), do: a * b

  def dispatch_builtin(:=, [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a == b)

  def dispatch_builtin(:"/=", [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a != b)

  def dispatch_builtin(:<, [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a < b)

  def dispatch_builtin(:<=, [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a <= b)

  def dispatch_builtin(:>, [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a > b)

  def dispatch_builtin(:>=, [a, b]) when is_number(a) and is_number(b),
    do: ExLisp.Builtins.lisp_bool(a >= b)

  def dispatch_builtin(name, [a, b]) do
    case name do
      :+ -> add_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :- -> sub_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :* -> mul_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :/ -> divide_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      := -> num_eq_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :"/=" -> num_neq_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :< -> num_lt_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :<= -> num_lte_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :> -> num_gt_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :>= -> num_gte_two(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :cons -> cons(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :eq -> eq(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :eql -> eql(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :case_eql -> case_eql(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :equal -> equal(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :equalp -> equalp(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :aref -> aref(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :svref -> svref(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :elt -> elt(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :nth -> nth(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :gethash -> gethash(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :char -> char(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :schar -> schar(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :mod -> mod(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :rem -> rem(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :expt -> expt(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :min -> min([unwrap_mv_primary(a), unwrap_mv_primary(b)])
      :max -> max([unwrap_mv_primary(a), unwrap_mv_primary(b)])
      :gcd -> gcd([unwrap_mv_primary(a), unwrap_mv_primary(b)])
      :lcm -> lcm([unwrap_mv_primary(a), unwrap_mv_primary(b)])
      :ash -> ash(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :logand -> logand(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :logior -> logior(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :logxor -> logxor(unwrap_mv_primary(a), unwrap_mv_primary(b))
      :typep -> typep(unwrap_mv_primary(a), unwrap_mv_primary(b))
      _ -> do_dispatch_builtin(name, [unwrap_mv_primary(a), unwrap_mv_primary(b)], [a, b])
    end
  end

  def dispatch_builtin(name, [a]) do
    case name do
      :"1+" -> add_two(unwrap_mv_primary(a), 1)
      :"1-" -> sub_two(unwrap_mv_primary(a), 1)
      :+ -> unwrap_mv_primary(a)
      :- -> negate_num(unwrap_mv_primary(a))
      :* -> unwrap_mv_primary(a)
      :/ -> divide_two(1, unwrap_mv_primary(a))
      :car -> car(unwrap_mv_primary(a))
      :cdr -> cdr(unwrap_mv_primary(a))
      :not -> if truthy?(unwrap_mv_primary(a)), do: nil, else: :t
      :null -> if truthy?(unwrap_mv_primary(a)), do: nil, else: :t
      :atom -> atom(unwrap_mv_primary(a))
      :consp -> consp(unwrap_mv_primary(a))
      :listp -> listp(unwrap_mv_primary(a))
      :numberp -> numberp(unwrap_mv_primary(a))
      :integerp -> integerp(unwrap_mv_primary(a))
      :floatp -> floatp(unwrap_mv_primary(a))
      :symbolp -> symbolp(unwrap_mv_primary(a))
      :keywordp -> keywordp(unwrap_mv_primary(a))
      :stringp -> stringp(unwrap_mv_primary(a))
      :characterp -> characterp(unwrap_mv_primary(a))
      :functionp -> functionp(unwrap_mv_primary(a))
      :boundp -> boundp(unwrap_mv_primary(a))
      :length -> length(unwrap_mv_primary(a))
      :reverse -> reverse(unwrap_mv_primary(a))
      :nreverse -> nreverse(unwrap_mv_primary(a))
      :abs -> abs(unwrap_mv_primary(a))
      :sqrt -> sqrt(unwrap_mv_primary(a))
      :identity -> unwrap_mv_primary(a)
      :values -> values([unwrap_mv_primary(a)])
      :values_list -> values_list(a)
      _ -> do_dispatch_builtin(name, [unwrap_mv_primary(a)], [a])
    end
  end

  def dispatch_builtin(name, []) do
    case name do
      :+ -> 0
      :* -> 1
      :/ -> ExLisp.Condition.error(:program_error, "/ requires at least 1 argument")
      :values -> values([])
      :gensym -> gensym([])
      _ -> do_dispatch_builtin(name, [], [])
    end
  end

  def dispatch_builtin(name, raw_args) do
    norm_raw = normalize_raw_args(raw_args)

    args =
      if name in [:values, :values_list, :_cl_values_, :_cl_values_list_] do
        norm_raw
      else
        Enum.map(norm_raw, &unwrap_mv_primary/1)
      end

    do_dispatch_builtin(name, args, norm_raw)
  end

  defp do_dispatch_builtin(name, args, raw_args) do
    case name do
      :+ ->
        add(args)

      :- ->
        sub(args)

      :* ->
        mul(args)

      :/ ->
        divide(args)

      := ->
        num_eq(args)

      :"/=" ->
        num_neq(args)

      :< ->
        num_lt(args)

      :<= ->
        num_lte(args)

      :> ->
        num_gt(args)

      :>= ->
        num_gte(args)

      :min ->
        min(args)

      :max ->
        max(args)

      :gcd ->
        gcd(args)

      :lcm ->
        lcm(args)

      :list ->
        list(args)

      :"list*" ->
        list_star(args)

      :append ->
        append(args)

      :"1+" ->
        case args do
          [x] -> one_plus(x)
        end

      :"1-" ->
        case args do
          [x] -> one_minus(x)
        end

      :not ->
        case args do
          [x] -> not_fn(x)
        end

      name
      when name in [
             :"string=",
             :_cl_string_eq_,
             :string_eq,
             :"string/=",
             :_cl_string_neq_,
             :string_neq,
             :"string<",
             :_cl_string_lt_,
             :string_lt,
             :"string<=",
             :_cl_string_lte_,
             :string_lte,
             :"string>",
             :_cl_string_gt_,
             :string_gt,
             :"string>=",
             :_cl_string_gte_,
             :string_gte,
             :string_equal,
             :_cl_string_equal_,
             :string_not_equal,
             :_cl_string_not_equal_,
             :string_lessp,
             :_cl_string_lessp_,
             :string_greaterp,
             :_cl_string_greaterp_,
             :string_not_greaterp,
             :_cl_string_not_greaterp_,
             :string_not_lessp,
             :_cl_string_not_lessp_,
             :string_upcase,
             :_cl_string_upcase_,
             :string_downcase,
             :_cl_string_downcase_,
             :string_capitalize,
             :_cl_string_capitalize_,
             :nstring_upcase,
             :_cl_nstring_upcase_,
             :nstring_downcase,
             :_cl_nstring_downcase_,
             :nstring_capitalize,
             :_cl_nstring_capitalize_,
             :make_string,
             :_cl_make_string_,
             :"char=",
             :_cl_char_eq_,
             :char_eq,
             :"char/=",
             :_cl_char_neq_,
             :char_neq,
             :"char<",
             :_cl_char_lt_,
             :char_lt,
             :"char<=",
             :_cl_char_lte_,
             :char_lte,
             :"char>",
             :_cl_char_gt_,
             :char_gt,
             :"char>=",
             :_cl_char_gte_,
             :char_gte,
             :char_equal,
             :_cl_char_equal_,
             :char_not_equal,
             :_cl_char_not_equal_,
             :char_lessp,
             :_cl_char_lessp_,
             :char_greaterp,
             :_cl_char_greaterp_,
             :char_not_greaterp,
             :_cl_char_not_greaterp_,
             :char_not_lessp,
             :_cl_char_not_lessp_
           ] ->
        canonical =
          case name do
            n when n in [:"string=", :_cl_string_eq_, :string_eq] -> :string_eq
            n when n in [:"string/=", :_cl_string_neq_, :string_neq] -> :string_neq
            n when n in [:"string<", :_cl_string_lt_, :string_lt] -> :string_lt
            n when n in [:"string<=", :_cl_string_lte_, :string_lte] -> :string_lte
            n when n in [:"string>", :_cl_string_gt_, :string_gt] -> :string_gt
            n when n in [:"string>=", :_cl_string_gte_, :string_gte] -> :string_gte
            n when n in [:string_equal, :_cl_string_equal_] -> :string_equal
            n when n in [:string_not_equal, :_cl_string_not_equal_] -> :string_not_equal
            n when n in [:string_lessp, :_cl_string_lessp_] -> :string_lessp
            n when n in [:string_greaterp, :_cl_string_greaterp_] -> :string_greaterp
            n when n in [:string_not_greaterp, :_cl_string_not_greaterp_] -> :string_not_greaterp
            n when n in [:string_not_lessp, :_cl_string_not_lessp_] -> :string_not_lessp
            n when n in [:string_upcase, :_cl_string_upcase_] -> :string_upcase
            n when n in [:string_downcase, :_cl_string_downcase_] -> :string_downcase
            n when n in [:string_capitalize, :_cl_string_capitalize_] -> :string_capitalize
            n when n in [:nstring_upcase, :_cl_nstring_upcase_] -> :nstring_upcase
            n when n in [:nstring_downcase, :_cl_nstring_downcase_] -> :nstring_downcase
            n when n in [:nstring_capitalize, :_cl_nstring_capitalize_] -> :nstring_capitalize
            n when n in [:make_string, :_cl_make_string_] -> :make_string
            n when n in [:"char=", :_cl_char_eq_, :char_eq] -> :char_eq
            n when n in [:"char/=", :_cl_char_neq_, :char_neq] -> :char_neq
            n when n in [:"char<", :_cl_char_lt_, :char_lt] -> :char_lt
            n when n in [:"char<=", :_cl_char_lte_, :char_lte] -> :char_lte
            n when n in [:"char>", :_cl_char_gt_, :char_gt] -> :char_gt
            n when n in [:"char>=", :_cl_char_gte_, :char_gte] -> :char_gte
            n when n in [:char_equal, :_cl_char_equal_] -> :char_equal
            n when n in [:char_not_equal, :_cl_char_not_equal_] -> :char_not_equal
            n when n in [:char_lessp, :_cl_char_lessp_] -> :char_lessp
            n when n in [:char_greaterp, :_cl_char_greaterp_] -> :char_greaterp
            n when n in [:char_not_greaterp, :_cl_char_not_greaterp_] -> :char_not_greaterp
            n when n in [:char_not_lessp, :_cl_char_not_lessp_] -> :char_not_lessp
          end

        Kernel.apply(__MODULE__, canonical, [args])

      :numerator ->
        case args do
          [x] -> numerator(x)
          _ -> ExLisp.Condition.error(:program_error, "NUMERATOR requires one argument")
        end

      :denominator ->
        case args do
          [x] -> denominator(x)
          _ -> ExLisp.Condition.error(:program_error, "DENOMINATOR requires one argument")
        end

      :rational ->
        case args do
          [x] -> rational(x)
          _ -> ExLisp.Condition.error(:program_error, "RATIONAL requires one argument")
        end

      :rationalp ->
        case args do
          [x] -> rationalp(x)
          _ -> ExLisp.Condition.error(:program_error, "RATIONALP requires one argument")
        end

      :realp ->
        case args do
          [x] -> realp(x)
          _ -> ExLisp.Condition.error(:program_error, "REALP requires one argument")
        end

      :parse_integer ->
        parse_integer(args)

      :read_byte ->
        case args do
          [stream] -> read_byte(stream)
          [stream, eof_error_p] -> read_byte(stream, eof_error_p)
          [stream, eof_error_p, eof_value] -> read_byte(stream, eof_error_p, eof_value)
          _ -> ExLisp.Condition.error(:program_error, "READ-BYTE requires a stream")
        end

      name when name in [:array_rank, :array_dimensions, :array_total_size] ->
        case args do
          [array] -> Kernel.apply(__MODULE__, name, [array])
          _ -> ExLisp.Condition.error(:program_error, "#{name} requires one array")
        end

      :write_byte ->
        case args do
          [byte, stream] -> write_byte(byte, stream)
          _ -> ExLisp.Condition.error(:program_error, "WRITE-BYTE requires byte and stream")
        end

      :make_symbol ->
        case args do
          [name] ->
            make_symbol(name)

          _ ->
            ExLisp.Condition.error(
              :program_error,
              format_control: "MAKE-SYMBOL requires one string"
            )
        end

      :copy_symbol ->
        copy_symbol(args)

      :special_operator_p ->
        case args do
          [sym] -> special_operator_p_value(sym)
          _ -> ExLisp.Condition.error(:program_error, "SPECIAL-OPERATOR-P requires one argument")
        end

      :set ->
        case args do
          [sym, val] -> set_symbol_value(sym, val)
          _ -> ExLisp.Condition.error(:program_error, "SET requires two arguments")
        end

      :symbol_plist ->
        case args do
          [sym] -> symbol_plist(sym)
          _ -> raise ArgumentError, "symbol-plist requires 1 argument"
        end

      :get ->
        case args do
          [sym, prop] ->
            get_symbol_prop(sym, prop, nil)

          [sym, prop, default] ->
            get_symbol_prop(sym, prop, default)

          _ ->
            ExLisp.Condition.error(
              :program_error,
              format_control: "GET requires two or three arguments"
            )
        end

      :remprop ->
        case args do
          [sym, prop] ->
            remprop(sym, prop)

          _ ->
            ExLisp.Condition.error(:program_error, "REMPROP requires two arguments")
        end

      name
      when name in [
             :logand,
             :logior,
             :logxor,
             :logeqv,
             :_cl_logand_,
             :_cl_logior_,
             :_cl_logxor_,
             :_cl_logeqv_
           ] ->
        canonical =
          case name do
            :_cl_logand_ -> :logand
            :_cl_logior_ -> :logior
            :_cl_logxor_ -> :logxor
            :_cl_logeqv_ -> :logeqv
            other -> other
          end

        Kernel.apply(__MODULE__, canonical, [args])

      :cons ->
        case args do
          [h, t] ->
            cons(h, t)

          _ ->
            ExLisp.Condition.error(
              :program_error,
              format_control: "cons requires exactly 2 arguments"
            )
        end

      :constantly ->
        case args do
          [x] -> constantly(x)
          _ -> constantly(args)
        end

      :complement ->
        case args do
          [f] ->
            complement(f)

          _ ->
            ExLisp.Condition.error(
              :program_error,
              format_control: "COMPLEMENT requires one argument"
            )
        end

      name
      when name in [
             :every,
             :some,
             :notany,
             :notevery,
             :_cl_every_,
             :_cl_some_,
             :_cl_notany_,
             :_cl_notevery_
           ] ->
        canonical =
          case name do
            :_cl_every_ -> :every
            :_cl_some_ -> :some
            :_cl_notany_ -> :notany
            :_cl_notevery_ -> :notevery
            other -> other
          end

        Kernel.apply(__MODULE__, canonical, [args])

      name when name in [:values, :_cl_values_] ->
        values(raw_args)

      name when name in [:values_list, :_cl_values_list_] ->
        case raw_args do
          [list] -> values_list(list)
          _ -> ExLisp.Condition.error(:program_error, "VALUES-LIST requires one argument")
        end

      name when name in [:compile, :_cl_compile_] ->
        compile(args)

      name when name in [:eval, :_cl_eval_] ->
        case args do
          [form] -> eval(form)
          _ -> ExLisp.Condition.error(:program_error, "EVAL requires one form")
        end

      :quit ->
        quit(args)

      :unintern ->
        case args do
          [sym, pkg] -> ExLisp.Package.unintern(sym, pkg)
          [sym] -> ExLisp.Package.unintern(sym)
          _ -> ExLisp.Condition.error(:program_error, "UNINTERN requires one or two arguments")
        end

      :receive ->
        receive_msg(args)

      :receive_msg ->
        receive_msg(args)

      :apply ->
        case args do
          [fn_val | rest] when rest != [] ->
            apply(fn_val, rest)

          _ ->
            ExLisp.Condition.error(:program_error, "APPLY requires at least two arguments")
        end

      :funcall ->
        case args do
          [fn_val | rest] -> funcall(fn_val, rest)
          _ -> raise ArgumentError, "funcall requires at least 1 argument"
        end

      :exit ->
        quit(args)

      _ ->
        arity = length(args)

        if name == :boundp do
          ExLisp.Condition.error(:program_error, "BOUNDP requires 1 argument")
        else
          cond do
            MapSet.member?(@variadic_builtins, name) ->
              Kernel.apply(__MODULE__, name, [args])

            function_exported?(__MODULE__, name, arity) ->
              Kernel.apply(__MODULE__, name, args)

            true ->
              ExLisp.Condition.error(
                :program_error,
                format_control: "Cannot invoke builtin: #{name} with #{arity} arguments"
              )
          end
        end
    end
  end

  # --- Arithmetic helpers ---

  def negate_num([:_values_ | _] = v), do: negate_num(unwrap_mv_primary(v))
  def negate_num({:complex, r, i}), do: {:complex, negate_num(r), negate_num(i)}
  def negate_num(%ExLisp.Ratio{} = r), do: ExLisp.Ratio.negate(r)
  def negate_num(x) when is_number(x), do: -x

  def add_two(a, b) when is_integer(a) and is_integer(b), do: a + b
  def add_two(a, b) when is_float(a) and is_float(b), do: a + b
  def add_two([:_values_ | _] = a, b), do: add_two(unwrap_mv_primary(a), b)
  def add_two(a, [:_values_ | _] = b), do: add_two(a, unwrap_mv_primary(b))

  def add_two({:complex, r1, i1}, {:complex, r2, i2}),
    do: {:complex, add_two(r1, r2), add_two(i1, i2)}

  def add_two({:complex, r1, i1}, b), do: {:complex, add_two(r1, b), i1}
  def add_two(a, {:complex, r2, i2}), do: {:complex, add_two(a, r2), i2}
  def add_two(%ExLisp.Ratio{} = a, b) when is_float(b), do: ExLisp.Ratio.to_float(a) + b
  def add_two(a, %ExLisp.Ratio{} = b) when is_float(a), do: a + ExLisp.Ratio.to_float(b)

  def add_two(a, b) when is_struct(a, ExLisp.Ratio) or is_struct(b, ExLisp.Ratio),
    do: ExLisp.Ratio.add(a, b)

  def add_two(a, b) when is_number(a) and is_number(b), do: a + b

  def sub_two(a, b) when is_integer(a) and is_integer(b), do: a - b
  def sub_two(a, b) when is_float(a) and is_float(b), do: a - b
  def sub_two([:_values_ | _] = a, b), do: sub_two(unwrap_mv_primary(a), b)
  def sub_two(a, [:_values_ | _] = b), do: sub_two(a, unwrap_mv_primary(b))

  def sub_two({:complex, r1, i1}, {:complex, r2, i2}),
    do: {:complex, sub_two(r1, r2), sub_two(i1, i2)}

  def sub_two({:complex, r1, i1}, b), do: {:complex, sub_two(r1, b), i1}
  def sub_two(a, {:complex, r2, i2}), do: {:complex, sub_two(a, r2), negate_num(i2)}
  def sub_two(%ExLisp.Ratio{} = a, b) when is_float(b), do: ExLisp.Ratio.to_float(a) - b
  def sub_two(a, %ExLisp.Ratio{} = b) when is_float(a), do: a - ExLisp.Ratio.to_float(b)

  def sub_two(a, b) when is_struct(a, ExLisp.Ratio) or is_struct(b, ExLisp.Ratio),
    do: ExLisp.Ratio.sub(a, b)

  def sub_two(a, b) when is_number(a) and is_number(b), do: a - b

  def mul_two(a, b) when is_integer(a) and is_integer(b), do: a * b
  def mul_two(a, b) when is_float(a) and is_float(b), do: a * b
  def mul_two([:_values_ | _] = a, b), do: mul_two(unwrap_mv_primary(a), b)
  def mul_two(a, [:_values_ | _] = b), do: mul_two(a, unwrap_mv_primary(b))

  def mul_two({:complex, r1, i1}, {:complex, r2, i2}) do
    {:complex, sub_two(mul_two(r1, r2), mul_two(i1, i2)),
     add_two(mul_two(r1, i2), mul_two(i1, r2))}
  end

  def mul_two({:complex, r1, i1}, b), do: {:complex, mul_two(r1, b), mul_two(i1, b)}
  def mul_two(a, {:complex, r2, i2}), do: {:complex, mul_two(a, r2), mul_two(a, i2)}
  def mul_two(%ExLisp.Ratio{} = a, b) when is_float(b), do: ExLisp.Ratio.to_float(a) * b
  def mul_two(a, %ExLisp.Ratio{} = b) when is_float(a), do: a * ExLisp.Ratio.to_float(b)

  def mul_two(a, b) when is_struct(a, ExLisp.Ratio) or is_struct(b, ExLisp.Ratio),
    do: ExLisp.Ratio.mul(a, b)

  def mul_two(a, b) when is_number(a) and is_number(b), do: a * b

  def divide_two(a, b) when is_integer(a) and is_integer(b) and b != 0, do: ExLisp.Ratio.new(a, b)
  def divide_two([:_values_ | _] = a, b), do: divide_two(unwrap_mv_primary(a), b)
  def divide_two(a, [:_values_ | _] = b), do: divide_two(a, unwrap_mv_primary(b))

  def divide_two(_a, 0),
    do: ExLisp.Condition.error(:division_by_zero, format_control: "division by zero")

  def divide_two(_a, b) when is_float(b) and b == 0.0,
    do: ExLisp.Condition.error(:division_by_zero, format_control: "division by zero")

  def divide_two(_a, %ExLisp.Ratio{numerator: 0}),
    do: ExLisp.Condition.error(:division_by_zero, format_control: "division by zero")

  def divide_two({:complex, r1, i1}, {:complex, r2, i2}) do
    denom = add_two(mul_two(r2, r2), mul_two(i2, i2))
    r = divide_two(add_two(mul_two(r1, r2), mul_two(i1, i2)), denom)
    i = divide_two(sub_two(mul_two(i1, r2), mul_two(r1, i2)), denom)
    {:complex, r, i}
  end

  def divide_two({:complex, r1, i1}, b), do: {:complex, divide_two(r1, b), divide_two(i1, b)}

  def divide_two(a, {:complex, r2, i2}) do
    denom = add_two(mul_two(r2, r2), mul_two(i2, i2))
    r = divide_two(mul_two(a, r2), denom)
    i = divide_two(negate_num(mul_two(a, i2)), denom)
    {:complex, r, i}
  end

  def divide_two(a, b) when is_integer(a) and is_integer(b), do: ExLisp.Ratio.new(a, b)
  def divide_two(%ExLisp.Ratio{} = a, b) when is_float(b), do: ExLisp.Ratio.to_float(a) / b
  def divide_two(a, %ExLisp.Ratio{} = b) when is_float(a), do: a / ExLisp.Ratio.to_float(b)

  def divide_two(a, b) when is_struct(a, ExLisp.Ratio) or is_struct(b, ExLisp.Ratio),
    do: ExLisp.Ratio.divide(a, b)

  def divide_two(a, b) when is_number(a) and is_number(b), do: a / b

  # --- Arithmetic operations ---

  def add(a, b), do: add_two(a, b)
  def add([]), do: 0
  def add([x]), do: x
  def add([a, b]), do: add_two(a, b)

  def add(args) when is_list(args),
    do: Enum.reduce(args, 0, fn elem, acc -> add_two(acc, elem) end)

  def sub(a, b), do: sub_two(a, b)
  def sub([]), do: ExLisp.Condition.error(:program_error, "- requires at least 1 argument")
  def sub([x]), do: negate_num(x)
  def sub([a, b]), do: sub_two(a, b)

  def sub([first | rest]) when is_list(rest) and rest != [] do
    Enum.reduce(rest, first, fn elem, acc -> sub_two(acc, elem) end)
  end

  def mul(a, b), do: mul_two(a, b)
  def mul([]), do: 1
  def mul([x]), do: x
  def mul([a, b]), do: mul_two(a, b)

  def mul(args) when is_list(args),
    do: Enum.reduce(args, 1, fn elem, acc -> mul_two(acc, elem) end)

  def divide(a, b), do: divide_two(a, b)
  def divide([]), do: ExLisp.Condition.error(:program_error, "/ requires at least 1 argument")
  def divide([x]), do: divide_two(1, x)
  def divide([a, b]), do: divide_two(a, b)

  def divide([first | rest]) when is_list(rest) and rest != [] do
    Enum.reduce(rest, first, fn elem, acc -> divide_two(acc, elem) end)
  end

  def one_plus(x), do: add_two(x, 1)
  def one_minus(x), do: sub_two(x, 1)

  def abs(%ExLisp.Ratio{numerator: n, denominator: d}),
    do: %ExLisp.Ratio{numerator: Kernel.abs(n), denominator: d}

  def abs({:complex, r, i}), do: complex_magnitude(r, i)
  def abs([x]), do: abs(unwrap_mv_primary(x))
  def abs(x) when is_number(x), do: Kernel.abs(x)

  def signum({:complex, r, i}) do
    mag = complex_magnitude(r, i)

    if mag == 0 do
      {:complex, r, i}
    else
      {:complex, number_to_float(r) / mag, number_to_float(i) / mag}
    end
  end

  def signum(%ExLisp.Ratio{numerator: n, denominator: _d}) do
    cond do
      n > 0 -> 1
      n < 0 -> -1
      true -> 0
    end
  end

  def signum([x]), do: signum(unwrap_mv_primary(x))

  def signum(x) when is_integer(x) do
    cond do
      x > 0 -> 1
      x < 0 -> -1
      true -> 0
    end
  end

  def signum(x) when is_float(x) do
    cond do
      x > 0.0 -> 1.0
      x < 0.0 -> -1.0
      true -> 0.0
    end
  end

  defp complex_magnitude(real, imag) do
    real = Kernel.abs(number_to_float(real))
    imag = Kernel.abs(number_to_float(imag))
    scale = max(real, imag)

    if scale == 0.0 do
      0.0
    else
      real = real / scale
      imag = imag / scale
      scale * :math.sqrt(real * real + imag * imag)
    end
  end

  defp complex_magnitude({:complex, real, imag}), do: complex_magnitude(real, imag)

  defp number_to_float(%ExLisp.Ratio{} = value), do: ExLisp.Ratio.to_float(value)
  defp number_to_float(value) when is_number(value), do: value * 1.0

  def min([first | rest]) do
    validate_real!(first)

    Enum.reduce(rest, first, fn value, acc ->
      validate_real!(value)
      min(acc, value)
    end)
  end

  def min([]), do: ExLisp.Condition.error(:program_error, "MIN requires at least one argument")

  def min(a, b) do
    case compare_nums(a, b) do
      :lt -> a
      relation when relation in [:gt, :eq] -> b
      :invalid -> ExLisp.Condition.error(:type_error, datum: [a, b], expected_type: :real)
    end
  end

  def max([first | rest]) do
    validate_real!(first)

    Enum.reduce(rest, first, fn value, acc ->
      validate_real!(value)
      max(acc, value)
    end)
  end

  def max([]), do: ExLisp.Condition.error(:program_error, "MAX requires at least one argument")

  def max(a, b) do
    case compare_nums(a, b) do
      :gt -> a
      relation when relation in [:lt, :eq] -> b
      :invalid -> ExLisp.Condition.error(:type_error, datum: [a, b], expected_type: :real)
    end
  end

  defp validate_real!(value) do
    unless ExLisp.Type.typep(value, :real) do
      ExLisp.Condition.error(:type_error, datum: value, expected_type: :real)
    end

    value
  end

  def mod(n, d) when is_integer(n) and is_integer(d) do
    r = Kernel.rem(n, d)
    if (r > 0 and d < 0) or (r < 0 and d > 0), do: r + d, else: r
  end

  def mod(n, d) when is_number(n) and is_number(d) do
    n - d * :math.floor(n / d)
  end

  def rem(n, d) when is_integer(n) and is_integer(d), do: Kernel.rem(n, d)
  def rem(n, d) when is_number(n) and is_number(d), do: n - d * Kernel.trunc(n / d)

  def floor(x, d \\ 1) do
    q =
      case divide_two(x, d) do
        %ExLisp.Ratio{numerator: vn, denominator: vd} ->
          if (vn >= 0 and vd > 0) or (vn <= 0 and vd < 0) do
            div(abs(vn), abs(vd))
          else
            quot = div(vn, vd)
            if rem(vn, vd) == 0, do: quot, else: quot - 1
          end

        v when is_integer(v) ->
          v

        v when is_float(v) ->
          Kernel.trunc(:math.floor(v))
      end

    r = sub_two(x, mul_two(q, d))
    [:_values_, [q, r]]
  end

  def ceiling(x, d \\ 1) do
    q =
      case divide_two(x, d) do
        %ExLisp.Ratio{numerator: vn, denominator: vd} ->
          if (vn >= 0 and vd > 0) or (vn <= 0 and vd < 0) do
            quot = div(vn, vd)
            if rem(vn, vd) == 0, do: quot, else: quot + 1
          else
            div(vn, vd)
          end

        v when is_integer(v) ->
          v

        v when is_float(v) ->
          Kernel.trunc(:math.ceil(v))
      end

    r = sub_two(x, mul_two(q, d))
    [:_values_, [q, r]]
  end

  def round(x, d \\ 1) do
    q =
      case divide_two(x, d) do
        %ExLisp.Ratio{numerator: vn, denominator: vd} ->
          {n, d_pos} = if vd < 0, do: {-vn, -vd}, else: {vn, vd}
          quot = div(n, d_pos)
          rem_val = Kernel.rem(n, d_pos)

          {q_floor, r} =
            if rem_val < 0 do
              {quot - 1, rem_val + d_pos}
            else
              {quot, rem_val}
            end

          cond do
            r * 2 < d_pos ->
              q_floor

            r * 2 > d_pos ->
              q_floor + 1

            true ->
              if Kernel.rem(q_floor, 2) == 0, do: q_floor, else: q_floor + 1
          end

        v when is_integer(v) ->
          v

        v when is_float(v) ->
          f_floor = :math.floor(v) |> Kernel.trunc()
          diff = v - f_floor

          cond do
            diff < 0.5 ->
              f_floor

            diff > 0.5 ->
              f_floor + 1

            true ->
              if Kernel.rem(f_floor, 2) == 0, do: f_floor, else: f_floor + 1
          end
      end

    r = sub_two(x, mul_two(q, d))
    [:_values_, [q, r]]
  end

  def truncate(x, d \\ 1) do
    q =
      case divide_two(x, d) do
        %ExLisp.Ratio{numerator: vn, denominator: vd} ->
          div(vn, vd)

        v when is_integer(v) ->
          v

        v when is_float(v) ->
          Kernel.trunc(v)
      end

    r = sub_two(x, mul_two(q, d))
    [:_values_, [q, r]]
  end

  def ffloor(x, d \\ 1), do: float_quotient_values(floor(x, d))
  def fceiling(x, d \\ 1), do: float_quotient_values(ceiling(x, d))
  def fround(x, d \\ 1), do: float_quotient_values(round(x, d))
  def ftruncate(x, d \\ 1), do: float_quotient_values(truncate(x, d))

  defp float_quotient_values([:_values_, [quotient, remainder]]) do
    [:_values_, [quotient * 1.0, remainder]]
  end

  def decode_float(value) when is_float(value) do
    if value == 0.0 do
      [:_values_, [0.0, 0, if(negative_float?(value), do: -1.0, else: 1.0)]]
    else
      <<_sign_bit::1, exponent_bits::11, fraction::52>> = <<Kernel.abs(value)::float>>

      {significand, exponent} =
        if exponent_bits == 0 do
          fraction_bits = fraction |> Integer.to_string(2) |> String.length()
          {fraction / (1 <<< fraction_bits), fraction_bits - 1074}
        else
          {(1.0 + fraction / (1 <<< 52)) / 2.0, exponent_bits - 1022}
        end

      sign = if(negative_float?(value), do: -1.0, else: 1.0)
      [:_values_, [significand, exponent, sign]]
    end
  end

  def decode_float(value), do: decode_float(value * 1.0)

  def integer_decode_float(value) when is_float(value) do
    if value == 0.0 do
      [:_values_, [0, 0, if(value < 0.0, do: -1, else: 1)]]
    else
      <<sign::1, exponent_bits::11, fraction::52>> = <<value::float>>
      sign = if(sign == 1, do: -1, else: 1)

      {significand, exponent} =
        if exponent_bits == 0 do
          {fraction, -1074}
        else
          {(1 <<< 52) + fraction, exponent_bits - 1023 - 52}
        end

      [:_values_, [significand, exponent, sign]]
    end
  end

  def integer_decode_float(value), do: integer_decode_float(value * 1.0)

  def float_digits(value) when is_float(value), do: 53
  def float_digits(_value), do: 53

  def float_precision(value) when is_float(value) and value != 0.0, do: 53
  def float_precision(_value), do: 0

  def float_radix(_value), do: 2

  def float_sign(value, other \\ 1.0)

  def float_sign(value, other) when is_float(value) do
    if negative_float?(value), do: -Kernel.abs(other * 1.0), else: Kernel.abs(other * 1.0)
  end

  def float_sign(value, other) when value < 0, do: -Kernel.abs(other * 1.0)
  def float_sign(_value, other), do: Kernel.abs(other * 1.0)

  def scale_float(value, integer) when is_number(value) and is_integer(integer) do
    value * :math.pow(2.0, integer)
  end

  def rationalize(%ExLisp.Ratio{} = value), do: value
  def rationalize(value) when is_integer(value), do: value

  def rationalize(value) when is_float(value) do
    simple = decimal_rational(value)
    if float(simple, value) == value, do: simple, else: rational(value)
  end

  def rationalize(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :real)

  defp decimal_rational(value) when value == 0.0, do: 0

  defp decimal_rational(value) do
    [coefficient, exponent] =
      case String.split(Float.to_string(value), ~r/e/i) do
        [base] -> [base, "0"]
        [base, exp] -> [base, exp]
      end

    negative = String.starts_with?(coefficient, "-")
    unsigned = String.trim_leading(coefficient, "-")

    {digits, fraction_digits} =
      case String.split(unsigned, ".", parts: 2) do
        [whole] -> {whole, 0}
        [whole, fraction] -> {whole <> fraction, Kernel.byte_size(fraction)}
      end

    numerator = String.to_integer(digits)
    scale = String.to_integer(exponent) - fraction_digits
    sign = if negative, do: -1, else: 1

    if scale >= 0 do
      sign * numerator * Integer.pow(10, scale)
    else
      ExLisp.Ratio.new(sign * numerator, Integer.pow(10, -scale))
    end
  end

  defp negative_float?(value) do
    <<sign::1, _::bitstring>> = <<value::float>>
    sign == 1
  end

  def sqrt({:complex, _, _} = value) do
    real = number_to_float(realpart(value))
    imag = number_to_float(imagpart(value))
    magnitude = complex_magnitude(value)
    root_real = :math.sqrt(max(0.0, (magnitude + real) / 2.0))

    root_imag =
      if imag < 0.0,
        do: -:math.sqrt(max(0.0, (magnitude - real) / 2.0)),
        else: :math.sqrt(max(0.0, (magnitude - real) / 2.0))

    {:complex, root_real, root_imag}
  end

  def sqrt(%ExLisp.Ratio{} = x), do: :math.sqrt(ExLisp.Ratio.to_float(x))
  def sqrt(x) when is_number(x) and x >= 0, do: :math.sqrt(x * 1.0)
  def sqrt(x) when is_number(x), do: {:complex, 0.0, :math.sqrt(-x * 1.0)}
  def sqrt(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def exp({:complex, real, imag}) do
    scale = :math.exp(number_to_float(real))
    {:complex, scale * :math.cos(number_to_float(imag)), scale * :math.sin(number_to_float(imag))}
  end

  def exp(%ExLisp.Ratio{} = x), do: checked_exp(ExLisp.Ratio.to_float(x), :exp, [x])
  def exp(x) when is_number(x), do: checked_exp(x * 1.0, :exp, [x])

  def expt(%ExLisp.Ratio{numerator: n, denominator: d}, power)
      when is_integer(power) and power >= 0 do
    ExLisp.Ratio.new(Integer.pow(n, power), Integer.pow(d, power))
  end

  def expt(%ExLisp.Ratio{numerator: n, denominator: d}, power)
      when is_integer(power) and power < 0 do
    ExLisp.Ratio.new(Integer.pow(d, -power), Integer.pow(n, -power))
  end

  def expt(base, power) when is_integer(base) and is_integer(power) and power < 0 do
    ExLisp.Ratio.new(1, Integer.pow(base, -power))
  end

  def expt(base, power) when is_integer(base) and is_integer(power) and power >= 0 do
    Integer.pow(base, power)
  end

  def expt({:complex, _, _} = base, power) when is_integer(power) do
    cond do
      power == 0 ->
        if is_float(realpart(base)) or is_float(imagpart(base)),
          do: {:complex, 1.0, 0.0},
          else: 1

      power == 1 ->
        base

      power < 0 ->
        divide_two(1, expt(base, -power)) |> canonical_complex_power()

      true ->
        complex_integer_power(base, power) |> canonical_complex_power()
    end
  end

  def expt(_base, power) when is_float(power) and power == 0.0, do: 1.0

  def expt(base, %ExLisp.Ratio{} = power) when is_number(base) do
    exp(mul_two(power, log(base)))
  end

  def expt(base, power) when is_number(base) and is_float(power) do
    if base < 0 do
      exp(mul_two(power, log({:complex, base * 1.0, 0.0})))
    else
      checked_pow(base * 1.0, power, [base, power])
    end
  end

  def expt(base, power) when is_number(base) and is_number(power) do
    checked_pow(base, power, [base, power])
  end

  def expt(%ExLisp.Ratio{} = base, power) when is_number(power) do
    checked_pow(ExLisp.Ratio.to_float(base), power, [base, power])
  end

  def expt(base, power) do
    exp(mul_two(power, log(base)))
  end

  defp checked_exp(value, operation, operands) do
    result =
      try do
        :math.exp(value)
      rescue
        ArithmeticError ->
          ExLisp.Condition.error(
            :floating_point_overflow,
            operation: operation,
            operands: operands
          )
      end

    if result == 0.0 and value != 0 do
      ExLisp.Condition.error(
        :floating_point_underflow,
        operation: operation,
        operands: operands
      )
    else
      result
    end
  end

  defp checked_pow(base, power, operands) do
    result =
      try do
        :math.pow(base, power)
      rescue
        ArithmeticError ->
          ExLisp.Condition.error(
            :floating_point_overflow,
            operation: :expt,
            operands: operands
          )
      end

    if result == 0.0 and base != 0 do
      ExLisp.Condition.error(
        :floating_point_underflow,
        operation: :expt,
        operands: operands
      )
    else
      result
    end
  end

  defp complex_integer_power(_base, 0), do: 1
  defp complex_integer_power(base, 1), do: base

  defp complex_integer_power(base, power) do
    half = complex_integer_power(base, div(power, 2))
    squared = mul_two(half, half)
    if rem(power, 2) == 0, do: squared, else: mul_two(squared, base)
  end

  defp canonical_complex_power({:complex, real, 0}), do: real
  defp canonical_complex_power(value), do: value

  def log(x, base \\ nil) do
    val =
      case x do
        %ExLisp.Ratio{} -> ExLisp.Ratio.to_float(x)
        {:complex, _, _} -> x
        _ -> x
      end

    result =
      case val do
        {:complex, _, _} -> {:complex, :math.log(complex_magnitude(val)), phase(val)}
        v when is_number(v) and v < 0 -> {:complex, :math.log(-v * 1.0), :math.pi()}
        _ -> :math.log(val * 1.0)
      end

    if base == nil do
      result
    else
      divide_two(result, log(base))
    end
  end

  def sin({:complex, real, imag}) do
    real = number_to_float(real)
    imag = number_to_float(imag)
    {:complex, :math.sin(real) * :math.cosh(imag), :math.cos(real) * :math.sinh(imag)}
  end

  def sin(x) when is_number(x), do: :math.sin(x)
  def sin(%ExLisp.Ratio{} = x), do: :math.sin(ExLisp.Ratio.to_float(x))
  def sin(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def cos({:complex, real, imag}) do
    real = number_to_float(real)
    imag = number_to_float(imag)
    {:complex, :math.cos(real) * :math.cosh(imag), -:math.sin(real) * :math.sinh(imag)}
  end

  def cos(x) when is_number(x), do: :math.cos(x)
  def cos(%ExLisp.Ratio{} = x), do: :math.cos(ExLisp.Ratio.to_float(x))
  def cos(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def tan({:complex, _, _} = value), do: divide_two(sin(value), cos(value))
  def tan(x) when is_number(x), do: :math.tan(x)
  def tan(%ExLisp.Ratio{} = x), do: :math.tan(ExLisp.Ratio.to_float(x))
  def tan(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def asin({:complex, _, _} = value),
    do:
      mul_two(
        {:complex, 0.0, -1.0},
        log(
          add_two(mul_two({:complex, 0.0, 1.0}, value), sqrt(sub_two(1, mul_two(value, value))))
        )
      )

  def asin(x) when is_number(x) and x >= -1 and x <= 1, do: :math.asin(x)
  def asin(x) when is_number(x), do: asin({:complex, x * 1.0, 0.0})
  def asin(%ExLisp.Ratio{} = x), do: asin(ExLisp.Ratio.to_float(x))
  def asin(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def acos({:complex, _, _} = value),
    do:
      mul_two(
        {:complex, 0.0, -1.0},
        log(
          add_two(value, mul_two({:complex, 0.0, 1.0}, sqrt(sub_two(1, mul_two(value, value)))))
        )
      )

  def acos(x) when is_number(x) and x >= -1 and x <= 1, do: :math.acos(x)
  def acos(x) when is_number(x), do: acos({:complex, x * 1.0, 0.0})
  def acos(%ExLisp.Ratio{} = x), do: acos(ExLisp.Ratio.to_float(x))
  def acos(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def atan({:complex, _, _} = value) do
    mul_two(
      {:complex, 0.0, 0.5},
      sub_two(
        log(sub_two(1, mul_two({:complex, 0.0, 1.0}, value))),
        log(add_two(1, mul_two({:complex, 0.0, 1.0}, value)))
      )
    )
  end

  def atan(x) when is_number(x), do: :math.atan(x)
  def atan(%ExLisp.Ratio{} = x), do: :math.atan(ExLisp.Ratio.to_float(x))

  def atan(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)
  end

  def atan(y, x) when is_number(y) and is_number(x), do: :math.atan2(y, x)

  def atan(y, x),
    do:
      ExLisp.Condition.error(
        :type_error,
        datum: if(ExLisp.Type.typep(y, :real), do: x, else: y),
        expected_type: :real
      )

  def sinh({:complex, real, imag}) do
    real = number_to_float(real)
    imag = number_to_float(imag)
    {:complex, :math.sinh(real) * :math.cos(imag), :math.cosh(real) * :math.sin(imag)}
  end

  def sinh(x) when is_number(x), do: :math.sinh(x)
  def sinh(%ExLisp.Ratio{} = x), do: :math.sinh(ExLisp.Ratio.to_float(x))
  def sinh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def cosh({:complex, real, imag}) do
    real = number_to_float(real)
    imag = number_to_float(imag)
    {:complex, :math.cosh(real) * :math.cos(imag), :math.sinh(real) * :math.sin(imag)}
  end

  def cosh(x) when is_number(x), do: :math.cosh(x)
  def cosh(%ExLisp.Ratio{} = x), do: :math.cosh(ExLisp.Ratio.to_float(x))
  def cosh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def tanh({:complex, _, _} = value), do: divide_two(sinh(value), cosh(value))
  def tanh(x) when is_number(x), do: :math.tanh(x)
  def tanh(%ExLisp.Ratio{} = x), do: :math.tanh(ExLisp.Ratio.to_float(x))
  def tanh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def asinh({:complex, _, _} = value),
    do: log(add_two(value, sqrt(add_two(mul_two(value, value), 1))))

  def asinh(x) when is_number(x), do: :math.asinh(x)
  def asinh(%ExLisp.Ratio{} = x), do: :math.asinh(ExLisp.Ratio.to_float(x))
  def asinh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def acosh({:complex, _, _} = value),
    do: log(add_two(value, mul_two(sqrt(sub_two(value, 1)), sqrt(add_two(value, 1)))))

  def acosh(x) when is_number(x) and x >= 1, do: :math.acosh(x)
  def acosh(x) when is_number(x), do: acosh({:complex, x * 1.0, 0.0})
  def acosh(%ExLisp.Ratio{} = x), do: acosh(ExLisp.Ratio.to_float(x))
  def acosh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def atanh({:complex, _, _} = value),
    do: mul_two(0.5, sub_two(log(add_two(1, value)), log(sub_two(1, value))))

  def atanh(x) when is_number(x) and x > -1 and x < 1, do: :math.atanh(x)
  def atanh(x) when is_number(x), do: atanh({:complex, x * 1.0, 0.0})
  def atanh(%ExLisp.Ratio{} = x), do: atanh(ExLisp.Ratio.to_float(x))
  def atanh(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def cis(x) when is_number(x), do: {:complex, :math.cos(x), :math.sin(x)}
  def cis([x]), do: cis(unwrap_mv_primary(x))

  def conjugate({:complex, r, i}), do: {:complex, r, negate_num(i)}
  def conjugate(x) when is_number(x), do: x
  def conjugate(%ExLisp.Ratio{} = r), do: r
  def conjugate([x]), do: conjugate(unwrap_mv_primary(x))

  def phase({:complex, r, i}), do: :math.atan2(number_to_float(i), number_to_float(r))

  def phase(x) when is_number(x) do
    if x < 0 or (x == 0.0 and is_float(x) and negative_float?(x)), do: :math.pi(), else: 0.0
  end

  def phase(%ExLisp.Ratio{numerator: n}) do
    if n < 0, do: :math.pi(), else: 0.0
  end

  def phase([x]), do: phase(unwrap_mv_primary(x))
  def phase(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def gcd([]), do: 0
  def gcd([x]), do: x |> unwrap_mv_primary() |> require_integer!() |> Kernel.abs()

  def gcd(args) when is_list(args) do
    args
    |> Enum.map(&unwrap_mv_primary/1)
    |> Enum.map(&require_integer!/1)
    |> Enum.reduce(0, &Integer.gcd/2)
  end

  def lcm([]), do: 1
  def lcm([x]), do: x |> unwrap_mv_primary() |> require_integer!() |> Kernel.abs()

  def lcm(args) when is_list(args) do
    args
    |> Enum.map(&unwrap_mv_primary/1)
    |> Enum.map(&require_integer!/1)
    |> Enum.reduce(1, fn a, b ->
      if a == 0 or b == 0, do: 0, else: Kernel.div(Kernel.abs(a * b), Integer.gcd(a, b))
    end)
  end

  def complex([real, imag]) do
    real = unwrap_mv_primary(real)
    imag = unwrap_mv_primary(imag)

    if is_float(real) or is_float(imag) do
      {:complex, number_to_float(real), number_to_float(imag)}
    else
      {:complex, real, imag}
    end
  end

  def complex([real]) do
    real_val = unwrap_mv_primary(real)
    if is_float(real_val), do: {:complex, real_val, 0.0}, else: real_val
  end

  def complex(real), do: complex([real])
  def complex(real, imag), do: complex([real, imag])

  def complexp({:complex, _, _}), do: :t
  def complexp([x]), do: complexp(x)
  def complexp(_), do: nil

  def realpart({:complex, r, _i}), do: r
  def realpart(r) when is_number(r), do: r
  def realpart(%ExLisp.Ratio{} = r), do: r
  def realpart([x]), do: realpart(x)

  def realpart(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def imagpart({:complex, _r, i}), do: i
  def imagpart(r) when is_float(r), do: if(negative_float?(r), do: -0.0, else: 0.0)
  def imagpart(r) when is_integer(r), do: 0
  def imagpart(%ExLisp.Ratio{}), do: 0
  def imagpart([x]), do: imagpart(x)

  def imagpart(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  # --- Numeric comparison helpers ---

  def compare_nums([:_values_ | _] = a, b), do: compare_nums(unwrap_mv_primary(a), b)
  def compare_nums(a, [:_values_ | _] = b), do: compare_nums(a, unwrap_mv_primary(b))

  def compare_nums(a, b) when is_integer(a) and is_integer(b) do
    cond do
      a < b -> :lt
      a > b -> :gt
      true -> :eq
    end
  end

  def compare_nums(a, b) when is_float(a) and is_float(b) do
    cond do
      a < b -> :lt
      a > b -> :gt
      true -> :eq
    end
  end

  def compare_nums(a, b) when is_float(a) and is_integer(b) do
    {an, ad} = Float.ratio(a)
    left = an
    right = b * ad
    if left < right, do: :lt, else: if(left > right, do: :gt, else: :eq)
  end

  def compare_nums(a, b) when is_integer(a) and is_float(b) do
    {bn, bd} = Float.ratio(b)
    left = a * bd
    right = bn
    if left < right, do: :lt, else: if(left > right, do: :gt, else: :eq)
  end

  def compare_nums(%ExLisp.Ratio{numerator: an, denominator: ad}, %ExLisp.Ratio{
        numerator: bn,
        denominator: bd
      }) do
    left = an * bd
    right = bn * ad

    cond do
      left < right -> :lt
      left > right -> :gt
      true -> :eq
    end
  end

  def compare_nums(%ExLisp.Ratio{numerator: an, denominator: ad}, b) when is_integer(b) do
    left = an
    right = b * ad

    cond do
      left < right -> :lt
      left > right -> :gt
      true -> :eq
    end
  end

  def compare_nums(a, %ExLisp.Ratio{numerator: bn, denominator: bd}) when is_integer(a) do
    left = a * bd
    right = bn

    cond do
      left < right -> :lt
      left > right -> :gt
      true -> :eq
    end
  end

  def compare_nums(%ExLisp.Ratio{} = a, b) when is_float(b) do
    {bn, bd} = Float.ratio(b)
    left = a.numerator * bd
    right = bn * a.denominator

    cond do
      left < right -> :lt
      left > right -> :gt
      true -> :eq
    end
  end

  def compare_nums(a, %ExLisp.Ratio{} = b) when is_float(a) do
    {an, ad} = Float.ratio(a)
    left = an * b.denominator
    right = b.numerator * ad

    cond do
      left < right -> :lt
      left > right -> :gt
      true -> :eq
    end
  end

  def compare_nums({:complex, r1, i1}, {:complex, r2, i2}) do
    if compare_nums(r1, r2) == :eq and compare_nums(i1, i2) == :eq, do: :eq, else: :invalid
  end

  def compare_nums({:complex, r1, i1}, b) do
    if compare_nums(r1, b) == :eq and compare_nums(i1, 0) == :eq, do: :eq, else: :invalid
  end

  def compare_nums(a, {:complex, r2, i2}) do
    if compare_nums(a, r2) == :eq and compare_nums(0, i2) == :eq, do: :eq, else: :invalid
  end

  def compare_nums(_, _), do: :invalid

  # --- Fast 2-argument comparison ---

  def num_lte_two(a, b) when is_integer(a) and is_integer(b) do
    if a <= b, do: :t, else: nil
  end

  def num_lte_two(a, b) when is_float(a) and is_float(b) do
    if a <= b, do: :t, else: nil
  end

  def num_lte_two(a, b) when is_number(a) and is_number(b) do
    if a <= b, do: :t, else: nil
  end

  def num_lte_two(a, b) do
    if compare_nums(a, b) in [:lt, :eq], do: :t, else: nil
  end

  def num_lt_two(a, b) when is_integer(a) and is_integer(b) do
    if a < b, do: :t, else: nil
  end

  def num_lt_two(a, b) when is_float(a) and is_float(b) do
    if a < b, do: :t, else: nil
  end

  def num_lt_two(a, b) when is_number(a) and is_number(b) do
    if a < b, do: :t, else: nil
  end

  def num_lt_two(a, b) do
    if compare_nums(a, b) == :lt, do: :t, else: nil
  end

  def num_gte_two(a, b) when is_integer(a) and is_integer(b) do
    if a >= b, do: :t, else: nil
  end

  def num_gte_two(a, b) when is_float(a) and is_float(b) do
    if a >= b, do: :t, else: nil
  end

  def num_gte_two(a, b) when is_number(a) and is_number(b) do
    if a >= b, do: :t, else: nil
  end

  def num_gte_two(a, b) do
    if compare_nums(a, b) in [:gt, :eq], do: :t, else: nil
  end

  def num_gt_two(a, b) when is_integer(a) and is_integer(b) do
    if a > b, do: :t, else: nil
  end

  def num_gt_two(a, b) when is_float(a) and is_float(b) do
    if a > b, do: :t, else: nil
  end

  def num_gt_two(a, b) when is_number(a) and is_number(b) do
    if a > b, do: :t, else: nil
  end

  def num_gt_two(a, b) do
    if compare_nums(a, b) == :gt, do: :t, else: nil
  end

  def num_eq_two(a, b) when is_integer(a) and is_integer(b) do
    if a == b, do: :t, else: nil
  end

  def num_eq_two(a, b) when is_float(a) and is_float(b) do
    if a == b, do: :t, else: nil
  end

  def num_eq_two(a, b) when is_number(a) and is_number(b) do
    if a == b, do: :t, else: nil
  end

  def num_eq_two(a, b) do
    if compare_nums(a, b) == :eq, do: :t, else: nil
  end

  def num_neq_two(a, b) when is_integer(a) and is_integer(b) do
    if a != b, do: :t, else: nil
  end

  def num_neq_two(a, b) when is_float(a) and is_float(b) do
    if a != b, do: :t, else: nil
  end

  def num_neq_two(a, b) when is_number(a) and is_number(b) do
    if a != b, do: :t, else: nil
  end

  def num_neq_two(a, b) do
    if compare_nums(a, b) != :eq, do: :t, else: nil
  end

  # --- Numeric comparisons ---

  def num_eq(a, b), do: num_eq_two(a, b)
  def num_eq([]), do: ExLisp.Condition.error(:program_error, "= requires at least 1 argument")
  def num_eq([_]), do: :t
  def num_eq([a, b]), do: num_eq_two(a, b)

  def num_eq(args) when is_list(args) do
    lisp_bool(num_eq_chain?(args))
  end

  defp num_eq_chain?([_]), do: true
  defp num_eq_chain?([a, b | rest]), do: compare_nums(a, b) == :eq and num_eq_chain?([b | rest])

  def num_neq(a, b), do: num_neq_two(a, b)
  def num_neq([]), do: ExLisp.Condition.error(:program_error, "/= requires at least 1 argument")
  def num_neq([_]), do: :t
  def num_neq([a, b]), do: num_neq_two(a, b)

  def num_neq([_, _, _ | _] = args) do
    if Enum.all?(args, &is_integer/1) do
      lisp_bool(MapSet.size(MapSet.new(args)) == Kernel.length(args))
    else
      lisp_bool(all_pairs_neq?(args))
    end
  end

  def num_neq(args) when is_list(args) do
    all_pairs_neq?(args) |> lisp_bool()
  end

  defp all_pairs_neq?([]), do: true
  defp all_pairs_neq?([_]), do: true

  defp all_pairs_neq?([head | tail]) do
    Enum.all?(tail, fn item -> compare_nums(head, item) != :eq end) and all_pairs_neq?(tail)
  end

  def num_lt(a, b), do: num_lt_two(a, b)
  def num_lt([]), do: ExLisp.Condition.error(:program_error, "< requires at least 1 argument")
  def num_lt([_]), do: :t
  def num_lt([a, b]), do: num_lt_two(a, b)

  def num_lt(args) when is_list(args) do
    lisp_bool(num_lt_chain?(args))
  end

  defp num_lt_chain?([_]), do: true
  defp num_lt_chain?([a, b | rest]), do: compare_nums(a, b) == :lt and num_lt_chain?([b | rest])

  def num_lte(a, b), do: num_lte_two(a, b)
  def num_lte([]), do: ExLisp.Condition.error(:program_error, "<= requires at least 1 argument")
  def num_lte([_]), do: :t
  def num_lte([a, b]), do: num_lte_two(a, b)

  def num_lte(args) when is_list(args) do
    lisp_bool(num_lte_chain?(args))
  end

  defp num_lte_chain?([_]), do: true

  defp num_lte_chain?([a, b | rest]),
    do: compare_nums(a, b) in [:lt, :eq] and num_lte_chain?([b | rest])

  def num_gt(a, b), do: num_gt_two(a, b)
  def num_gt([]), do: ExLisp.Condition.error(:program_error, "> requires at least 1 argument")
  def num_gt([_]), do: :t
  def num_gt([a, b]), do: num_gt_two(a, b)

  def num_gt(args) when is_list(args) do
    lisp_bool(num_gt_chain?(args))
  end

  defp num_gt_chain?([_]), do: true
  defp num_gt_chain?([a, b | rest]), do: compare_nums(a, b) == :gt and num_gt_chain?([b | rest])

  def num_gte(a, b), do: num_gte_two(a, b)
  def num_gte([]), do: ExLisp.Condition.error(:program_error, ">= requires at least 1 argument")
  def num_gte([_]), do: :t
  def num_gte([a, b]), do: num_gte_two(a, b)

  def num_gte(args) when is_list(args) do
    lisp_bool(num_gte_chain?(args))
  end

  defp num_gte_chain?([_]), do: true

  defp num_gte_chain?([a, b | rest]),
    do: compare_nums(a, b) in [:gt, :eq] and num_gte_chain?([b | rest])

  # --- Equality and predicates ---

  def eq(x, y) when x in [nil, [], nil] and y in [nil, [], nil], do: :t
  def eq({:__keyword__, x}, {:__keyword__, y}), do: eq(x, y)
  def eq({:__keyword__, x}, y), do: eq(x, y)
  def eq(x, {:__keyword__, y}), do: eq(x, y)
  def eq(x, y) when is_binary(x) and is_binary(y), do: :erts_debug.same(x, y) |> lisp_bool()

  def eq(%ExLisp.Symbol{id: xid, name: name}, %ExLisp.Symbol{id: yid, name: name}),
    do: (xid != nil and xid == yid) |> lisp_bool()

  def eq(%ExLisp.Package{id: xid, name: x}, %ExLisp.Package{id: yid, name: y}),
    do: ((xid != nil and xid == yid) or x == y) |> lisp_bool()

  def eq(x, y) when is_atom(x) and is_atom(y), do: (x === y) |> lisp_bool()

  def eq(x, y) when is_list(x) and is_list(y),
    do:
      (:erts_debug.same(x, y) or
         :erts_debug.same(ExLisp.MutableCons.resolve(x), ExLisp.MutableCons.resolve(y)))
      |> lisp_bool()

  def eq(x, y) when is_binary(x) and is_binary(y) do
    :erts_debug.same(ExLisp.MutableString.resolve(x), ExLisp.MutableString.resolve(y))
    |> lisp_bool()
  end

  def eq(x, y), do: :erts_debug.same(x, y) |> lisp_bool()
  def eqt(x, y), do: eq(x, y)

  def eql(x, y) when x in [nil, [], nil] and y in [nil, [], nil], do: :t
  def eql(x, y) when is_binary(x) and is_binary(y), do: eq(x, y)
  def eql({:__keyword__, value}, other), do: eql(value, other)
  def eql(other, {:__keyword__, value}), do: eql(other, value)

  def eql(%ExLisp.Symbol{id: xid, name: name}, %ExLisp.Symbol{id: yid, name: name}),
    do: (xid != nil and xid == yid) |> lisp_bool()

  def eql(%ExLisp.Stream{id: id}, %ExLisp.Stream{id: id}), do: :t

  def eql(%ExLisp.Package{id: xid, name: x}, %ExLisp.Package{id: yid, name: y}),
    do: ((xid != nil and xid == yid) or x == y) |> lisp_bool()

  def eql(%{name: x, cpl: _} = left, %{name: y, cpl: _} = right),
    do: (x == y and left == right) |> lisp_bool()

  def eql(x, y) when is_atom(x) and is_atom(y), do: (x === y) |> lisp_bool()

  def eql(x, y) when is_number(x) and is_number(y) do
    (x === y and is_float(x) == is_float(y)) |> lisp_bool()
  end

  def eql(%ExLisp.Ratio{} = x, %ExLisp.Ratio{} = y), do: (x == y) |> lisp_bool()

  def eql(%ExLisp.Character{code: x}, %ExLisp.Character{code: y}),
    do: (x == y) |> lisp_bool()

  def eql({:complex, r1, i1}, {:complex, r2, i2}) do
    (eql(r1, r2) == :t and eql(i1, i2) == :t) |> lisp_bool()
  end

  def eql(x, y), do: :erts_debug.same(x, y) |> lisp_bool()
  def eqlt(x, y), do: eql(x, y)

  def case_eql(x, y) when is_list(x) and is_list(y), do: equal(x, y)
  def case_eql(x, y), do: eql(x, y)

  def equal(%ExLisp.Package{id: xid, name: x}, %ExLisp.Package{id: yid, name: y}),
    do: ((xid != nil and xid == yid) or x == y) |> lisp_bool()

  def equal([h1 | t1], [h2 | t2]) do
    if equal(h1, h2) == :t do
      equal(t1, t2)
    else
      nil
    end
  end

  def equal(x, y) when x in [nil, [], nil] and y in [nil, [], nil], do: :t

  def equal(x, y) when is_atom(x) and is_atom(y) do
    x_str = Atom.to_string(x)
    y_str = Atom.to_string(y)

    if String.contains?(x_str, ".") != String.contains?(y_str, ".") and
         symbol_name(x) == symbol_name(y) do
      :t
    else
      (x == y) |> lisp_bool()
    end
  end

  def equal(x, {:array, [_], _} = y) when is_binary(x) do
    equal_string_or_bit_vector(x, y)
  end

  def equal({:array, [_], _} = x, y) when is_binary(y) do
    equal_string_or_bit_vector(x, y)
  end

  def equal({:array, [_], _} = x, {:array, [_], _} = y) do
    equal_string_or_bit_vector(x, y)
  end

  def equal(x, y) when is_number(x) and is_number(y), do: eql(x, y)
  def equal(x, y), do: (x == y) |> lisp_bool()
  def equalt(x, y), do: equal(x, y)

  def equalp(%ExLisp.Character{} = c1, %ExLisp.Character{} = c2) do
    char_equal(c1, c2)
  end

  def equalp(%ExLisp.Package{id: xid, name: x}, %ExLisp.Package{id: yid, name: y}),
    do: ((xid != nil and xid == yid) or x == y) |> lisp_bool()

  def equalp(x, y) when x in [nil, [], nil] and y in [nil, [], nil], do: :t

  def equalp({:struct, name, x_tid}, {:struct, name, y_tid}) do
    x_slots = :ets.tab2list(x_tid) |> Enum.into(%{})
    y_slots = :ets.tab2list(y_tid) |> Enum.into(%{})

    if Map.keys(x_slots) |> MapSet.new() == Map.keys(y_slots) |> MapSet.new() do
      Enum.all?(x_slots, fn {slot, value} ->
        Map.fetch(y_slots, slot)
        |> case do
          {:ok, other} -> equalp(value, other) == :t
          :error -> false
        end
      end)
      |> lisp_bool()
    else
      nil
    end
  end

  def equalp({:hash_table, x_test, x_tid}, {:hash_table, y_test, y_tid}) do
    equalp_hash_tables(x_test, x_tid, y_test, y_tid)
  end

  def equalp(%ExLisp.Ratio{} = x, %ExLisp.Ratio{} = y) do
    (x == y) |> lisp_bool()
  end

  def equalp(%ExLisp.Ratio{} = x, y) when is_number(y) do
    (compare_nums(x, y) == :eq) |> lisp_bool()
  end

  def equalp(x, %ExLisp.Ratio{} = y) when is_number(x) do
    (compare_nums(x, y) == :eq) |> lisp_bool()
  end

  def equalp(x, {:array, [_], _} = y) when is_binary(x) do
    ly = seq_to_list(y)
    chars = String.to_charlist(x) |> Enum.map(&ExLisp.Character.new/1)

    if length(chars) == length(ly) do
      Enum.zip(chars, ly)
      |> Enum.all?(fn {a, b} -> equalp(a, b) == :t end)
      |> lisp_bool()
    else
      nil
    end
  end

  def equalp({:array, [_], _} = x, y) when is_binary(y) do
    equalp(y, x)
  end

  def equalp({:array, _, _} = x, {:array, _, _} = y) do
    lx = seq_to_list(x)
    ly = seq_to_list(y)
    d1 = array_dimensions(x)
    d2 = array_dimensions(y)

    cond do
      length(d1) == 1 and length(d2) == 1 ->
        if length(lx) == length(ly) do
          Enum.zip(lx, ly)
          |> Enum.all?(fn {a, b} -> equalp(a, b) == :t end)
          |> lisp_bool()
        else
          nil
        end

      d1 == d2 and length(lx) == length(ly) ->
        Enum.zip(lx, ly)
        |> Enum.all?(fn {a, b} -> equalp(a, b) == :t end)
        |> lisp_bool()

      true ->
        nil
    end
  end

  def equalp(x, y) when is_binary(x) and is_binary(y) do
    (String.downcase(x) == String.downcase(y)) |> lisp_bool()
  end

  def equalp(x, y) when is_number(x) and is_number(y) do
    (x == y) |> lisp_bool()
  end

  def equalp([head1 | tail1], [head2 | tail2]) do
    if equalp(head1, head2) == :t do
      equalp(tail1, tail2)
    else
      nil
    end
  end

  def equalp(x, y)
      when is_integer(x) and is_integer(y) and x >= 0 and x <= 0x10FFFF and y >= 0 and
             y <= 0x10FFFF do
    (x == y or
       try do
         String.downcase(<<x::utf8>>) == String.downcase(<<y::utf8>>)
       rescue
         _ -> false
       end)
    |> lisp_bool()
  end

  def equalp(x, y), do: (x == y) |> lisp_bool()

  defp equal_string_or_bit_vector(x, y) do
    cond do
      x == y ->
        :t

      equal_character_sequence?(x, y) or equal_bit_vector?(x, y) ->
        equal_sequence_items(seq_to_list(x), seq_to_list(y))

      true ->
        nil
    end
  end

  defp equal_sequence_items(x, y) do
    if Kernel.length(x) == Kernel.length(y) do
      Enum.zip(x, y)
      |> Enum.all?(fn {a, b} -> equal(a, b) == :t end)
      |> lisp_bool()
    else
      nil
    end
  end

  defp equal_character_sequence?(x, y), do: character_sequence?(x) and character_sequence?(y)
  defp equal_bit_vector?(x, y), do: bit_vector_sequence?(x) and bit_vector_sequence?(y)

  defp character_sequence?(value) when is_binary(value), do: true

  defp character_sequence?({:array, [_], tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        normalize_type_spec(Map.get(meta, :element_type, :t)) in [
          :character,
          :base_char,
          :standard_char,
          :extended_char,
          nil
        ]

      _ ->
        false
    end
  end

  defp character_sequence?(_), do: false

  defp bit_vector_sequence?({:array, [_], tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        normalize_type_spec(Map.get(meta, :element_type, :t)) in [
          :bit,
          :unsigned_byte_1,
          [0, 1],
          [:integer, 0, 1]
        ]

      _ ->
        false
    end
  end

  defp bit_vector_sequence?(_), do: false

  defp equalp_hash_tables(x_test, x_tid, y_test, y_tid) do
    with true <- hash_tests_equal?(x_test, y_test),
         x_entries = :ets.tab2list(x_tid),
         y_entries = :ets.tab2list(y_tid),
         true <- Kernel.length(x_entries) == Kernel.length(y_entries),
         true <- equalp_hash_entries?(x_entries, y_tid, y_test) do
      :t
    else
      _ -> nil
    end
  end

  defp equalp_hash_entries?(entries, tid, test) do
    Enum.all?(entries, fn {key, value} ->
      case find_hash_entry(tid, test, key) do
        {:ok, _stored_key, other_value} -> equalp(value, other_value) == :t
        :error -> false
      end
    end)
  end

  defp hash_tests_equal?(left, right) do
    normalized_left = normalize_hash_test(left)
    normalized_right = normalize_hash_test(right)
    normalized_left != nil and normalized_left == normalized_right
  end

  defp normalize_hash_test(test) when is_atom(test) do
    name =
      test |> Atom.to_string() |> String.replace_prefix("_cl_", "") |> String.trim_trailing("_")

    name in ["eq", "eql", "equal", "equalp"] && String.to_atom(name)
  end

  defp normalize_hash_test(%ExLisp.Closure{name: name}), do: normalize_hash_test(name)

  defp normalize_hash_test(fun) when is_function(fun) do
    case :erlang.fun_info(fun, :name) do
      {:name, name} -> normalize_hash_test(name)
      _ -> nil
    end
  end

  defp normalize_hash_test(_), do: nil

  defp hash_key_equal?(test, left, right) do
    case test |> normalize_hash_test() do
      :eq ->
        hash_identity_equal?(left, right)

      :eql ->
        hash_eql_equal?(left, right)

      :equal ->
        equal(left, right) == :t

      :equalp ->
        equalp(left, right) == :t

      _ ->
        false
    end
  end

  defp hash_identity_equal?(left, right) when is_float(left) and is_float(right),
    do: exact_number_equal?(left, right)

  defp hash_identity_equal?(left, right), do: eq(left, right) == :t

  defp hash_eql_equal?(left, right) when is_number(left) and is_number(right),
    do: exact_number_equal?(left, right) and is_float(left) == is_float(right)

  defp hash_eql_equal?(left, right), do: eql(left, right) == :t

  defp exact_number_equal?(left, right) when is_float(left) and is_float(right),
    do: :erlang.term_to_binary(left) == :erlang.term_to_binary(right)

  defp exact_number_equal?(left, right), do: left === right

  def atom(x) do
    !(is_list(x) and x != []) |> lisp_bool()
  end

  def consp(x) do
    (is_list(x) and x != []) |> lisp_bool()
  end

  def listp(x) do
    (is_list(x) or x == nil) |> lisp_bool()
  end

  def numberp(%ExLisp.Ratio{}), do: :t
  def numberp({:complex, _, _}), do: :t
  def numberp(x), do: is_number(x) |> lisp_bool()

  def rationalp(%ExLisp.Ratio{}), do: :t
  def rationalp(x) when is_integer(x), do: :t
  def rationalp(_), do: nil

  def realp(%ExLisp.Ratio{}), do: :t
  def realp(x) when is_number(x), do: :t
  def realp([x]), do: realp(x)
  def realp(_), do: nil

  def integerp(x), do: is_integer(x) |> lisp_bool()
  def floatp(x), do: is_float(x) |> lisp_bool()

  def numerator(%ExLisp.Ratio{numerator: n}), do: n
  def numerator(x) when is_integer(x), do: x

  def numerator(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :rational)

  def denominator(%ExLisp.Ratio{denominator: d}), do: d
  def denominator(x) when is_integer(x), do: 1

  def denominator(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :rational)

  def rational(%ExLisp.Ratio{} = r), do: r
  def rational(x) when is_integer(x), do: x

  def rational(x) when is_float(x) do
    {n, d} = Float.ratio(x)
    ExLisp.Ratio.new(n, d)
  end

  def rational(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :real)
  end

  def symbolp(x) do
    (x != :standard_io and (is_atom(x) or is_struct(x, ExLisp.Symbol) or x == []))
    |> lisp_bool()
  end

  def keywordp(nil), do: nil
  def keywordp(:t), do: nil
  def keywordp(:":nil"), do: :t
  def keywordp(:":t"), do: :t
  def keywordp({:__keyword__, _}), do: :t

  def keywordp(x) when is_atom(x) do
    str = Atom.to_string(x)

    if String.starts_with?(str, "#:") do
      nil
    else
      norm = normalize_sym_prop(x)

      common_lisp_non_variable? =
        BuiltinFunction.visible_builtin?(norm) or special_operator_p(norm) == :t or
          norm in [:case, :inline, :method, :random_state, :safety, :shadow, :type]

      (Process.get({:exlisp_symbol_package, x}) == "KEYWORD" or
         String.starts_with?(str, ":") or
         (ExLisp.Env.keyword?(x) and not common_lisp_non_variable?))
      |> lisp_bool()
    end
  end

  def keywordp(_), do: nil

  def stringp(x) do
    cond do
      is_binary(x) ->
        :t

      match?({:array, [_], _}, x) ->
        {:array, _, tid} = x

        case :ets.lookup(tid, :__meta__) do
          [{:__meta__, %{element_type: etype}}] ->
            norm = normalize_type_spec(etype)
            (norm in [:character, :base_char, :standard_char, :extended_char, nil]) |> lisp_bool()

          _ ->
            nil
        end

      true ->
        nil
    end
  end

  def simple_string_p(x) do
    cond do
      is_binary(x) ->
        :t

      match?({:array, [_], _}, x) ->
        {:array, _, tid} = x

        case :ets.lookup(tid, :__meta__) do
          [{:__meta__, meta}] ->
            etype = Map.get(meta, :element_type, :t)
            norm = normalize_type_spec(etype)
            is_char_type = norm in [:character, :base_char, :standard_char, :extended_char, nil]
            adj = Map.get(meta, :adjustable, false)
            fp = Map.get(meta, :fill_pointer, nil)
            disp = Map.get(meta, :displaced_to, nil)
            (is_char_type and not adj and fp == nil and disp == nil) |> lisp_bool()

          _ ->
            nil
        end

      true ->
        nil
    end
  end

  def characterp(%ExLisp.Character{}), do: :t
  def characterp(_), do: nil

  def functionp(%ExLisp.Closure{}), do: :t

  def functionp(x),
    do:
      (is_function(x) or (is_atom(x) and (BuiltinFunction.builtin?(x) or ExLisp.Env.has_fun?(x))))
      |> lisp_bool()

  def null(x), do: !truthy?(x) |> lisp_bool()
  def endp(x) when x in [nil, []], do: :t
  def endp(x) when is_list(x), do: nil
  def endp(x), do: ExLisp.Condition.error(:type_error, datum: x, expected_type: :list)
  def not_fn(x), do: !truthy?(x) |> lisp_bool()

  def zerop([:_values_ | _] = v), do: zerop(unwrap_mv_primary(v))

  def zerop({:complex, real, imag}) do
    if compare_nums(real, 0) == :eq and compare_nums(imag, 0) == :eq, do: :t, else: nil
  end

  def zerop(%ExLisp.Ratio{numerator: 0}), do: :t
  def zerop(%ExLisp.Ratio{}), do: nil
  def zerop(x) when is_number(x), do: (x == 0) |> lisp_bool()
  def zerop(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :number)

  def plusp([:_values_ | _] = v), do: plusp(unwrap_mv_primary(v))
  def plusp(%ExLisp.Ratio{numerator: n}), do: (n > 0) |> lisp_bool()
  def plusp(x) when is_number(x), do: (x > 0) |> lisp_bool()
  def plusp(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :real)

  def minusp([:_values_ | _] = v), do: minusp(unwrap_mv_primary(v))
  def minusp(%ExLisp.Ratio{numerator: n}), do: (n < 0) |> lisp_bool()
  def minusp(x) when is_number(x), do: (x < 0) |> lisp_bool()
  def minusp(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :real)

  def evenp([:_values_ | _] = v), do: evenp(unwrap_mv_primary(v))
  def evenp(x) when is_integer(x), do: (Kernel.rem(x, 2) == 0) |> lisp_bool()
  def evenp(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :integer)

  def oddp([:_values_ | _] = v), do: oddp(unwrap_mv_primary(v))
  def oddp(x) when is_integer(x), do: (Kernel.rem(x, 2) != 0) |> lisp_bool()
  def oddp(other), do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :integer)

  def boundp([sym]), do: boundp(sym)
  def boundp(:t), do: :t
  def boundp(nil), do: :t

  def boundp(%ExLisp.Symbol{name: name} = sym) do
    norm = normalize_sym_prop(sym)

    bound_symbol?(
      sym,
      norm,
      String.starts_with?(String.downcase(name), ":")
    )
  end

  def boundp(sym) when is_atom(sym) do
    str = Atom.to_string(sym)
    norm = normalize_sym_prop(sym)

    bound_symbol?(
      sym,
      norm,
      String.starts_with?(str, ":")
    )
  end

  def boundp(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :symbol)
  end

  defp bound_symbol?(sym, norm, keyword_symbol?) do
    function_or_declaration? =
      BuiltinFunction.visible_builtin?(norm) or special_operator_p(norm) == :t or
        norm in [:case, :inline, :method, :random_state, :safety, :shadow, :type]

    keyword_symbol? =
      keyword_symbol? or
        ((Process.get({:exlisp_symbol_package, sym}) == "KEYWORD" or
            ExLisp.Env.keyword?(sym)) and not function_or_declaration?)

    if keyword_symbol? do
      :t
    else
      (norm in [:t, nil] or (not function_or_declaration? and ExLisp.Env.has_var?(norm)))
      |> lisp_bool()
    end
  end

  def fboundp(sym) do
    norm = normalize_function_name(sym)

    (ExLisp.Env.has_fun?(norm) or macro_function(norm) != nil or
       BuiltinFunction.visible_builtin?(norm) or special_operator_p(norm) == :t)
    |> lisp_bool()
  end

  defp normalize_function_name([:setf, name] = function_name) do
    if symbol_designator?(name) do
      :"setf_#{normalize_sym_prop(name)}"
    else
      ExLisp.Condition.error(:type_error, datum: function_name, expected_type: :function_name)
    end
  end

  defp normalize_function_name(function_name) do
    if function_name != :standard_io and symbol_designator?(function_name) do
      normalize_sym_prop(function_name)
    else
      ExLisp.Condition.error(:type_error, datum: function_name, expected_type: :function_name)
    end
  end

  defp symbol_designator?(nil), do: true
  defp symbol_designator?(:standard_io), do: false
  defp symbol_designator?(value) when is_atom(value), do: true
  defp symbol_designator?(%ExLisp.Symbol{}), do: true
  defp symbol_designator?({:__keyword__, _}), do: true
  defp symbol_designator?(_), do: false

  defp normalize_type_spec(spec) do
    cond do
      is_integer(spec) ->
        spec

      is_list(spec) ->
        Enum.map(spec, &normalize_type_spec/1)

      is_atom(spec) ->
        spec
        |> Atom.to_string()
        |> String.trim_leading(":")
        |> String.downcase()
        |> String.replace("-", "_")
        |> String.to_atom()

      is_binary(spec) ->
        spec
        |> String.trim_leading(":")
        |> String.downcase()
        |> String.replace("-", "_")
        |> String.to_atom()

      match?(%ExLisp.Symbol{}, spec) ->
        spec.name
        |> String.downcase()
        |> String.replace("-", "_")
        |> String.to_atom()

      is_map(spec) and is_atom(spec[:name]) ->
        normalize_type_spec(spec.name)

      true ->
        spec
    end
  end

  def subtypep(type1, type2) do
    ExLisp.Type.subtypep(type1, type2)
  end

  def typep(val, type_spec) do
    if ExLisp.Type.typep(val, type_spec) do
      :t
    else
      nil
    end
  end

  def deftype(name, lambda_list, body) do
    ExLisp.Type.define_deftype(name, lambda_list, body)
  end

  def upgraded_array_element_type(args) when is_list(args) do
    case args do
      [typespec, env | _] -> ExLisp.Type.upgraded_array_element_type(typespec, env)
      [typespec] -> ExLisp.Type.upgraded_array_element_type(typespec, nil)
      typespec -> ExLisp.Type.upgraded_array_element_type(typespec, nil)
    end
  end

  def upgraded_array_element_type(typespec),
    do: ExLisp.Type.upgraded_array_element_type(typespec, nil)

  def upgraded_array_element_type(typespec, env),
    do: ExLisp.Type.upgraded_array_element_type(typespec, env)

  def upgraded_complex_part_type(args) when is_list(args) do
    case args do
      [typespec, env | _] -> ExLisp.Type.upgraded_complex_part_type(typespec, env)
      [typespec] -> ExLisp.Type.upgraded_complex_part_type(typespec, nil)
      typespec -> ExLisp.Type.upgraded_complex_part_type(typespec, nil)
    end
  end

  def upgraded_complex_part_type(typespec),
    do: ExLisp.Type.upgraded_complex_part_type(typespec, nil)

  def upgraded_complex_part_type(typespec, env),
    do: ExLisp.Type.upgraded_complex_part_type(typespec, env)

  def simple_array_p(val) do
    cond do
      is_binary(val) ->
        :t

      match?({:array, _, _}, val) ->
        {:array, _, tid} = val

        case :ets.lookup(tid, :__meta__) do
          [{:__meta__, meta}] ->
            fp = Map.get(meta, :fill_pointer, nil)
            adj = Map.get(meta, :adjustable, false)
            disp = Map.get(meta, :displaced_to, nil)
            (fp == nil and not adj and disp == nil) |> lisp_bool()

          _ ->
            nil
        end

      true ->
        nil
    end
  end

  def bit_vector_p([arr]), do: bit_vector_p(arr)

  def bit_vector_p({:array, [_], tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        norm = normalize_type_spec(Map.get(meta, :element_type, :t))
        (norm in [:bit, :unsigned_byte_1, [0, 1], [:integer, 0, 1]]) |> lisp_bool()

      _ ->
        nil
    end
  end

  def bit_vector_p(_), do: nil

  def simple_bit_vector_p([arr]), do: simple_bit_vector_p(arr)

  def simple_bit_vector_p({:array, [_], tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        fp = Map.get(meta, :fill_pointer, nil)
        adj = Map.get(meta, :adjustable, false)
        disp = Map.get(meta, :displaced_to, nil)
        norm = normalize_type_spec(Map.get(meta, :element_type, :t))

        (fp == nil and not adj and disp == nil and
           norm in [:bit, :unsigned_byte_1, [0, 1], [:integer, 0, 1]])
        |> lisp_bool()

      _ ->
        nil
    end
  end

  def simple_bit_vector_p(_), do: nil

  def bit(arr, idx), do: aref(arr, idx)
  def bit({:array, [], _} = arr), do: row_major_aref(arr, 0)

  def bit(args) when is_list(args) do
    case args do
      [] -> ExLisp.Condition.error(:program_error, "BIT requires an array")
      _ -> aref(args)
    end
  end

  def sbit(arr, idx), do: aref(arr, idx)
  def sbit({:array, [], _} = arr), do: row_major_aref(arr, 0)

  def sbit(args) when is_list(args) do
    case args do
      [] -> ExLisp.Condition.error(:program_error, "SBIT requires an array")
      _ -> aref(args)
    end
  end

  def primary_val([:_values_, [first | _]]), do: first
  def primary_val([:_values_, []]), do: nil
  def primary_val(other), do: other

  # --- List operations ---

  def rplaca(cons, object) do
    unless consp(cons) == :t do
      ExLisp.Condition.error(:type_error, datum: cons, expected_type: :cons)
    end

    ExLisp.MutableCons.rplaca(cons, object)
  end

  def rplaca(args) when is_list(args) do
    case args do
      [c, obj] -> rplaca(c, obj)
      _ -> ExLisp.Condition.error(:program_error, "RPLACA requires two arguments")
    end
  end

  def rplacd(cons, object) do
    unless consp(cons) == :t do
      ExLisp.Condition.error(:type_error, datum: cons, expected_type: :cons)
    end

    ExLisp.MutableCons.rplacd(cons, object)
  end

  def rplacd(args) when is_list(args) do
    case args do
      [c, obj] -> rplacd(c, obj)
      _ -> ExLisp.Condition.error(:program_error, "RPLACD requires two arguments")
    end
  end

  def cons(head, nil), do: [primary_val(head)]
  def cons(head, []), do: [primary_val(head)]
  def cons(head, tail) when is_list(tail), do: [primary_val(head) | tail]

  def cons(head, tail) do
    h = primary_val(head)
    t = primary_val(tail)
    if t in [nil, []], do: [h], else: [h | t]
  end

  def car(cons) do
    case ExLisp.MutableCons.resolve_cell(cons) do
      [head | _] ->
        ExLisp.MutableCons.resolve_cell(head)

      nil ->
        nil

      [] ->
        nil

      other ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
    end
  end

  def cdr(cons) do
    case ExLisp.MutableCons.resolve_cell(cons) do
      [_ | tail] ->
        ExLisp.MutableCons.resolve_cell(tail)

      nil ->
        nil

      [] ->
        nil

      other ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
    end
  end

  def first(list), do: car(list)
  def rest(list), do: cdr(list)

  def caar(x), do: car(car(x))
  def cadr(x), do: car(cdr(x))
  def cdar(x), do: cdr(car(x))
  def cddr(x), do: cdr(cdr(x))

  def second(list), do: cadr(list)

  def caaar(x), do: car(car(car(x)))
  def caadr(x), do: car(car(cdr(x)))
  def cadar(x), do: car(cdr(car(x)))
  def caddr(x), do: car(cdr(cdr(x)))
  def cdaar(x), do: cdr(car(car(x)))
  def cdadr(x), do: cdr(car(cdr(x)))
  def cddar(x), do: cdr(cdr(car(x)))
  def cdddr(x), do: cdr(cdr(cdr(x)))

  def third(list), do: caddr(list)

  def caaaar(x), do: car(caaar(x))
  def caaadr(x), do: car(caadr(x))
  def caadar(x), do: car(cadar(x))
  def caaddr(x), do: car(caddr(x))
  def cadaar(x), do: car(cdaar(x))
  def cadadr(x), do: car(cdadr(x))
  def caddar(x), do: car(cddar(x))
  def cadddr(x), do: car(cdddr(x))
  def cdaaar(x), do: cdr(caaar(x))
  def cdaadr(x), do: cdr(caadr(x))
  def cdadar(x), do: cdr(cadar(x))
  def cdaddr(x), do: cdr(caddr(x))
  def cddaar(x), do: cdr(cdaar(x))
  def cddadr(x), do: cdr(cdadr(x))
  def cdddar(x), do: cdr(cddar(x))
  def cddddr(x), do: cdr(cdddr(x))

  def fourth(list), do: cadddr(list)
  def fifth(list) when is_list(list), do: Enum.at(list, 4, nil)
  def fifth(_), do: nil
  def sixth(list) when is_list(list), do: Enum.at(list, 5, nil)
  def sixth(_), do: nil
  def seventh(list) when is_list(list), do: Enum.at(list, 6, nil)
  def seventh(_), do: nil
  def eighth(list) when is_list(list), do: Enum.at(list, 7, nil)
  def eighth(_), do: nil
  def ninth(list) when is_list(list), do: Enum.at(list, 8, nil)
  def ninth(_), do: nil
  def tenth(list) when is_list(list), do: Enum.at(list, 9, nil)
  def tenth(_), do: nil

  def list(args) when is_list(args), do: Enum.map(args, &primary_val/1)

  def ensure_list(nil), do: []
  def ensure_list(value) when is_list(value), do: value
  def ensure_list(value), do: [value]

  def list_star([]), do: nil
  def list_star([x]) when x in [nil, []], do: []
  def list_star([x]), do: primary_val(x)

  def list_star([first | rest]) do
    tail = list_star(rest)

    if tail == [] do
      [primary_val(first)]
    else
      [primary_val(first) | tail]
    end
  end

  def append([]), do: nil
  def append([single]), do: single

  def append(lists) when is_list(lists) do
    norm_lists = if proper_list?(lists), do: lists, else: normalize_raw_args(lists)

    case norm_lists do
      [] ->
        nil

      [single] ->
        single

      _ ->
        [last | rev_leading] = Enum.reverse(norm_lists)

        leading = Enum.reverse(rev_leading)

        Enum.each(leading, fn item ->
          case item do
            nil ->
              :ok

            [] ->
              :ok

            list when is_list(list) ->
              ensure_proper_list!(list)

            other ->
              raise ArgumentError,
                    "append requires proper list arguments except the last, got: #{inspect(other)}"
          end
        end)

        Enum.reduce(rev_leading, last, fn list, acc ->
          cond do
            list == nil or list == [] ->
              acc

            is_list(list) ->
              cond do
                acc in [nil, []] ->
                  fresh_list_cells(list)

                is_list(acc) ->
                  list ++ acc

                true ->
                  Enum.reduce(Enum.reverse(list), acc, fn elem, tail -> [elem | tail] end)
              end

            true ->
              acc
          end
        end)
    end
  end

  defp ensure_proper_list!([]), do: :ok
  defp ensure_proper_list!([_ | nil]), do: :ok
  defp ensure_proper_list!([_ | tail]) when is_list(tail), do: ensure_proper_list!(tail)

  defp ensure_proper_list!(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

  def append(a, b), do: append([a, b])

  defp fresh_list_cells(list) do
    list
    |> Enum.reverse()
    |> Enum.reduce([], fn elem, acc -> [elem | acc] end)
  end

  def nconc([]), do: nil
  def nconc([single]), do: single

  def nconc(lists) when is_list(lists) do
    norm_lists = normalize_raw_args(lists)

    case norm_lists do
      [] ->
        nil

      [single] ->
        single

      _ ->
        {result, replacements} = nconc_replacements(norm_lists)

        Enum.each(replacements, fn {original, replacement} ->
          ExLisp.MutableCons.replace(original, replacement)
        end)

        result
    end
  end

  def nconc(a, b), do: nconc([a, b])
  def nconc(a, b, c), do: nconc([a, b, c])
  def nconc(a, b, c, d), do: nconc([a, b, c, d])

  defp nconc_replacements(norm_lists) do
    [last | rev_leading] = Enum.reverse(norm_lists)
    suffix = if is_nil(last), do: [], else: last

    Enum.reduce(rev_leading, {suffix, []}, fn list, {suffix, replacements} ->
      if list in [nil, []] do
        {suffix, replacements}
      else
        combined =
          list
          |> collect_cars_for_nconc([])
          |> Enum.reduce(suffix, fn elem, tail -> [elem | tail] end)

        {combined, [{list, combined} | replacements]}
      end
    end)
  end

  defp collect_cars_for_nconc([], acc), do: acc
  defp collect_cars_for_nconc([head, :., _tail | _], acc), do: [head | acc]

  defp collect_cars_for_nconc([head | tail], acc) when is_list(tail),
    do: collect_cars_for_nconc(tail, [head | acc])

  defp collect_cars_for_nconc([head | _tail], acc), do: [head | acc]

  def reverse(seq) do
    cond do
      seq in [nil, []] ->
        []

      is_binary(seq) ->
        String.reverse(seq)

      is_list(seq) ->
        unless proper_list?(seq) do
          ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
        end

        try do
          :lists.reverse(seq)
        rescue
          _ -> safe_reverse(seq, [])
        end

      match?({:array, [_len], _tid}, seq) ->
        {:array, [_len], tid} = seq
        items = seq_to_list(seq)

        elem_type =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, meta}] -> Map.get(meta, :element_type, :t)
            _ -> :t
          end

        make_array([
          Kernel.length(items),
          :initial_contents,
          Enum.reverse(items),
          :element_type,
          elem_type
        ])

      true ->
        ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
    end
  end

  defp safe_reverse([], acc), do: acc
  defp safe_reverse([head | tail], acc) when is_list(tail), do: safe_reverse(tail, [head | acc])
  defp safe_reverse([head | tail], acc) when tail in [nil, nil], do: [head | acc]
  defp safe_reverse([head | _tail], acc), do: [head | acc]

  def nreverse(seq) do
    cond do
      match?({:array, [_len], _tid}, seq) ->
        {:array, [_len], tid} = seq
        items = seq_to_list(seq)
        rev_items = Enum.reverse(items)

        Enum.with_index(rev_items)
        |> Enum.each(fn {val, idx} -> :ets.insert(tid, {idx, val}) end)

        seq

      true ->
        result = reverse(seq)
        if is_list(seq), do: ExLisp.MutableCons.replace(seq, result)
        result
    end
  end

  def length(seq) do
    cond do
      seq in [nil, [], false] ->
        0

      is_list(seq) ->
        proper_list_length(seq, 0, seq)

      is_binary(seq) ->
        String.length(seq)

      match?({:array, _, _}, seq) ->
        {:array, dims, tid} = seq

        case :ets.lookup(tid, :__meta__) do
          [{:__meta__, %{fill_pointer: fp}}] when is_integer(fp) -> fp
          [{:__meta__, %{dimensions: [dim | _]}}] -> dim
          _ -> hd(dims)
        end

      true ->
        ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
    end
  end

  defp proper_list_length([], count, _original), do: count

  defp proper_list_length([_head, :., _tail], _count, original),
    do: ExLisp.Condition.error(:type_error, datum: original, expected_type: :sequence)

  defp proper_list_length([_ | tail], count, original) when is_list(tail),
    do: proper_list_length(tail, count + 1, original)

  defp proper_list_length([_ | nil], count, _original), do: count + 1

  defp proper_list_length(_improper, _count, original) do
    ExLisp.Condition.error(:type_error, datum: original, expected_type: :sequence)
  end

  defp test_match?(test_fn, item, candidate) do
    ensure_test_arity!(test_fn, 2)

    case test_fn do
      {:test_not, pred} ->
        ensure_test_arity!(pred, 2)
        not truthy?(invoke_test_fn(pred, [item, candidate]))

      :eq ->
        eq(unwrap_mv_primary(item), unwrap_mv_primary(candidate)) == :t

      :eql ->
        eql(unwrap_mv_primary(item), unwrap_mv_primary(candidate)) == :t

      :equal ->
        equal(unwrap_mv_primary(item), unwrap_mv_primary(candidate)) == :t

      :equalp ->
        equalp(unwrap_mv_primary(item), unwrap_mv_primary(candidate)) == :t

      %ExLisp.Closure{name: name} when name in [:eq, :eql, :equal, :equalp] ->
        test_match?(name, item, candidate)

      pred ->
        truthy?(invoke_test_fn(pred, [item, candidate]))
    end
  end

  defp invoke_test_fn(pred, args) do
    if is_function(pred) do
      {:arity, arity} = :erlang.fun_info(pred, :arity)

      if arity != length(args) do
        ExLisp.Condition.error(:program_error, "Invalid test function arity")
      end
    end

    invoke_fn(pred, args)
  rescue
    error in [ArgumentError, FunctionClauseError] ->
      ExLisp.Condition.error(
        :program_error,
        format_control: "Invalid test function arguments: #{Exception.message(error)}"
      )
  end

  defp ensure_test_arity!(pred, arg_count) do
    predicate_name =
      case pred do
        atom when is_atom(atom) -> Atom.to_string(atom)
        %ExLisp.Closure{name: name} -> Atom.to_string(name || "")
        %ExLisp.Symbol{name: name} -> name
        _ -> ""
      end
      |> String.split([".", ":"], trim: true)
      |> List.last()

    arity =
      if predicate_name in ["not", "identity", "null", "atom", "numberp"], do: 1

    if arity != nil and arity != arg_count do
      ExLisp.Condition.error(
        :program_error,
        format_control: "Invalid test function arity"
      )
    end
  end

  defp apply_member_key(nil, value), do: value
  defp apply_member_key(:identity, value), do: value
  defp apply_member_key(%ExLisp.Closure{name: :identity}, value), do: value
  defp apply_member_key(key_fn, value), do: invoke_fn(key_fn, [value])

  def nth(args) when is_list(args) do
    case args do
      [n, list] when is_integer(n) and n >= 0 ->
        unless list == nil or is_list(list) do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
        end

        case list_elt(list || [], n) do
          {:ok, value} ->
            value

          :end ->
            nil

          :error ->
            ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
        end

      [n, _list] when is_integer(n) and n < 0 ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      [n, _list] ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      _ ->
        ExLisp.Condition.error(:program_error, "NTH requires an index and list")
    end
  end

  def nth(_),
    do: ExLisp.Condition.error(:program_error, "NTH requires an index and list")

  def nth(n, list), do: nth([n, list])

  def nthcdr(args) when is_list(args) do
    case args do
      [n, list] when is_integer(n) and n >= 0 ->
        unless list == nil or is_list(list) do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
        end

        if n == 0 do
          list
        else
          do_nthcdr(n, list)
        end

      [n, _list] when is_integer(n) and n < 0 ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      [n, _list] ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "NTHCDR requires two arguments"
        )
    end
  end

  def nthcdr(_arg) do
    ExLisp.Condition.error(
      :program_error,
      format_control: "NTHCDR requires two arguments"
    )
  end

  def nthcdr(n, list) when is_integer(n) and n >= 0 do
    unless list == nil or is_list(list) do
      ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
    end

    do_nthcdr(n, list)
  end

  def nthcdr(n, _list) when is_integer(n) and n < 0,
    do: ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

  def nthcdr(n, _list),
    do: ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

  defp do_nthcdr(0, list), do: list
  defp do_nthcdr(n, [_, :., tail]) when n > 0, do: do_nthcdr(n - 1, tail)
  defp do_nthcdr(n, [_ | tail]) when n > 0 and is_list(tail), do: do_nthcdr(n - 1, tail)
  defp do_nthcdr(1, [_ | tail]), do: tail

  defp do_nthcdr(n, list) when n > 1 and is_list(list) do
    ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
  end

  defp do_nthcdr(n, other) when n > 0 and other not in [nil, []],
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

  defp do_nthcdr(_n, _other), do: nil

  def last(args) when is_list(args) do
    case args do
      [list] ->
        last(list, 1)

      [list, n] when is_integer(n) and n >= 0 ->
        last(list, n)

      [_, n] when is_integer(n) and n < 0 ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0, :*])

      [_, n] ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0, :*])

      _ ->
        ExLisp.Condition.error(:program_error, "LAST requires 1 or 2 arguments")
    end
  end

  def last(list, n \\ 1)
  def last(list, _n) when list in [nil, []], do: nil

  def last(list, n) when is_integer(n) and n >= 0 do
    if not is_list(list) do
      ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
    end

    {tails, terminal} = collect_tails(list, [])
    k = length(tails)

    cond do
      n == 0 -> terminal
      n >= k -> list
      true -> Enum.at(tails, n - 1)
    end
  end

  def last(_list, n) when is_integer(n) and n < 0 do
    ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0, :*])
  end

  def last(_list, n) do
    ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0, :*])
  end

  defp collect_tails([_ | tail] = cons, acc) when is_list(tail) do
    collect_tails(tail, [cons | acc])
  end

  defp collect_tails([_ | tail] = cons, acc) do
    {[cons | acc], tail}
  end

  defp collect_tails(other, acc) do
    {acc, other}
  end

  def butlast(args) when is_list(args) do
    case args do
      [list] ->
        butlast(list, 1)

      [list, n] when is_integer(n) and n >= 0 ->
        butlast(list, n)

      [_, n] when is_integer(n) and n < 0 ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      [_, n] ->
        ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])

      _ ->
        ExLisp.Condition.error(:program_error, "BUTLAST requires one or two arguments")
    end
  end

  def butlast(list, n \\ 1)
  def butlast(list, _n) when list in [nil, []], do: []

  def butlast(list, n) when is_integer(n) and n >= 0 do
    if not is_list(list) do
      ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
    end

    cars = collect_cars(list, [])
    k = length(cars)

    cond do
      n >= k -> []
      true -> Enum.take(cars, k - n)
    end
  end

  def butlast(_list, n) when is_integer(n) and n < 0 do
    ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])
  end

  def butlast(_list, n) do
    ExLisp.Condition.error(:type_error, datum: n, expected_type: [:integer, 0])
  end

  defp collect_cars([head | tail], acc) when is_list(tail) do
    collect_cars(tail, [head | acc])
  end

  defp collect_cars([head | _non_list_tail], acc) do
    Enum.reverse([head | acc])
  end

  defp collect_cars(_, acc) do
    Enum.reverse(acc)
  end

  def nbutlast(args) when is_list(args) do
    case args do
      [list] -> nbutlast(list, 1)
      [list, n] -> nbutlast(list, n)
      _ -> ExLisp.Condition.error(:program_error, "NBUTLAST requires one or two arguments")
    end
  end

  def nbutlast(list), do: nbutlast(list, 1)

  def nbutlast(list, n) when is_integer(n) and n >= 0 and (is_list(list) or is_nil(list)) do
    resolved = ExLisp.MutableCons.resolve(list || [])
    len = cons_cell_length(resolved)

    cond do
      n == 0 ->
        list

      n >= len ->
        nil

      true ->
        cut_cell = nthcdr(len - n - 1, resolved)
        ExLisp.MutableCons.rplacd(cut_cell, nil)
        list
    end
  end

  def nbutlast(list, n),
    do:
      ExLisp.Condition.error(:type_error,
        datum:
          if(is_integer(n) and n >= 0 and not (is_list(list) or is_nil(list)), do: list, else: n),
        expected_type:
          if(is_integer(n) and n >= 0 and not (is_list(list) or is_nil(list)),
            do: :list,
            else: [:integer, 0, :*]
          )
      )

  defp cons_cell_length(list), do: cons_cell_length(list, 0)
  defp cons_cell_length([], count), do: count
  defp cons_cell_length([_ | tail], count), do: cons_cell_length(tail, count + 1)
  defp cons_cell_length(_dotted_tail, count), do: count

  def member(args) when is_list(args) do
    case args do
      [item, list | rest_opts] when is_list(list) or list == nil ->
        unless proper_list?(list || []),
          do: ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)

        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        find_member_rec(item, list || [], test_fn, key_fn)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "MEMBER requires at least two arguments")
    end
  end

  def member(item, list), do: member([item, list])

  defp find_member_rec(_item, [], _test_fn, _key_fn), do: nil

  defp find_member_rec(item, [head | tail] = list, test_fn, key_fn)
       when is_list(tail) or tail == nil do
    h_val = apply_member_key(key_fn, head)

    if test_match?(test_fn, item, h_val) do
      list
    else
      find_member_rec(item, tail || [], test_fn, key_fn)
    end
  end

  defp find_member_rec(item, [head | tail] = list, test_fn, key_fn) do
    h_val = apply_member_key(key_fn, head)

    if test_match?(test_fn, item, h_val) do
      list
    else
      ExLisp.Condition.error(:type_error, datum: tail, expected_type: :list)
    end
  end

  defp find_member_rec(_item, other, _test_fn, _key_fn) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  def member_if(args) when is_list(args) do
    case args do
      [predicate, list | rest_opts] when is_list(list) or list == nil ->
        unless proper_list?(list || []),
          do: ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)

        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)
        find_member_if_rec(predicate, list || [], key_fn, true)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "MEMBER-IF requires at least two arguments")
    end
  end

  def member_if(predicate, list), do: member_if([predicate, list])

  def member_if_not(args) when is_list(args) do
    case args do
      [predicate, list | rest_opts] when is_list(list) or list == nil ->
        unless proper_list?(list || []),
          do: ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)

        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)
        find_member_if_rec(predicate, list || [], key_fn, false)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "MEMBER-IF-NOT requires at least two arguments")
    end
  end

  def member_if_not(predicate, list), do: member_if_not([predicate, list])

  defp find_member_if_rec(_pred, [], _key_fn, _expected), do: nil

  defp find_member_if_rec(pred, [head | tail] = list, key_fn, expected)
       when is_list(tail) or tail == nil do
    h_val = if key_fn, do: invoke_fn(key_fn, [head]), else: head
    res = truthy?(invoke_fn(pred, [h_val]))

    if (res and expected) or (not res and not expected) do
      list
    else
      find_member_if_rec(pred, tail || [], key_fn, expected)
    end
  end

  defp find_member_if_rec(pred, [head | tail] = list, key_fn, expected) do
    h_val = if key_fn, do: invoke_fn(key_fn, [head]), else: head
    res = truthy?(invoke_fn(pred, [h_val]))

    if (res and expected) or (not res and not expected) do
      list
    else
      ExLisp.Condition.error(:type_error, datum: tail, expected_type: :list)
    end
  end

  defp find_member_if_rec(_pred, other, _key_fn, _expected) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  defp alist_key(entry) do
    case entry do
      [k, :., _v | _] -> k
      [k | _] -> k
      {k, _} -> k
      _ -> nil
    end
  end

  defp alist_val(entry) do
    case entry do
      [_, :., v | _] -> v
      [_ | tail] -> tail
      {_, v} -> v
      _ -> nil
    end
  end

  def acons(key, val, alist) do
    [[key | val] | if(alist in [nil, nil], do: [], else: alist)]
  end

  def acons(args) when is_list(args) do
    case args do
      [k, v, alist] -> acons(k, v, alist)
      _ -> ExLisp.Condition.error(:program_error, "ACONS requires three arguments")
    end
  end

  def acons(_),
    do: ExLisp.Condition.error(:program_error, "ACONS requires three arguments")

  def assoc(args) when is_list(args) do
    case args do
      [item, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:test, :test_not, :key])
        alist = ensure_list_arg(alist)
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            test_match?(test_fn, item, k_val)

          {_k, _v} = entry ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            test_match?(test_fn, item, k_val)

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "ASSOC requires at least two arguments"
        )
    end
  end

  def assoc(item, alist), do: assoc([item, alist])

  def assoc_if(args) when is_list(args) do
    case args do
      [predicate, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            truthy?(invoke_fn(predicate, [k_val]))

          {_k, _v} = entry ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            truthy?(invoke_fn(predicate, [k_val]))

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "ASSOC-IF requires at least two arguments")
    end
  end

  def assoc_if(predicate, alist), do: assoc_if([predicate, alist])

  def assoc_if_not(args) when is_list(args) do
    case args do
      [predicate, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            not truthy?(invoke_fn(predicate, [k_val]))

          {_k, _v} = entry ->
            k = alist_key(entry)
            k_val = if key_fn, do: invoke_fn(key_fn, [k]), else: k
            not truthy?(invoke_fn(predicate, [k_val]))

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "ASSOC-IF-NOT requires at least two arguments")
    end
  end

  def assoc_if_not(predicate, alist), do: assoc_if_not([predicate, alist])

  def rassoc(args) when is_list(args) do
    case args do
      [item, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:test, :test_not, :key])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            test_match?(test_fn, item, v_val)

          {_k, _v} = entry ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            test_match?(test_fn, item, v_val)

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "RASSOC requires at least two arguments")
    end
  end

  def rassoc(item, alist), do: rassoc([item, alist])

  def rassoc_if(args) when is_list(args) do
    case args do
      [predicate, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            truthy?(invoke_fn(predicate, [v_val]))

          {_k, _v} = entry ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            truthy?(invoke_fn(predicate, [v_val]))

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "RASSOC-IF requires at least two arguments")
    end
  end

  def rassoc_if(predicate, alist), do: rassoc_if([predicate, alist])

  def rassoc_if_not(args) when is_list(args) do
    case args do
      [predicate, alist | rest_opts] when is_list(alist) or alist == nil ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            not truthy?(invoke_fn(predicate, [v_val]))

          {_k, _v} = entry ->
            v = alist_val(entry)
            v_val = if key_fn, do: invoke_fn(key_fn, [v]), else: v
            not truthy?(invoke_fn(predicate, [v_val]))

          nil ->
            false

          other ->
            ExLisp.Condition.error(:type_error, datum: other, expected_type: :cons)
        end)

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "RASSOC-IF-NOT requires at least two arguments")
    end
  end

  def rassoc_if_not(predicate, alist), do: rassoc_if_not([predicate, alist])

  def copy_list(args) when is_list(args) do
    case args do
      [list] when is_list(list) -> copy_list_cells(list)
      [other] -> other
      _ -> ExLisp.Condition.error(:program_error, "COPY-LIST requires one argument")
    end
  end

  def copy_list(list) when is_list(list), do: copy_list_cells(list)
  def copy_list(other), do: other

  defp copy_list_cells([]), do: []
  defp copy_list_cells([head | tail]) when is_list(tail), do: [head | copy_list_cells(tail)]

  defp copy_list_cells([head | tail]),
    do: List.foldr([head], tail, fn item, copied -> [item | copied] end)

  def copy_alist(args) when is_list(args) do
    case args do
      [alist] when is_list(alist) or alist == nil -> do_copy_alist(alist || [])
      [other] -> ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
      _ -> ExLisp.Condition.error(:program_error, "COPY-ALIST requires one argument")
    end
  end

  def copy_alist(alist) when is_list(alist) or alist == nil, do: do_copy_alist(alist || [])

  def copy_alist(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

  defp do_copy_alist([head | tail]) when is_list(tail) do
    [copy_alist_entry(head) | do_copy_alist(tail)]
  end

  defp do_copy_alist([]), do: []

  defp do_copy_alist(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

  defp copy_alist_entry([k, :., v | _]), do: cons(k, [:., v])
  defp copy_alist_entry([k | v]), do: cons(k, v)
  defp copy_alist_entry({k, v}), do: fresh_term({k, v})
  defp copy_alist_entry(other), do: other

  defp fresh_term(term), do: :erlang.binary_to_term(:erlang.term_to_binary(term))

  def revappend(args) when is_list(args) do
    case args do
      [list1, list2] ->
        l1 = ensure_list_arg(list1)
        l2 = list2

        if l2 == nil or (is_list(l2) and proper_list?(l2)) do
          l2 = l2 || []
          Enum.reverse(l1) ++ l2
        else
          Enum.reduce(l1, l2, fn elem, acc -> [elem | acc] end)
        end

      _ ->
        ExLisp.Condition.error(:program_error, "REVAPPEND requires two arguments")
    end
  end

  def revappend(list1, list2), do: revappend([list1, list2])
  def nreconc(args) when is_list(args), do: revappend(args)
  def nreconc(list1, list2), do: revappend([list1, list2])

  def tree_equal(args) when is_list(args) do
    case args do
      [tree1, tree2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:test, :test_not])

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        tree_equal_rec(tree1, tree2, test_fn) |> lisp_bool()

      _ ->
        ExLisp.Condition.error(:program_error, "TREE-EQUAL requires at least two arguments")
    end
  end

  def tree_equal(tree1, tree2), do: tree_equal([tree1, tree2])

  defp tree_equal_rec(tree1, tree2, test_fn) do
    cond do
      is_list(tree1) and is_list(tree2) ->
        case {tree1, tree2} do
          {[], []} ->
            true

          {[h1, :., t1], [h2, :., t2]} ->
            tree_equal_rec(h1, h2, test_fn) and tree_equal_rec(t1, t2, test_fn)

          {[h1 | t1], [h2 | t2]} ->
            tree_equal_rec(h1, h2, test_fn) and tree_equal_rec(t1, t2, test_fn)

          _ ->
            false
        end

      not is_list(tree1) and not is_list(tree2) ->
        test_match?(test_fn, tree1, tree2)

      true ->
        false
    end
  end

  def copy_tree(args) when is_list(args) do
    case args do
      [tree] -> do_copy_tree(tree)
      _ -> ExLisp.Condition.error(:program_error, "COPY-TREE requires one argument")
    end
  end

  def copy_tree(tree), do: do_copy_tree(tree)

  defp do_copy_tree([head, :., tail]) do
    [do_copy_tree(head), :., do_copy_tree(tail)]
  end

  defp do_copy_tree([head | tail]) when not is_list(tail) do
    [do_copy_tree(head) | do_copy_tree(tail)]
  end

  defp do_copy_tree([head | tail]) do
    [do_copy_tree(head) | do_copy_tree(tail)]
  end

  defp do_copy_tree([]), do: []
  defp do_copy_tree(other), do: other

  def tailp(args) when is_list(args) do
    case args do
      [sublist, list] -> tailp(sublist, list)
      _ -> ExLisp.Condition.error(:program_error, "TAILP requires two arguments")
    end
  end

  def tailp(sublist, list) do
    do_tailp(sublist, list) |> lisp_bool()
  end

  defp do_tailp(sublist, curr) do
    cond do
      truthy?(eql(curr, sublist)) ->
        true

      curr in [nil, []] ->
        false

      is_list(curr) ->
        case curr do
          [_ | tail] -> do_tailp(sublist, tail)
        end

      true ->
        false
    end
  end

  def ldiff(args) when is_list(args) do
    case args do
      [list, sublist] when is_list(list) or list == nil ->
        ldiff(list, sublist)

      [other, _sublist] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "LDIFF requires two arguments"
        )
    end
  end

  def ldiff(list, sublist) when is_list(list) or list == nil do
    do_ldiff(list || [], sublist, [])
  end

  def ldiff(other, _sublist) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  defp do_ldiff(curr, object, acc) do
    cond do
      truthy?(eql(curr, object)) ->
        Enum.reverse(acc)

      curr in [nil, []] ->
        Enum.reverse(acc)

      is_list(curr) ->
        case curr do
          [head, :., tail] ->
            if truthy?(eql([head, :., tail], object)) do
              Enum.reverse(acc)
            else
              do_ldiff(tail, object, [head | acc])
            end

          [head | tail] when is_list(tail) ->
            do_ldiff(tail, object, [head | acc])

          [head | tail] ->
            if truthy?(eql(tail, object)) do
              Enum.reverse([head | acc])
            else
              reconstruct_improper([head | acc], tail)
            end
        end

      true ->
        reconstruct_improper(acc, curr)
    end
  end

  defp reconstruct_improper([], tail), do: tail

  defp reconstruct_improper([head | rest], tail) do
    reconstruct_improper(rest, [head | tail])
  end

  def list_length(list) when list in [nil, []], do: 0
  def list_length(list) when is_list(list), do: ExLisp.MutableCons.list_length(list)

  def list_length(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

  def adjoin(args) when is_list(args) do
    case args do
      [item, list | rest_opts] when is_list(list) or list == nil ->
        unless proper_list?(list || []) do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: :list)
        end

        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        list = list || []
        item_key = if key_fn, do: invoke_fn(key_fn, [item]), else: item

        found =
          if key_fn == nil and test_fn == :eql and eql_hashable?(item) and
               Enum.all?(list, &eql_hashable?/1) do
            MapSet.member?(MapSet.new(list), item_key)
          else
            Enum.any?(list, fn elem ->
              elem_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem
              test_match?(test_fn, item_key, elem_key)
            end)
          end

        if found do
          list
        else
          [item | list]
        end

      [_, other | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)

      _ ->
        ExLisp.Condition.error(:program_error, "ADJOIN requires at least two arguments")
    end
  end

  def adjoin(item, list), do: adjoin([item, list])

  def union(args) when is_list(args) do
    case args do
      [list1, list2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = ensure_list_arg(list1)
        l2 = ensure_list_arg(list2)

        if key_fn == nil and test_fn == :eql and Enum.all?(l1, &eql_hashable?/1) and
             Enum.all?(l2, &eql_hashable?/1) do
          l2_set = MapSet.new(l2)

          Enum.reduce(l1, l2, fn elem, acc ->
            if MapSet.member?(l2_set, elem), do: acc, else: [elem | acc]
          end)
        else
          Enum.reduce(l1, l2, fn elem, acc ->
            target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

            exists =
              Enum.any?(l2, fn x ->
                k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
                test_match?(test_fn, target_key, k_val)
              end)

            if exists, do: acc, else: [elem | acc]
          end)
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "UNION requires at least two arguments"
        )
    end
  end

  def union(list1, list2), do: union([list1, list2])
  def nunion(args) when is_list(args), do: union(args)
  def nunion(list1, list2), do: union([list1, list2])

  def intersection(args) when is_list(args) do
    case args do
      [list1, list2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = ensure_list_arg(list1)
        l2 = ensure_list_arg(list2)

        if key_fn == nil and test_fn == :eql and Enum.all?(l1, &eql_hashable?/1) and
             Enum.all?(l2, &eql_hashable?/1) do
          candidates = MapSet.new(l2)
          Enum.filter(l1, &MapSet.member?(candidates, &1))
        else
          Enum.filter(l1, fn elem ->
            target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

            Enum.any?(l2, fn x ->
              k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
              test_match?(test_fn, target_key, k_val)
            end)
          end)
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "INTERSECTION requires at least two arguments"
        )
    end
  end

  def intersection(list1, list2), do: intersection([list1, list2])
  def nintersection(args) when is_list(args), do: intersection(args)
  def nintersection(list1, list2), do: intersection([list1, list2])

  def set_difference(args) when is_list(args) do
    case args do
      [list1, list2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = ensure_list_arg(list1)
        l2 = ensure_list_arg(list2)

        if key_fn == nil and test_fn == :eql and Enum.all?(l1, &eql_hashable?/1) and
             Enum.all?(l2, &eql_hashable?/1) do
          exclusions = MapSet.new(l2)
          Enum.reject(l1, &MapSet.member?(exclusions, &1))
        else
          Enum.filter(l1, fn elem ->
            target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

            not Enum.any?(l2, fn x ->
              k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
              test_match?(test_fn, target_key, k_val)
            end)
          end)
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "SET-DIFFERENCE requires at least two arguments"
        )
    end
  end

  def set_difference(list1, list2), do: set_difference([list1, list2])
  def nset_difference(args) when is_list(args), do: set_difference(args)
  def nset_difference(list1, list2), do: set_difference([list1, list2])

  def set_exclusive_or(args) when is_list(args) do
    case args do
      [list1, list2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = ensure_list_arg(list1)
        l2 = ensure_list_arg(list2)

        if key_fn == nil and test_fn == :eql and Enum.all?(l1, &eql_hashable?/1) and
             Enum.all?(l2, &eql_hashable?/1) do
          l1_set = MapSet.new(l1)
          l2_set = MapSet.new(l2)

          Enum.reject(l1, &MapSet.member?(l2_set, &1)) ++
            Enum.reject(l2, &MapSet.member?(l1_set, &1))
        else
          diff1 =
            Enum.filter(l1, fn elem ->
              target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

              not Enum.any?(l2, fn x ->
                k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
                test_match?(test_fn, target_key, k_val)
              end)
            end)

          diff2 =
            Enum.filter(l2, fn elem ->
              target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

              not Enum.any?(l1, fn x ->
                k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
                test_match?(test_fn, k_val, target_key)
              end)
            end)

          diff1 ++ diff2
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "SET-EXCLUSIVE-OR requires at least two arguments"
        )
    end
  end

  def set_exclusive_or(list1, list2), do: set_exclusive_or([list1, list2])
  def nset_exclusive_or(args) when is_list(args), do: set_exclusive_or(args)
  def nset_exclusive_or(list1, list2), do: set_exclusive_or([list1, list2])

  def subsetp(args) when is_list(args) do
    case args do
      [list1, list2 | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = ensure_list_arg(list1)
        l2 = ensure_list_arg(list2)

        if key_fn == nil and test_fn == :eql and Enum.all?(l1, &eql_hashable?/1) and
             Enum.all?(l2, &eql_hashable?/1) do
          candidates = MapSet.new(l2)
          Enum.all?(l1, &MapSet.member?(candidates, &1))
        else
          Enum.all?(l1, fn elem ->
            target_key = if key_fn, do: invoke_fn(key_fn, [elem]), else: elem

            Enum.any?(l2, fn x ->
              k_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
              test_match?(test_fn, target_key, k_val)
            end)
          end)
        end
        |> lisp_bool()

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "SUBSETP requires at least two arguments"
        )
    end
  end

  def subsetp(list1, list2), do: subsetp([list1, list2])

  def pairlis(args) when is_list(args) do
    case args do
      [keys, values] ->
        pairlis(keys, values, [])

      [keys, values, alist] ->
        pairlis(keys, values, alist)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "PAIRLIS requires two or three arguments"
        )
    end
  end

  def pairlis(keys, values, alist) do
    k_list = ensure_list_arg(keys)
    v_list = ensure_list_arg(values)

    if length(k_list) != length(v_list) do
      raise ArgumentError, "pairlis keys and values must have the same length"
    end

    base_alist = ensure_list_arg(alist)

    Enum.zip(k_list, v_list)
    |> Enum.reverse()
    |> Enum.reduce(base_alist, fn {k, v}, acc ->
      [[k | v] | acc]
    end)
  end

  def mapcar(args) when is_list(args) do
    case args do
      [fn_val, single_list] ->
        mapcar(fn_val, single_list)

      [fn_val | lists] when lists != [] ->
        list_arrays = Enum.map(lists, &ensure_list_arg/1)
        do_mapcar_n(list_arrays, fn_val, [])

      _ ->
        ExLisp.Condition.error(:program_error, "MAPCAR requires function and a list")
    end
  end

  def mapcar(fn_val, other) do
    do_mapcar1(ensure_list_arg(other), fn_val, [])
  end

  defp do_mapcar1([], _fn_val, acc), do: :lists.reverse(acc)

  defp do_mapcar1([h | t], fn_val, acc) when is_function(fn_val, 1) do
    value = fn_val.(h) |> unwrap_mv_primary()
    do_mapcar1(t, fn_val, [value | acc])
  end

  defp do_mapcar1([h | t], fn_val, acc) do
    value = invoke_fn(fn_val, [h]) |> unwrap_mv_primary()
    do_mapcar1(t, fn_val, [value | acc])
  end

  defp do_mapcar_n(lists, fn_val, acc) do
    if Enum.any?(lists, &(&1 == [] or &1 == nil)) do
      :lists.reverse(acc)
    else
      heads = Enum.map(lists, fn [h | _] -> h end)
      tails = Enum.map(lists, fn [_ | t] -> t end)
      res = invoke_fn(fn_val, heads) |> unwrap_mv_primary()
      do_mapcar_n(tails, fn_val, [res | acc])
    end
  end

  def mapc(args) when is_list(args) do
    case args do
      [fn_val, single_list] ->
        mapc(fn_val, single_list)

      [fn_val | lists] when lists != [] ->
        list_arrays = Enum.map(lists, &ensure_list_arg/1)
        do_mapc_n(list_arrays, fn_val)
        hd(lists)

      _ ->
        ExLisp.Condition.error(:program_error, "MAPC requires function and a list")
    end
  end

  def mapc(fn_val, other) do
    lst = ensure_list_arg(other)
    do_mapc1(lst, fn_val)
    other
  end

  defp do_mapc1([], _fn_val), do: :ok

  defp do_mapc1([h | t], fn_val) when is_function(fn_val, 1) do
    fn_val.(unwrap_mv_primary(h))
    do_mapc1(t, fn_val)
  end

  defp do_mapc1([h | t], fn_val) do
    invoke_fn(fn_val, [h])
    do_mapc1(t, fn_val)
  end

  defp do_mapc_n(lists, fn_val) do
    if Enum.any?(lists, &(&1 == [] or &1 == nil)) do
      :ok
    else
      heads = Enum.map(lists, fn [h | _] -> h end)
      tails = Enum.map(lists, fn [_ | t] -> t end)
      invoke_fn(fn_val, heads)
      do_mapc_n(tails, fn_val)
    end
  end

  def mapcan(args) when is_list(args) do
    case args do
      [_fn_val | lists] when lists != [] ->
        res_lists = mapcar(args)
        append(res_lists)

      _ ->
        ExLisp.Condition.error(:program_error, "MAPCAN requires function and a list")
    end
  end

  def mapcan(fn_val, list), do: mapcan([fn_val, list])

  def maplist(args) when is_list(args) do
    case args do
      [fn_val | lists] when lists != [] ->
        list_arrays = Enum.map(lists, &ensure_list_arg/1)
        do_maplist_rec(fn_val, list_arrays, [])

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MAPLIST requires a function and at least one list"
        )
    end
  end

  def maplist(fn_val, list), do: maplist([fn_val, list])

  defp do_maplist_rec(fn_val, lists, acc) do
    if Enum.any?(lists, &(&1 == [] or &1 == nil)) do
      Enum.reverse(acc)
    else
      res = invoke_fn(fn_val, lists)
      tails = Enum.map(lists, fn [_ | t] -> t end)
      do_maplist_rec(fn_val, tails, [res | acc])
    end
  end

  def mapl(args) when is_list(args) do
    case args do
      [_fn_val | lists] when lists != [] ->
        maplist(args)
        hd(lists)

      _ ->
        ExLisp.Condition.error(:program_error, "MAPL requires a function and at least one list")
    end
  end

  def mapl(fn_val, list), do: mapl([fn_val, list])

  def mapcon(args) when is_list(args) do
    case args do
      [_fn_val | lists] when lists != [] ->
        res_lists = maplist(args)
        append(res_lists)

      _ ->
        ExLisp.Condition.error(:program_error, "MAPCON requires a function and at least one list")
    end
  end

  def mapcon(fn_val, list), do: mapcon([fn_val, list])

  defp ensure_list_arg(l) when is_list(l) do
    if proper_list?(l) do
      l
    else
      ExLisp.Condition.error(:type_error, datum: l, expected_type: :list)
    end
  end

  defp ensure_list_arg(nil), do: []

  defp ensure_list_arg(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  defp is_string_type?(type_spec) do
    norm = normalize_type_spec(type_spec)

    cond do
      norm in [:string, :simple_string, :base_string, :simple_base_string] ->
        true

      is_list(norm) and hd(norm) in [:string, :simple_string, :base_string, :simple_base_string] ->
        true

      is_list(norm) and hd(norm) in [:vector, :simple_vector, :array, :simple_array] ->
        case norm do
          [_hd, et | _] ->
            normalize_type_spec(et) in [:character, :base_char, :standard_char]

          _ ->
            false
        end

      true ->
        false
    end
  end

  defp is_bit_vector_type?(type_spec) do
    norm = normalize_type_spec(type_spec)

    cond do
      norm in [:bit_vector, :simple_bit_vector] ->
        true

      is_list(norm) and hd(norm) in [:bit_vector, :simple_bit_vector] ->
        true

      is_list(norm) and hd(norm) in [:vector, :simple_vector, :array, :simple_array] ->
        case norm do
          [_hd, et | _] ->
            normalize_type_spec(et) in [:bit, :unsigned_byte_1, [0, 1], [:integer, 0, 1]]

          _ ->
            false
        end

      true ->
        false
    end
  end

  defp list_to_string_compat(list) do
    list
    |> Enum.map(fn
      %ExLisp.Character{code: c} -> c
      c when is_integer(c) -> c
      <<c::utf8>> -> c
      c -> char_code(c)
    end)
    |> List.to_string()
    |> :binary.copy()
  end

  def coerce_list_to_type(list, type_spec) do
    norm = ExLisp.Type.expand_type(type_spec) |> normalize_type_spec()

    cond do
      norm == :sequence ->
        ExLisp.Condition.error(:type_error, datum: type_spec, expected_type: :sequence_type)

      norm in [:cons] ->
        if list == [] do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)
        else
          list
        end

      norm in [nil, :null] ->
        if list != [] do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)
        else
          []
        end

      norm == :list ->
        list

      norm in [
        :fixnum,
        :integer,
        :symbol,
        :number,
        :float,
        :ratio,
        :rational,
        :character,
        :hash_table,
        :function,
        :package,
        :boolean
      ] ->
        ExLisp.Condition.error(:type_error, datum: type_spec, expected_type: :sequence_type)

      is_list(norm) and hd(norm) == :or ->
        members = tl(norm)
        element_types = Enum.map(members, &sequence_type_element_type/1) |> Enum.uniq()

        if length(element_types) > 1 do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)
        end

        member =
          Enum.find(members, fn candidate ->
            sequence_type_accepts_length?(candidate, Kernel.length(list))
          end)

        if member do
          coerce_list_to_type(list, member)
        else
          ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)
        end

      is_list(norm) ->
        head = hd(norm)

        if head not in [
             :vector,
             :simple_vector,
             :array,
             :simple_array,
             :string,
             :simple_string,
             :base_string,
             :simple_base_string,
             :bit_vector,
             :simple_bit_vector,
             :list,
             :cons,
             :null,
             :values
           ] do
          ExLisp.Condition.error(:type_error, datum: type_spec, expected_type: :sequence_type)
        end

        fixed_size =
          case norm do
            [:vector, _et, s | _] when is_integer(s) -> s
            [:vector, s | _] when is_integer(s) -> s
            [:simple_vector, s | _] when is_integer(s) -> s
            [:bit_vector, s | _] when is_integer(s) -> s
            [:simple_bit_vector, s | _] when is_integer(s) -> s
            [:string, s | _] when is_integer(s) -> s
            [:simple_string, s | _] when is_integer(s) -> s
            [:base_string, s | _] when is_integer(s) -> s
            [:simple_base_string, s | _] when is_integer(s) -> s
            [:array, _et, [s | _] | _] when is_integer(s) -> s
            [:simple_array, _et, [s | _] | _] when is_integer(s) -> s
            _ -> nil
          end

        if fixed_size != nil and Kernel.length(list) != fixed_size do
          ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)
        end

        cond do
          head in [:list, :cons, :null] ->
            if head == :cons and list == [],
              do: ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)

            if head == :null and list != [],
              do: ExLisp.Condition.error(:type_error, datum: list, expected_type: type_spec)

            list

          is_string_type?(norm) ->
            list
            |> Enum.map(fn
              c when is_integer(c) -> c
              <<c::utf8>> -> c
              c -> char_code(c)
            end)
            |> List.to_string()
            |> :binary.copy()
            |> :binary.copy()

          is_bit_vector_type?(norm) ->
            make_array([Kernel.length(list), :initial_contents, list, :element_type, :bit])

          true ->
            elem_type =
              case norm do
                [_h, et | _] when not is_integer(et) -> normalize_type_spec(et)
                _ -> :t
              end

            make_array([Kernel.length(list), :initial_contents, list, :element_type, elem_type])
        end

      is_string_type?(norm) ->
        list
        |> Enum.map(fn
          c when is_integer(c) -> c
          <<c::utf8>> -> c
          c -> char_code(c)
        end)
        |> List.to_string()

      is_bit_vector_type?(norm) ->
        make_array([Kernel.length(list), :initial_contents, list, :element_type, :bit])

      norm in [:vector, :simple_vector] ->
        make_array([Kernel.length(list), :initial_contents, list])

      true ->
        list
    end
  end

  defp sequence_type_element_type(type_spec) do
    case normalize_type_spec(type_spec) do
      [head, element_type | _]
      when head in [:vector, :simple_vector, :array, :simple_array] ->
        element_type

      [head | _] when head in [:string, :simple_string, :base_string, :simple_base_string] ->
        :character

      [head | _] when head in [:bit_vector, :simple_bit_vector] ->
        :bit

      head when is_atom(head) ->
        head

      _ ->
        :t
    end
  end

  defp sequence_type_accepts_length?(type_spec, length) do
    norm = normalize_type_spec(type_spec)

    fixed_size =
      case norm do
        [:vector, _et, size | _] when is_integer(size) -> size
        [:vector, size | _] when is_integer(size) -> size
        [:simple_vector, size | _] when is_integer(size) -> size
        [:bit_vector, size | _] when is_integer(size) -> size
        [:simple_bit_vector, size | _] when is_integer(size) -> size
        [:string, size | _] when is_integer(size) -> size
        [:simple_string, size | _] when is_integer(size) -> size
        [:base_string, size | _] when is_integer(size) -> size
        [:simple_base_string, size | _] when is_integer(size) -> size
        [:array, _et, [size | _] | _] when is_integer(size) -> size
        [:simple_array, _et, [size | _] | _] when is_integer(size) -> size
        _ -> nil
      end

    sequence_kind =
      cond do
        norm in [
          :list,
          :vector,
          :simple_vector,
          :string,
          :simple_string,
          :base_string,
          :simple_base_string,
          :bit_vector,
          :simple_bit_vector
        ] ->
          true

        is_list(norm) and
            hd(norm) in [
              :list,
              :vector,
              :simple_vector,
              :string,
              :simple_string,
              :base_string,
              :simple_base_string,
              :bit_vector,
              :simple_bit_vector,
              :array,
              :simple_array
            ] ->
          true

        true ->
          false
      end

    sequence_kind and (is_nil(fixed_size) or fixed_size == length)
  end

  def seq_to_list(seq) do
    cond do
      seq in [nil, [], false] ->
        []

      is_list(seq) ->
        if proper_list?(seq) do
          seq
        else
          ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
        end

      is_binary(seq) ->
        for <<c::utf8 <- seq>>, do: ExLisp.Character.new(c)

      match?({:array, _dims, _tid}, seq) ->
        {:array, dims, tid} = seq

        {dims, fill_pointer, element_type} =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, meta}] ->
              {
                Map.get(meta, :dimensions, dims),
                Map.get(meta, :fill_pointer),
                Map.get(meta, :element_type, :t)
              }

            _ ->
              {dims, nil, :t}
          end

        actual_len =
          case fill_pointer do
            fp when is_integer(fp) ->
              fp

            _ ->
              case dims do
                [] -> 1
                [dim] -> dim
                _ -> Enum.reduce(dims, 1, &Kernel.*/2)
              end
          end

        if actual_len <= 0 do
          []
        else
          for i <- 0..(actual_len - 1), do: row_major_aref_with_type(seq, i, element_type)
        end

      true ->
        ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
    end
  end

  def make_list(args) when is_list(args) do
    case args do
      [size | rest] when is_integer(size) and size >= 0 ->
        opts = parse_lisp_keywords(rest, [:initial_element])
        initial_element = Keyword.get(opts, :initial_element, nil)
        if size == 0, do: [], else: List.duplicate(initial_element, size)

      [size] when is_integer(size) and size >= 0 ->
        if size == 0, do: [], else: List.duplicate(nil, size)

      [size] ->
        ExLisp.Condition.error(:type_error, datum: size, expected_type: [:integer, 0])

      _ ->
        ExLisp.Condition.error(:program_error, "MAKE-LIST requires a non-negative integer size")
    end
  end

  def make_list(size) when is_integer(size) and size >= 0, do: make_list([size])

  def make_list(size),
    do: ExLisp.Condition.error(:type_error, datum: size, expected_type: [:integer, 0])

  def make_sequence(args) when is_list(args) do
    case args do
      [result_type, size, single_elem]
      when is_integer(size) and size >= 0 and
             single_elem not in [
               :initial_element,
               :_cl_initial_element_,
               :"initial-element",
               :":initial-element"
             ] ->
        make_sequence([result_type, size, :initial_element, single_elem])

      [result_type, size | rest] when is_integer(size) and size >= 0 ->
        opts = parse_lisp_keywords(rest, [:initial_element])
        has_init = Keyword.has_key?(opts, :initial_element)
        init_elem = Keyword.get(opts, :initial_element, nil)

        norm = normalize_type_spec(result_type)

        if norm == :sequence do
          ExLisp.Condition.error(
            :type_error,
            datum: result_type,
            expected_type: :sequence_type
          )
        end

        if norm in [
             :fixnum,
             :integer,
             :symbol,
             :number,
             :float,
             :ratio,
             :rational,
             :character,
             :hash_table,
             :function,
             :package,
             :boolean
           ] do
          ExLisp.Condition.error(
            :type_error,
            datum: result_type,
            expected_type: :sequence_type
          )
        end

        if is_list(norm) do
          head = hd(norm)

          if head not in [
               :vector,
               :simple_vector,
               :array,
               :simple_array,
               :string,
               :simple_string,
               :base_string,
               :simple_base_string,
               :bit_vector,
               :simple_bit_vector,
               :list,
               :cons,
               :null,
               :values
             ] do
            ExLisp.Condition.error(
              :type_error,
              datum: result_type,
              expected_type: :sequence_type
            )
          end

          fixed_size =
            case norm do
              [:vector, _et, s | _] when is_integer(s) -> s
              [:vector, s | _] when is_integer(s) -> s
              [:simple_vector, s | _] when is_integer(s) -> s
              [:bit_vector, s | _] when is_integer(s) -> s
              [:simple_bit_vector, s | _] when is_integer(s) -> s
              [:string, s | _] when is_integer(s) -> s
              [:simple_string, s | _] when is_integer(s) -> s
              [:base_string, s | _] when is_integer(s) -> s
              [:simple_base_string, s | _] when is_integer(s) -> s
              [:array, _et, [s | _] | _] when is_integer(s) -> s
              [:simple_array, _et, [s | _] | _] when is_integer(s) -> s
              _ -> nil
            end

          if fixed_size != nil and size != fixed_size do
            ExLisp.Condition.error(
              :type_error,
              datum: size,
              expected_type: result_type
            )
          end
        end

        cond do
          norm in [:cons] ->
            if size == 0 do
              ExLisp.Condition.error(:type_error, datum: size, expected_type: result_type)
            else
              List.duplicate(init_elem, size)
            end

          norm in [nil, :null] ->
            if size > 0 do
              ExLisp.Condition.error(:type_error, datum: size, expected_type: result_type)
            else
              []
            end

          norm == :list or (is_list(norm) and hd(norm) in [:list, :cons, :null]) ->
            if size == 0, do: [], else: List.duplicate(init_elem, size)

          is_string_type?(norm) ->
            ch =
              cond do
                has_init and is_integer(init_elem) ->
                  init_elem

                has_init and is_binary(init_elem) and Kernel.byte_size(init_elem) > 0 ->
                  :binary.first(init_elem)

                has_init and characterp(init_elem) == :t ->
                  char_code(init_elem)

                true ->
                  0
              end

            if size == 0, do: "", else: List.duplicate(ch, size) |> List.to_string()

          is_bit_vector_type?(norm) ->
            val = if has_init, do: init_elem, else: 0
            make_array([size, :initial_element, val, :element_type, :bit])

          true ->
            elem_type =
              case norm do
                [_h, et | _] when not is_integer(et) -> normalize_type_spec(et)
                _ -> :t
              end

            if has_init do
              make_array([size, :initial_element, init_elem, :element_type, elem_type])
            else
              make_array([size, :element_type, elem_type])
            end
        end

      [result_type, size] when is_integer(size) and size >= 0 ->
        make_sequence([result_type, size])

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MAKE-SEQUENCE requires a result type and non-negative integer size"
        )
    end
  end

  def make_sequence(type, size), do: make_sequence([type, size])
  def make_sequence(type, size, init), do: make_sequence([type, size, :initial_element, init])

  def concatenate(args) when is_list(args) do
    case args do
      [result_type | seqs] ->
        all_elements =
          seqs
          |> Enum.reduce([], fn seq, acc ->
            Enum.reduce(seq_to_list(seq), acc, fn element, reversed -> [element | reversed] end)
          end)
          |> Enum.reverse()

        coerce_list_to_type(all_elements, result_type)

      _ ->
        ExLisp.Condition.error(:program_error, "CONCATENATE requires a result type")
    end
  end

  def concatenate(result_type), do: coerce_list_to_type([], result_type)

  def concatenate(result_type, seqs) when is_list(seqs) do
    concatenate([result_type | seqs])
  end

  def map(args) when is_list(args) do
    case args do
      [result_type, fn_arg | seqs] when seqs != [] ->
        lists = Enum.map(seqs, &seq_to_list/1)
        results = do_map_zip(lists, fn_arg, [])
        norm = normalize_type_spec(result_type)

        if norm in [nil, :null] do
          nil
        else
          coerce_list_to_type(results, result_type)
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MAP requires result-type, function, and at least one sequence"
        )
    end
  end

  def map(result_type, fn_arg, seq1), do: map([result_type, fn_arg, seq1])
  def map(result_type, fn_arg, seq1, seq2), do: map([result_type, fn_arg, seq1, seq2])

  defp do_map_zip(lists, fn_arg, acc) do
    if Enum.any?(lists, &(&1 == [])) do
      Enum.reverse(acc)
    else
      heads = Enum.map(lists, &hd/1)
      tails = Enum.map(lists, &tl/1)
      res = invoke_fn(fn_arg, heads)
      do_map_zip(tails, fn_arg, [res | acc])
    end
  end

  def map_into(args) when is_list(args) do
    case args do
      [res_seq, fn_arg | sequences] ->
        unless ExLisp.Type.typep(res_seq, :sequence) do
          ExLisp.Condition.error(:type_error, datum: res_seq, expected_type: :sequence)
        end

        res_len =
          case res_seq do
            {:array, dims, _} -> hd(dims)
            bin when is_binary(bin) -> String.length(bin)
            other -> length(other)
          end

        seq_lists = Enum.map(sequences, &seq_to_list/1)

        max_count =
          if seq_lists == [] do
            res_len
          else
            Enum.min([res_len | Enum.map(seq_lists, &Kernel.length/1)])
          end

        new_elements =
          if max_count == 0 do
            []
          else
            if seq_lists == [] do
              for _ <- 1..max_count, do: invoke_fn(fn_arg, [])
            else
              do_map_into_elements(seq_lists, fn_arg, max_count, [])
            end
          end

        cond do
          match?({:array, [_], _}, res_seq) ->
            {:array, [_], tid} = res_seq

            Enum.with_index(new_elements)
            |> Enum.each(fn {val, idx} -> :ets.insert(tid, {idx, val}) end)

            case :ets.lookup(tid, :__meta__) do
              [{:__meta__, %{fill_pointer: fp} = meta}] when is_integer(fp) ->
                :ets.insert(tid, {:__meta__, %{meta | fill_pointer: Kernel.length(new_elements)}})

              _ ->
                :ok
            end

            res_seq

          is_list(res_seq) ->
            result = new_elements ++ Enum.drop(res_seq, Kernel.length(new_elements))
            ExLisp.MutableCons.replace(res_seq, result)

          is_binary(res_seq) ->
            result =
              list_to_string_compat(
                new_elements ++
                  Enum.drop(String.to_charlist(res_seq), Kernel.length(new_elements))
              )

            ExLisp.MutableString.replace(res_seq, result)

          true ->
            res_seq
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MAP-INTO requires a result sequence and function"
        )
    end
  end

  def map_into(res_seq, fn_arg), do: map_into([res_seq, fn_arg])
  def map_into(res_seq, fn_arg, s1), do: map_into([res_seq, fn_arg, s1])

  defp do_map_into_elements(_seq_lists, _fn_arg, 0, acc), do: Enum.reverse(acc)

  defp do_map_into_elements(seq_lists, fn_arg, count, acc) do
    if Enum.any?(seq_lists, &(&1 == [])) do
      Enum.reverse(acc)
    else
      args = Enum.map(seq_lists, &hd/1)
      tails = Enum.map(seq_lists, &tl/1)
      res = invoke_fn(fn_arg, args)
      do_map_into_elements(tails, fn_arg, count - 1, [res | acc])
    end
  end

  defp check_start_end!(start_idx, end_idx, total_len) do
    if not is_integer(start_idx) or start_idx < 0 or start_idx > total_len do
      ExLisp.Condition.error(:type_error,
        datum: start_idx,
        expected_type: [:integer, 0, total_len]
      )
    end

    if end_idx != nil and
         (not is_integer(end_idx) or end_idx < 0 or end_idx > total_len or end_idx < start_idx) do
      ExLisp.Condition.error(:type_error,
        datum: end_idx,
        expected_type: [:integer, start_idx, total_len]
      )
    end
  end

  defp sequence_bounds(opts, total_len, start_key, end_key) do
    start_idx = Keyword.get(opts, start_key, 0)
    end_option = Keyword.get(opts, end_key, nil)
    end_idx = if is_integer(end_option), do: end_option, else: total_len
    check_start_end!(start_idx, end_option, total_len)
    {start_idx, end_idx}
  end

  def search(args) when is_list(args) do
    case args do
      [seq1, seq2 | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [
            :from_end,
            :test,
            :test_not,
            :key,
            :start1,
            :start2,
            :end1,
            :end2
          ])

        key_fn = Keyword.get(opts, :key, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        binary_fast_path? =
          key_fn == nil and test_fn == :eql and ascii_binary?(seq1) and ascii_binary?(seq2)

        {first, second, len1, len2} =
          if binary_fast_path? do
            {seq1, seq2, Kernel.byte_size(seq1), Kernel.byte_size(seq2)}
          else
            first = seq_to_list(seq1)
            second = seq_to_list(seq2)
            {first, second, Kernel.length(first), Kernel.length(second)}
          end

        {start1, end1} = sequence_bounds(opts, len1, :start1, :end1)
        {start2, end2} = sequence_bounds(opts, len2, :start2, :end2)

        if binary_fast_path? do
          binary_search(first, second, start1, end1, start2, end2, from_end)
        else
          sub1 = Enum.slice(first, start1, max(0, end1 - start1))
          sub2 = Enum.slice(second, start2, max(0, end2 - start2))
          sub1_len = Kernel.length(sub1)
          sub2_len = Kernel.length(sub2)

          if sub1_len == 0 do
            if from_end, do: end2, else: start2
          else
            max_start = sub2_len - sub1_len

            if max_start < 0 do
              nil
            else
              do_search(sub1, sub2, sub1_len, max_start, start2, from_end, key_fn, test_fn)
            end
          end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "SEARCH requires two sequences")
    end
  end

  def search(seq1, seq2), do: search([seq1, seq2])

  defp binary_search(pattern, target, start1, end1, start2, end2, from_end)
       when is_binary(pattern) and is_binary(target) do
    pattern_length = end1 - start1
    target_length = end2 - start2

    if pattern_length > target_length do
      nil
    else
      pattern_part = :erlang.binary_part(pattern, start1, pattern_length)
      target_part = :erlang.binary_part(target, start2, target_length)

      cond do
        pattern_length == 0 ->
          if from_end, do: end2, else: start2

        from_end ->
          reversed_pattern = reverse_binary(pattern_part)
          reversed_target = reverse_binary(target_part)

          case :binary.match(reversed_target, reversed_pattern) do
            {index, _length} -> start2 + target_length - index - pattern_length
            :nomatch -> nil
          end

        true ->
          case :binary.match(target_part, pattern_part) do
            {index, _length} -> start2 + index
            :nomatch -> nil
          end
      end
    end
  end

  defp reverse_binary(binary),
    do: binary |> :binary.bin_to_list() |> Enum.reverse() |> :erlang.list_to_binary()

  defp ascii_binary?(binary) when :erlang.byte_size(binary) >= 4096,
    do: :re.run(binary, "[^\\x00-\\x7F]", capture: :none) == :nomatch

  defp ascii_binary?(<<>>), do: true
  defp ascii_binary?(<<byte, rest::binary>>) when byte < 128, do: ascii_binary?(rest)
  defp ascii_binary?(_binary), do: false

  defp prefix_match?([], _l2, _key_fn, _test_fn), do: true
  defp prefix_match?(_l1, [], _key_fn, _test_fn), do: false

  defp prefix_match?([h1 | t1], [h2 | t2], key_fn, test_fn) do
    k1 = apply_key(key_fn, h1)
    k2 = apply_key(key_fn, h2)

    if test_match?(test_fn, k1, k2) do
      prefix_match?(t1, t2, key_fn, test_fn)
    else
      false
    end
  end

  defp do_search(sub1, sub2, sub1_len, max_start, start2, from_end, key_fn, test_fn) do
    if from_end do
      do_search_from_end(sub1, sub2, sub1_len, 0, max_start, start2, key_fn, test_fn, nil)
    else
      do_search_forward(sub1, sub2, sub1_len, 0, max_start, start2, key_fn, test_fn)
    end
  end

  defp do_search_forward(_sub1, _sub2, _sub1_len, curr_idx, max_start, _start2, _key_fn, _test_fn)
       when curr_idx > max_start,
       do: nil

  defp do_search_forward(
         sub1,
         [_h2 | t2] = sub2,
         sub1_len,
         curr_idx,
         max_start,
         start2,
         key_fn,
         test_fn
       ) do
    if prefix_match?(sub1, sub2, key_fn, test_fn) do
      start2 + curr_idx
    else
      do_search_forward(sub1, t2, sub1_len, curr_idx + 1, max_start, start2, key_fn, test_fn)
    end
  end

  defp do_search_from_end(
         _sub1,
         _sub2,
         _sub1_len,
         curr_idx,
         max_start,
         start2,
         _key_fn,
         _test_fn,
         last_match
       )
       when curr_idx > max_start do
    if last_match != nil, do: start2 + last_match, else: nil
  end

  defp do_search_from_end(
         sub1,
         [_h2 | t2] = sub2,
         sub1_len,
         curr_idx,
         max_start,
         start2,
         key_fn,
         test_fn,
         last_match
       ) do
    new_match =
      if prefix_match?(sub1, sub2, key_fn, test_fn) do
        curr_idx
      else
        last_match
      end

    do_search_from_end(
      sub1,
      t2,
      sub1_len,
      curr_idx + 1,
      max_start,
      start2,
      key_fn,
      test_fn,
      new_match
    )
  end

  def mismatch(args) when is_list(args) do
    case args do
      [seq1, seq2 | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [
            :from_end,
            :test,
            :test_not,
            :key,
            :start1,
            :start2,
            :end1,
            :end2
          ])

        key_fn = Keyword.get(opts, :key, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        l1 = seq_to_list(seq1)
        l2 = seq_to_list(seq2)
        len1 = Kernel.length(l1)
        len2 = Kernel.length(l2)

        {start1, end1} = sequence_bounds(opts, len1, :start1, :end1)
        {start2, end2} = sequence_bounds(opts, len2, :start2, :end2)

        sub1 = Enum.slice(l1, start1, max(0, end1 - start1))
        sub2 = Enum.slice(l2, start2, max(0, end2 - start2))

        if from_end do
          rev1 = Enum.reverse(sub1)
          rev2 = Enum.reverse(sub2)

          match_count = do_mismatch_from_end_count(rev1, rev2, key_fn, test_fn, 0)

          if match_count == length(sub1) and match_count == length(sub2) do
            nil
          else
            end1 - match_count
          end
        else
          do_mismatch_forward(sub1, sub2, start1, key_fn, test_fn)
        end

      _ ->
        ExLisp.Condition.error(:program_error, "MISMATCH requires two sequences")
    end
  end

  def mismatch(seq1, seq2), do: mismatch([seq1, seq2])

  defp do_mismatch_from_end_count([h1 | t1], [h2 | t2], key_fn, test_fn, count) do
    k1 = apply_key(key_fn, h1)
    k2 = apply_key(key_fn, h2)

    if test_match?(test_fn, k1, k2) do
      do_mismatch_from_end_count(t1, t2, key_fn, test_fn, count + 1)
    else
      count
    end
  end

  defp do_mismatch_from_end_count(_l1, _l2, _key_fn, _test_fn, count), do: count

  defp do_mismatch_forward([], [], _pos1, _key_fn, _test_fn), do: nil
  defp do_mismatch_forward([], _l2, pos1, _key_fn, _test_fn), do: pos1
  defp do_mismatch_forward(_l1, [], pos1, _key_fn, _test_fn), do: pos1

  defp do_mismatch_forward([h1 | t1], [h2 | t2], pos1, key_fn, test_fn) do
    k1 = apply_key(key_fn, h1)
    k2 = apply_key(key_fn, h2)

    if test_match?(test_fn, k1, k2) do
      do_mismatch_forward(t1, t2, pos1 + 1, key_fn, test_fn)
    else
      pos1
    end
  end

  def reduce(args) when is_list(args) do
    case args do
      [fn_val, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :from_end, :start, :end, :initial_value])
        key_fn = Keyword.get(opts, :key, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))
        has_init = Keyword.has_key?(opts, :initial_value)
        init_val = Keyword.get(opts, :initial_value, nil)

        list = seq_to_list(seq)
        len = Kernel.length(list)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)
        end_idx = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub = Enum.slice(list, start_idx, max(0, end_idx - start_idx))

        case {sub, has_init} do
          {[], true} ->
            init_val

          {[], false} ->
            invoke_fn(fn_val, [])

          {[single], false} ->
            apply_key(key_fn, single)

          {items, true} ->
            if from_end do
              Enum.reduce(Enum.reverse(items), init_val, fn elem, acc ->
                k = apply_key(key_fn, elem)
                invoke_fn(fn_val, [k, acc])
              end)
            else
              Enum.reduce(items, init_val, fn elem, acc ->
                k = apply_key(key_fn, elem)
                invoke_fn(fn_val, [acc, k])
              end)
            end

          {items, false} ->
            if from_end do
              [last_elem | rev_rest] = Enum.reverse(items)
              last_k = apply_key(key_fn, last_elem)

              Enum.reduce(rev_rest, last_k, fn elem, acc ->
                k = apply_key(key_fn, elem)
                invoke_fn(fn_val, [k, acc])
              end)
            else
              [first | rest] = items
              first_k = apply_key(key_fn, first)

              Enum.reduce(rest, first_k, fn elem, acc ->
                k = apply_key(key_fn, elem)
                invoke_fn(fn_val, [acc, k])
              end)
            end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "REDUCE requires function and sequence")
    end
  end

  def reduce(fn_val, seq), do: reduce([fn_val, seq])
  def reduce(fn_val, seq, initial_val), do: reduce([fn_val, seq, :initial_value, initial_val])

  def subseq(args) when is_list(args) do
    case args do
      [seq, start_idx] ->
        do_subseq(seq, start_idx, nil)

      [seq, start_idx, end_idx] ->
        do_subseq(seq, start_idx, end_idx)

      _ ->
        ExLisp.Condition.error(:program_error, "SUBSEQ requires sequence and bounding indexes")
    end
  end

  defp do_subseq(seq, start_idx, end_opt) do
    list = seq_to_list(seq)
    len = Kernel.length(list)
    end_idx = if is_integer(end_opt), do: end_opt, else: len
    check_start_end!(start_idx, end_opt, len)

    sub_items = Enum.slice(list, start_idx, max(0, end_idx - start_idx))

    cond do
      is_binary(seq) ->
        list_to_string_compat(sub_items)

      is_list(seq) ->
        sub_items

      match?({:array, [_], _}, seq) ->
        {:array, [_], tid} = seq

        elem_type =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, meta}] -> Map.get(meta, :element_type, :t)
            _ -> :t
          end

        make_array([
          Kernel.length(sub_items),
          :initial_contents,
          sub_items,
          :element_type,
          elem_type
        ])

      true ->
        sub_items
    end
  end

  def subseq(seq, start_idx), do: subseq([seq, start_idx])
  def subseq(seq, start_idx, end_idx), do: subseq([seq, start_idx, end_idx])

  defp do_remove_elements(seq, match_fn, opts) do
    list = seq_to_list(seq)
    len = Kernel.length(list)
    start_idx = Keyword.get(opts, :start, 0) || 0
    end_opt = Keyword.get(opts, :end, nil)
    end_idx = if is_integer(end_opt), do: end_opt, else: len
    check_start_end!(start_idx, end_opt, len)
    from_end = truthy?(Keyword.get(opts, :from_end, nil))

    count_limit =
      case Keyword.get(opts, :count, nil) do
        nil -> nil
        n when is_integer(n) and n < 0 -> 0
        n when is_integer(n) -> n
        other -> raise ArgumentError, "count must be an integer: #{inspect(other)}"
      end

    indexed = Enum.with_index(list)
    {prefix, middle_and_suffix} = Enum.split(indexed, start_idx)
    {middle, suffix} = Enum.split(middle_and_suffix, max(0, end_idx - start_idx))

    target_items = if from_end, do: Enum.reverse(middle), else: middle

    {kept_items_rev, _removed_count} =
      Enum.reduce(target_items, {[], 0}, fn {elem, orig_idx}, {acc, cnt} ->
        if (count_limit == nil or cnt < count_limit) and match_fn.(elem) do
          {acc, cnt + 1}
        else
          {[{elem, orig_idx} | acc], cnt}
        end
      end)

    kept_middle = if from_end, do: kept_items_rev, else: Enum.reverse(kept_items_rev)
    final_indexed = prefix ++ kept_middle ++ suffix
    res_list = Enum.map(final_indexed, &elem(&1, 0))

    cond do
      is_binary(seq) ->
        list_to_string_compat(res_list)

      is_list(seq) ->
        res_list

      match?({:array, [_], _}, seq) ->
        {:array, [_], tid} = seq

        elem_type =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, meta}] -> Map.get(meta, :element_type, :t)
            _ -> :t
          end

        make_array([
          Kernel.length(res_list),
          :initial_contents,
          res_list,
          :element_type,
          elem_type
        ])

      true ->
        res_list
    end
  end

  def remove(args) when is_list(args) do
    case args do
      [item, seq | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [
            :test,
            :test_not,
            :key,
            :start,
            :end,
            :from_end,
            :count
          ])

        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          test_match?(test_fn, item, k)
        end

        do_remove_elements(seq, match_fn, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "SUBSTITUTE requires newitem, olditem, and sequence"
        )
    end
  end

  defp put_array_displacement(tid, target, offset) do
    :ets.insert(tid, {:__displaced__, target, offset})
    :erlang.put({:lisp_array_displacement, tid}, {target, offset})
  end

  defp get_array_displacement(tid) do
    case :erlang.get({:lisp_array_displacement, tid}) do
      {target, offset} ->
        {target, offset}

      :undefined ->
        case :ets.lookup(tid, :__displaced__) do
          [{:__displaced__, target, offset}] -> {target, offset}
          _ -> nil
        end
    end
  end

  defp normalize_array_value(tid, value) when is_integer(value) do
    element_type =
      case :ets.lookup(tid, :__meta__) do
        [{:__meta__, %{element_type: type}}] -> type
        _ -> :t
      end

    normalize_array_value_for_type(value, element_type)
  end

  defp normalize_array_value(_tid, value), do: value

  defp normalize_array_value_for_type(value, element_type) do
    if element_type in [
         :character,
         :base_char,
         :standard_char,
         :extended_char,
         :"base-char",
         :"standard-char",
         :"extended-char"
       ],
       do: ExLisp.Character.new(value),
       else: value
  end

  def remove(item, seq), do: remove([item, seq])

  defp register_destructive_result([_predicate, seq | _], result) do
    cond do
      is_list(seq) and is_list(result) ->
        ExLisp.MutableCons.replace(seq, result)

      is_binary(seq) and is_binary(result) ->
        ExLisp.MutableString.replace(seq, result)

      true ->
        result
    end
  end

  def delete(args) when is_list(args) do
    result = remove(args)
    register_destructive_result(args, result)
  end

  def delete(item, seq), do: delete([item, seq])

  def remove_if(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end, :count])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          truthy?(invoke_fn(predicate, [k]))
        end

        do_remove_elements(seq, match_fn, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "SUBSTITUTE-IF-NOT requires newitem, predicate, and sequence"
        )
    end
  end

  def remove_if(predicate, seq), do: remove_if([predicate, seq])

  def delete_if(args) when is_list(args) do
    result = remove_if(args)
    register_destructive_result(args, result)
  end

  def delete_if(predicate, seq), do: delete_if([predicate, seq])

  def remove_if_not(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end, :count])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          not truthy?(invoke_fn(predicate, [k]))
        end

        do_remove_elements(seq, match_fn, opts)

      _ ->
        []
    end
  end

  def remove_if_not(predicate, seq), do: remove_if_not([predicate, seq])

  def delete_if_not(args) when is_list(args) do
    result = remove_if_not(args)
    register_destructive_result(args, result)
  end

  def delete_if_not(predicate, seq), do: delete_if_not([predicate, seq])

  defp do_substitute_elements(newitem, seq, match_fn, opts) do
    list = seq_to_list(seq)
    len = Kernel.length(list)
    start_idx = Keyword.get(opts, :start, 0) || 0
    end_opt = Keyword.get(opts, :end, nil)
    end_idx = if is_integer(end_opt), do: end_opt, else: len
    check_start_end!(start_idx, end_opt, len)
    from_end = truthy?(Keyword.get(opts, :from_end, nil))

    count_limit =
      case Keyword.get(opts, :count, nil) do
        nil -> nil
        n when is_integer(n) and n < 0 -> 0
        n when is_integer(n) -> n
        other -> raise ArgumentError, "count must be an integer: #{inspect(other)}"
      end

    indexed = Enum.with_index(list)
    {prefix, middle_and_suffix} = Enum.split(indexed, start_idx)
    {middle, suffix} = Enum.split(middle_and_suffix, max(0, end_idx - start_idx))

    target_items = if from_end, do: Enum.reverse(middle), else: middle

    {substituted_rev, _sub_count} =
      Enum.reduce(target_items, {[], 0}, fn {elem, orig_idx}, {acc, cnt} ->
        if (count_limit == nil or cnt < count_limit) and match_fn.(elem) do
          {[{newitem, orig_idx} | acc], cnt + 1}
        else
          {[{elem, orig_idx} | acc], cnt}
        end
      end)

    sub_middle = if from_end, do: substituted_rev, else: Enum.reverse(substituted_rev)
    final_indexed = prefix ++ sub_middle ++ suffix
    res_list = Enum.map(final_indexed, &elem(&1, 0))

    cond do
      is_binary(seq) ->
        list_to_string_compat(res_list)

      is_list(seq) ->
        res_list

      match?({:array, [_], _}, seq) ->
        {:array, [_], tid} = seq

        elem_type =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, meta}] -> Map.get(meta, :element_type, :t)
            _ -> :t
          end

        make_array([
          Kernel.length(res_list),
          :initial_contents,
          res_list,
          :element_type,
          elem_type
        ])

      true ->
        res_list
    end
  end

  def substitute(args) when is_list(args) do
    case args do
      [newitem, olditem, seq | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [
            :test,
            :test_not,
            :key,
            :start,
            :end,
            :from_end,
            :count
          ])

        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          test_match?(test_fn, olditem, k)
        end

        do_substitute_elements(newitem, seq, match_fn, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "SUBSTITUTE requires newitem, olditem, and sequence"
        )
    end
  end

  def substitute(newitem, olditem, seq), do: substitute([newitem, olditem, seq])

  def nsubstitute(args) when is_list(args) do
    result = substitute(args)
    destructive_sequence_result(args, 2, result)
  end

  def nsubstitute(newitem, olditem, seq), do: nsubstitute([newitem, olditem, seq])

  def substitute_if(args) when is_list(args) do
    case args do
      [newitem, predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end, :count])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          truthy?(invoke_fn(predicate, [k]))
        end

        do_substitute_elements(newitem, seq, match_fn, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "SUBSTITUTE-IF requires newitem, predicate, and sequence"
        )
    end
  end

  def substitute_if(newitem, predicate, seq), do: substitute_if([newitem, predicate, seq])

  def nsubstitute_if(args) when is_list(args) do
    result = substitute_if(args)
    destructive_sequence_result(args, 2, result)
  end

  def nsubstitute_if(newitem, predicate, seq), do: nsubstitute_if([newitem, predicate, seq])

  def substitute_if_not(args) when is_list(args) do
    case args do
      [newitem, predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end, :count])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn elem ->
          k = apply_key(key_fn, elem)
          not truthy?(invoke_fn(predicate, [k]))
        end

        do_substitute_elements(newitem, seq, match_fn, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "SUBSTITUTE-IF-NOT requires newitem, predicate, and sequence"
        )
    end
  end

  def substitute_if_not(newitem, predicate, seq), do: substitute_if_not([newitem, predicate, seq])

  def nsubstitute_if_not(args) when is_list(args) do
    result = substitute_if_not(args)
    destructive_sequence_result(args, 2, result)
  end

  def nsubstitute_if_not(newitem, predicate, seq),
    do: nsubstitute_if_not([newitem, predicate, seq])

  defp destructive_sequence_result(args, sequence_index, result) do
    sequence = Enum.at(args, sequence_index)

    cond do
      is_list(sequence) ->
        ExLisp.MutableCons.replace(sequence, result)

      match?({:array, [_], _}, sequence) ->
        result
        |> seq_to_list()
        |> Enum.with_index()
        |> Enum.each(fn {value, index} -> set_aref(sequence, index, value) end)

        sequence

      true ->
        result
    end
  end

  def remove_duplicates(args) when is_list(args) do
    case args do
      [seq | rest] ->
        opts = parse_lisp_keywords(rest, [:test, :test_not, :key, :from_end, :start, :end])
        key_fn = Keyword.get(opts, :key, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        list = seq_to_list(seq)
        len = Kernel.length(list)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)
        end_idx = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        indexed = Enum.with_index(list)
        {prefix, middle_and_suffix} = Enum.split(indexed, start_idx)
        {middle, suffix} = Enum.split(middle_and_suffix, max(0, end_idx - start_idx))

        do_filter_dups = fn items ->
          Enum.reduce(items, [], fn {elem, orig_idx}, acc ->
            k_val = apply_key(key_fn, elem)

            exists =
              Enum.any?(acc, fn {_, _, k} ->
                test_match?(test_fn, k_val, k)
              end)

            if exists, do: acc, else: [{elem, orig_idx, k_val} | acc]
          end)
          |> Enum.reverse()
        end

        kept_middle =
          if from_end do
            do_filter_dups.(middle)
          else
            Enum.reverse(middle) |> do_filter_dups.() |> Enum.reverse()
          end

        final_indexed = prefix ++ kept_middle ++ suffix
        res_list = Enum.map(final_indexed, &elem(&1, 0))

        cond do
          is_binary(seq) ->
            list_to_string_compat(res_list)

          is_list(seq) ->
            res_list

          match?({:array, [_], _}, seq) ->
            {:array, [_], tid} = seq

            elem_type =
              case :ets.lookup(tid, :__meta__) do
                [{:__meta__, meta}] -> Map.get(meta, :element_type, :t)
                _ -> :t
              end

            make_array([
              Kernel.length(res_list),
              :initial_contents,
              res_list,
              :element_type,
              elem_type
            ])

          true ->
            res_list
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "REMOVE-DUPLICATES requires a sequence"
        )
    end
  end

  def remove_duplicates(seq), do: remove_duplicates([seq])
  def delete_duplicates(args), do: remove_duplicates(args)

  def find(args) when is_list(args) do
    case args do
      [item, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:test, :test_not, :key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        list = seq_to_list(seq)
        total_len = Kernel.length(list)
        end_opt = Keyword.get(opts, :end, nil)
        actual_end = if is_integer(end_opt), do: end_opt, else: total_len
        check_start_end!(start_idx, end_opt, total_len)

        sub = Enum.slice(list, start_idx, max(actual_end - start_idx, 0))
        target_list = if from_end, do: Enum.reverse(sub), else: sub

        Enum.find(target_list, nil, fn elem ->
          k_val = apply_key(key_fn, elem)
          test_match?(test_fn, item, k_val)
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "POSITION requires item and sequence")
    end
  end

  def find(item, seq), do: find([item, seq])

  def find_if(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        list = seq_to_list(seq)
        total_len = Kernel.length(list)
        end_opt = Keyword.get(opts, :end, nil)
        actual_end = if is_integer(end_opt), do: end_opt, else: total_len
        check_start_end!(start_idx, end_opt, total_len)

        sub = Enum.slice(list, start_idx, max(actual_end - start_idx, 0))
        target_list = if from_end, do: Enum.reverse(sub), else: sub

        Enum.find(target_list, nil, fn elem ->
          k_val = apply_key(key_fn, elem)
          truthy?(invoke_fn(predicate, [k_val]))
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "FIND-IF requires predicate and sequence")
    end
  end

  def find_if(predicate, seq), do: find_if([predicate, seq])

  def find_if_not(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        list = seq_to_list(seq)
        total_len = Kernel.length(list)
        end_opt = Keyword.get(opts, :end, nil)
        actual_end = if is_integer(end_opt), do: end_opt, else: total_len
        check_start_end!(start_idx, end_opt, total_len)

        sub = Enum.slice(list, start_idx, max(actual_end - start_idx, 0))
        target_list = if from_end, do: Enum.reverse(sub), else: sub

        Enum.find(target_list, nil, fn elem ->
          k_val = apply_key(key_fn, elem)
          not truthy?(invoke_fn(predicate, [k_val]))
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "FIND-IF-NOT requires predicate and sequence")
    end
  end

  def find_if_not(predicate, seq), do: find_if_not([predicate, seq])

  def position(args) when is_list(args) do
    case args do
      [item, seq | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [:test, :test_not, :key, :start, :end, :from_end])

        do_position(item, seq, opts)

      _ ->
        ExLisp.Condition.error(:program_error, "POSITION requires item and sequence")
    end
  end

  def position(item, seq), do: do_position(item, seq, [])

  defp do_position(item, seq, opts) do
    list = seq_to_list(seq)
    start_idx = Keyword.get(opts, :start, 0) || 0
    total_len = Kernel.length(list)
    end_opt = Keyword.get(opts, :end, nil)
    end_idx = if is_integer(end_opt), do: end_opt, else: total_len
    check_start_end!(start_idx, end_opt, total_len)
    key_fn = Keyword.get(opts, :key, nil)
    from_end = truthy?(Keyword.get(opts, :from_end, nil))

    test_fn =
      cond do
        Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
        Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
        true -> :eql
      end

    actual_end = min(end_idx, total_len)
    sub = Enum.slice(list, start_idx, max(actual_end - start_idx, 0))

    match_fn = fn elem ->
      k_val = apply_key(key_fn, elem)
      test_match?(test_fn, item, k_val)
    end

    if from_end do
      case Enum.reverse(sub) |> Enum.find_index(match_fn) do
        nil -> nil
        rev_idx -> actual_end - 1 - rev_idx
      end
    else
      case Enum.find_index(sub, match_fn) do
        nil -> nil
        idx -> start_idx + idx
      end
    end
  end

  def position_if(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        list = seq_to_list(seq)
        len = Kernel.length(list)
        eff_end = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub_list =
          if start_idx >= len or eff_end <= start_idx do
            []
          else
            Enum.slice(list, start_idx, max(0, eff_end - start_idx))
          end

        match_fn = fn x ->
          elem_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
          truthy?(invoke_fn(predicate, [elem_val]))
        end

        if from_end do
          sub_len = Kernel.length(sub_list)

          case Enum.reverse(sub_list) |> Enum.find_index(match_fn) do
            nil -> nil
            rev_idx -> start_idx + (sub_len - 1 - rev_idx)
          end
        else
          case Enum.find_index(sub_list, match_fn) do
            nil -> nil
            idx -> start_idx + idx
          end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "POSITION requires item and sequence")
    end
  end

  def position_if(predicate, seq), do: position_if([predicate, seq])

  def position_if_not(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)
        from_end = truthy?(Keyword.get(opts, :from_end, nil))

        list = seq_to_list(seq)
        len = Kernel.length(list)
        eff_end = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub_list =
          if start_idx >= len or eff_end <= start_idx do
            []
          else
            Enum.slice(list, start_idx, max(0, eff_end - start_idx))
          end

        match_fn = fn x ->
          elem_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
          not truthy?(invoke_fn(predicate, [elem_val]))
        end

        if from_end do
          sub_len = Kernel.length(sub_list)

          case Enum.reverse(sub_list) |> Enum.find_index(match_fn) do
            nil -> nil
            rev_idx -> start_idx + (sub_len - 1 - rev_idx)
          end
        else
          case Enum.find_index(sub_list, match_fn) do
            nil -> nil
            idx -> start_idx + idx
          end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "POSITION-IF-NOT requires predicate and sequence")
    end
  end

  def position_if_not(predicate, seq), do: position_if_not([predicate, seq])

  def count(args) when is_list(args) do
    case args do
      [item, seq | rest_opts] ->
        opts =
          parse_lisp_keywords(rest_opts, [:test, :test_not, :key, :start, :end, :from_end])

        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        list = seq_to_list(seq)
        len = Kernel.length(list)
        end_opt = Keyword.get(opts, :end, nil)
        end_idx = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub =
          if start_idx >= len or end_idx <= start_idx do
            []
          else
            Enum.slice(list, start_idx, max(0, end_idx - start_idx))
          end

        sub = if truthy?(Keyword.get(opts, :from_end, nil)), do: Enum.reverse(sub), else: sub

        Enum.count(sub, fn elem ->
          k_val = apply_key(key_fn, elem)
          test_match?(test_fn, item, k_val)
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "COUNT requires item and sequence")
    end
  end

  def count(item, seq), do: count([item, seq])

  def count_if(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)

        list = seq_to_list(seq)
        len = Kernel.length(list)
        eff_end = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub_list =
          if start_idx >= len or eff_end <= start_idx do
            []
          else
            Enum.slice(list, start_idx, max(0, eff_end - start_idx))
          end

        sub_list =
          if truthy?(Keyword.get(opts, :from_end, nil)),
            do: Enum.reverse(sub_list),
            else: sub_list

        Enum.count(sub_list, fn x ->
          elem_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
          truthy?(invoke_fn(predicate, [elem_val]))
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "COUNT-IF requires predicate and sequence")
    end
  end

  def count_if(predicate, seq), do: count_if([predicate, seq])

  def count_if_not(args) when is_list(args) do
    case args do
      [predicate, seq | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :start, :end, :from_end])
        key_fn = Keyword.get(opts, :key, nil)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_opt = Keyword.get(opts, :end, nil)

        list = seq_to_list(seq)
        len = Kernel.length(list)
        eff_end = if is_integer(end_opt), do: end_opt, else: len
        check_start_end!(start_idx, end_opt, len)

        sub_list =
          if start_idx >= len or eff_end <= start_idx do
            []
          else
            Enum.slice(list, start_idx, max(0, eff_end - start_idx))
          end

        sub_list =
          if truthy?(Keyword.get(opts, :from_end, nil)),
            do: Enum.reverse(sub_list),
            else: sub_list

        Enum.count(sub_list, fn x ->
          elem_val = if key_fn, do: invoke_fn(key_fn, [x]), else: x
          not truthy?(invoke_fn(predicate, [elem_val]))
        end)

      _ ->
        ExLisp.Condition.error(:program_error, "COUNT-IF-NOT requires predicate and sequence")
    end
  end

  def count_if_not(predicate, seq), do: count_if_not([predicate, seq])

  def every(args) when is_list(args) do
    case args do
      [predicate | sequences] when sequences != [] ->
        unless function_designator?(predicate) do
          ExLisp.Condition.error(:type_error, datum: predicate, expected_type: :function)
        end

        seq_lists = Enum.map(sequences, &seq_to_list/1)
        do_every_lists(predicate, seq_lists)

      _ ->
        ExLisp.Condition.error(:program_error, "EVERY requires at least two arguments")
    end
  end

  defp do_every_lists(predicate, seq_lists) do
    if Enum.any?(seq_lists, &(&1 == [] or &1 == nil)) do
      :t
    else
      args = Enum.map(seq_lists, &hd/1)
      tails = Enum.map(seq_lists, &tl/1)

      if truthy?(invoke_fn(predicate, args)) do
        do_every_lists(predicate, tails)
      else
        nil
      end
    end
  end

  def every(predicate, seq), do: every([predicate, seq])
  def every(predicate, s1, s2), do: every([predicate, s1, s2])

  def some(args) when is_list(args) do
    case args do
      [predicate | sequences] when sequences != [] ->
        unless function_designator?(predicate) do
          ExLisp.Condition.error(:type_error, datum: predicate, expected_type: :function)
        end

        seq_lists = Enum.map(sequences, &seq_to_list/1)
        do_some_lists(predicate, seq_lists)

      _ ->
        ExLisp.Condition.error(:program_error, "SOME requires at least two arguments")
    end
  end

  defp do_some_lists(predicate, seq_lists) do
    if Enum.any?(seq_lists, &(&1 == [] or &1 == nil)) do
      nil
    else
      args = Enum.map(seq_lists, &hd/1)
      tails = Enum.map(seq_lists, &tl/1)
      res = invoke_fn(predicate, args)

      if truthy?(res) do
        res
      else
        do_some_lists(predicate, tails)
      end
    end
  end

  def some(predicate, seq), do: some([predicate, seq])
  def some(predicate, s1, s2), do: some([predicate, s1, s2])

  def notany(args) when is_list(args) do
    case some(args) do
      nil -> :t
      _ -> nil
    end
  end

  def notany(predicate, seq), do: notany([predicate, seq])
  def notany(predicate, s1, s2), do: notany([predicate, s1, s2])

  def notevery(args) when is_list(args) do
    case every(args) do
      :t -> nil
      _ -> :t
    end
  end

  def notevery(predicate, seq), do: notevery([predicate, seq])
  def notevery(predicate, s1, s2), do: notevery([predicate, s1, s2])

  def fill(args) when is_list(args) do
    case args do
      [seq, item | rest] ->
        opts = parse_lisp_keywords(rest, [:start, :end])
        list = seq_to_list(seq)
        total_len = Kernel.length(list)
        start_idx = Keyword.get(opts, :start, 0)
        end_opt = Keyword.get(opts, :end, nil)
        end_idx = if is_integer(end_opt), do: end_opt, else: total_len
        check_start_end!(start_idx, end_opt, total_len)

        res =
          list
          |> Enum.with_index()
          |> Enum.map(fn {val, i} ->
            if i >= start_idx and i < end_idx, do: item, else: val
          end)

        cond do
          is_binary(seq) ->
            ExLisp.MutableString.replace(seq, list_to_string_compat(res))

          is_list(seq) ->
            ExLisp.MutableCons.replace(seq, res)

          match?({:array, [_], _}, seq) ->
            {:array, [_], tid} = seq
            res |> Enum.with_index() |> Enum.each(fn {v, i} -> :ets.insert(tid, {i, v}) end)
            seq

          true ->
            res
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "FILL requires a sequence and an item"
        )
    end
  end

  def fill(seq, item), do: fill([seq, item])

  def replace(args) when is_list(args) do
    case args do
      [seq1, seq2 | rest] ->
        opts = parse_lisp_keywords(rest, [:start1, :end1, :start2, :end2])
        l1 = seq_to_list(seq1)
        total1 = Kernel.length(l1)
        {start1, end1} = sequence_bounds(opts, total1, :start1, :end1)

        l2 = seq_to_list(seq2)
        total2 = Kernel.length(l2)
        {start2, end2} = sequence_bounds(opts, total2, :start2, :end2)

        count = min(max(end1 - start1, 0), max(end2 - start2, 0))
        replacement_items = Enum.slice(l2, start2, count)

        prefix = Enum.take(l1, start1)
        suffix = Enum.drop(l1, start1 + count)
        res = prefix ++ replacement_items ++ suffix

        cond do
          is_binary(seq1) ->
            ExLisp.MutableString.replace(seq1, list_to_string_compat(res))

          is_list(seq1) ->
            ExLisp.MutableCons.replace(seq1, res)

          match?({:array, [_], _}, seq1) ->
            {:array, [_], tid} = seq1
            res |> Enum.with_index() |> Enum.each(fn {v, i} -> :ets.insert(tid, {i, v}) end)
            seq1

          true ->
            res
        end

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "REPLACE requires two sequences"
        )
    end
  end

  def replace(seq1, seq2), do: replace([seq1, seq2])

  def merge(args) when is_list(args) do
    case args do
      [result_type, seq1, seq2, predicate | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)
        l1 = seq_to_list(seq1)
        l2 = seq_to_list(seq2)
        merged = do_merge(l1, l2, predicate, key_fn, [])
        coerce_list_to_type(merged, result_type)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MERGE requires result-type, two sequences, and predicate"
        )
    end
  end

  def merge(result_type, seq1, seq2, predicate), do: merge([result_type, seq1, seq2, predicate])

  defp do_merge([], l2, _predicate, _key_fn, acc), do: Enum.reverse(acc) ++ l2
  defp do_merge(l1, [], _predicate, _key_fn, acc), do: Enum.reverse(acc) ++ l1

  defp do_merge([h1 | t1] = l1, [h2 | t2] = l2, predicate, key_fn, acc) do
    k1 = apply_key(key_fn, h1)
    k2 = apply_key(key_fn, h2)

    if truthy?(invoke_fn(predicate, [k2, k1])) do
      do_merge(l1, t2, predicate, key_fn, [h2 | acc])
    else
      do_merge(t1, l2, predicate, key_fn, [h1 | acc])
    end
  end

  def sort(args) when is_list(args) do
    case args do
      [seq, predicate | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)
        list = seq_to_list(seq)

        sorted =
          list
          |> Enum.with_index()
          |> Enum.sort(fn {a, i}, {b, j} ->
            ka = apply_key(key_fn, a)
            kb = apply_key(key_fn, b)

            cond do
              truthy?(invoke_fn(predicate, [ka, kb])) -> true
              truthy?(invoke_fn(predicate, [kb, ka])) -> false
              true -> i <= j
            end
          end)
          |> Enum.map(fn {val, _idx} -> val end)

        cond do
          match?({:array, [_], _}, seq) ->
            {:array, [_], tid} = seq

            Enum.with_index(sorted)
            |> Enum.each(fn {val, idx} -> :ets.insert(tid, {idx, val}) end)

            seq

          is_binary(seq) ->
            sorted
            |> list_to_string_compat()
            |> then(&ExLisp.MutableString.replace(seq, &1))

          true ->
            sorted
        end

      _ ->
        ExLisp.Condition.error(:program_error, "SORT requires sequence and predicate")
    end
  end

  def sort(seq, predicate), do: sort([seq, predicate])
  def stable_sort(args) when is_list(args), do: sort(args)
  def stable_sort(seq, predicate), do: sort([seq, predicate])

  def copy_seq(seq) do
    cond do
      seq in [nil, []] ->
        []

      is_list(seq) ->
        unless proper_list?(seq) do
          ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
        end

        copy_list_cells(seq)

      is_binary(seq) ->
        stable_binary_copy(seq)

      match?({:array, _, _}, seq) ->
        list = seq_to_list(seq)
        {:array, _, tid} = seq

        raw_elem_type =
          case :ets.lookup(tid, :__meta__) do
            [{:__meta__, %{element_type: et}}] -> et
            _ -> :t
          end

        make_array([Kernel.length(list), :initial_contents, list, :element_type, raw_elem_type])

      true ->
        ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
    end
  end

  def compile(args) when is_list(args) do
    case args do
      [n, definition | _] when n in [nil, []] ->
        compiled_fun = compile_definition_to_beam(definition)
        values(compiled_fun, nil, nil)

      [name, definition | _] ->
        compiled_res = compile_definition_to_beam(definition, name)
        sym_name = normalize_sym_prop(name)

        if is_function(compiled_res) or is_struct(compiled_res, ExLisp.Closure) do
          ExLisp.Env.put_fun(sym_name, compiled_res)
        end

        values(name, nil, nil)

      [name] ->
        sym_name = normalize_sym_prop(name)

        case ExLisp.Env.get_fun_ast(sym_name) do
          nil ->
            case ExLisp.Env.get_fun(sym_name) do
              %ExLisp.Closure{ast: ast} when ast != nil ->
                compiled_res = compile_ast_to_beam(ast, sym_name)

                if is_function(compiled_res) or is_struct(compiled_res, ExLisp.Closure) do
                  ExLisp.Env.put_fun(sym_name, compiled_res)
                end

              _ ->
                :ok
            end

          ast ->
            compiled_res = compile_ast_to_beam(ast, sym_name)

            if is_function(compiled_res) or is_struct(compiled_res, ExLisp.Closure) do
              ExLisp.Env.put_fun(sym_name, compiled_res)
            end
        end

        values(name, nil, nil)

      _ ->
        nil
    end
  end

  def compile(name), do: compile([name])
  def compile(name, definition), do: compile([name, definition])

  defp compile_definition_to_beam(definition, name \\ nil) do
    case definition do
      %ExLisp.Closure{ast: ast} when ast != nil ->
        compile_ast_to_beam(ast, name)

      _ ->
        ast = ExLisp.Macro.lisp_data_to_ast(definition)
        compile_ast_to_beam(ast, name)
    end
  end

  defp compile_ast_to_beam(ast, name) do
    target_ast =
      if name != nil and match?({:list, _, [{:id, _, ["lambda"]} | _]}, ast) do
        {:list, _, [_ | lambda_rest]} = ast
        name_str = Atom.to_string(normalize_sym_prop(name))
        {:list, 1, [{:id, 1, ["defun"]}, {:id, 1, [name_str]} | lambda_rest]}
      else
        ast
      end

    try do
      LispBeam.compile_and_eval_asts([target_ast])
    rescue
      _ ->
        LispBeam.evaluate_ast(target_ast)
    end
  end

  def compiled_function_p(args) when is_list(args) do
    case args do
      [first | _] -> compiled_function_p(first)
      _ -> nil
    end
  end

  def compiled_function_p(val) do
    if ExLisp.Type.typep(val, :compiled_function), do: :t, else: nil
  end

  defp subst_tree(tree, match_fn, new_val) do
    if match_fn.(tree) do
      new_val
    else
      case tree do
        [car, :., cdr] ->
          new_car = subst_tree(car, match_fn, new_val)
          new_cdr = subst_tree(cdr, match_fn, new_val)
          if new_cdr == nil or new_cdr == [], do: [new_car], else: [new_car, :., new_cdr]

        [car | cdr] when not is_list(cdr) ->
          new_car = subst_tree(car, match_fn, new_val)
          new_cdr = subst_tree(cdr, match_fn, new_val)
          [new_car | new_cdr]

        [car | cdr] ->
          new_car = subst_tree(car, match_fn, new_val)
          new_cdr = subst_tree(cdr, match_fn, new_val)
          [new_car | new_cdr]

        other ->
          other
      end
    end
  end

  defp invoke_subst_predicate(predicate, node) do
    invoke =
      fn -> {:ok, truthy?(invoke_fn(predicate, [node]))} end

    if is_list(node) do
      ExLisp.Condition.run_handler_case(
        invoke,
        [{:type_error, fn _condition -> :type_error end}]
      )
    else
      invoke.()
    end
  end

  def subst(args) when is_list(args) do
    case args do
      [new_val, old_val, tree | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        match_fn = fn node ->
          node_key = if key_fn, do: invoke_fn(key_fn, [node]), else: node
          test_match?(test_fn, old_val, node_key)
        end

        subst_tree(tree, match_fn, new_val)

      _ ->
        ExLisp.Condition.error(:program_error, "SUBST requires new, old, and tree")
    end
  end

  def subst(new_val, old_val, tree), do: subst([new_val, old_val, tree])
  def nsubst(args) when is_list(args), do: subst(args)
  def nsubst(new_val, old_val, tree), do: subst([new_val, old_val, tree])

  def subst_if(args) when is_list(args) do
    case args do
      [new_val, predicate, tree | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn node ->
          node_key = if key_fn, do: invoke_fn(key_fn, [node]), else: node

          case invoke_subst_predicate(predicate, node_key) do
            {:ok, result} -> result
            :type_error -> false
          end
        end

        subst_tree(tree, match_fn, new_val)

      _ ->
        ExLisp.Condition.error(:program_error, "SUBST-IF requires new, predicate, and tree")
    end
  end

  def subst_if(new_val, predicate, tree), do: subst_if([new_val, predicate, tree])
  def nsubst_if(args) when is_list(args), do: subst_if(args)
  def nsubst_if(new_val, predicate, tree), do: subst_if([new_val, predicate, tree])

  def subst_if_not(args) when is_list(args) do
    case args do
      [new_val, predicate, tree | rest_opts] ->
        opts = parse_lisp_keywords(rest_opts, [:key])
        key_fn = Keyword.get(opts, :key, nil)

        match_fn = fn node ->
          node_key = if key_fn, do: invoke_fn(key_fn, [node]), else: node

          case invoke_subst_predicate(predicate, node_key) do
            {:ok, result} -> not result
            :type_error -> false
          end
        end

        subst_tree(tree, match_fn, new_val)

      _ ->
        ExLisp.Condition.error(:program_error, "SUBST-IF-NOT requires new, predicate, and tree")
    end
  end

  def subst_if_not(new_val, predicate, tree), do: subst_if_not([new_val, predicate, tree])
  def nsubst_if_not(args) when is_list(args), do: subst_if_not(args)
  def nsubst_if_not(new_val, predicate, tree), do: subst_if_not([new_val, predicate, tree])

  defp sublis_tree(tree, alist, test_fn, key_fn) do
    tree_key = if key_fn, do: invoke_fn(key_fn, [tree]), else: tree

    match =
      if is_list(alist) do
        Enum.find(alist, fn
          entry when is_list(entry) and entry != [] ->
            k = alist_key(entry)
            test_match?(test_fn, tree_key, k)

          {k, _v} ->
            test_match?(test_fn, tree_key, k)

          _ ->
            false
        end)
      else
        nil
      end

    if match != nil do
      alist_val(match)
    else
      case tree do
        [car, :., cdr] ->
          new_car = sublis_tree(car, alist, test_fn, key_fn)
          new_cdr = sublis_tree(cdr, alist, test_fn, key_fn)
          if new_cdr == nil or new_cdr == [], do: [new_car], else: [new_car, :., new_cdr]

        [car | cdr] when not is_list(cdr) ->
          new_car = sublis_tree(car, alist, test_fn, key_fn)
          new_cdr = sublis_tree(cdr, alist, test_fn, key_fn)
          [new_car | new_cdr]

        [car | cdr] ->
          new_car = sublis_tree(car, alist, test_fn, key_fn)
          new_cdr = sublis_tree(cdr, alist, test_fn, key_fn)
          [new_car | new_cdr]

        other ->
          other
      end
    end
  end

  def sublis(args) when is_list(args) do
    case args do
      [alist, tree | rest_opts] ->
        alist = ensure_list_arg(alist)
        opts = parse_lisp_keywords(rest_opts, [:key, :test, :test_not])
        key_fn = Keyword.get(opts, :key, nil)

        test_fn =
          cond do
            Keyword.has_key?(opts, :test_not) -> {:test_not, Keyword.get(opts, :test_not)}
            Keyword.has_key?(opts, :test) -> Keyword.get(opts, :test)
            true -> :eql
          end

        sublis_tree(tree, alist, test_fn, key_fn)

      _ ->
        ExLisp.Condition.error(:program_error, "SUBLIS requires alist and tree")
    end
  end

  def sublis(alist, tree), do: sublis([alist, tree])
  def nsublis(args) when is_list(args), do: sublis(args)
  def nsublis(alist, tree), do: sublis([alist, tree])

  # --- String & character functions ---

  def string_designator_to_string(val) do
    cond do
      is_binary(val) ->
        val

      is_atom(val) ->
        case val do
          nil -> "NIL"
          :t -> "T"
          _ -> symbol_name(val)
        end

      match?({:__keyword__, _}, val) ->
        val |> elem(1) |> symbol_name()

      match?(%ExLisp.Symbol{}, val) ->
        symbol_name(val)

      match?(%ExLisp.Character{}, val) ->
        to_string(val)

      match?({:array, [_len], _tid}, val) ->
        to_string_val(val)

      true ->
        ExLisp.Condition.error(:type_error, [
          :datum,
          val,
          :expected_type,
          :string_designator,
          :format_control,
          "Not a string designator: ~S",
          :format_arguments,
          [val]
        ])
    end
  end

  defp run_string_compare(chars1, chars2, i1, comparison, case_fold) do
    case {chars1, chars2} do
      {[], []} ->
        if comparison in [:=, :<=, :>=] do
          if comparison == :=, do: :t, else: i1
        else
          nil
        end

      {[], _} ->
        if comparison in [:"/=", :<, :<=] do
          i1
        else
          nil
        end

      {_, []} ->
        if comparison in [:"/=", :>, :>=] do
          i1
        else
          nil
        end

      {[c1 | t1], [c2 | t2]} ->
        code1 = raw_char_code(c1)
        code2 = raw_char_code(c2)
        u1 = if case_fold, do: raw_char_code(char_upcase(as_character(c1))), else: code1
        u2 = if case_fold, do: raw_char_code(char_upcase(as_character(c2))), else: code2

        if u1 == u2 do
          run_string_compare(t1, t2, i1 + 1, comparison, case_fold)
        else
          mismatch? =
            case comparison do
              := -> false
              :"/=" -> true
              :< -> u1 < u2
              :<= -> u1 <= u2
              :> -> u1 > u2
              :>= -> u1 >= u2
            end

          if mismatch? do
            if comparison == :=, do: :t, else: i1
          else
            nil
          end
        end
    end
  end

  defp do_string_compare(args, comparison, case_fold) do
    case args do
      [s1, s2 | rest] ->
        str1 = string_designator_to_string(s1)
        str2 = string_designator_to_string(s2)
        opts = parse_lisp_keywords(rest, [:start1, :end1, :start2, :end2])

        chars1 = String.to_charlist(str1)
        chars2 = String.to_charlist(str2)
        len1 = length(chars1)
        len2 = length(chars2)

        start1 = Keyword.get(opts, :start1, 0) || 0
        end1 = Keyword.get(opts, :end1, len1) || len1
        start2 = Keyword.get(opts, :start2, 0) || 0
        end2 = Keyword.get(opts, :end2, len2) || len2
        check_start_end!(start1, end1, len1)
        check_start_end!(start2, end2, len2)

        sub_chars1 = Enum.slice(chars1, start1, max(0, end1 - start1))
        sub_chars2 = Enum.slice(chars2, start2, max(0, end2 - start2))

        run_string_compare(sub_chars1, sub_chars2, start1, comparison, case_fold)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "String comparison requires at least two string arguments"
        )
    end
  end

  def string_eq(args) when is_list(args), do: do_string_compare(args, :=, false)
  def string_eq(s1, s2), do: do_string_compare([s1, s2], :=, false)

  def string_neq(args) when is_list(args), do: do_string_compare(args, :"/=", false)
  def string_neq(s1, s2), do: do_string_compare([s1, s2], :"/=", false)

  def string_lt(args) when is_list(args), do: do_string_compare(args, :<, false)
  def string_lt(s1, s2), do: do_string_compare([s1, s2], :<, false)

  def string_lte(args) when is_list(args), do: do_string_compare(args, :<=, false)
  def string_lte(s1, s2), do: do_string_compare([s1, s2], :<=, false)

  def string_gt(args) when is_list(args), do: do_string_compare(args, :>, false)
  def string_gt(s1, s2), do: do_string_compare([s1, s2], :>, false)

  def string_gte(args) when is_list(args), do: do_string_compare(args, :>=, false)
  def string_gte(s1, s2), do: do_string_compare([s1, s2], :>=, false)

  def string_equal(args) when is_list(args), do: do_string_compare(args, :=, true)
  def string_equal(s1, s2), do: do_string_compare([s1, s2], :=, true)

  def string_not_equal(args) when is_list(args), do: do_string_compare(args, :"/=", true)
  def string_not_equal(s1, s2), do: do_string_compare([s1, s2], :"/=", true)

  def string_lessp(args) when is_list(args), do: do_string_compare(args, :<, true)
  def string_lessp(s1, s2), do: do_string_compare([s1, s2], :<, true)

  def string_greaterp(args) when is_list(args), do: do_string_compare(args, :>, true)
  def string_greaterp(s1, s2), do: do_string_compare([s1, s2], :>, true)

  def string_not_greaterp(args) when is_list(args), do: do_string_compare(args, :<=, true)
  def string_not_greaterp(s1, s2), do: do_string_compare([s1, s2], :<=, true)

  def string_not_lessp(args) when is_list(args), do: do_string_compare(args, :>=, true)
  def string_not_lessp(s1, s2), do: do_string_compare([s1, s2], :>=, true)

  defp alphanumeric_code?(c) do
    (c >= ?a and c <= ?z) or (c >= ?A and c <= ?Z) or (c >= ?0 and c <= ?9)
  end

  def string_upcase(args) when is_list(args) do
    case args do
      [s | rest] ->
        str = string_designator_to_string(s)
        opts = parse_lisp_keywords(rest, [:start, :end])
        chars = String.to_charlist(str)
        len = length(chars)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        transformed =
          chars
          |> Enum.with_index()
          |> Enum.map(fn {c, idx} ->
            if idx >= start_idx and idx < end_idx do
              raw_char_code(char_upcase(as_character(c)))
            else
              c
            end
          end)

        List.to_string(transformed)

      _ ->
        ExLisp.Condition.error(:program_error, "STRING-UPCASE requires at least one argument")
    end
  end

  def string_upcase(s), do: string_upcase([s])

  def string_downcase(args) when is_list(args) do
    case args do
      [s | rest] ->
        str = string_designator_to_string(s)
        opts = parse_lisp_keywords(rest, [:start, :end])
        chars = String.to_charlist(str)
        len = length(chars)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        transformed =
          chars
          |> Enum.with_index()
          |> Enum.map(fn {c, idx} ->
            if idx >= start_idx and idx < end_idx do
              raw_char_code(char_downcase(as_character(c)))
            else
              c
            end
          end)

        List.to_string(transformed)

      _ ->
        ExLisp.Condition.error(:program_error, "STRING-DOWNCASE requires at least one argument")
    end
  end

  def string_downcase(s), do: string_downcase([s])

  def string_capitalize(args) when is_list(args) do
    case args do
      [s | rest] ->
        str = string_designator_to_string(s)
        opts = parse_lisp_keywords(rest, [:start, :end])
        chars = String.to_charlist(str)
        len = length(chars)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        {transformed, _in_word} =
          Enum.reduce(Enum.with_index(chars), {[], false}, fn {c, idx}, {acc, in_word} ->
            if idx >= start_idx and idx < end_idx do
              if alphanumeric_code?(c) do
                if in_word do
                  {[raw_char_code(char_downcase(as_character(c))) | acc], true}
                else
                  {[raw_char_code(char_upcase(as_character(c))) | acc], true}
                end
              else
                {[c | acc], false}
              end
            else
              {[c | acc], in_word}
            end
          end)

        transformed |> Enum.reverse() |> List.to_string()

      _ ->
        ExLisp.Condition.error(:program_error, "STRING-CAPITALIZE requires at least one argument")
    end
  end

  def string_capitalize(s), do: string_capitalize([s])

  def nstring_upcase(args) when is_list(args) do
    case args do
      [{:array, _, _tid} = arr | rest] ->
        opts = parse_lisp_keywords(rest, [:start, :end])
        len = length(arr)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        for i <- start_idx..(end_idx - 1)//1 do
          c = aref([arr, i])

          if is_integer(c) or match?(%ExLisp.Character{}, c),
            do: set_aref(arr, i, char_upcase(as_character(c)))
        end

        arr

      [s | _] when is_binary(s) ->
        transformed = string_upcase(args)
        ExLisp.MutableString.replace(s, transformed)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "NSTRING-UPCASE requires a string"
        )
    end
  end

  def nstring_upcase(s), do: nstring_upcase([s])

  def nstring_downcase(args) when is_list(args) do
    case args do
      [{:array, _, _tid} = arr | rest] ->
        opts = parse_lisp_keywords(rest, [:start, :end])
        len = length(arr)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        for i <- start_idx..(end_idx - 1)//1 do
          c = aref([arr, i])

          if is_integer(c) or match?(%ExLisp.Character{}, c),
            do: set_aref(arr, i, char_downcase(as_character(c)))
        end

        arr

      [s | _] when is_binary(s) ->
        transformed = string_downcase(args)
        ExLisp.MutableString.replace(s, transformed)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "NSTRING-DOWNCASE requires a string"
        )
    end
  end

  def nstring_downcase(s), do: nstring_downcase([s])

  def nstring_capitalize(args) when is_list(args) do
    case args do
      [{:array, _, _tid} = arr | rest] ->
        opts = parse_lisp_keywords(rest, [:start, :end])
        len = length(arr)
        start_idx = Keyword.get(opts, :start, 0) || 0
        end_idx = Keyword.get(opts, :end, len) || len
        check_start_end!(start_idx, end_idx, len)

        if start_idx < end_idx do
          Enum.reduce(start_idx..(end_idx - 1)//1, false, fn i, in_w ->
            c = aref([arr, i])

            if (is_integer(c) or match?(%ExLisp.Character{}, c)) and
                 alphanumeric_code?(raw_char_code(c)) do
              if in_w do
                set_aref(arr, i, char_downcase(as_character(c)))
                true
              else
                set_aref(arr, i, char_upcase(as_character(c)))
                true
              end
            else
              false
            end
          end)
        end

        arr

      [s | _] when is_binary(s) ->
        transformed = string_capitalize(args)
        ExLisp.MutableString.replace(s, transformed)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "NSTRING-CAPITALIZE requires a string"
        )
    end
  end

  def nstring_capitalize(s), do: nstring_capitalize([s])

  defp char_bag_to_set(bag) do
    codes =
      cond do
        is_binary(bag) ->
          String.to_charlist(bag)

        match?({:array, _, _}, bag) ->
          len = length(bag)
          for i <- 0..(len - 1)//1, do: aref([bag, i]) |> char_code()

        is_list(bag) ->
          Enum.map(bag, &char_code/1)

        is_tuple(bag) ->
          bag |> Tuple.to_list() |> Enum.map(&char_code/1)

        true ->
          []
      end

    MapSet.new(codes)
  end

  def string_trim(args) when is_list(args) do
    case args do
      [bag, s] -> string_trim(bag, s)
      _ -> ExLisp.Condition.error(:program_error, "STRING-TRIM requires two arguments")
    end
  end

  def string_trim(bag, s) do
    set = char_bag_to_set(bag)
    chars = String.to_charlist(string_designator_to_string(s))

    trimmed_leading = Enum.drop_while(chars, &MapSet.member?(set, &1))

    trimmed_all =
      trimmed_leading
      |> Enum.reverse()
      |> Enum.drop_while(&MapSet.member?(set, &1))
      |> Enum.reverse()

    List.to_string(trimmed_all)
  end

  def string_left_trim(args) when is_list(args) do
    case args do
      [bag, s] -> string_left_trim(bag, s)
      _ -> ExLisp.Condition.error(:program_error, "STRING-LEFT-TRIM requires two arguments")
    end
  end

  def string_left_trim(bag, s) do
    set = char_bag_to_set(bag)
    chars = String.to_charlist(string_designator_to_string(s))
    trimmed = Enum.drop_while(chars, &MapSet.member?(set, &1))
    List.to_string(trimmed)
  end

  def string_right_trim(args) when is_list(args) do
    case args do
      [bag, s] -> string_right_trim(bag, s)
      _ -> ExLisp.Condition.error(:program_error, "STRING-RIGHT-TRIM requires two arguments")
    end
  end

  def string_right_trim(bag, s) do
    set = char_bag_to_set(bag)
    chars = String.to_charlist(string_designator_to_string(s))

    trimmed =
      chars |> Enum.reverse() |> Enum.drop_while(&MapSet.member?(set, &1)) |> Enum.reverse()

    List.to_string(trimmed)
  end

  def string(x) do
    if stringp(x) == :t, do: x, else: string_designator_to_string(x)
  end

  def to_string_val(val) when is_binary(val), do: val
  def to_string_val({:__keyword__, value}), do: symbol_name(value)
  def to_string_val(%ExLisp.Symbol{} = sym), do: symbol_name(sym)
  def to_string_val(%ExLisp.Character{code: code}), do: List.to_string([code])
  def to_string_val(val) when is_atom(val), do: symbol_name(val)

  def to_string_val(val) when is_integer(val) and val >= 0 and val <= 0x10FFFF,
    do: List.to_string([val])

  def to_string_val({:array, [len], tid} = arr) when is_integer(len) do
    meta =
      case :ets.lookup(tid, :__meta__) do
        [{:__meta__, m}] -> m
        _ -> %{}
      end

    actual_len =
      case meta do
        %{fill_pointer: fp} when is_integer(fp) -> fp
        %{dimensions: [current_len | _]} -> current_len
        _ -> len
      end

    if actual_len <= 0 do
      ""
    else
      try do
        0..(actual_len - 1)//1
        |> Enum.map(fn idx ->
          val = aref([arr, idx])

          cond do
            match?(%ExLisp.Character{}, val) -> val.code
            is_integer(val) and val >= 0 and val <= 0x10FFFF -> val
            is_binary(val) and Kernel.byte_size(val) > 0 -> hd(String.to_charlist(val))
            true -> throw({:not_char, val})
          end
        end)
        |> List.to_string()
      catch
        _, _ -> inspect(arr)
      end
    end
  end

  def to_string_val(val), do: inspect(val)

  def char(str, idx) when is_integer(idx) and idx >= 0 do
    cond do
      is_binary(str) ->
        case String.at(str, idx) do
          nil ->
            ExLisp.Condition.error(:type_error,
              datum: idx,
              expected_type: :valid_sequence_index
            )

          <<code::utf8>> ->
            ExLisp.Character.new(code)
        end

      match?({:array, [_], _}, str) ->
        aref([str, idx])

      true ->
        ExLisp.Condition.error(:type_error, datum: str, expected_type: :string)
    end
  end

  def char(str, idx) do
    unless is_integer(idx) and idx >= 0 do
      ExLisp.Condition.error(:type_error, datum: idx, expected_type: [:integer, 0])
    end

    ExLisp.Condition.error(:type_error, datum: str, expected_type: :string)
  end

  def schar(str, idx), do: char(str, idx)

  def set_char(seq, idx, val) do
    cond do
      match?({:array, _, _}, seq) ->
        set_aref(seq, idx, val)

      true ->
        val
    end
  end

  def set_char_update_seq(seq, idx, val) do
    cond do
      match?({:array, _, _}, seq) ->
        set_aref(seq, idx, val)
        seq

      is_binary(seq) and is_integer(idx) and idx >= 0 ->
        char_code =
          cond do
            match?(%ExLisp.Character{}, val) -> val.code
            is_integer(val) -> val
            is_binary(val) -> hd(String.to_charlist(val))
            true -> ?\s
          end

        chars = String.to_charlist(seq)
        List.replace_at(chars, idx, char_code) |> List.to_string()

      true ->
        seq
    end
  end

  def set_elt_update_seq(seq, idx, val) do
    case seq do
      {:array, [len], _} ->
        if not is_integer(idx) or idx < 0 or idx >= len do
          ExLisp.Condition.error(:type_error,
            datum: idx,
            expected_type: [:integer, 0, len - 1]
          )
        end

        set_aref(seq, idx, val)
        seq

      {:array, _dims, _} ->
        set_aref(seq, idx, val)
        seq

      _ when is_list(seq) ->
        len = length(seq)

        if not is_integer(idx) or idx < 0 or idx >= len do
          ExLisp.Condition.error(:type_error,
            datum: idx,
            expected_type: [:integer, 0, len - 1]
          )
        end

        ExLisp.MutableCons.set_nth(idx, seq, val)

      _ when is_binary(seq) ->
        len = String.length(seq)

        if not is_integer(idx) or idx < 0 or idx >= len do
          ExLisp.Condition.error(:type_error,
            datum: idx,
            expected_type: [:integer, 0, len - 1]
          )
        end

        set_char_update_seq(seq, idx, val)

      _ ->
        ExLisp.Condition.error(:type_error, datum: seq, expected_type: :sequence)
    end
  end

  def set_subseq_update_seq(seq, start, val), do: set_subseq_update_seq(seq, start, nil, val)

  def set_subseq_update_seq(seq, start, end_idx, val) do
    start = if is_integer(start), do: max(0, start), else: 0

    case seq do
      {:array, [len], _} ->
        actual_end = if is_integer(end_idx), do: min(len, max(start, end_idx)), else: len
        count = actual_end - start

        val_list =
          cond do
            is_list(val) ->
              val

            is_binary(val) ->
              String.to_charlist(val)

            match?({:array, _, _}, val) ->
              val_len = length(val)
              if val_len == 0, do: [], else: for(i <- 0..(val_len - 1), do: aref(val, i))

            true ->
              []
          end

        val_list = Enum.take(val_list, count)

        Enum.with_index(val_list)
        |> Enum.each(fn {item, i} ->
          set_aref(seq, start + i, item)
        end)

        seq

      _ when is_list(seq) ->
        len = Kernel.length(seq)
        actual_end = if is_integer(end_idx), do: min(len, max(start, end_idx)), else: len
        count = actual_end - start

        val_list =
          cond do
            is_list(val) ->
              val

            is_binary(val) ->
              String.to_charlist(val)

            match?({:array, _, _}, val) ->
              val_len = length(val)
              if val_len == 0, do: [], else: for(i <- 0..(val_len - 1), do: aref(val, i))

            true ->
              []
          end

        val_list = Enum.take(val_list, count)
        prefix = Enum.take(seq, start)
        suffix = Enum.drop(seq, start + length(val_list))
        prefix ++ val_list ++ suffix

      _ when is_binary(seq) ->
        chars = String.to_charlist(seq)
        len = length(chars)
        actual_end = if is_integer(end_idx), do: min(len, max(start, end_idx)), else: len
        count = actual_end - start

        val_chars =
          cond do
            is_binary(val) ->
              String.to_charlist(val)

            is_list(val) ->
              Enum.map(val, fn
                %ExLisp.Character{code: c} -> c
                c when is_integer(c) -> c
                s when is_binary(s) -> hd(String.to_charlist(s))
                _ -> ?\s
              end)

            true ->
              []
          end

        val_chars = Enum.take(val_chars, count)
        prefix = Enum.take(chars, start)
        suffix = Enum.drop(chars, start + length(val_chars))
        List.to_string(prefix ++ val_chars ++ suffix)

      _ ->
        seq
    end
  end

  def character(%ExLisp.Character{} = ch), do: ch

  def character(ch) do
    cond do
      is_binary(ch) ->
        case String.to_charlist(ch) do
          [c] -> ExLisp.Character.new(c)
          _ -> ExLisp.Condition.error(:type_error, datum: ch, expected_type: :character)
        end

      match?(%ExLisp.Symbol{}, ch) ->
        name = symbol_name(ch)

        case String.to_charlist(name) do
          [c] -> ExLisp.Character.new(c)
          _ -> ExLisp.Condition.error(:type_error, datum: ch, expected_type: :character)
        end

      is_atom(ch) ->
        name = symbol_name(ch)

        case String.to_charlist(name) do
          [c] -> ExLisp.Character.new(c)
          _ -> ExLisp.Condition.error(:type_error, datum: ch, expected_type: :character)
        end

      true ->
        ExLisp.Condition.error(:type_error, datum: ch, expected_type: :character)
    end
  end

  def char_code(%ExLisp.Character{code: code}), do: code

  def char_code(ch) do
    ExLisp.Condition.error(:type_error, datum: ch, expected_type: :character)
  end

  defp raw_char_code(%ExLisp.Character{code: code}), do: code
  defp raw_char_code(code) when is_integer(code), do: code
  defp as_character(%ExLisp.Character{} = char), do: char
  defp as_character(code) when is_integer(code), do: ExLisp.Character.new(code)

  def code_char(code) when is_integer(code) and code >= 0 and code <= 0x10FFFF do
    if code in 0xD800..0xDFFF do
      nil
    else
      ExLisp.Character.new(code)
    end
  end

  def code_char(_), do: nil

  def char_upcase(c) do
    code = char_code(c)
    up = if code >= ?a and code <= ?z, do: code - 32, else: code
    ExLisp.Character.new(up)
  end

  def char_downcase(c) do
    code = char_code(c)
    down = if code >= ?A and code <= ?Z, do: code + 32, else: code
    ExLisp.Character.new(down)
  end

  def char_equal([]), do: arity_program_error("char-equal")

  def char_equal([char]) do
    char_code(char)
    :t
  end

  def char_equal([first | rest]) do
    c1 = char_upcase(first)
    Enum.all?(rest, fn c -> char_upcase(c) == c1 end) |> lisp_bool()
  end

  def char_equal(c) do
    char_code(c)
    :t
  end

  def char_equal(c1, c2), do: char_equal([c1, c2])

  def char_not_equal([]), do: arity_program_error("char-not-equal")

  def char_not_equal([char]) do
    char_code(char)
    :t
  end

  def char_not_equal(args) when is_list(args) do
    codes = Enum.map(args, &char_upcase/1)
    (length(codes) == length(Enum.uniq(codes))) |> lisp_bool()
  end

  def char_not_equal(c) do
    char_code(c)
    :t
  end

  def char_not_equal(c1, c2), do: char_not_equal([c1, c2])

  def char_lessp([]), do: arity_program_error("char-lessp")

  def char_lessp([char]) do
    char_code(char)
    :t
  end

  def char_lessp(args) when is_list(args) do
    char_ordered?(args, :lt, :case) |> lisp_bool()
  end

  def char_lessp(c) do
    char_code(c)
    :t
  end

  def char_lessp(c1, c2), do: char_lessp([c1, c2])

  def char_greaterp([]), do: arity_program_error("char-greaterp")

  def char_greaterp([char]) do
    char_code(char)
    :t
  end

  def char_greaterp(args) when is_list(args) do
    char_ordered?(args, :gt, :case) |> lisp_bool()
  end

  def char_greaterp(c) do
    char_code(c)
    :t
  end

  def char_greaterp(c1, c2), do: char_greaterp([c1, c2])

  def char_not_greaterp([]), do: arity_program_error("char-not-greaterp")

  def char_not_greaterp([char]) do
    char_code(char)
    :t
  end

  def char_not_greaterp(args) when is_list(args) do
    char_ordered?(args, :lte, :case) |> lisp_bool()
  end

  def char_not_greaterp(c) do
    char_code(c)
    :t
  end

  def char_not_greaterp(c1, c2), do: char_not_greaterp([c1, c2])

  def char_not_lessp([]), do: arity_program_error("char-not-lessp")

  def char_not_lessp([char]) do
    char_code(char)
    :t
  end

  def char_not_lessp(args) when is_list(args) do
    char_ordered?(args, :gte, :case) |> lisp_bool()
  end

  def char_not_lessp(c) do
    char_code(c)
    :t
  end

  def char_not_lessp(c1, c2), do: char_not_lessp([c1, c2])

  def alpha_char_p(c) do
    code = char_code(c)
    ((code >= ?a and code <= ?z) or (code >= ?A and code <= ?Z)) |> lisp_bool()
  end

  def digit_char_p(c, radix \\ 10) do
    code = char_code(c)
    rad = validate_radix!(radix)

    weight =
      cond do
        code >= ?0 and code <= ?9 -> code - ?0
        code >= ?a and code <= ?z -> code - ?a + 10
        code >= ?A and code <= ?Z -> code - ?A + 10
        true -> nil
      end

    if weight != nil and weight < rad, do: weight, else: nil
  end

  def alphanumericp(c) do
    code = char_code(c)

    ((code >= ?a and code <= ?z) or (code >= ?A and code <= ?Z) or (code >= ?0 and code <= ?9))
    |> lisp_bool()
  end

  def standard_char_p(c) do
    code = char_code(c)
    (code == ?\n or (code >= 32 and code <= 126)) |> lisp_bool()
  end

  def graphic_char_p(c) do
    code = char_code(c)
    (code >= 32 and code <= 126) |> lisp_bool()
  end

  def upper_case_p(c) do
    code = char_code(c)
    (code >= ?A and code <= ?Z) |> lisp_bool()
  end

  def lower_case_p(c) do
    code = char_code(c)
    (code >= ?a and code <= ?z) |> lisp_bool()
  end

  def both_case_p(c) do
    alpha_char_p(c)
  end

  def char_eq([]), do: arity_program_error("char=")

  def char_eq([char]) do
    char_code(char)
    :t
  end

  def char_eq([first | rest]) do
    c1 = char_code(first)
    Enum.all?(rest, fn c -> char_code(c) == c1 end) |> lisp_bool()
  end

  def char_eq(c) do
    char_code(c)
    :t
  end

  def char_eq(c1, c2), do: char_eq([c1, c2])

  def char_neq([]), do: arity_program_error("char/=")

  def char_neq([char]) do
    char_code(char)
    :t
  end

  def char_neq(args) when is_list(args) do
    codes = Enum.map(args, &char_code/1)
    (length(codes) == length(Enum.uniq(codes))) |> lisp_bool()
  end

  def char_neq(c) do
    char_code(c)
    :t
  end

  def char_neq(c1, c2), do: char_neq([c1, c2])

  def char_lt([]), do: arity_program_error("char<")

  def char_lt([char]) do
    char_code(char)
    :t
  end

  def char_lt(args) when is_list(args) do
    char_ordered?(args, :lt, :code) |> lisp_bool()
  end

  def char_lt(c) do
    char_code(c)
    :t
  end

  def char_lt(c1, c2), do: char_lt([c1, c2])

  def char_lte([]), do: arity_program_error("char<=")

  def char_lte([char]) do
    char_code(char)
    :t
  end

  def char_lte(args) when is_list(args) do
    char_ordered?(args, :lte, :code) |> lisp_bool()
  end

  def char_lte(c) do
    char_code(c)
    :t
  end

  def char_lte(c1, c2), do: char_lte([c1, c2])

  def char_gt([]), do: arity_program_error("char>")

  def char_gt([char]) do
    char_code(char)
    :t
  end

  def char_gt(args) when is_list(args) do
    char_ordered?(args, :gt, :code) |> lisp_bool()
  end

  def char_gt(c) do
    char_code(c)
    :t
  end

  def char_gt(c1, c2), do: char_gt([c1, c2])

  def char_gte([]), do: arity_program_error("char>=")

  def char_gte([char]) do
    char_code(char)
    :t
  end

  def char_gte(args) when is_list(args) do
    char_ordered?(args, :gte, :code) |> lisp_bool()
  end

  def char_gte(c) do
    char_code(c)
    :t
  end

  def char_gte(c1, c2), do: char_gte([c1, c2])

  defp char_ordered?([_], _relation, _mode), do: true

  defp char_ordered?([first, second | rest], relation, mode) do
    first = normalize_char_for_compare(first, mode)
    second = normalize_char_for_compare(second, mode)
    first_pair_matches = char_relation?(first, second, relation)
    rest_matches = char_ordered_from?(second, rest, relation, mode)

    first_pair_matches and rest_matches
  end

  defp char_ordered_from?(_previous, [], _relation, _mode), do: true

  defp char_ordered_from?(previous, [next | rest], relation, mode) do
    next = normalize_char_for_compare(next, mode)
    pair_matches = char_relation?(previous, next, relation)
    rest_matches = char_ordered_from?(next, rest, relation, mode)
    pair_matches and rest_matches
  end

  defp normalize_char_for_compare(char, :code), do: char_code(char)
  defp normalize_char_for_compare(char, :case), do: char_upcase(char)

  defp char_relation?(left, right, :lt), do: left < right
  defp char_relation?(left, right, :lte), do: left <= right
  defp char_relation?(left, right, :gt), do: left > right
  defp char_relation?(left, right, :gte), do: left >= right

  defp arity_program_error(name) do
    ExLisp.Condition.error(:program_error, "#{name} requires at least 1 argument")
  end

  # --- Hash tables ---

  defp normalize_hash_test_or_error(test) do
    case normalize_hash_test(test) do
      name when name in [:eq, :eql, :equal, :equalp] -> name
      _ -> raise ArgumentError, "invalid hash table test: #{inspect(test)}"
    end
  end

  defp find_hash_entry(tid, test, key) do
    if fast_hash_lookup_key?(key) do
      case :ets.lookup(tid, key) do
        [{stored_key, value}] ->
          if hash_key_equal?(test, stored_key, key),
            do: {:ok, stored_key, value},
            else: :error

        [] ->
          :error
      end
    else
      local_hash_entries(tid)
      |> Enum.find_value(:error, fn {stored_key, value} ->
        if hash_key_equal?(test, stored_key, key) do
          {:ok, stored_key, value}
        end
      end)
    end
  end

  defp fast_hash_lookup_key?(key) when is_atom(key), do: true
  defp fast_hash_lookup_key?(_key), do: false

  def make_hash_table(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]
    opts = parse_lisp_keywords(args_list)
    test = Keyword.get(opts, :test, :eql) |> normalize_hash_test_or_error()
    tid = :ets.new(:lisp_hash_table, [:set, :public])
    {:hash_table, test, tid}
  end

  defp local_hash_entries(tid) do
    case Process.get({:exlisp_hash_entries, tid}, :missing) do
      :missing -> :ets.tab2list(tid)
      entries -> entries
    end
  end

  defp put_local_hash_entries(tid, entries) do
    Process.put({:exlisp_hash_entries, tid}, entries)
    :ok
  end

  def gethash(key, hash_table, default \\ nil)

  def gethash(key, {:hash_table, test, tid}, default) do
    case find_hash_entry(tid, test, key) do
      {:ok, _stored_key, value} -> value
      :error -> default
    end
  end

  def gethash(_key, table, _default),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def gethash_mv(key, hash_table, default \\ nil)

  def gethash_mv(key, {:hash_table, test, tid}, default) do
    case find_hash_entry(tid, test, key) do
      {:ok, _stored_key, value} -> [:_values_, [value, :t]]
      :error -> [:_values_, [default, nil]]
    end
  end

  def gethash_mv(_key, table, _default),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def set_gethash(key, {:hash_table, test, tid}, val) do
    if fast_hash_lookup_key?(key) do
      :ets.insert(tid, {key, val})
      Process.delete({:exlisp_hash_entries, tid})
      val
    else
      entries = local_hash_entries(tid)

      updated =
        case Enum.find_index(entries, fn {stored_key, _value} ->
               hash_key_equal?(test, stored_key, key)
             end) do
          nil ->
            [{key, val} | entries]

          index ->
            List.update_at(entries, index, fn {stored_key, _value} -> {stored_key, val} end)
        end

      :ets.delete_all_objects(tid)
      Enum.each(updated, &:ets.insert(tid, &1))
      put_local_hash_entries(tid, updated)
      val
    end
  end

  def set_gethash(_key, table, _val),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def remhash(key, {:hash_table, test, tid}) do
    if fast_hash_lookup_key?(key) do
      case :ets.lookup(tid, key) do
        [_] ->
          :ets.delete(tid, key)
          Process.delete({:exlisp_hash_entries, tid})
          :t

        [] ->
          nil
      end
    else
      entries = local_hash_entries(tid)

      case Enum.find_index(entries, fn {stored_key, _value} ->
             hash_key_equal?(test, stored_key, key)
           end) do
        index when is_integer(index) ->
          remaining = List.delete_at(entries, index)
          :ets.delete_all_objects(tid)
          Enum.each(remaining, &:ets.insert(tid, &1))
          put_local_hash_entries(tid, remaining)

          :t

        nil ->
          nil
      end
    end
  end

  def remhash(_key, table),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def clrhash({:hash_table, _test, tid} = ht) do
    :ets.delete_all_objects(tid)
    Process.delete({:exlisp_hash_entries, tid})
    ht
  end

  def clrhash(table),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def hash_table_count({:hash_table, _test, tid}) do
    :ets.info(tid, :size) || 0
  end

  def hash_table_count(table),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def hash_table_p({:hash_table, _, _}), do: :t
  def hash_table_p(_), do: nil

  def maphash(fun, {:hash_table, _test, tid}) do
    Enum.each(local_hash_entries(tid), fn {key, value} ->
      funcall(fun, [key, value])
    end)

    nil
  end

  def maphash(_fun, table),
    do: ExLisp.Condition.error(:type_error, datum: table, expected_type: :hash_table)

  def hash_table_keys(args) when is_list(args) do
    case args do
      [table] -> hash_table_keys(table)
      _ -> []
    end
  end

  def hash_table_keys({:hash_table, _test, tid}) do
    local_hash_entries(tid) |> Enum.map(&elem(&1, 0))
  end

  def hash_table_keys(_), do: []

  def hash_table_values(args) when is_list(args) do
    case args do
      [table] -> hash_table_values(table)
      _ -> []
    end
  end

  def hash_table_values({:hash_table, _test, tid}) do
    local_hash_entries(tid) |> Enum.map(&elem(&1, 1))
  end

  def hash_table_values(_), do: []

  def hash_table_pairs(args) when is_list(args) do
    case args do
      [table] -> hash_table_pairs(table)
      _ -> []
    end
  end

  def hash_table_pairs({:hash_table, _test, tid}) do
    local_hash_entries(tid) |> Enum.map(fn {key, value} -> [key | value] end)
  end

  def hash_table_pairs(_), do: []

  def all_symbols_list([pkg_desig]), do: ExLisp.Package.all_symbols_list(pkg_desig)
  def all_symbols_list(pkg_desig), do: ExLisp.Package.all_symbols_list(pkg_desig)

  def external_symbols_list([pkg_desig]), do: ExLisp.Package.external_symbols_list(pkg_desig)
  def external_symbols_list(pkg_desig), do: ExLisp.Package.external_symbols_list(pkg_desig)

  def present_symbols_list([pkg_desig]), do: ExLisp.Package.present_symbols_list(pkg_desig)
  def present_symbols_list(pkg_desig), do: ExLisp.Package.present_symbols_list(pkg_desig)

  # --- Array / vector ---

  def make_array(args) when is_list(args) do
    case args do
      [dims | rest] ->
        opts =
          parse_lisp_keywords(rest, [
            :element_type,
            :initial_element,
            :initial_contents,
            :adjustable,
            :fill_pointer,
            :displaced_to,
            :displaced_index_offset
          ])

        dimensions =
          cond do
            is_nil(dims) ->
              []

            is_integer(dims) ->
              [dims]

            is_list(dims) and proper_list?(dims) ->
              dims

            true ->
              ExLisp.Condition.error(:type_error, datum: dims, expected_type: :array_dimensions)
          end

        unless Enum.all?(dimensions, &(is_integer(&1) and &1 >= 0)) do
          ExLisp.Condition.error(:type_error, datum: dims, expected_type: :array_dimensions)
        end

        initial_element = Keyword.get(opts, :initial_element, nil)
        initial_contents = Keyword.get(opts, :initial_contents, nil)
        displaced_to = Keyword.get(opts, :displaced_to, nil)
        displaced_offset = Keyword.get(opts, :displaced_index_offset, 0) || 0
        fill_pointer = Keyword.get(opts, :fill_pointer, nil)
        adjustable = Keyword.get(opts, :adjustable, nil) not in [nil, nil, false]

        tid =
          :ets.new(:lisp_array, [
            :set,
            :public
          ])

        cond do
          displaced_to != nil ->
            :ok

          initial_contents != nil ->
            flat_contents = flatten_initial_contents(initial_contents, dimensions)

            objects =
              Enum.with_index(flat_contents, fn val, idx ->
                {idx, encode_array_value(tid, val)}
              end)

            :ets.insert(tid, objects)

          true ->
            # Default element is stored in metadata; no need to insert total_size items individually!
            :ok
        end

        fill_ptr_val =
          cond do
            fill_pointer == :t -> length(dimensions) == 1 && hd(dimensions)
            is_integer(fill_pointer) -> fill_pointer
            true -> nil
          end

        element_type = Keyword.get(opts, :element_type, :t)

        if initial_element != nil do
          :ets.insert(tid, {:__init__, encode_array_value(tid, initial_element)})
        else
          :ets.insert(tid, {:__init__, nil})
        end

        if displaced_to != nil do
          put_array_displacement(tid, displaced_to, displaced_offset)
        end

        :ets.insert(
          tid,
          {:__meta__,
           %{
             dimensions: dimensions,
             fill_pointer: fill_ptr_val,
             adjustable: adjustable,
             initial_element: initial_element,
             element_type: element_type,
             displaced_to: displaced_to,
             displaced_index_offset: displaced_offset
           }}
        )

        {:array, dimensions, tid}

      _ ->
        ExLisp.Condition.error(:program_error, "MAKE-ARRAY requires dimensions")
    end
  end

  def make_array(dims), do: make_array([dims])

  @doc """
  Constructs an array from nested initial-contents and an optional rank.
  Used by reader array literals like #2A((1 2) (3 4)).
  """
  def make_array_from_contents(contents, rank) do
    dims =
      cond do
        rank == 0 ->
          []

        rank == 1 ->
          [length(seq_to_list(contents))]

        rank != nil and is_integer(rank) and rank > 1 ->
          infer_dimensions(contents, rank)

        true ->
          infer_dimensions(contents, nil)
      end

    make_array([dims, :initial_contents, contents])
  end

  def make_array_from_contents([contents, rank]), do: make_array_from_contents(contents, rank)
  def make_array_from_contents([contents]), do: make_array_from_contents(contents, nil)
  def make_array_from_contents(contents), do: make_array_from_contents(contents, nil)

  defp infer_dimensions(contents, nil) do
    cond do
      is_list(contents) and contents != [] ->
        [length(contents) | infer_dimensions(hd(contents), nil)]

      true ->
        []
    end
  end

  defp infer_dimensions(contents, depth) when depth > 0 do
    list = seq_to_list(contents)

    case list do
      [] -> [0 | List.duplicate(0, depth - 1)]
      [first | _] -> [length(list) | infer_dimensions(first, depth - 1)]
    end
  end

  defp infer_dimensions(_contents, 0), do: []

  defp flatten_initial_contents(contents, dims) do
    cond do
      dims == [] ->
        [contents]

      is_binary(contents) ->
        seq_to_list(contents)

      length(dims) <= 1 ->
        if is_list(contents), do: contents, else: seq_to_list(contents)

      true ->
        flatten_multidim_contents(contents, length(dims))
    end
  end

  defp flatten_multidim_contents(contents, depth) when depth > 1 and is_list(contents) do
    Enum.flat_map(contents, &flatten_multidim_contents(&1, depth - 1))
  end

  defp flatten_multidim_contents(contents, depth) when depth > 1 do
    if sequence_like?(contents) do
      contents
      |> seq_to_list()
      |> Enum.flat_map(&flatten_multidim_contents(&1, depth - 1))
    else
      [contents]
    end
  end

  defp flatten_multidim_contents(contents, _depth) do
    cond do
      is_binary(contents) -> seq_to_list(contents)
      is_list(contents) -> contents
      match?({:array, _, _}, contents) -> seq_to_list(contents)
      true -> [contents]
    end
  end

  defp sequence_like?(value) do
    is_list(value) or is_binary(value) or match?({:array, _, _}, value)
  end

  def vector(args) when is_list(args) do
    make_array([length(args), :initial_contents, args])
  end

  def aref({:array, [dim], tid}, idx) when is_integer(idx) do
    validate_array_subscripts!({:array, [dim], tid}, [idx])

    case :ets.lookup(tid, idx) do
      [{_, val}] ->
        val = decode_array_value(tid, val)
        normalize_array_value(tid, val)

      _ ->
        case get_array_displacement(tid) do
          {target, offset} ->
            row_major_aref(target, offset + idx)

          _ ->
            case :ets.lookup(tid, :__init__) do
              [{_, default}] ->
                decode_array_value(tid, default)

              _ ->
                nil
            end
        end
    end
  end

  def aref(str, idx) when is_binary(str) and is_integer(idx) do
    chars = String.to_charlist(str)

    if idx >= 0 and idx < length(chars) do
      ExLisp.Character.new(Enum.at(chars, idx))
    else
      ExLisp.Condition.error(:type_error,
        datum: idx,
        expected_type: [:integer, 0, length(chars) - 1]
      )
    end
  end

  def aref([{:array, [dim], tid}, idx]) when is_integer(idx) do
    aref({:array, [dim], tid}, idx)
  end

  def aref([str, idx]) when is_binary(str) and is_integer(idx) do
    aref(str, idx)
  end

  def aref(args) when is_list(args) do
    case args do
      [{:array, dims, tid} | indices] ->
        dims = current_array_dimensions(tid, dims)
        validate_array_subscripts!({:array, dims, tid}, indices)

        flat_idx =
          case {dims, indices} do
            {[_single_dim], [single_idx]} when is_integer(single_idx) -> single_idx
            _ -> compute_flat_index(dims, indices)
          end

        case :ets.lookup(tid, flat_idx) do
          [{^flat_idx, val}] ->
            val = decode_array_value(tid, val)
            normalize_array_value(tid, val)

          [] ->
            case get_array_displacement(tid) do
              {target, offset} ->
                row_major_aref(target, offset + flat_idx)

              nil ->
                case :ets.lookup(tid, :__init__) do
                  [{:__init__, default}] ->
                    decode_array_value(tid, default)

                  [] ->
                    case :ets.lookup(tid, :__meta__) do
                      [{:__meta__, %{initial_element: default}}] ->
                        default

                      _ ->
                        nil
                    end
                end
            end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "AREF requires an array and subscripts")
    end
  end

  def set_aref({:array, [single_dim], tid}, index, val) when is_integer(index) do
    validate_array_subscripts!({:array, [single_dim], tid}, [index])

    case get_array_displacement(tid) do
      {{:array, _, _} = target, offset} ->
        set_aref(target, offset + index, val)

      _ ->
        :ets.insert(tid, {index, encode_array_value(tid, val)})
        val
    end
  end

  def set_aref({:array, [single_dim], tid}, [index], val) when is_integer(index) do
    set_aref({:array, [single_dim], tid}, index, val)
  end

  def set_aref(str, [index], val) when is_binary(str) and is_integer(index) do
    set_elt_update_seq(str, index, val)
  end

  def set_aref(arr, indices, val) do
    case arr do
      {:array, dims, tid} ->
        dims = current_array_dimensions(tid, dims)
        validate_array_subscripts!(arr, if(is_list(indices), do: indices, else: [indices]))

        flat_idx =
          case {dims, indices} do
            {[], []} ->
              0

            {[_single_dim], single_idx} when is_integer(single_idx) ->
              single_idx

            {[_single_dim], [single_idx]} ->
              single_idx

            _ ->
              idx_list = if is_list(indices), do: indices, else: [indices]
              compute_flat_index(dims, idx_list)
          end

        case get_array_displacement(tid) do
          {{:array, _, _} = target, offset} ->
            set_aref(target, offset + flat_idx, val)

          _ ->
            :ets.insert(tid, {flat_idx, encode_array_value(tid, val)})
            val
        end

      _ ->
        val
    end
  end

  def set_aref_update_seq(arr, indices, val) do
    updated = set_aref(arr, indices, val)
    if is_binary(arr), do: updated, else: arr
  end

  def set_svref({:array, [dim], tid}, index, val) when is_integer(index) do
    validate_array_subscripts!({:array, [dim], tid}, [index])
    :ets.insert(tid, {index, encode_array_value(tid, val)})
    val
  end

  def set_svref(arr, index, val) do
    set_aref(arr, index, val)
  end

  def svref([arr, index]), do: svref(arr, index)
  def svref(_), do: ExLisp.Condition.error(:program_error, "SVREF requires vector and index")

  def svref({:array, [dim], tid}, index) when is_integer(index) do
    validate_array_subscripts!({:array, [dim], tid}, [index])

    case :ets.lookup(tid, index) do
      [{_, val}] ->
        decode_array_value(tid, val)

      _ ->
        case :ets.lookup(tid, :__init__) do
          [{_, default}] ->
            default

          _ ->
            case :ets.lookup(tid, :__meta__) do
              [{_, %{initial_element: default}}] -> default
              _ -> nil
            end
        end
    end
  end

  def svref(vector, _index),
    do: ExLisp.Condition.error(:type_error, datum: vector, expected_type: :simple_vector)

  def elt([seq, index]), do: elt(seq, index)

  def elt(args) when is_list(args),
    do: ExLisp.Condition.error(:program_error, "ELT requires two arguments")

  def elt(_),
    do: ExLisp.Condition.error(:program_error, "ELT requires two arguments")

  def elt({:array, _dims, _tid} = arr, index) when is_integer(index) do
    len = length(arr)

    if index < 0 or index >= len do
      ExLisp.Condition.error(:type_error,
        datum: index,
        expected_type: [:integer, 0, len - 1]
      )
    else
      aref([arr, index])
    end
  end

  def elt(list, index) when is_list(list) and is_integer(index) do
    case list_elt(list, index) do
      {:ok, value} ->
        value

      result when result in [:end, :error] ->
        ExLisp.Condition.error(:type_error,
          datum: index,
          expected_type: [:integer, 0, Kernel.length(list) - 1]
        )
    end
  end

  def elt(str, index) when is_binary(str) and is_integer(index) do
    chars = String.to_charlist(str)

    if index < 0 or index >= Kernel.length(chars) do
      ExLisp.Condition.error(:type_error,
        datum: index,
        expected_type: [:integer, 0, Kernel.length(chars) - 1]
      )
    else
      ExLisp.Character.new(Enum.at(chars, index))
    end
  end

  def elt(_seq, index) do
    ExLisp.Condition.error(:type_error,
      datum: index,
      expected_type: :valid_sequence_index
    )
  end

  def set_elt({:array, _dims, _tid} = arr, index, val) when is_integer(index) do
    len = length(arr)

    if index < 0 or index >= len do
      ExLisp.Condition.error(:type_error,
        datum: index,
        expected_type: [:integer, 0, len - 1]
      )
    else
      set_aref(arr, index, val)
    end
  end

  def set_elt(list, index, val) when is_list(list) and is_integer(index) do
    case list_replace_at(list, index, val) do
      {:ok, replacement} ->
        replacement

      :error ->
        ExLisp.Condition.error(:type_error,
          datum: index,
          expected_type: [:integer, 0, Kernel.length(list) - 1]
        )
    end
  end

  def set_elt(str, index, val) when is_binary(str) and is_integer(index) do
    chars = String.to_charlist(str)

    if index < 0 or index >= Kernel.length(chars) do
      ExLisp.Condition.error(:type_error,
        datum: index,
        expected_type: [:integer, 0, Kernel.length(chars) - 1]
      )
    else
      char_code =
        case val do
          %ExLisp.Character{code: code} -> code
          code when is_integer(code) -> code
          _ -> ?\s
        end

      List.replace_at(chars, index, char_code) |> List.to_string()
    end
  end

  def set_elt(seq, _index, _val) do
    raise RuntimeError, "Invalid sequence for set_elt: #{inspect(seq)}"
  end

  defp list_replace_at([_value | tail], 0, replacement), do: {:ok, [replacement | tail]}

  defp list_replace_at([value | tail], index, replacement) when index > 0 do
    case list_replace_at(tail, index - 1, replacement) do
      {:ok, updated_tail} -> {:ok, [value | updated_tail]}
      :error -> :error
    end
  end

  defp list_replace_at(_list, _index, _replacement), do: :error

  def arrayp([arr]), do: arrayp(arr)
  def arrayp({:array, _, _}), do: :t
  def arrayp(str) when is_binary(str), do: :t
  def arrayp(_), do: nil

  def vectorp({:array, [_], _}), do: :t
  def vectorp(str) when is_binary(str), do: :t
  def vectorp(_), do: nil

  def simple_vector_p([arr]), do: simple_vector_p(arr)

  def simple_vector_p({:array, [_], tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        fp = Map.get(meta, :fill_pointer, nil)
        adj = Map.get(meta, :adjustable, false)
        disp = Map.get(meta, :displaced_to, nil)
        norm = normalize_type_spec(Map.get(meta, :element_type, :t))

        (fp == nil and not adj and disp == nil and norm in [:t, :*, :_]) |> lisp_bool()

      _ ->
        nil
    end
  end

  def simple_vector_p(_), do: nil

  def array_dimensions({:array, dims, tid}) do
    current_array_dimensions(tid, dims)
  end

  def array_dimensions(str) when is_binary(str), do: [String.length(str)]

  def array_dimensions(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def array_dimension({:array, dims, tid}, axis) when is_integer(axis) do
    dimensions = current_array_dimensions(tid, dims)

    if axis >= 0 and axis < length(dimensions) do
      Enum.at(dimensions, axis)
    else
      ExLisp.Condition.error(:type_error,
        datum: axis,
        expected_type: [:integer, 0, length(dimensions) - 1]
      )
    end
  end

  def array_dimension(str, 0) when is_binary(str), do: String.length(str)

  def array_dimension(str, axis) when is_binary(str) and is_integer(axis) do
    ExLisp.Condition.error(:type_error, datum: axis, expected_type: [:integer, 0, 0])
  end

  def array_dimension(array, axis) do
    ExLisp.Condition.error(
      :type_error,
      datum: if(match?({:array, _, _}, array) or is_binary(array), do: axis, else: array),
      expected_type:
        if(match?({:array, _, _}, array) or is_binary(array), do: :integer, else: :array)
    )
  end

  def array_dimension(_array),
    do: ExLisp.Condition.error(:program_error, "ARRAY-DIMENSION requires array and axis")

  def array_rank({:array, _, _} = arr), do: arr |> array_dimensions() |> length()
  def array_rank(str) when is_binary(str), do: 1

  def array_rank(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def array_in_bounds_p([str | indices]) when is_binary(str) do
    indices =
      case indices do
        [single] when is_list(single) -> single
        _ -> indices
      end

    if length(indices) == 1 and is_integer(hd(indices)) and hd(indices) >= 0 and
         hd(indices) < String.length(str),
       do: :t
  end

  def array_in_bounds_p([{:array, dims, tid} | indices]) do
    dims = current_array_dimensions(tid, dims)

    flat_indices =
      case indices do
        [single] when is_list(single) -> single
        _ -> indices
      end

    if length(dims) == length(flat_indices) and
         Enum.zip(flat_indices, dims)
         |> Enum.all?(fn {i, d} -> is_integer(i) and i >= 0 and i < d end) do
      :t
    else
      nil
    end
  end

  def array_in_bounds_p([]),
    do: ExLisp.Condition.error(:program_error, "ARRAY-IN-BOUNDS-P requires an array")

  def array_in_bounds_p(array) when not is_list(array),
    do:
      ExLisp.Condition.error(:program_error, "ARRAY-IN-BOUNDS-P requires an array and subscripts")

  def array_in_bounds_p({:array, dims, tid}, indices) when is_list(indices) do
    dims = current_array_dimensions(tid, dims)

    if length(dims) == length(indices) and
         Enum.zip(indices, dims) |> Enum.all?(fn {i, d} -> is_integer(i) and i >= 0 and i < d end) do
      :t
    else
      nil
    end
  end

  def array_in_bounds_p({:array, [_dim], _} = arr, idx) when is_integer(idx) do
    array_in_bounds_p(arr, [idx])
  end

  def array_in_bounds_p(_arr, _), do: nil

  def array_row_major_index([{:array, dims, tid} | subscripts]) do
    dims = current_array_dimensions(tid, dims)

    flat_subs =
      case subscripts do
        [single] when is_list(single) -> single
        _ -> subscripts
      end

    validate_array_subscripts!({:array, dims, tid}, flat_subs)
    compute_flat_index(dims, flat_subs)
  end

  def array_row_major_index([]),
    do: ExLisp.Condition.error(:program_error, "ARRAY-ROW-MAJOR-INDEX requires an array")

  def array_row_major_index({:array, dims, tid}, subscripts) when is_list(subscripts) do
    dims = current_array_dimensions(tid, dims)
    validate_array_subscripts!({:array, dims, tid}, subscripts)
    compute_flat_index(dims, subscripts)
  end

  def array_row_major_index({:array, _dims, _tid} = arr, idx) when is_integer(idx) do
    validate_array_subscripts!(arr, [idx])
    idx
  end

  def array_row_major_index(array, _),
    do: ExLisp.Condition.error(:type_error, datum: array, expected_type: :array)

  def row_major_aref({:array, _dims, tid} = arr, idx) when is_integer(idx) do
    validate_row_major_index!(arr, idx)

    case :ets.lookup(tid, idx) do
      [{^idx, val}] ->
        val = decode_array_value(tid, val)
        normalize_array_value(tid, val)

      [] ->
        case get_array_displacement(tid) do
          {target, offset} ->
            row_major_aref(target, offset + idx)

          nil ->
            case :ets.lookup(tid, :__init__) do
              [{:__init__, default}] ->
                decode_array_value(tid, default)

              [] ->
                case :ets.lookup(tid, :__meta__) do
                  [{:__meta__, %{initial_element: default}}] ->
                    default

                  _ ->
                    nil
                end
            end
        end
    end
  end

  def row_major_aref(str, idx) when is_binary(str) and is_integer(idx), do: aref(str, idx)
  def row_major_aref([arr, idx]), do: row_major_aref(arr, idx)

  def set_row_major_aref({:array, _dims, tid} = arr, idx, val) when is_integer(idx) do
    validate_row_major_index!(arr, idx)

    case get_array_displacement(tid) do
      {{:array, _, _} = target, offset} ->
        set_aref(target, offset + idx, val)

      _ ->
        :ets.insert(tid, {idx, encode_array_value(tid, val)})
        val
    end
  end

  def set_row_major_aref([arr, idx], val), do: set_row_major_aref(arr, idx, val)

  def array_element_type({:array, _, tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{element_type: elem_type}}] -> elem_type
      _ -> :t
    end
  end

  def array_element_type(seq) when is_binary(seq), do: :character

  def array_element_type(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def array_displacement({:array, _, tid}) do
    case get_array_displacement(tid) do
      {target, offset} ->
        [:_values_, [target, offset || 0]]

      _ ->
        [:_values_, [nil, 0]]
    end
  end

  def array_displacement(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def array_total_size({:array, dims, tid}) do
    current_array_dimensions(tid, dims) |> Enum.reduce(1, &Kernel.*/2)
  end

  def array_total_size(str) when is_binary(str), do: String.length(str)

  def array_total_size(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def vector_push(val, {:array, _dims, tid} = arr) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{fill_pointer: fp, dimensions: [max_dim]} = meta}]
      when is_integer(fp) and fp < max_dim ->
        set_aref(arr, fp, val)
        :ets.insert(tid, {:__meta__, %{meta | fill_pointer: fp + 1}})
        fp

      [{:__meta__, %{fill_pointer: fp}}] when is_integer(fp) ->
        nil

      _ ->
        ExLisp.Condition.error(:type_error, datum: arr, expected_type: :fill_pointer_vector)
    end
  end

  def vector_push(_val, vector) do
    ExLisp.Condition.error(:type_error, datum: vector, expected_type: :fill_pointer_vector)
  end

  def vector_push_extend(val, arr, extension \\ nil)

  def vector_push_extend(val, {:array, dims, tid} = arr, extension) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{fill_pointer: fp} = meta}]
      when is_integer(fp) ->
        max_dim =
          case Map.get(meta, :dimensions, dims) do
            [dimension] -> dimension
            _ -> 0
          end

        if fp < max_dim do
          set_aref(arr, fp, val)
          :ets.insert(tid, {:__meta__, %{meta | fill_pointer: fp + 1}})
          fp
        else
          if Map.get(meta, :adjustable, false) do
            ext = if is_integer(extension) and extension > 0, do: extension, else: max(max_dim, 1)
            new_max = max_dim + ext

            old_values =
              if max_dim > 0 do
                for index <- 0..(max_dim - 1),
                    do: {index, row_major_aref(arr, index)}
              else
                []
              end

            :ets.select_delete(tid, [{{:"$1", :_}, [{:is_integer, :"$1"}], [true]}])
            :ets.delete(tid, :__displaced__)
            :erlang.erase({:lisp_array_displacement, tid})
            Enum.each(old_values, fn {index, value} -> :ets.insert(tid, {index, value}) end)
            :ets.insert(tid, {fp, val})

            :ets.insert(
              tid,
              {:__meta__,
               %{
                 meta
                 | dimensions: [new_max],
                   fill_pointer: fp + 1,
                   displaced_to: nil,
                   displaced_index_offset: 0
               }}
            )

            fp
          else
            nil
          end
        end

      _ ->
        ExLisp.Condition.error(:type_error, datum: arr, expected_type: :fill_pointer_vector)
    end
  end

  def vector_push_extend(_val, vector, _extension) do
    ExLisp.Condition.error(:type_error, datum: vector, expected_type: :vector)
  end

  def vector_push_extend([val, arr]), do: vector_push_extend(val, arr)
  def vector_push_extend([val, arr, extension]), do: vector_push_extend(val, arr, extension)

  def vector_push_extend(args) when is_list(args) do
    ExLisp.Condition.error(
      :program_error,
      format_control: "VECTOR-PUSH-EXTEND requires two or three arguments"
    )
  end

  def vector_push([val, arr]), do: vector_push(val, arr)

  def vector_push(args) when is_list(args) do
    ExLisp.Condition.error(
      :program_error,
      format_control: "VECTOR-PUSH requires two arguments"
    )
  end

  def vector_pop({:array, [_], tid} = vector) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{fill_pointer: fp} = meta}] when is_integer(fp) and fp > 0 ->
        new_fp = fp - 1

        val =
          case :ets.lookup(tid, new_fp) do
            [{^new_fp, v}] -> v
            [] -> nil
          end

        :ets.insert(tid, {:__meta__, %{meta | fill_pointer: new_fp}})
        val

      _ ->
        ExLisp.Condition.error(:type_error, datum: vector, expected_type: :fill_pointer_vector)
    end
  end

  def vector_pop(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :fill_pointer_vector)

  def adjust_array([{:array, _old_dims, tid} = arr, new_dims | rest_opts]) do
    opts =
      parse_lisp_keywords(rest_opts, [
        :element_type,
        :initial_element,
        :initial_contents,
        :fill_pointer,
        :displaced_to,
        :displaced_index_offset
      ])

    dimensions =
      cond do
        is_nil(new_dims) ->
          []

        is_integer(new_dims) ->
          [new_dims]

        is_list(new_dims) and proper_list?(new_dims) ->
          new_dims

        true ->
          ExLisp.Condition.error(:type_error, datum: new_dims, expected_type: :array_dimensions)
      end

    unless Enum.all?(dimensions, &(is_integer(&1) and &1 >= 0)) do
      ExLisp.Condition.error(:type_error, datum: new_dims, expected_type: :array_dimensions)
    end

    old_meta =
      case :ets.lookup(tid, :__meta__) do
        [{:__meta__, m}] -> m
        [] -> %{}
      end

    old_dims = Map.get(old_meta, :dimensions, [])
    initial_element = Keyword.get(opts, :initial_element, Map.get(old_meta, :initial_element))
    initial_contents = Keyword.get(opts, :initial_contents)
    element_type = Keyword.get(opts, :element_type, Map.get(old_meta, :element_type, :t))
    adjustable = Map.get(old_meta, :adjustable, false)
    old_fill_pointer = Map.get(old_meta, :fill_pointer)

    fill_pointer =
      cond do
        Keyword.has_key?(opts, :fill_pointer) and opts[:fill_pointer] == :t ->
          if length(dimensions) == 1, do: hd(dimensions)

        Keyword.has_key?(opts, :fill_pointer) and is_integer(opts[:fill_pointer]) ->
          opts[:fill_pointer]

        Keyword.has_key?(opts, :fill_pointer) ->
          old_fill_pointer

        true ->
          if is_integer(old_fill_pointer), do: min(old_fill_pointer, hd(dimensions))
      end

    displaced_to =
      if Keyword.has_key?(opts, :displaced_to),
        do: opts[:displaced_to],
        else: nil

    displaced_offset =
      if Keyword.has_key?(opts, :displaced_index_offset),
        do: opts[:displaced_index_offset] || 0,
        else: 0

    old_values =
      if initial_contents == nil and displaced_to == nil do
        copy_array_overlap(arr, old_dims, dimensions)
      else
        []
      end

    new_tid =
      if adjustable do
        tid
      else
        :ets.new(:lisp_array, [:set, :public])
      end

    :ets.select_delete(new_tid, [{{:"$1", :_}, [{:is_integer, :"$1"}], [true]}])
    :ets.delete(new_tid, :__displaced__)
    :erlang.erase({:lisp_array_displacement, new_tid})
    :ets.insert(new_tid, {:__init__, initial_element})

    cond do
      displaced_to != nil ->
        put_array_displacement(new_tid, displaced_to, displaced_offset)

      initial_contents != nil ->
        initial_contents
        |> flatten_initial_contents(dimensions)
        |> Enum.with_index()
        |> Enum.each(fn {value, index} -> :ets.insert(new_tid, {index, value}) end)

      true ->
        Enum.each(old_values, fn {index, value} -> :ets.insert(new_tid, {index, value}) end)
    end

    new_meta =
      old_meta
      |> Map.put(:dimensions, dimensions)
      |> Map.put(:initial_element, initial_element)
      |> Map.put(:element_type, element_type)
      |> Map.put(:fill_pointer, fill_pointer)
      |> Map.put(:adjustable, adjustable)
      |> Map.put(:displaced_to, displaced_to)
      |> Map.put(:displaced_index_offset, displaced_offset)

    :ets.insert(new_tid, {:__meta__, new_meta})
    if adjustable, do: arr, else: {:array, dimensions, new_tid}
  end

  def adjust_array(args) when is_list(args) do
    case args do
      [other, _ | _] ->
        ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

      _ ->
        ExLisp.Condition.error(:program_error, "ADJUST-ARRAY requires array and dimensions")
    end
  end

  def adjust_array(arr, new_dims), do: adjust_array([arr, new_dims])

  defp copy_array_overlap(arr, old_dims, new_dims) do
    shared_dims = Enum.zip(old_dims, new_dims) |> Enum.map(fn {old, new} -> min(old, new) end)

    if length(shared_dims) == length(old_dims) and length(shared_dims) == length(new_dims) do
      for indices <- cartesian_indices(shared_dims) do
        {compute_flat_index(new_dims, indices),
         row_major_aref(arr, compute_flat_index(old_dims, indices))}
      end
    else
      old_size = Enum.reduce(old_dims, 1, &Kernel.*/2)
      new_size = Enum.reduce(new_dims, 1, &Kernel.*/2)

      if old_dims == [] or new_dims == [] do
        []
      else
        for index <- 0..(min(old_size, new_size) - 1),
            index >= 0,
            do: {index, row_major_aref(arr, index)}
      end
    end
  end

  defp cartesian_indices([]), do: [[]]
  defp cartesian_indices([0 | _rest]), do: []

  defp cartesian_indices([dimension | rest]) do
    for index <- 0..(dimension - 1),
        index >= 0,
        suffix <- cartesian_indices(rest),
        do: [index | suffix]
  end

  def coerce(args) when is_list(args) do
    case args do
      [object, result_type | _] -> coerce(object, result_type)
      _ -> raise ArgumentError, "coerce requires 2 arguments"
    end
  end

  def coerce(object, result_type) do
    norm = ExLisp.Type.expand_type(result_type) |> normalize_type_spec()

    array_result? =
      norm in [:array, :simple_array, :vector, :simple_vector] or
        (is_list(norm) and hd(norm) in [:array, :simple_array, :vector, :simple_vector])

    already_coerced? =
      ExLisp.Type.typep(object, result_type) and
        (not array_result? or
           (match?({:array, _, _}, object) or is_binary(object) or
              match?({:bit_vector, _}, object)))

    cond do
      already_coerced? ->
        object

      # Coerce to character
      norm in [:character, :base_char, :standard_char] ->
        cond do
          is_integer(object) ->
            ExLisp.Character.new(object)

          is_binary(object) and Kernel.byte_size(object) == 1 ->
            ExLisp.Character.new(:binary.first(object))

          match?(%ExLisp.Character{}, object) ->
            object

          is_atom(object) ->
            str = symbol_name(object)

            if Kernel.byte_size(str) == 1,
              do: ExLisp.Character.new(:binary.first(str)),
              else: raise(ArgumentError, "Cannot coerce #{inspect(object)} to character")

          true ->
            raise ArgumentError, "Cannot coerce #{inspect(object)} to character"
        end

      # Coerce to float / single-float / double-float
      norm in [:float, :short_float, :single_float, :double_float, :long_float] ->
        cond do
          is_number(object) ->
            object * 1.0

          match?(%ExLisp.Ratio{}, object) ->
            object.numerator / object.denominator

          true ->
            raise ArgumentError, "Cannot coerce #{inspect(object)} to float"
        end

      # Coerce to complex
      norm in [:complex] or (is_list(norm) and hd(norm) == :complex) ->
        part_type =
          case norm do
            [:complex, type | _] when type != :* -> type
            _ -> nil
          end

        convert_part = fn value ->
          if part_type == nil, do: value, else: coerce(value, part_type)
        end

        cond do
          is_float(object) ->
            {:complex, convert_part.(object), convert_part.(0.0)}

          is_integer(object) ->
            {:complex, convert_part.(object), convert_part.(0)}

          match?(%ExLisp.Ratio{}, object) ->
            {:complex, convert_part.(object), convert_part.(0)}

          match?({:complex, _, _}, object) ->
            {:complex, real, imag} = object
            {:complex, convert_part.(real), convert_part.(imag)}

          true ->
            raise ArgumentError, "Cannot coerce #{inspect(object)} to complex"
        end

      # Coerce to function
      norm in [:function, :compiled_function] ->
        cond do
          is_function(object) or match?(%ExLisp.Closure{}, object) ->
            object

          is_atom(object) ->
            symbol_function(object)

          is_list(object) ->
            case hd(object) |> to_string() |> String.split(".") |> List.last() do
              operator when operator in ["lambda", "_cl_lambda_"] ->
                ExLisp.Evaluator.eval(ExLisp.Macro.lisp_data_to_ast(object), %{})

              _ ->
                raise ArgumentError, "Cannot coerce #{inspect(object)} to function"
            end

          true ->
            raise ArgumentError, "Cannot coerce #{inspect(object)} to function"
        end

      # Sequence coercions (list, vector, string, bit-vector, etc.)
      true ->
        seq_list = seq_to_list(object)
        coerce_list_to_type(seq_list, result_type)
    end
  end

  def fill_pointer(args) when is_list(args) do
    case args do
      [arr] -> do_fill_pointer(arr)
      _ -> ExLisp.Condition.error(:program_error, "FILL-POINTER requires one argument")
    end
  end

  def fill_pointer(vector), do: do_fill_pointer(vector)

  defp do_fill_pointer({:array, _, tid} = vector) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{fill_pointer: fp}}] when is_integer(fp) ->
        fp

      _ ->
        ExLisp.Condition.error(
          :type_error,
          datum: vector,
          expected_type: :fill_pointer_vector
        )
    end
  end

  defp do_fill_pointer(vector) do
    ExLisp.Condition.error(:type_error, datum: vector, expected_type: :fill_pointer_vector)
  end

  def set_fill_pointer([arr, fp]), do: set_fill_pointer(arr, fp)

  def set_fill_pointer({:array, _, tid}, fp) when is_integer(fp) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, meta}] ->
        :ets.insert(tid, {:__meta__, %{meta | fill_pointer: fp}})
        fp

      _ ->
        fp
    end
  end

  def array_has_fill_pointer_p({:array, _, tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{fill_pointer: fp}}] when not is_nil(fp) -> :t
      _ -> nil
    end
  end

  def array_has_fill_pointer_p(string) when is_binary(string), do: nil

  def array_has_fill_pointer_p(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)

  def adjustable_array_p(args) when is_list(args) do
    if args == [] do
      ExLisp.Condition.error(:program_error, "ADJUSTABLE-ARRAY-P requires one argument")
    else
      ExLisp.Condition.error(:type_error, datum: args, expected_type: :array)
    end
  end

  def adjustable_array_p({:array, _, tid}) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{adjustable: true}}] -> :t
      _ -> nil
    end
  end

  def adjustable_array_p(array) when is_binary(array), do: nil

  def adjustable_array_p(other) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :array)
  end

  # --- Bit vector / Bit array operations ---

  defp bit_op_2(op_fn, bit_arr1, bit_arr2, opt_arg) do
    total1 = array_total_size(bit_arr1)
    dims1 = array_dimensions(bit_arr1)

    dest =
      cond do
        opt_arg == :t -> bit_arr1
        match?({:array, _, _}, opt_arg) -> opt_arg
        true -> make_array([dims1, :element_type, :bit])
      end

    indices = if total1 == 0, do: [], else: 0..(total1 - 1)

    for idx <- indices do
      b1 = row_major_aref(bit_arr1, idx) || 0
      b2 = row_major_aref(bit_arr2, idx) || 0
      res_bit = op_fn.(b1, b2)
      set_row_major_aref(dest, idx, res_bit)
    end

    dest
  end

  def bit_and(a, b), do: bit_op_2(fn x, y -> Bitwise.band(x, y) end, a, b, nil)

  def bit_and(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.band(x, y) end, a, b, opt)

  def bit_and(args) when is_list(args) do
    case args do
      [a, b] -> bit_and(a, b)
      [a, b, opt] -> bit_and(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-AND requires two or three arguments")
    end
  end

  def bit_ior(a, b), do: bit_op_2(fn x, y -> Bitwise.bor(x, y) end, a, b, nil)

  def bit_ior(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.bor(x, y) end, a, b, opt)

  def bit_ior(args) when is_list(args) do
    case args do
      [a, b] -> bit_ior(a, b)
      [a, b, opt] -> bit_ior(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-IOR requires two or three arguments")
    end
  end

  def bit_xor(a, b), do: bit_op_2(fn x, y -> Bitwise.bxor(x, y) end, a, b, nil)

  def bit_xor(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.bxor(x, y) end, a, b, opt)

  def bit_xor(args) when is_list(args) do
    case args do
      [a, b] -> bit_xor(a, b)
      [a, b, opt] -> bit_xor(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-XOR requires two or three arguments")
    end
  end

  def bit_eqv(a, b), do: bit_op_2(fn x, y -> if(x == y, do: 1, else: 0) end, a, b, nil)

  def bit_eqv(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> if(x == y, do: 1, else: 0) end, a, b, opt)

  def bit_eqv(args) when is_list(args) do
    case args do
      [a, b] -> bit_eqv(a, b)
      [a, b, opt] -> bit_eqv(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-EQV requires two or three arguments")
    end
  end

  def bit_nand(a, b), do: bit_op_2(fn x, y -> 1 - Bitwise.band(x, y) end, a, b, nil)

  def bit_nand(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> 1 - Bitwise.band(x, y) end, a, b, opt)

  def bit_nand(args) when is_list(args) do
    case args do
      [a, b] -> bit_nand(a, b)
      [a, b, opt] -> bit_nand(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-NAND requires two or three arguments")
    end
  end

  def bit_nor(a, b), do: bit_op_2(fn x, y -> 1 - Bitwise.bor(x, y) end, a, b, nil)

  def bit_nor(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> 1 - Bitwise.bor(x, y) end, a, b, opt)

  def bit_nor(args) when is_list(args) do
    case args do
      [a, b] -> bit_nor(a, b)
      [a, b, opt] -> bit_nor(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-NOR requires two or three arguments")
    end
  end

  def bit_andc1(a, b), do: bit_op_2(fn x, y -> Bitwise.band(1 - x, y) end, a, b, nil)

  def bit_andc1(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.band(1 - x, y) end, a, b, opt)

  def bit_andc1(args) when is_list(args) do
    case args do
      [a, b] -> bit_andc1(a, b)
      [a, b, opt] -> bit_andc1(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-ANDC1 requires two or three arguments")
    end
  end

  def bit_andc2(a, b), do: bit_op_2(fn x, y -> Bitwise.band(x, 1 - y) end, a, b, nil)

  def bit_andc2(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.band(x, 1 - y) end, a, b, opt)

  def bit_andc2(args) when is_list(args) do
    case args do
      [a, b] -> bit_andc2(a, b)
      [a, b, opt] -> bit_andc2(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-ANDC2 requires two or three arguments")
    end
  end

  def bit_orc1(a, b), do: bit_op_2(fn x, y -> Bitwise.bor(1 - x, y) end, a, b, nil)

  def bit_orc1(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.bor(1 - x, y) end, a, b, opt)

  def bit_orc1(args) when is_list(args) do
    case args do
      [a, b] -> bit_orc1(a, b)
      [a, b, opt] -> bit_orc1(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-ORC1 requires two or three arguments")
    end
  end

  def bit_orc2(a, b), do: bit_op_2(fn x, y -> Bitwise.bor(x, 1 - y) end, a, b, nil)

  def bit_orc2(a, b, opt) when not is_list(a),
    do: bit_op_2(fn x, y -> Bitwise.bor(x, 1 - y) end, a, b, opt)

  def bit_orc2(args) when is_list(args) do
    case args do
      [a, b] -> bit_orc2(a, b)
      [a, b, opt] -> bit_orc2(a, b, opt)
      _ -> ExLisp.Condition.error(:program_error, "BIT-ORC2 requires two or three arguments")
    end
  end

  def bit_not(bit_arr_or_args) when is_list(bit_arr_or_args) do
    case bit_arr_or_args do
      [a] -> bit_not(a, nil)
      [a, opt] -> bit_not(a, opt)
      _ -> nil
    end
  end

  def bit_not(bit_arr), do: bit_not(bit_arr, nil)

  def bit_not(bit_arr, opt_arg) do
    total = array_total_size(bit_arr)
    dims = array_dimensions(bit_arr)

    dest =
      cond do
        opt_arg == :t -> bit_arr
        match?({:array, _, _}, opt_arg) -> opt_arg
        true -> make_array([dims, :element_type, :bit])
      end

    indices = if total == 0, do: [], else: 0..(total - 1)

    for idx <- indices do
      b = row_major_aref(bit_arr, idx) || 0
      set_row_major_aref(dest, idx, 1 - b)
    end

    dest
  end

  defp compute_flat_index(dims, indices) do
    Enum.zip(indices, dims)
    |> Enum.reduce(0, fn {idx, dim}, acc ->
      acc * dim + idx
    end)
  end

  defp validate_array_subscripts!({:array, dims, tid}, indices) do
    dims = current_array_dimensions(tid, dims)

    unless valid_array_subscripts?(dims, indices) do
      ExLisp.Condition.error(:type_error,
        datum: indices,
        expected_type: :valid_array_index
      )
    end

    :ok
  end

  defp valid_array_subscripts?([], []), do: true

  defp valid_array_subscripts?([dimension | dimensions], [index | indices])
       when is_integer(index) and index >= 0 and index < dimension,
       do: valid_array_subscripts?(dimensions, indices)

  defp valid_array_subscripts?(_dimensions, _indices), do: false

  defp validate_row_major_index!({:array, dims, tid}, index) do
    dims = current_array_dimensions(tid, dims)
    total_size = Enum.reduce(dims, 1, &Kernel.*/2)

    unless index >= 0 and index < total_size do
      ExLisp.Condition.error(:type_error,
        datum: index,
        expected_type: [:integer, 0, total_size - 1]
      )
    end

    :ok
  end

  defp current_array_dimensions(tid, fallback) do
    case :ets.lookup(tid, :__meta__) do
      [{:__meta__, %{dimensions: dims}}] -> dims
      _ -> fallback
    end
  end

  def parse_lisp_keywords(args, allowed_keys \\ nil) do
    if rem(length(args), 2) != 0 do
      ExLisp.Condition.error(
        :program_error,
        format_control: "Odd number of keyword arguments: #{inspect(args)}"
      )
    end

    pairs =
      args
      |> Enum.chunk_every(2)
      |> Enum.map(fn [k, v] ->
        key_atom =
          cond do
            is_atom(k) ->
              k
              |> Atom.to_string()
              |> String.trim_leading(":")
              |> String.replace("-", "_")
              |> String.to_atom()

            true ->
              ExLisp.Condition.error(
                :program_error,
                format_control: "Keyword argument name must be a symbol: #{inspect(k)}"
              )
          end

        {key_atom, v}
      end)

    if allowed_keys != nil do
      allow_other_keys =
        case List.keyfind(pairs, :allow_other_keys, 0) do
          {:allow_other_keys, val} -> val not in [nil, nil, false]
          nil -> false
        end

      unless allow_other_keys do
        allowed_set = MapSet.new([:allow_other_keys | allowed_keys])

        for {k, _v} <- pairs do
          unless MapSet.member?(allowed_set, k) do
            ExLisp.Condition.error(
              :program_error,
              format_control: "Unrecognized keyword argument: #{inspect(k)}"
            )
          end
        end
      end
    end

    pairs
  end

  # --- Structure & CLOS objects ---

  def make_struct(struct_name, default_slots, args) do
    opts = parse_lisp_keywords(args)
    tid = :ets.new(:lisp_struct, [:set, :public])

    Enum.each(default_slots, fn {slot, default_val} ->
      val = Keyword.get(opts, slot, default_val)
      put_struct_slot(tid, slot, val)
    end)

    {:struct, struct_name, tid}
  end

  def get_struct_slot({:instance, class, tid}, slot_name) do
    slot_value({:instance, class, tid}, slot_name)
  end

  def get_struct_slot({:struct, _name, tid}, slot_name) do
    norm_slot =
      cond do
        is_atom(slot_name) ->
          slot_name |> Atom.to_string() |> String.replace("-", "_") |> String.to_atom()

        true ->
          slot_name
      end

    case :erlang.get({:lisp_struct_slot, tid, norm_slot}) do
      nil ->
        case :ets.lookup(tid, norm_slot) do
          [{^norm_slot, val}] -> val
          _ -> nil
        end

      val ->
        val
    end
  end

  def get_struct_slot(_other, _slot), do: nil

  def set_struct_slot({:instance, class, tid}, slot_name, val) do
    set_slot_value({:instance, class, tid}, slot_name, val)
  end

  def set_struct_slot({:struct, _name, tid}, slot_name, val) do
    norm_slot =
      cond do
        is_atom(slot_name) ->
          slot_name |> Atom.to_string() |> String.replace("-", "_") |> String.to_atom()

        true ->
          slot_name
      end

    put_struct_slot(tid, norm_slot, val)
    val
  end

  def set_struct_slot(_other, _slot, val), do: val

  def copy_struct({:struct, name, tid}) do
    new_tid = :ets.new(:lisp_struct, [:set, :public])

    :ets.foldl(
      fn {k, _v}, _acc ->
        put_struct_slot(new_tid, k, get_struct_slot({:struct, name, tid}, k))
      end,
      nil,
      tid
    )

    {:struct, name, new_tid}
  end

  def copy_struct(other), do: other

  defp put_struct_slot(tid, slot, val) do
    :ets.insert(tid, {slot, val})
    :erlang.put({:lisp_struct_slot, tid, slot}, val)
  end

  def make_instance(args) when is_list(args) do
    case args do
      [class_name | initargs] ->
        ExLisp.CLOS.make_instance(class_name, initargs)

      _ ->
        raise ArgumentError, "make-instance requires at least class name"
    end
  end

  def make_instance(class_name), do: ExLisp.CLOS.make_instance(class_name, [])

  def slot_value(instance, slot_name), do: ExLisp.CLOS.slot_value(instance, slot_name)

  def set_slot_value(instance, slot_name, val),
    do: ExLisp.CLOS.set_slot_value(instance, slot_name, val)

  def slot_boundp(instance, slot_name), do: ExLisp.CLOS.slot_boundp(instance, slot_name)

  def slot_makunbound(instance, slot_name), do: ExLisp.CLOS.slot_makunbound(instance, slot_name)

  def slot_exists_p(instance, slot_name), do: ExLisp.CLOS.slot_exists_p(instance, slot_name)

  def class_of(obj), do: ExLisp.CLOS.class_of(obj)

  def find_class(name), do: ExLisp.CLOS.find_class(name)
  def find_class(name, errorp), do: ExLisp.CLOS.find_class(name, errorp)

  def class_name(class_or_name), do: ExLisp.CLOS.class_name(class_or_name)
  def class_precedence_list(class_or_name), do: ExLisp.CLOS.class_precedence_list(class_or_name)

  def subclassp(sub, super), do: ExLisp.CLOS.subclassp(sub, super)

  def call_next_method(args \\ nil), do: ExLisp.CLOS.call_next_method(args)

  def next_method_p, do: ExLisp.CLOS.next_method_p()

  # --- I/O & formatting ---

  def print(obj) do
    IO.puts("")
    IO.inspect(ExLisp.to_repl_display(obj))
    obj
  end

  def prin1(obj) do
    IO.inspect(ExLisp.to_repl_display(obj))
    obj
  end

  def princ(obj) do
    cond do
      is_binary(obj) ->
        IO.write(obj)

      match?(%ExLisp.Character{}, obj) ->
        IO.write(to_string(obj))

      true ->
        IO.write("#{inspect(ExLisp.to_repl_display(obj))}")
    end

    obj
  end

  def write(args) when is_list(args) do
    case args do
      [obj | rest] ->
        stream =
          case rest do
            [:stream, s | _] -> s
            [s | _] when is_pid(s) -> s
            _ -> nil
          end

        str_val = inspect(ExLisp.to_repl_display(obj))
        if stream && is_pid(stream), do: IO.write(stream, str_val), else: IO.write(str_val)
        obj

      _ ->
        nil
    end
  end

  def write(obj), do: write([obj])

  def write_to_string(obj) do
    inspect(ExLisp.to_repl_display(obj))
  end

  def prin1_to_string(obj), do: write_to_string(obj)

  def princ_to_string(obj) do
    cond do
      is_binary(obj) -> obj
      match?(%ExLisp.Character{}, obj) -> to_string(obj)
      true -> to_string(ExLisp.to_repl_display(obj))
    end
  end

  def eval(form) do
    ast = ExLisp.Macro.lisp_data_to_ast(form)
    LispBeam.evaluate_ast(ast)
  end

  def load(path) do
    file_path = to_string_val(path)

    cond do
      File.exists?(file_path) ->
        ExLisp.load_file(file_path)
        :t

      File.exists?("#{file_path}.lisp") ->
        ExLisp.load_file("#{file_path}.lisp")
        :t

      true ->
        raise "File not found: #{file_path}"
    end
  end

  def uiop_symbol_call([package, name | args]) do
    symbol_name = "#{to_string_val(package)}.#{to_string_val(name)}"
    function = ExLisp.Env.get_fun(ExLisp.Env.normalize_name(symbol_name))
    invoke_fn(function, args)
  end

  def file_exists_p(path), do: if(File.regular?(path |> to_string_val()), do: :t, else: nil)

  def directory_exists_p(path),
    do: if(File.dir?(path |> to_string_val()), do: :t, else: nil)

  def directory_pathname_p(path) do
    value = to_string_val(path)
    if String.ends_with?(value, "/") or File.dir?(value), do: :t, else: nil
  end

  def directory_files(path) do
    path
    |> to_string_val()
    |> Path.join("*")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
  end

  def subdirectories(path) do
    path
    |> to_string_val()
    |> Path.join("*")
    |> Path.wildcard()
    |> Enum.filter(&File.dir?/1)
    |> Enum.map(&(&1 <> "/"))
  end

  def unix_namestring(path), do: path |> ExLisp.Pathname.namestring() |> Path.expand()
  def delete_file_if_exists(path), do: if(File.rm(to_string_val(path)) == :ok, do: :t, else: nil)
  def getcwd([]), do: File.cwd!()
  def getcwd, do: File.cwd!()

  def default_temporary_directory([]), do: ExLisp.Pathname.pathname(System.tmp_dir!() <> "/")
  def default_temporary_directory, do: ExLisp.Pathname.pathname(System.tmp_dir!() <> "/")

  def ensure_directory_pathname(path) do
    value = path |> to_string_val() |> String.trim_trailing("/")
    ExLisp.Pathname.pathname(value <> "/")
  end

  def print_condition_backtrace(args) when is_list(args) do
    [condition | opts] = args
    options = parse_lisp_keywords(opts)
    stream = Keyword.get(options, :stream, :standard_error)
    IO.inspect(condition, device: if(stream == :standard_error, do: :stderr, else: :stdio))
    nil
  end

  def swank_create_server(_args), do: nil
  def swank_stop_server(_args), do: nil

  def compile_file(path, opts \\ []) do
    file_path = to_string_val(path)

    case ExLisp.compile_file(file_path, opts) do
      {:ok, _mod, beam_path} ->
        beam_path

      {:error, reason} ->
        raise "Compilation error for #{file_path}: #{inspect(reason)}"
    end
  end

  def read_from_string(args) when is_list(args) do
    case args do
      [string | rest] ->
        unless stringp(string) == :t do
          ExLisp.Condition.error(:type_error, datum: string, expected_type: :string)
        end

        {eof_error_p, eof_value, keyword_args} =
          case rest do
            [eof_error_p, eof_value | keyword_args] -> {eof_error_p, eof_value, keyword_args}
            [eof_error_p | keyword_args] -> {eof_error_p, nil, keyword_args}
            [] -> {:t, nil, []}
          end

        options = parse_lisp_keywords(keyword_args, [:start, :end, :preserve_whitespace])
        start = Keyword.get(options, :start, 0) || 0
        end_pos = Keyword.get(options, :end)
        preserve_whitespace = Keyword.get(options, :preserve_whitespace, nil) not in [nil, false]
        original = to_string_val(string)
        original_length = String.length(original)

        unless is_integer(start) and start >= 0 and start <= original_length do
          ExLisp.Condition.error(:type_error, datum: start, expected_type: :bounding_index)
        end

        unless is_nil(end_pos) or
                 (is_integer(end_pos) and end_pos >= start and end_pos <= original_length) do
          ExLisp.Condition.error(:type_error, datum: end_pos, expected_type: :bounding_index)
        end

        str =
          if is_integer(end_pos) do
            String.slice(original, start, max(end_pos - start, 0))
          else
            String.slice(original, start..-1//1)
          end

        read_suppressed =
          try do
            ExLisp.Env.get_var(:"*read_suppress*") not in [nil, false]
          rescue
            _ -> false
          end

        if read_suppressed do
          source_chars = String.to_charlist(str)
          validate_suppressed_syntax!(str)

          case scan_first_expr(source_chars, 0, [], false, false, 0, []) do
            {:ok, _expression, consumed_count} ->
              consumed_count =
                if not preserve_whitespace and
                     Enum.at(source_chars, consumed_count) in [?\s, ?\t, ?\n, ?\r] do
                  consumed_count + 1
                else
                  consumed_count
                end

              values(nil, start + consumed_count)

            :eof ->
              values(nil, start + String.length(str))

            :incomplete ->
              ExLisp.Condition.error(:reader_error, "Incomplete form under read suppression")
          end
        else
          readtable =
            try do
              ExLisp.Env.get_var(:"*readtable*")
            rescue
              _ -> ExLisp.Readtable.current_readtable()
            end

          str = ExLisp.Readtable.normalize_reader_syntax(str, readtable)

          chars = String.to_charlist(str)

          custom_macro_result =
            case chars do
              [char | rest] ->
                case ExLisp.Readtable.custom_macro_character(char, readtable) do
                  {:dispatch, _function, _non_terminating} ->
                    ExLisp.Condition.error(:reader_error, "Invalid dispatch macro expression")

                  {function, _non_terminating} ->
                    stream = ExLisp.Stream.make_string_input_stream(rest |> List.to_string())
                    value = invoke_fn(function, [stream, ExLisp.Character.new(char)])
                    values(value, start + 1 + ExLisp.Stream.file_position(stream))

                  nil ->
                    nil
                end

              [] ->
                nil
            end

          if custom_macro_result != nil do
            custom_macro_result
          else
            terminating_macro_index =
              chars
              |> Enum.with_index()
              |> Enum.find_value(fn {char, index} ->
                case ExLisp.Readtable.custom_macro_character(char, readtable) do
                  {_, false} -> index
                  {:dispatch, _, false} -> index
                  _ -> nil
                end
              end)

            source =
              if terminating_macro_index && terminating_macro_index > 0 do
                Enum.take(chars, terminating_macro_index) |> List.to_string()
              else
                str
              end

            source_chars = String.to_charlist(source)

            case scan_first_expr(source_chars, 0, [], false, false, 0, []) do
              {:ok, expr_str, consumed_count} ->
                consumed_count =
                  if not preserve_whitespace and
                       Enum.at(source_chars, consumed_count) in [?\s, ?\t, ?\n, ?\r] do
                    consumed_count + 1
                  else
                    consumed_count
                  end

                values(parse_read_expr(expr_str), start + consumed_count)

              :eof ->
                if eof_error_p in [:t, true] do
                  ExLisp.Condition.error(
                    :end_of_file,
                    stream: ExLisp.Stream.make_string_input_stream(str),
                    format_control: "Unexpected end of input"
                  )
                else
                  values(eof_value, start + String.length(str))
                end

              :incomplete ->
                ExLisp.Condition.error(
                  :reader_error,
                  "Incomplete form while reading from string"
                )
            end
          end
        end

      _ ->
        ExLisp.Condition.error(:program_error, "READ-FROM-STRING requires a string")
    end
  end

  def read_from_string(str) when is_binary(str), do: read_from_string([str])
  def read_from_string({:array, _, _} = str), do: read_from_string([str])

  def read(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]

    case args_list do
      [] ->
        stream = ExLisp.Stream.standard_input_stream()

        case read_one_s_expr(stream) do
          {:ok, val} ->
            val

          :eof ->
            ExLisp.Condition.error(
              :end_of_file,
              stream: ExLisp.Stream.standard_input_stream(),
              format_control: "End of file on standard input"
            )
        end

      [source | rest] ->
        if length(rest) > 3 do
          ExLisp.Condition.error(
            :program_error,
            format_control: "READ accepts at most four arguments"
          )
        end

        eof_error_p =
          case rest do
            [p | _] -> p not in [nil, nil, false]
            _ -> true
          end

        eof_val =
          case rest do
            [_, val | _] -> val
            _ -> nil
          end

        if is_binary(source) do
          trimmed = String.trim(source)

          if trimmed == "" do
            if eof_error_p do
              ExLisp.Condition.error(
                :end_of_file,
                stream: source,
                format_control: "End of file on input string"
              )
            else
              eof_val
            end
          else
            parse_read_expr(trimmed)
          end
        else
          device =
            case source do
              nil -> ExLisp.Stream.standard_input_stream()
              :t -> ExLisp.Stream.terminal_io_stream()
              %ExLisp.Stream{} = stream -> stream
              pid when is_pid(pid) -> pid
              _ -> :stdio
            end

          case read_one_s_expr(device) do
            {:ok, val} ->
              val

            :eof ->
              if eof_error_p do
                ExLisp.Condition.error(
                  :end_of_file,
                  stream: device,
                  format_control: "End of file on stream"
                )
              else
                eof_val
              end

            :incomplete ->
              ExLisp.Condition.error(
                :end_of_file,
                stream: device,
                format_control: "End of file while reading an expression"
              )
          end
        end
    end
  end

  defp read_one_s_expr(%ExLisp.Stream{id: id, device: pid})
       when is_pid(pid) do
    key = {:exlisp_stream_unread, id}
    unread = Process.get(key, [])

    case try_string_io_contents(pid) do
      {:ok, {in_str, _out_str}} ->
        combined = List.to_string(unread) <> in_str

        case scan_first_expr(String.to_charlist(combined), 0, [], false, false, 0, []) do
          {:ok, expr_str, consumed_count} ->
            consumed_count =
              if not Process.get(:exlisp_preserve_whitespace, false) and
                   Enum.at(String.to_charlist(combined), consumed_count) in [?\s, ?\t, ?\n, ?\r] do
                consumed_count + 1
              else
                consumed_count
              end

            unread_count = min(consumed_count, length(unread))
            remaining_unread = Enum.drop(unread, unread_count)
            Process.put(key, remaining_unread)
            device_count = consumed_count - unread_count
            if device_count > 0, do: _ = IO.read(pid, device_count)
            {:ok, parse_read_expr(expr_str)}

          :eof ->
            :eof

          :incomplete ->
            :incomplete
        end

      _ ->
        read_from_io_device(pid)
    end
  end

  defp read_one_s_expr(%ExLisp.Stream{type: type, extra: extra})
       when type in [:two_way, :echo] do
    read_one_s_expr(Map.fetch!(extra, :input))
  end

  defp read_one_s_expr(
         %ExLisp.Stream{
           id: id,
           type: :concatenated,
           extra: %{streams: initial_streams}
         } = stream
       ) do
    streams = Process.get({:exlisp_concatenated_streams, id}, initial_streams)

    case streams do
      [] ->
        :eof

      [head | tail] ->
        case read_one_s_expr(head) do
          :eof ->
            Process.put({:exlisp_concatenated_streams, id}, tail)
            read_one_s_expr(%{stream | extra: %{streams: tail}})

          result ->
            result
        end
    end
  end

  defp read_one_s_expr(device) do
    case try_string_io_contents(device) do
      {:ok, {in_str, _out_str}} ->
        read_from_string_buffer(device, in_str)

      _ ->
        read_from_io_device(device)
    end
  end

  defp try_string_io_contents(device) do
    if is_pid(device) do
      try do
        case StringIO.contents(device) do
          {in_str, out_str} when is_binary(in_str) and is_binary(out_str) ->
            {:ok, {in_str, out_str}}

          _ ->
            :error
        end
      rescue
        _ -> :error
      catch
        _, _ -> :error
      end
    else
      :error
    end
  end

  defp read_from_string_buffer(device, in_str) do
    chars = String.to_charlist(in_str)

    case scan_first_expr(chars, 0, [], false, false, 0, []) do
      {:ok, expr_str, consumed_count} ->
        _ = IO.read(device, consumed_count)
        {:ok, parse_read_expr(expr_str)}

      :eof ->
        :eof
    end
  end

  defp scan_first_expr([], consumed, stack, in_str, _in_cmt, block_depth, current) do
    if current != [] and stack == [] and not in_str and block_depth == 0 do
      {:ok, current |> Enum.reverse() |> List.to_string(), consumed}
    else
      if current != [] or stack != [] or in_str or block_depth > 0,
        do: :incomplete,
        else: :eof
    end
  end

  # Skipping leading whitespace & comments before expression starts
  defp scan_first_expr([ws | rest], consumed, [], false, false, 0, [])
       when ws in [?\s, ?\t, ?\n, ?\r] do
    scan_first_expr(rest, consumed + 1, [], false, false, 0, [])
  end

  defp scan_first_expr([?; | rest], consumed, [], false, false, 0, []) do
    scan_first_expr(rest, consumed + 1, [], false, true, 0, [])
  end

  defp scan_first_expr([?#, ?| | rest], consumed, [], false, false, 0, []) do
    scan_first_expr(rest, consumed + 2, [], false, false, 1, [])
  end

  # Inside line comment
  defp scan_first_expr([?\n | rest], consumed, stack, _in_str, true, 0, current) do
    if stack == [] and current != [] do
      {:ok, current |> Enum.reverse() |> List.to_string(), consumed}
    else
      scan_first_expr(rest, consumed + 1, stack, false, false, 0, current)
    end
  end

  defp scan_first_expr([_c | rest], consumed, stack, in_str, true, 0, current) do
    scan_first_expr(rest, consumed + 1, stack, in_str, true, 0, current)
  end

  # Inside block comment
  defp scan_first_expr([?#, ?| | rest], consumed, stack, in_str, in_cmt, depth, current)
       when depth > 0 do
    scan_first_expr(rest, consumed + 2, stack, in_str, in_cmt, depth + 1, current)
  end

  defp scan_first_expr([?|, ?# | rest], consumed, stack, in_str, in_cmt, 1, current) do
    scan_first_expr(rest, consumed + 2, stack, in_str, in_cmt, 0, current)
  end

  defp scan_first_expr([?|, ?# | rest], consumed, stack, in_str, in_cmt, depth, current)
       when depth > 1 do
    scan_first_expr(rest, consumed + 2, stack, in_str, in_cmt, depth - 1, current)
  end

  defp scan_first_expr([_c | rest], consumed, stack, in_str, in_cmt, depth, current)
       when depth > 0 do
    scan_first_expr(rest, consumed + 1, stack, in_str, in_cmt, depth, current)
  end

  # Inside string literal
  defp scan_first_expr([?\\, c | rest], consumed, stack, true, false, 0, current) do
    scan_first_expr(rest, consumed + 2, stack, true, false, 0, [c, ?\\ | current])
  end

  defp scan_first_expr([?\" | rest], consumed, stack, true, false, 0, current) do
    new_curr = [?\" | current]

    if stack == [] do
      {:ok, new_curr |> Enum.reverse() |> List.to_string(), consumed + 1}
    else
      scan_first_expr(rest, consumed + 1, stack, false, false, 0, new_curr)
    end
  end

  defp scan_first_expr([c | rest], consumed, stack, true, false, 0, current) do
    scan_first_expr(rest, consumed + 1, stack, true, false, 0, [c | current])
  end

  # Outside strings, a single escape keeps the following delimiter in the token.
  defp scan_first_expr([?\\, c | rest], consumed, stack, false, false, 0, current) do
    scan_first_expr(rest, consumed + 2, stack, false, false, 0, [c, ?\\ | current])
  end

  # String start
  defp scan_first_expr([?\" | rest], consumed, stack, false, false, 0, current) do
    scan_first_expr(rest, consumed + 1, stack, true, false, 0, [?\" | current])
  end

  # Opening bracket
  defp scan_first_expr([open | rest], consumed, stack, false, false, 0, current)
       when open == ?( and current == [] do
    scan_first_expr(rest, consumed + 1, [?) | stack], false, false, 0, [open | current])
  end

  defp scan_first_expr([open | rest], consumed, [], false, false, 0, current)
       when open == ?( and current != [] do
    prefix = current |> Enum.reverse() |> List.to_string()

    if String.starts_with?(prefix, "#") do
      scan_first_expr(rest, consumed + 1, [?)], false, false, 0, [open | current])
    else
      {:ok, prefix, consumed}
    end
  end

  defp scan_first_expr([open | rest], consumed, stack, false, false, 0, current)
       when open == ?( and stack != [] do
    scan_first_expr(rest, consumed + 1, [?) | stack], false, false, 0, [open | current])
  end

  # Closing bracket
  defp scan_first_expr(
         [close | rest],
         consumed,
         [expected | stack_rest],
         false,
         false,
         0,
         current
       )
       when close == expected do
    new_curr = [close | current]

    if stack_rest == [] do
      {:ok, new_curr |> Enum.reverse() |> List.to_string(), consumed + 1}
    else
      scan_first_expr(rest, consumed + 1, stack_rest, false, false, 0, new_curr)
    end
  end

  # Delimiter when stack is empty and we already have token characters
  defp scan_first_expr([delim | _rest], consumed, [], false, false, 0, current)
       when delim in [?\s, ?\t, ?\n, ?\r, ?;, ?(, ?)] and
              current != [] do
    {:ok, current |> Enum.reverse() |> List.to_string(), consumed}
  end

  # General character
  defp scan_first_expr([c | rest], consumed, stack, false, false, 0, current) do
    scan_first_expr(rest, consumed + 1, stack, false, false, 0, [c | current])
  end

  defp validate_suppressed_syntax!(str) do
    trimmed = String.trim_leading(str, " \t\n\r")

    if String.starts_with?(trimmed, "' )") or String.starts_with?(trimmed, "')") or
         trimmed in ["#<", "# ", "#)"] do
      ExLisp.Condition.error(
        :reader_error,
        stream: ExLisp.Stream.make_string_input_stream(str),
        format_control: "Invalid reader syntax"
      )
    end
  end

  defp read_from_io_device(device) do
    case IO.read(device, :line) do
      :eof -> :eof
      {:error, _} -> :eof
      line -> {:ok, parse_read_expr(line)}
    end
  end

  defp parse_read_expr(str) do
    Process.put(:exlisp_reader_mode, true)

    try do
      case ExLisp.LispParser.parse(str) do
        {:ok, ast} ->
          ast_to_lisp_val(ast)

        {:error, reason} ->
          ExLisp.Condition.error(:reader_error, reason)
      end
    after
      Process.delete(:exlisp_reader_mode)
    end
  end

  defp ast_to_lisp_val(ast) do
    case ast do
      {:reader_macro, _, inner} ->
        LispBeam.evaluate_ast(inner)

      {:lit, v} ->
        v

      {:integer, _, v} ->
        v

      {:float, _, v} ->
        v

      {:keyword, _, v} ->
        v

      {:id, _, [name]} ->
        preserve_case = ExLisp.Readtable.readtable_case() == :preserve

        cond do
          not preserve_case and String.downcase(name) == "nil" ->
            nil

          not preserve_case and String.downcase(name) == "t" ->
            :t

          true ->
            ExLisp.Package.intern(name)
            |> unwrap_mv_primary()
        end

      {:list, _, [{:id, _, [op]} | _]} = reader_macro
      when op in ["function", "make_array", "make_array_from_contents"] ->
        LispBeam.evaluate_ast(reader_macro)

      {:list, _, items} ->
        Enum.map(items, &ast_to_lisp_val/1)

      {:vector, _, items} ->
        items |> Enum.map(&ast_to_lisp_val/1) |> vector()

      {:quoted, _, items} ->
        Enum.map(items, &ast_to_lisp_val/1)

      _ ->
        ast
    end
  end

  def format(args) when is_list(args) do
    case args do
      [dest, fmt_string | rest] ->
        format(dest, fmt_string, rest)

      _ ->
        ""
    end
  end

  def format(dest, fmt_string, args) when is_list(args) do
    fmt = to_string_val(fmt_string)
    formatted = ExLisp.CLFormat.format(fmt, args)

    cond do
      dest in [:t, :T, true, "t", "T"] ->
        IO.write(formatted)
        nil

      dest in [nil, false] ->
        formatted

      match?(%ExLisp.Stream{}, dest) ->
        ExLisp.Stream.write_string(formatted, dest)
        nil

      is_pid(dest) or is_port(dest) ->
        IO.write(dest, formatted)
        nil

      true ->
        formatted
    end
  end

  def format(dest, fmt_string, arg) do
    format(dest, fmt_string, [arg])
  end

  def format(dest, fmt_string) do
    format(dest, fmt_string, [])
  end

  # --- Utilities ---

  def progv_eval(symbols, values, body_fn) when is_function(body_fn, 0) do
    sym_list = if is_list(symbols), do: symbols, else: [symbols]
    val_list = if is_list(values), do: values, else: [values]

    old_bindings =
      Enum.map(sym_list, fn sym ->
        norm = normalize_sym_prop(sym)

        old_val =
          if ExLisp.Env.has_var?(norm), do: {:ok, ExLisp.Env.get_var(norm)}, else: :unbound

        {norm, old_val}
      end)

    sym_list
    |> Enum.zip_reduce(val_list ++ Stream.cycle([nil]), nil, fn sym, val, _acc ->
      norm = normalize_sym_prop(sym)
      ExLisp.Env.put_var(norm, val)
      nil
    end)

    try do
      body_fn.()
    after
      Enum.each(old_bindings, fn
        {norm, {:ok, old_val}} -> ExLisp.Env.put_var(norm, old_val)
        {norm, :unbound} -> ExLisp.Env.delete_var(norm)
      end)
    end
  end

  def error(args) when is_list(args) do
    case args do
      [datum | rest] -> ExLisp.Condition.error(datum, rest)
      datum -> ExLisp.Condition.error(datum, [])
    end
  end

  def error(datum), do: ExLisp.Condition.error(datum, [])
  def error(datum, a1), do: ExLisp.Condition.error(datum, [a1])
  def error(datum, a1, a2), do: ExLisp.Condition.error(datum, [a1, a2])
  def error(datum, a1, a2, a3), do: ExLisp.Condition.error(datum, [a1, a2, a3])
  def error(datum, a1, a2, a3, a4), do: ExLisp.Condition.error(datum, [a1, a2, a3, a4])
  def error(datum, a1, a2, a3, a4, a5), do: ExLisp.Condition.error(datum, [a1, a2, a3, a4, a5])

  def error(datum, a1, a2, a3, a4, a5, a6),
    do: ExLisp.Condition.error(datum, [a1, a2, a3, a4, a5, a6])

  def warn(args) when is_list(args) do
    case args do
      [datum | rest] -> ExLisp.Condition.warn(datum, rest)
      datum -> ExLisp.Condition.warn(datum, [])
    end
  end

  def warn(datum), do: ExLisp.Condition.warn(datum, [])
  def warn(datum, a1), do: ExLisp.Condition.warn(datum, [a1])
  def warn(datum, a1, a2), do: ExLisp.Condition.warn(datum, [a1, a2])

  def cerror(args) when is_list(args) do
    case args do
      [continue_control, datum | rest] -> ExLisp.Condition.cerror(continue_control, datum, rest)
      _ -> ExLisp.Condition.error(:program_error, "CERROR requires at least two arguments")
    end
  end

  def cerror(continue_control, datum), do: ExLisp.Condition.cerror(continue_control, datum, [])

  def cerror(continue_control, datum, a1),
    do: ExLisp.Condition.cerror(continue_control, datum, [a1])

  def cerror(continue_control, datum, a1, a2),
    do: ExLisp.Condition.cerror(continue_control, datum, [a1, a2])

  # --- Symbol & package ---

  defp get_plist_table do
    case :ets.whereis(:lisp_symbol_plist) do
      :undefined ->
        try do
          :ets.new(:lisp_symbol_plist, [:set, :public, :named_table])
        rescue
          _ -> :lisp_symbol_plist
        end

      tid ->
        tid
    end
  end

  defp normalize_sym_prop(%ExLisp.Symbol{id: id, name: name}) do
    if id != nil do
      :"$uninterned_#{id}$"
    else
      normalize_sym_prop(name)
    end
  end

  defp normalize_sym_prop(item) do
    item = LispBeam.extract_symbol_name(item)

    cond do
      is_atom(item) ->
        item
        |> Atom.to_string()
        |> String.downcase()
        |> String.replace("-", "_")
        |> String.to_atom()

      is_binary(item) ->
        item |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      true ->
        item
    end
  end

  def gensym(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]

    prefix =
      case args_list do
        [p | _] when is_binary(p) -> p
        [p | _] when is_atom(p) -> Atom.to_string(p)
        [p | _] when is_integer(p) -> "G#{p}"
        _ -> "G"
      end

    id = System.unique_integer([:positive, :monotonic])
    :"#{String.downcase(prefix)}#{id}"
  end

  def gentemp(args \\ []), do: gensym(args)

  def make_symbol(name) do
    unless stringp(name) == :t do
      ExLisp.Condition.error(:type_error, datum: name, expected_type: :string)
    end

    str = to_string_val(name)
    %ExLisp.Symbol{name: str, id: System.unique_integer([:positive, :monotonic])}
  end

  def copy_symbol(args) when is_list(args) do
    case args do
      [sym] -> copy_symbol(sym, nil)
      [sym, copy_props] -> copy_symbol(sym, copy_props)
      _ -> ExLisp.Condition.error(:program_error, "COPY-SYMBOL requires one or two arguments")
    end
  end

  def copy_symbol(sym, copy_props \\ nil) do
    sym = unwrap_mv_primary(sym)
    copy_props = unwrap_mv_primary(copy_props)
    name = symbol_name(sym)
    new_sym = %ExLisp.Symbol{name: name, id: System.unique_integer([:positive, :monotonic])}

    if truthy?(copy_props) do
      old_plist = symbol_plist(sym)
      set_symbol_plist(new_sym, old_plist)

      if truthy?(boundp(sym)) do
        try do
          val = symbol_value(sym)
          set_symbol_value(new_sym, val)
        rescue
          _ -> :ok
        end
      end

      if truthy?(fboundp(sym)) do
        try do
          fun = symbol_function(sym)
          set_symbol_function(new_sym, fun)
        rescue
          _ -> :ok
        end
      end
    end

    new_sym
  end

  @special_operators MapSet.new([
                       :block,
                       :catch,
                       :eval_when,
                       :flet,
                       :function,
                       :go,
                       :if,
                       :labels,
                       :let,
                       :letstar,
                       :"let*",
                       :load_time_value,
                       :locally,
                       :macrolet,
                       :multiple_value_call,
                       :multiple_value_prog1,
                       :progn,
                       :progv,
                       :quote,
                       :return_from,
                       :setq,
                       :symbol_macrolet,
                       :tagbody,
                       :the,
                       :throw,
                       :unwind_protect
                     ])

  def special_operator_p(sym) do
    special_operator_p_value(sym)
  end

  defp special_operator_p_value(sym) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    norm = normalize_sym_prop(sym)
    MapSet.member?(@special_operators, norm) |> lisp_bool()
  end

  def compiler_macro_function(args) when is_list(args) do
    case args do
      [name] -> compiler_macro_function(name)
      _ -> raise ArgumentError, "compiler-macro-function requires 1 argument"
    end
  end

  def compiler_macro_function(name), do: ExLisp.Env.get_compiler_macro(name)

  def symbol_name(%ExLisp.Symbol{name: name}), do: name
  def symbol_name({:__keyword__, name}), do: symbol_name(name)

  def symbol_name(sym) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    str = Atom.to_string(sym)

    str = String.trim_leading(str, ":")

    str =
      case ExLisp.Package.symbol_package(sym) do
        %ExLisp.Package{name: package_name} ->
          prefix = String.downcase(package_name) <> "."

          if String.starts_with?(String.downcase(str), prefix) do
            String.slice(str, String.length(prefix)..-1//1)
          else
            str
          end

        _ ->
          str
      end

    cleaned =
      case str do
        "#:UNINTERNED_" <> rest ->
          case String.split(rest, "_", parts: 2) do
            [_id, name] ->
              if String.starts_with?(name, "|") and String.ends_with?(name, "|") do
                String.slice(name, 1..-2//1)
              else
                String.replace(name, "_", "-") |> String.upcase()
              end

            _ ->
              rest
          end

        "#:uninterned_" <> rest ->
          case String.split(rest, "_", parts: 2) do
            [_id, name] ->
              if String.starts_with?(name, "|") and String.ends_with?(name, "|") do
                String.slice(name, 1..-2//1)
              else
                String.replace(name, "_", "-") |> String.upcase()
              end

            _ ->
              rest
          end

        "#:" <> rest ->
          rest

        "|" <> rest ->
          if String.length(rest) > 0, do: String.trim_trailing(rest, "|"), else: "|"

        other ->
          other |> String.upcase() |> String.replace("_", "-")
      end

    cleaned
  end

  def symbol_value([sym]), do: symbol_value(sym)
  def symbol_value(nil), do: nil
  def symbol_value(:t), do: :t

  def symbol_value(sym) do
    sym = unwrap_mv_primary(sym)

    case sym do
      nil ->
        nil

      :t ->
        :t

      _ ->
        norm = normalize_sym_prop(sym)
        ExLisp.Env.get_var(norm)
    end
  end

  def set_symbol_value([sym, val]), do: set_symbol_value(sym, val)

  def set_symbol_value(sym, val) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    sym = unwrap_mv_primary(sym)
    val = unwrap_mv_primary(val)
    norm = normalize_sym_prop(sym)
    ExLisp.Env.set_var(norm, val)
    val
  end

  def symbol_function(sym) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    norm = normalize_sym_prop(sym)
    ExLisp.Env.get_fun(norm)
  end

  def fdefinition(sym) do
    norm = normalize_function_name(sym)

    cond do
      ExLisp.Env.has_fun?(norm) ->
        ExLisp.Env.get_fun(norm)

      macro_function(norm) != nil ->
        macro_function(norm)

      special_operator_p(norm) == :t ->
        ExLisp.Closure.new(fn _args -> nil end, norm)

      true ->
        ExLisp.Condition.error(:undefined_function, name: sym)
    end
  end

  def set_symbol_function(sym, fun) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    norm = normalize_sym_prop(sym)
    ExLisp.Env.put_fun(norm, fun)
    fun
  end

  def set_fdefinition(sym, fun) do
    norm = normalize_function_name(sym)
    ExLisp.Env.put_fun(norm, fun)
    fun
  end

  def fmakunbound(sym) do
    norm = normalize_function_name(sym)
    ExLisp.Env.delete_fun(norm)
    ExLisp.Env.delete_macro(norm)
    sym
  end

  def makunbound(sym) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    norm = normalize_sym_prop(sym)
    ExLisp.Env.delete_var(norm)
    :erlang.erase(norm)
    sym
  end

  def cell_error_name([c | _]), do: cell_error_name(c)

  def cell_error_name(c) do
    cond do
      match?({:instance, _, _}, c) ->
        case ExLisp.CLOS.slot_value(c, :name) do
          nil ->
            ctrl = ExLisp.CLOS.slot_value(c, :format_control) || ""

            cond do
              String.starts_with?(ctrl, "Unbound variable: ") ->
                name = String.trim_leading(ctrl, "Unbound variable: ")
                String.to_atom(name)

              String.starts_with?(ctrl, "Undefined function: ") ->
                name = String.trim_leading(ctrl, "Undefined function: ")
                String.to_atom(name)

              true ->
                nil
            end

          name ->
            name
        end

      is_struct(c) and Map.has_key?(c, :message) ->
        msg = c.message

        cond do
          String.starts_with?(msg, "Unbound variable: ") ->
            name = String.trim_leading(msg, "Unbound variable: ")
            String.to_atom(name)

          String.starts_with?(msg, "Undefined function: ") ->
            name = String.trim_leading(msg, "Undefined function: ")
            String.to_atom(name)

          true ->
            nil
        end

      is_atom(c) ->
        c

      true ->
        nil
    end
  end

  def get(args) when is_list(args) do
    case args do
      [sym, prop, default] -> get_symbol_prop(sym, prop, default)
      [sym, prop] -> get_symbol_prop(sym, prop, nil)
      _ -> ExLisp.Condition.error(:program_error, "GET requires at least two arguments")
    end
  end

  def get(sym, prop, default \\ nil) do
    get_symbol_prop(sym, prop, default)
  end

  def set_get(sym, prop, val) do
    set_symbol_prop(sym, prop, val)
  end

  def get_symbol_prop(sym, prop, default \\ nil) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    sym = unwrap_mv_primary(sym)
    prop = unwrap_mv_primary(prop)
    default = unwrap_mv_primary(default)
    norm_sym = normalize_sym_prop(sym)
    norm_prop = normalize_sym_prop(prop)
    plist = symbol_plist(norm_sym)
    get_plist_prop(plist, norm_prop, default)
  end

  def set_symbol_prop(sym, prop, val) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    sym = unwrap_mv_primary(sym)
    prop = unwrap_mv_primary(prop)
    val = unwrap_mv_primary(val)
    norm_sym = normalize_sym_prop(sym)
    norm_prop = normalize_sym_prop(prop)
    plist = symbol_plist(norm_sym)
    new_plist = set_plist_prop(plist, norm_prop, val)
    set_symbol_plist(norm_sym, new_plist)
    val
  end

  def remprop(sym, prop) do
    unless symbol_designator?(sym) do
      ExLisp.Condition.error(:type_error, datum: sym, expected_type: :symbol)
    end

    sym = unwrap_mv_primary(sym)
    prop = unwrap_mv_primary(prop)
    norm_sym = normalize_sym_prop(sym)
    norm_prop = normalize_sym_prop(prop)
    plist = symbol_plist(norm_sym)

    case remove_plist_prop(plist, norm_prop) do
      {true, new_plist} ->
        set_symbol_plist(norm_sym, new_plist)
        :t

      {false, _} ->
        nil
    end
  end

  def symbol_plist(sym) do
    sym = unwrap_mv_primary(sym)
    tab = get_plist_table()
    norm_sym = normalize_sym_prop(sym)

    case :ets.lookup(tab, {:plist, norm_sym}) do
      [{_, plist}] when is_list(plist) -> plist
      _ -> []
    end
  end

  def set_symbol_plist(sym, plist) do
    sym = unwrap_mv_primary(sym)
    plist = unwrap_mv_primary(plist)
    tab = get_plist_table()
    norm_sym = normalize_sym_prop(sym)
    plist_list = if is_list(plist), do: plist, else: []
    :ets.insert(tab, {{:plist, norm_sym}, plist_list})
    plist
  end

  defp get_plist_prop([], _prop, default), do: default

  defp get_plist_prop([p, v | rest], prop, default) do
    if p == prop or normalize_sym_prop(p) == prop do
      v
    else
      get_plist_prop(rest, prop, default)
    end
  end

  defp get_plist_prop(_other, _prop, default), do: default

  defp set_plist_prop([], prop, val), do: [prop, val]

  defp set_plist_prop([p, _v | rest], prop, val)
       when p == prop or :erlang.element(1, {p == prop}) == true do
    [prop, val | rest]
  end

  defp set_plist_prop([p, v | rest], prop, val) do
    if p == prop or normalize_sym_prop(p) == prop do
      [prop, val | rest]
    else
      [p, v | set_plist_prop(rest, prop, val)]
    end
  end

  defp set_plist_prop(other, prop, val), do: [prop, val | List.wrap(other)]

  defp remove_plist_prop([], _prop), do: {false, []}

  defp remove_plist_prop([p, _v | rest], prop) when p == prop do
    {true, rest}
  end

  defp remove_plist_prop([p, v | rest], prop) do
    if normalize_sym_prop(p) == prop do
      {true, rest}
    else
      {removed?, new_rest} = remove_plist_prop(rest, prop)
      {removed?, [p, v | new_rest]}
    end
  end

  defp remove_plist_prop(other, _prop), do: {false, other}

  # --- Bitwise & math operations ---

  def logand(args) when is_list(args) do
    Enum.each(args, &require_integer!/1)
    Enum.reduce(args, -1, &band/2)
  end

  def logand, do: -1

  def logand(a, b) do
    require_integer!(a)
    require_integer!(b)
    band(a, b)
  end

  defp require_integer!(value) do
    if not is_integer(value) do
      ExLisp.Condition.error(:type_error, datum: value, expected_type: :integer)
    end

    value
  end

  def logior(args) when is_list(args) do
    Enum.each(args, &require_integer!/1)
    Enum.reduce(args, 0, &bor/2)
  end

  def logior, do: 0

  def logior(a, b) do
    require_integer!(a)
    require_integer!(b)
    bor(a, b)
  end

  def logxor(args) when is_list(args) do
    Enum.each(args, &require_integer!/1)
    Enum.reduce(args, 0, &bxor/2)
  end

  def logxor, do: 0

  def logxor(a, b) do
    require_integer!(a)
    require_integer!(b)
    bxor(a, b)
  end

  def lognot(n) when is_integer(n), do: bnot(n)

  def lognot(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :integer)

  def logeqv(args) when is_list(args) do
    Enum.each(args, &require_integer!/1)

    case args do
      [] -> -1
      [single] -> single
      [first | rest] -> Enum.reduce(rest, first, fn elem, acc -> bnot(bxor(acc, elem)) end)
    end
  end

  def logeqv, do: -1

  def logeqv(a, b) do
    require_integer!(a)
    require_integer!(b)
    bnot(bxor(a, b))
  end

  def lognand(a, b), do: bnot(band(require_integer!(a), require_integer!(b)))
  def lognor(a, b), do: bnot(bor(require_integer!(a), require_integer!(b)))
  def logandc1(a, b), do: band(bnot(require_integer!(a)), require_integer!(b))
  def logandc2(a, b), do: band(require_integer!(a), bnot(require_integer!(b)))
  def logorc1(a, b), do: bor(bnot(require_integer!(a)), require_integer!(b))
  def logorc2(a, b), do: bor(require_integer!(a), bnot(require_integer!(b)))

  def ash(n, count) when is_integer(n) and is_integer(count) do
    if count >= 0 do
      bsl(n, count)
    else
      bsr(n, -count)
    end
  end

  def ash(n, count) do
    ExLisp.Condition.error(
      :type_error,
      datum: if(is_integer(n), do: count, else: n),
      expected_type: :integer
    )
  end

  def logbitp(index, n) when is_integer(index) and is_integer(n) do
    if index < 0 do
      ExLisp.Condition.error(
        :type_error,
        datum: index,
        expected_type: [:integer, 0]
      )
    end

    if band(bsr(n, index), 1) == 1, do: :t, else: nil
  end

  def logbitp(index, n) do
    if is_integer(index) do
      ExLisp.Condition.error(:type_error, datum: n, expected_type: :integer)
    else
      ExLisp.Condition.error(:type_error, datum: index, expected_type: [:integer, 0])
    end
  end

  def logcount(0), do: 0
  def logcount(-1), do: 0

  def logcount(n) when is_integer(n) and n > 0 do
    bin = :binary.encode_unsigned(n)
    count_byte_bits(bin, 0)
  end

  def logcount(n) when is_integer(n) and n < 0 do
    logcount(bnot(n))
  end

  def logcount(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :integer)

  defp count_byte_bits(<<>>, acc), do: acc

  defp count_byte_bits(<<byte, rest::binary>>, acc) do
    count_byte_bits(rest, acc + byte_popcount(byte))
  end

  defp byte_popcount(b) do
    b1 = b - band(bsr(b, 1), 0x55)
    b2 = band(b1, 0x33) + band(bsr(b1, 2), 0x33)
    band(b2 + bsr(b2, 4), 0x0F)
  end

  def integer_length(0), do: 0
  def integer_length(-1), do: 0

  def integer_length(n) when is_integer(n) and n > 0 do
    bin = :binary.encode_unsigned(n)
    <<first, _rest::binary>> = bin
    (Kernel.byte_size(bin) - 1) * 8 + byte_len_bits(first)
  end

  def integer_length(n) when is_integer(n) and n < 0 do
    integer_length(bnot(n))
  end

  def integer_length(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :integer)

  defp byte_len_bits(b) when b >= 128, do: 8
  defp byte_len_bits(b) when b >= 64, do: 7
  defp byte_len_bits(b) when b >= 32, do: 6
  defp byte_len_bits(b) when b >= 16, do: 5
  defp byte_len_bits(b) when b >= 8, do: 4
  defp byte_len_bits(b) when b >= 4, do: 3
  defp byte_len_bits(b) when b >= 2, do: 2
  defp byte_len_bits(b) when b >= 1, do: 1
  defp byte_len_bits(0), do: 0

  def isqrt(n) when is_integer(n) and n >= 0 do
    if n == 0 do
      0
    else
      do_isqrt(n, n)
    end
  end

  def isqrt(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: [:integer, 0])

  defp do_isqrt(n, x0) do
    x1 = div(x0 + div(n, x0), 2)

    if x1 < x0 do
      do_isqrt(n, x1)
    else
      x0
    end
  end

  def byte(size, pos) when is_integer(size) and is_integer(pos), do: {:byte, size, pos}

  def byte_size({:byte, size, _pos}) when is_integer(size), do: size
  def byte_position({:byte, _size, pos}) when is_integer(pos), do: pos

  def ldb({:byte, size, pos}, integer)
      when is_integer(size) and is_integer(pos) and is_integer(integer) do
    mask = bsl(1, size) - 1
    shifted = if pos >= 0, do: bsr(integer, pos), else: bsl(integer, -pos)
    band(shifted, mask)
  end

  def ldb_test({:byte, size, pos} = bytespec, integer)
      when is_integer(size) and is_integer(pos) and is_integer(integer) do
    lisp_bool(ldb(bytespec, integer) != 0)
  end

  def mask_field({:byte, size, pos}, integer)
      when is_integer(size) and size >= 0 and is_integer(pos) and pos >= 0 and
             is_integer(integer) do
    band(integer, bsl(bsl(1, size) - 1, pos))
  end

  def random(arg1, arg2 \\ nil)

  def random(limit, state) when is_integer(limit) and limit > 0,
    do: random_from_state(limit, state, &:rand.uniform_s/2)

  def random(limit, state) when is_float(limit) and limit > 0.0,
    do: random_from_state(limit, state, fn _, seed -> :rand.uniform_s(seed) end)

  def random(limit, _state),
    do:
      ExLisp.Condition.error(
        :type_error,
        datum: limit,
        expected_type: [:or, [:integer, 1, :*], [:float, 0, :*]]
      )

  def make_random_state, do: clone_random_state(nil)
  def make_random_state(state) when state in [nil, :t], do: clone_random_state(state)
  def make_random_state({:random_state, _} = state), do: clone_random_state(state)

  def make_random_state(other),
    do:
      ExLisp.Condition.error(
        :type_error,
        datum: other,
        expected_type: [:or, [:member, nil, :t], :random_state]
      )

  defp clone_random_state(:t) do
    unique = System.unique_integer([:positive, :monotonic])
    seed_s = :rand.seed_s(:exsss, {unique, unique >>> 16, System.system_time()})
    build_random_state(seed_s)
  end

  defp clone_random_state({:random_state, tid}) do
    seed_s = lookup_random_seed(tid)
    build_random_state(seed_s)
  end

  defp clone_random_state(_) do
    build_random_state(global_random_seed())
  end

  defp global_random_seed() do
    tid = ensure_global_random_table()

    case :ets.lookup(tid, :seed) do
      [{:seed, seed_s}] ->
        seed_s

      [] ->
        seed_s = :rand.seed_s(:exsss)
        :ets.insert(tid, {:seed, seed_s})
        seed_s
    end
  end

  defp ensure_global_random_table() do
    case :ets.whereis(:exlisp_global_random_state) do
      :undefined ->
        try do
          :ets.new(:exlisp_global_random_state, [:named_table, :public, :set])
        rescue
          ArgumentError -> :exlisp_global_random_state
        end

      tid ->
        tid
    end
  end

  defp build_random_state(seed_s) do
    tid = :ets.new(:lisp_random_state, [:set, :public])
    :ets.insert(tid, {:seed, seed_s})
    {:random_state, tid}
  end

  defp lookup_random_seed(tid) do
    case :ets.lookup(tid, :seed) do
      [{:seed, seed_s}] -> seed_s
      [] -> global_random_seed()
    end
  end

  defp random_from_state(limit, {:random_state, tid}, uniform_fun) do
    seed_s = lookup_random_seed(tid)
    {value, next_seed} = uniform_fun.(limit, seed_s)
    :ets.insert(tid, {:seed, next_seed})
    normalize_random_value(value, limit)
  end

  defp random_from_state(limit, _global, _uniform_fun) do
    tid = ensure_global_random_table()
    seed_s = global_random_seed()

    {value, next_seed} =
      if is_integer(limit) do
        :rand.uniform_s(limit, seed_s)
      else
        :rand.uniform_s(seed_s)
      end

    :ets.insert(tid, {:seed, next_seed})
    normalize_random_value(value, limit)
  end

  defp normalize_random_value(value, limit) when is_integer(limit), do: value - 1
  defp normalize_random_value(value, limit) when is_float(limit), do: value * limit

  def make_string(args) when is_list(args) do
    case args do
      [size | rest] ->
        unless is_integer(size) and size >= 0 do
          ExLisp.Condition.error(:type_error, datum: size, expected_type: [:integer, 0])
        end

        opts = parse_lisp_keywords(rest, [:initial_element, :element_type])

        initial_element =
          case List.keyfind(opts, :initial_element, 0) do
            {:initial_element, elem} ->
              cond do
                match?(%ExLisp.Character{}, elem) -> elem.code
                is_integer(elem) -> elem
                is_binary(elem) and Kernel.byte_size(elem) > 0 -> hd(String.to_charlist(elem))
                true -> ?\s
              end

            nil ->
              ?\s
          end

        String.duplicate(<<initial_element::utf8>>, size)

      _ ->
        ExLisp.Condition.error(:program_error, "MAKE-STRING requires at least one argument")
    end
  end

  def make_string(size, opts \\ []) when is_integer(size) and size >= 0 do
    opt_list = if is_list(opts), do: opts, else: [opts]
    make_string([size | opt_list])
  end

  def char_name(char) do
    code = char_code(char)
    ExLisp.Character.code_to_name(code)
  end

  def name_char(name) do
    str = string_designator_to_string(name)

    case ExLisp.Character.name_to_code(str) do
      nil -> nil
      code -> ExLisp.Character.new(code)
    end
  end

  def digit_char(arg1, arg2 \\ 10)

  def digit_char(args, _radix) when is_list(args) do
    case args do
      [weight, radix | _] -> digit_char(weight, radix)
      [weight | _] -> digit_char(weight, 10)
      _ -> nil
    end
  end

  def digit_char(weight, radix) do
    unless is_integer(weight) and weight >= 0 do
      ExLisp.Condition.error(:type_error, datum: weight, expected_type: [:integer, 0])
    end

    radix = validate_radix!(radix)

    if weight < radix do
      code =
        cond do
          weight < 10 -> ?0 + weight
          true -> ?A + (weight - 10)
        end

      ExLisp.Character.new(code)
    else
      nil
    end
  end

  defp validate_radix!(radix) when is_integer(radix) and radix >= 2 and radix <= 36, do: radix

  defp validate_radix!(radix) do
    ExLisp.Condition.error(:type_error, datum: radix, expected_type: [:integer, 2, 36])
  end

  def char_int(char), do: char_code(char)
  def int_char(int), do: code_char(int)

  def sxhash(obj) do
    obj
    |> sxhash_canonical()
    |> :erlang.phash2(2_147_483_647)
  end

  defp sxhash_canonical(value) when is_binary(value),
    do: {:character_sequence, String.to_charlist(value)}

  defp sxhash_canonical(%ExLisp.Character{code: code}),
    do: {:character, code}

  defp sxhash_canonical(%ExLisp.Symbol{} = symbol),
    do: {:symbol, symbol_name(symbol)}

  defp sxhash_canonical(%ExLisp.Pathname{} = path),
    do: {:pathname, Map.from_struct(path)}

  defp sxhash_canonical(%ExLisp.Ratio{} = ratio),
    do: {:ratio, ratio.numerator, ratio.denominator}

  defp sxhash_canonical({:complex, real, imaginary}),
    do: {:complex, sxhash_canonical(real), sxhash_canonical(imaginary)}

  defp sxhash_canonical(value) when is_float(value) and value == 0.0,
    do: {:float, 0}

  defp sxhash_canonical({:array, _, tid} = array) do
    values = seq_to_list(array) |> Enum.map(&sxhash_canonical/1)

    cond do
      character_sequence?(array) ->
        {:character_sequence,
         seq_to_list(array)
         |> Enum.map(fn
           %ExLisp.Character{code: code} -> code
           value -> value
         end)}

      bit_vector_sequence?(array) ->
        {:bit_sequence, values}

      true ->
        {:array_object, tid}
    end
  end

  defp sxhash_canonical(value) when is_atom(value) do
    local_name =
      value
      |> Atom.to_string()
      |> String.split(".", parts: 2)
      |> List.last()

    {:symbol, local_name}
  end

  defp sxhash_canonical(value), do: value

  def make_string_input_stream(args) when is_list(args) do
    case args do
      [string, arg2, arg3 | _] -> ExLisp.Stream.make_string_input_stream(string, arg2, arg3)
      [string, arg2] -> ExLisp.Stream.make_string_input_stream(string, arg2, nil)
      [string] -> ExLisp.Stream.make_string_input_stream(string, 0, nil)
      _ -> raise ArgumentError, "make-string-input-stream requires at least 1 argument"
    end
  end

  def make_string_input_stream(string, arg2 \\ 0, arg3 \\ nil) do
    ExLisp.Stream.make_string_input_stream(string, arg2, arg3)
  end

  def make_string_output_stream(opts \\ []) do
    ExLisp.Stream.make_string_output_stream(opts)
  end

  def get_output_stream_string(args) when is_list(args) do
    case args do
      [stream | _] -> ExLisp.Stream.get_output_stream_string(stream)
      _ -> ""
    end
  end

  def get_output_stream_string(stream) do
    ExLisp.Stream.get_output_stream_string(stream)
  end

  def boole(op, integer1, integer2)
      when is_integer(op) and is_integer(integer1) and is_integer(integer2) do
    case op do
      0 ->
        0

      1 ->
        -1

      2 ->
        integer1

      3 ->
        integer2

      4 ->
        bnot(integer1)

      5 ->
        bnot(integer2)

      6 ->
        band(integer1, integer2)

      7 ->
        bor(integer1, integer2)

      8 ->
        bxor(integer1, integer2)

      9 ->
        bnot(bxor(integer1, integer2))

      10 ->
        bnot(band(integer1, integer2))

      11 ->
        bnot(bor(integer1, integer2))

      12 ->
        band(bnot(integer1), integer2)

      13 ->
        band(integer1, bnot(integer2))

      14 ->
        bor(bnot(integer1), integer2)

      15 ->
        bor(integer1, bnot(integer2))

      _ ->
        ExLisp.Condition.error(
          :type_error,
          datum: op,
          expected_type: [:integer, 0, 15]
        )
    end
  end

  def boole(op, integer1, integer2) do
    {datum, expected_type} =
      cond do
        not is_integer(op) -> {op, [:integer, 0, 15]}
        not is_integer(integer1) -> {integer1, :integer}
        true -> {integer2, :integer}
      end

    ExLisp.Condition.error(:type_error, datum: datum, expected_type: expected_type)
  end

  def logtest(integer1, integer2) when is_integer(integer1) and is_integer(integer2) do
    if band(integer1, integer2) != 0, do: :t, else: nil
  end

  def logtest(integer1, integer2) do
    ExLisp.Condition.error(
      :type_error,
      datum: if(is_integer(integer1), do: integer2, else: integer1),
      expected_type: :integer
    )
  end

  def parse_integer(args) when is_list(args) do
    case args do
      [str | rest] ->
        str_val = to_string_val(str)
        opts = parse_lisp_keywords(rest, [:start, :end, :radix, :junk_allowed])
        start_idx = Keyword.get(opts, :start, 0)
        end_idx = Keyword.get(opts, :end, nil)
        radix = Keyword.get(opts, :radix, 10)

        junk_allowed =
          truthy?(Keyword.get(opts, :junk_allowed, Keyword.get(opts, :"junk-allowed", nil)))

        do_parse_integer(str_val, start_idx, end_idx, radix, junk_allowed)

      [] ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "PARSE-INTEGER requires at least 1 argument"
        )
    end
  end

  def parse_integer(str, opts) when is_list(opts) do
    parse_integer([str | opts])
  end

  defp do_parse_integer(str, start_idx, end_idx, radix, junk_allowed) do
    str_len = String.length(str)
    s = if is_integer(start_idx) and start_idx >= 0, do: start_idx, else: 0
    e = if is_integer(end_idx) and end_idx <= str_len, do: end_idx, else: str_len

    if s > e or s > str_len do
      ExLisp.Condition.error(
        :parse_error,
        format_control: "invalid bounding index: start=#{s}, end=#{e}"
      )
    end

    target_chars =
      str
      |> String.slice(s, e - s)
      |> String.to_charlist()

    {trimmed_chars, ws_count} = skip_leading_ws(target_chars, 0)
    current_offset = s + ws_count

    case trimmed_chars do
      [] ->
        if junk_allowed do
          [:_values_, [nil, current_offset]]
        else
          ExLisp.Condition.error(:parse_error, format_control: "parse-integer: no digits found")
        end

      [first_char | rest_after_sign] when first_char in [?+, ?-] ->
        sign = if first_char == ?-, do: -1, else: 1
        sign_offset = current_offset + 1
        {digits, rest_after_digits} = read_digits(rest_after_sign, radix, [])

        if digits == [] do
          if junk_allowed do
            [:_values_, [nil, current_offset]]
          else
            ExLisp.Condition.error(
              :parse_error,
              format_control: "parse-integer: no digits after sign"
            )
          end
        else
          int_val = Integer.undigits(digits, radix) * sign
          parsed_end_offset = sign_offset + length(digits)

          if junk_allowed do
            [:_values_, [int_val, parsed_end_offset]]
          else
            {trailing_rest, _trailing_ws_count} = skip_leading_ws(rest_after_digits, 0)

            if trailing_rest != [] do
              ExLisp.Condition.error(
                :parse_error,
                format_control: "parse-integer: junk found in string"
              )
            else
              [:_values_, [int_val, e]]
            end
          end
        end

      chars ->
        {digits, rest_after_digits} = read_digits(chars, radix, [])

        if digits == [] do
          if junk_allowed do
            [:_values_, [nil, current_offset]]
          else
            ExLisp.Condition.error(:parse_error, format_control: "parse-integer: no digits found")
          end
        else
          int_val = Integer.undigits(digits, radix)
          parsed_end_offset = current_offset + length(digits)

          if junk_allowed do
            [:_values_, [int_val, parsed_end_offset]]
          else
            {trailing_rest, _trailing_ws_count} = skip_leading_ws(rest_after_digits, 0)

            if trailing_rest != [] do
              ExLisp.Condition.error(
                :parse_error,
                format_control: "parse-integer: junk found in string"
              )
            else
              [:_values_, [int_val, e]]
            end
          end
        end
    end
  end

  defp skip_leading_ws([c | rest], count) when c in [?\s, ?\t, ?\n, ?\r, 12] do
    skip_leading_ws(rest, count + 1)
  end

  defp skip_leading_ws(chars, count), do: {chars, count}

  defp read_digits([c | rest], radix, acc) do
    digit_val = char_to_digit_val(c)

    if digit_val != nil and digit_val < radix do
      read_digits(rest, radix, acc ++ [digit_val])
    else
      {acc, [c | rest]}
    end
  end

  defp read_digits([], _radix, acc), do: {acc, []}

  defp char_to_digit_val(c) do
    cond do
      c >= ?0 and c <= ?9 -> c - ?0
      c >= ?A and c <= ?Z -> c - ?A + 10
      c >= ?a and c <= ?z -> c - ?a + 10
      true -> nil
    end
  end

  def dpb(newbyte, {:byte, size, pos}, integer)
      when is_integer(newbyte) and is_integer(size) and is_integer(pos) and is_integer(integer) do
    mask = bsl(1, size) - 1
    masked_val = band(newbyte, mask)
    shifted_val = bsl(masked_val, pos)
    clear_mask = bnot(bsl(mask, pos))
    bor(band(integer, clear_mask), shifted_val)
  end

  def deposit_field(newbyte, {:byte, size, pos} = bytespec, integer)
      when is_integer(newbyte) and is_integer(size) and is_integer(pos) and is_integer(integer) do
    dpb(ldb(bytespec, newbyte), bytespec, integer)
  end

  # --- REPL history & re-execution ---

  def r(args \\ []) do
    n =
      case args do
        [num | _] when is_integer(num) -> num
        num when is_integer(num) -> num
        _ -> -1
      end

    case ExLisp.Env.get_history_code(n) do
      nil ->
        IO.puts(:stderr, "No history code found for index #{n}")
        nil

      code ->
        IO.puts("==> #{code}")
        ExLisp.eval_repl(code)
    end
  end

  def v(args \\ []) do
    n =
      case args do
        [num | _] when is_integer(num) -> num
        num when is_integer(num) -> num
        _ -> -1
      end

    ExLisp.Env.get_history_result(n)
  end

  # --- Property list (plist) & macro expansion ---

  def getf(args) when is_list(args) do
    case args do
      [plist, indicator] -> getf(plist, indicator, nil)
      [plist, indicator, default] -> getf(plist, indicator, default)
      _ -> ExLisp.Condition.error(:program_error, "GETF requires two or three arguments")
    end
  end

  def getf(plist, indicator, default \\ nil)

  def getf(plist, indicator, default) when is_list(plist) do
    ensure_proper_list!(plist)
    do_getf(plist, indicator, default)
  end

  def getf(nil, _indicator, default), do: default

  def getf(other, _indicator, _default) do
    ExLisp.Condition.error(:type_error, datum: other, expected_type: :list)
  end

  defp do_getf(nil, _indicator, default), do: default
  defp do_getf([], _indicator, default), do: default
  defp do_getf([_single | nil], _indicator, default), do: default
  defp do_getf([_single], _indicator, default), do: default

  defp do_getf([k, v | rest], indicator, default) do
    if eq(k, indicator) == :t do
      v
    else
      do_getf(rest, indicator, default)
    end
  end

  defp do_getf(_other, _indicator, default), do: default

  def get_properties(args) when is_list(args) do
    case args do
      [plist, indicator_list] ->
        proper_plist = if is_nil(plist), do: [], else: plist
        proper_indicators = if is_nil(indicator_list), do: [], else: indicator_list
        ensure_proper_list!(proper_plist)
        ensure_proper_list!(proper_indicators)
        do_get_properties(proper_plist, proper_indicators)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "GET-PROPERTIES requires two arguments"
        )
    end
  end

  def get_properties(plist, indicator_list), do: get_properties([plist, indicator_list])

  defp do_get_properties([], _ind_list), do: [:_values_, [nil, nil, nil]]
  defp do_get_properties([_single], _ind_list), do: [:_values_, [nil, nil, nil]]

  defp do_get_properties([ind, val | rest] = tail, ind_list) do
    if is_list(rest) do
      if Enum.any?(ind_list, fn target -> eq(ind, target) == :t end) do
        [:_values_, [ind, val, tail]]
      else
        do_get_properties(rest, ind_list)
      end
    else
      ExLisp.Condition.error(:type_error, datum: rest, expected_type: :list)
    end
  end

  def rem_plist(plist, indicator) when is_list(plist) do
    case do_rem_plist(plist, indicator) do
      {:removed, new_list} -> [new_list, :t]
      :not_found -> [plist, nil]
    end
  end

  def rem_plist(other, _indicator), do: [other, nil]

  defp do_rem_plist(nil, _indicator), do: :not_found
  defp do_rem_plist([], _indicator), do: :not_found
  defp do_rem_plist([_single], _indicator), do: :not_found

  defp do_rem_plist([k, v | rest], indicator) do
    if eq(k, indicator) == :t do
      {:removed, rest}
    else
      case do_rem_plist(rest, indicator) do
        {:removed, new_rest} -> {:removed, [k, v | new_rest]}
        :not_found -> :not_found
      end
    end
  end

  defp do_rem_plist(_other, _indicator), do: :not_found

  def exlisp_check_key_args(args, allowed_keys, allow_other_keys) do
    if is_list(args) do
      pairs = Enum.chunk_every(args, 2)

      explicit_allow =
        Enum.find_value(pairs, nil, fn
          [k, v] ->
            norm_k =
              case k do
                a when is_atom(a) ->
                  Atom.to_string(a)
                  |> String.trim_leading(":")
                  |> String.downcase()
                  |> String.replace("-", "_")

                s when is_binary(s) ->
                  s
                  |> String.trim_leading(":")
                  |> String.downcase()
                  |> String.replace("-", "_")

                _ ->
                  ""
              end

            if norm_k in ["allow_other_keys", "allow-other-keys"] do
              {:ok, truthy?(v)}
            else
              nil
            end

          _ ->
            nil
        end)

      allowed? =
        case explicit_allow do
          {:ok, val} -> val
          nil -> truthy?(allow_other_keys)
        end

      unless allowed? do
        norm_allowed =
          Enum.map(allowed_keys, fn ak ->
            case ak do
              a when is_atom(a) ->
                Atom.to_string(a)
                |> String.trim_leading(":")
                |> String.downcase()
                |> String.replace("-", "_")

              s when is_binary(s) ->
                s
                |> String.trim_leading(":")
                |> String.downcase()
                |> String.replace("-", "_")

              _ ->
                ""
            end
          end)

        Enum.each(pairs, fn
          [k | _] when is_atom(k) or is_binary(k) ->
            norm_k =
              case k do
                a when is_atom(a) ->
                  Atom.to_string(a)
                  |> String.trim_leading(":")
                  |> String.downcase()
                  |> String.replace("-", "_")

                s when is_binary(s) ->
                  s
                  |> String.trim_leading(":")
                  |> String.downcase()
                  |> String.replace("-", "_")
              end

            unless norm_k in norm_allowed or norm_k in ["allow_other_keys", "allow-other-keys"] do
              ExLisp.Condition.error(
                :program_error,
                format_control: "Unrecognized keyword argument: #{inspect(k)}"
              )
            end

          _ ->
            :ok
        end)
      end
    end

    :t
  end

  def put_plist(args) when is_list(args) do
    case args do
      [plist, indicator, value] -> put_plist(plist, indicator, value)
      _ -> raise ArgumentError, "put-plist requires 3 arguments"
    end
  end

  def put_plist(plist, indicator, value) when is_list(plist) do
    case do_put_plist(plist, indicator, value) do
      {:updated, new_list} -> new_list
      :not_found -> [indicator, value | plist]
    end
  end

  def put_plist(nil, indicator, value), do: [indicator, value]
  def put_plist(_other, indicator, value), do: [indicator, value]

  defp do_put_plist(nil, _indicator, _value), do: :not_found
  defp do_put_plist([], _indicator, _value), do: :not_found
  defp do_put_plist([_single], _indicator, _value), do: :not_found

  defp do_put_plist([k, v | rest], indicator, value) do
    if eq(k, indicator) == :t do
      {:updated, [k, value | rest]}
    else
      case do_put_plist(rest, indicator, value) do
        {:updated, new_rest} -> {:updated, [k, v | new_rest]}
        :not_found -> :not_found
      end
    end
  end

  defp do_put_plist(_other, _indicator, _value), do: :not_found

  def set_nth(args) when is_list(args) do
    case args do
      [idx, list, val] -> set_nth(idx, list, val)
      _ -> raise ArgumentError, "set-nth requires 3 arguments"
    end
  end

  def set_nth(idx, list, val) when is_integer(idx) and idx >= 0 and is_list(list) do
    do_set_nth(idx, list, val)
  end

  def set_nth(_idx, list, _val), do: list

  defp do_set_nth(0, [_ | tail], val), do: [val | tail]

  defp do_set_nth(n, [head | tail], val) when n > 0 and is_list(tail) do
    [head | do_set_nth(n - 1, tail, val)]
  end

  defp do_set_nth(_n, list, _val), do: list

  @builtin_macro_names [
    :push,
    :pop,
    :pushnew,
    :remf,
    :incf,
    :decf,
    :setf,
    :psetf,
    :shiftf,
    :rotatef,
    :when,
    :unless,
    :cond,
    :case,
    :typecase,
    :ecase,
    :etypecase,
    :ccase,
    :ctypecase,
    :dotimes,
    :dolist,
    :do,
    :do_star,
    :loop,
    :multiple_value_bind,
    :multiple_value_setq,
    :multiple_value_list,
    :nth_value,
    :prog,
    :prog_star,
    :prog1,
    :prog2,
    :return,
    :with_open_file,
    :with_input_from_string,
    :with_output_to_string,
    :handler_case,
    :handler_bind,
    :ignore_errors,
    :restart_case,
    :restart_bind,
    :destructuring_bind,
    :defmacro,
    :defun,
    :defvar,
    :defparameter,
    :defconstant,
    :and,
    :or,
    :define_symbol_macro,
    :define_compiler_macro,
    :defclass,
    :defgeneric,
    :defmethod,
    :define_condition,
    :define_method_combination,
    :defpackage,
    :declaim,
    :proclaim,
    :in_package,
    :prog_star,
    :do_star,
    :psetq,
    :defstruct,
    :deftype,
    :define_modify_macro,
    :define_setf_expander,
    :defsetf,
    :check_type,
    :assert,
    :with_accessors,
    :with_slots,
    :with_hash_table_iterator,
    :with_package_iterator,
    :do_symbols,
    :do_external_symbols,
    :do_all_symbols,
    :with_compilation_unit,
    :with_condition_restarts,
    :with_open_stream,
    :with_simple_restart,
    :with_standard_io_syntax,
    :lambda,
    :time,
    :loop_finish,
    :"do*",
    :"prog*"
  ]

  def macro_function(sym, _env \\ nil) do
    macro_name =
      case sym do
        a when is_atom(a) ->
          a
          |> Atom.to_string()
          |> String.downcase()
          |> String.replace("-", "_")
          |> String.to_atom()

        %ExLisp.Symbol{name: n} ->
          String.downcase(n) |> String.replace("-", "_") |> String.to_atom()

        s when is_binary(s) ->
          String.downcase(s) |> String.replace("-", "_") |> String.to_atom()

        _ ->
          nil
      end

    cond do
      macro_name && ExLisp.Env.has_macro?(macro_name) ->
        ExLisp.Env.get_macro(macro_name)

      macro_name && macro_name in @builtin_macro_names ->
        %ExLisp.Closure{
          name: macro_name,
          fun: fn
            [_form, _environment] -> nil
            _ -> ExLisp.Condition.error(:program_error, "Malformed macro invocation")
          end,
          variadic: true
        }

      true ->
        nil
    end
  end

  def macroexpand_1(form, _env \\ nil) do
    case form do
      symbol when is_atom(symbol) ->
        if ExLisp.Env.has_symbol_macro?(symbol) do
          ExLisp.Env.get_symbol_macro(symbol) |> ExLisp.Macro.ast_to_lisp_data()
        else
          form
        end

      [op | args] when is_list(args) ->
        op_name =
          case op do
            a when is_atom(a) -> a
            %ExLisp.Symbol{name: n} -> String.downcase(n) |> String.to_atom()
            s when is_binary(s) -> String.downcase(s) |> String.to_atom()
            _ -> nil
          end

        if op_name && ExLisp.Env.has_macro?(op_name) do
          macro_fun = ExLisp.Env.get_macro(op_name)

          expanded =
            cond do
              match?(%ExLisp.Closure{}, macro_fun) -> invoke_fn(macro_fun, [args, form])
              is_function(macro_fun, 2) -> macro_fun.(args, form)
              true -> macro_fun.(args)
            end

          expanded
        else
          form
        end

      _ ->
        form
    end
  end

  def macroexpand(form, env \\ nil) do
    expanded = macroexpand_1(form, env)

    if expanded == form do
      form
    else
      macroexpand(expanded, env)
    end
  end

  # --- Package operations & module management ---

  def find_package(args) when is_list(args) do
    case args do
      [pkg | _] -> ExLisp.Package.find_package(pkg)
      pkg -> ExLisp.Package.find_package(pkg)
    end
  end

  def find_package(pkg), do: ExLisp.Package.find_package(pkg)

  def packagep(pkg), do: ExLisp.Package.packagep(pkg)
  def package_name(pkg), do: ExLisp.Package.package_name(pkg)
  def package_nicknames(pkg), do: ExLisp.Package.package_nicknames(pkg)
  def package_use_list(pkg), do: ExLisp.Package.package_use_list(pkg)
  def package_used_by_list(pkg), do: ExLisp.Package.package_used_by_list(pkg)
  def package_shadowing_symbols(pkg), do: ExLisp.Package.package_shadowing_symbols(pkg)
  def list_all_packages, do: ExLisp.Package.list_all_packages()
  def list_all_packages([]), do: ExLisp.Package.list_all_packages()

  def list_all_packages(_),
    do: ExLisp.Condition.error(:program_error, "LIST-ALL-PACKAGES accepts no arguments")

  def make_package(args) when is_list(args) do
    case args do
      [name | opts] ->
        opt_kw = parse_lisp_keywords(opts, [:nicknames, :use])
        ExLisp.Package.make_package(name, opt_kw)

      [] ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "MAKE-PACKAGE requires a package name"
        )
    end
  end

  def make_package(name), do: ExLisp.Package.make_package(name)
  def make_package(name, opts), do: ExLisp.Package.make_package(name, opts)

  def delete_package(args) when is_list(args) do
    case args do
      [pkg | _] -> ExLisp.Package.delete_package(pkg)
      pkg -> ExLisp.Package.delete_package(pkg)
    end
  end

  def delete_package(pkg), do: ExLisp.Package.delete_package(pkg)

  def rename_package(args) when is_list(args) do
    case args do
      [pkg, new_name, new_nicks] ->
        ExLisp.Package.rename_package(pkg, new_name, new_nicks)

      [pkg, new_name] ->
        ExLisp.Package.rename_package(pkg, new_name, [])

      _ ->
        ExLisp.Condition.error(:program_error, "RENAME-PACKAGE requires two or three arguments")
    end
  end

  def rename_package(pkg, new_name), do: ExLisp.Package.rename_package(pkg, new_name, [])

  def rename_package(pkg, new_name, new_nicks),
    do: ExLisp.Package.rename_package(pkg, new_name, new_nicks)

  def defpackage(args) when is_list(args) do
    case args do
      [name | opts] -> ExLisp.Package.defpackage(name, opts)
      name -> ExLisp.Package.defpackage(name)
    end
  end

  def defpackage(name), do: ExLisp.Package.defpackage(name)
  def defpackage(name, opts), do: ExLisp.Package.defpackage(name, opts)

  def in_package(args) when is_list(args) do
    case args do
      [name | _] -> ExLisp.Package.in_package(name)
      name -> ExLisp.Package.in_package(name)
    end
  end

  def in_package(name), do: ExLisp.Package.in_package(name)

  def export(args) when is_list(args) do
    case args do
      [symbols, pkg] -> ExLisp.Package.export(symbols, pkg)
      [symbols] -> ExLisp.Package.export(symbols)
      _ -> ExLisp.Condition.error(:program_error, "EXPORT requires one or two arguments")
    end
  end

  def export(symbols), do: ExLisp.Package.export(symbols)
  def export(symbols, pkg), do: ExLisp.Package.export(symbols, pkg)

  def unexport(args) when is_list(args) do
    case args do
      [symbols, pkg | _] -> ExLisp.Package.unexport(symbols, pkg)
      [symbols] -> ExLisp.Package.unexport(symbols)
      symbols -> ExLisp.Package.unexport(symbols)
    end
  end

  def unexport(symbols), do: ExLisp.Package.unexport(symbols)
  def unexport(symbols, pkg), do: ExLisp.Package.unexport(symbols, pkg)

  def import(args) when is_list(args) do
    case args do
      [symbols, pkg] -> ExLisp.Package.import(symbols, pkg)
      [symbols] -> ExLisp.Package.import(symbols)
      _ -> ExLisp.Condition.error(:program_error, "IMPORT requires one or two arguments")
    end
  end

  def import(symbols), do: ExLisp.Package.import(symbols)
  def import(symbols, pkg), do: ExLisp.Package.import(symbols, pkg)

  def shadow(args) when is_list(args) do
    case args do
      [symbols, pkg] -> ExLisp.Package.shadow(symbols, pkg)
      [symbols] -> ExLisp.Package.shadow(symbols)
      _ -> ExLisp.Condition.error(:program_error, "SHADOW requires one or two arguments")
    end
  end

  def shadow(symbols), do: ExLisp.Package.shadow(symbols)
  def shadow(symbols, pkg), do: ExLisp.Package.shadow(symbols, pkg)

  def shadowing_import(args) when is_list(args) do
    case args do
      [symbols, pkg] ->
        ExLisp.Package.shadowing_import(symbols, pkg)

      [symbols] ->
        ExLisp.Package.shadowing_import(symbols)

      _ ->
        ExLisp.Condition.error(:program_error, "SHADOWING-IMPORT requires one or two arguments")
    end
  end

  def shadowing_import(symbols), do: ExLisp.Package.shadowing_import(symbols)
  def shadowing_import(symbols, pkg), do: ExLisp.Package.shadowing_import(symbols, pkg)

  def use_package(args) when is_list(args) do
    case args do
      [pkgs, target_pkg] -> ExLisp.Package.use_package(pkgs, target_pkg)
      [pkgs] -> ExLisp.Package.use_package(pkgs)
      _ -> ExLisp.Condition.error(:program_error, "USE-PACKAGE requires one or two arguments")
    end
  end

  def use_package(pkgs), do: ExLisp.Package.use_package(pkgs)
  def use_package(pkgs, target_pkg), do: ExLisp.Package.use_package(pkgs, target_pkg)

  def unuse_package(args) when is_list(args) do
    case args do
      [pkgs, target_pkg | _] -> ExLisp.Package.unuse_package(pkgs, target_pkg)
      [pkgs] -> ExLisp.Package.unuse_package(pkgs)
      pkgs -> ExLisp.Package.unuse_package(pkgs)
    end
  end

  def unuse_package(pkgs), do: ExLisp.Package.unuse_package(pkgs)
  def unuse_package(pkgs, target_pkg), do: ExLisp.Package.unuse_package(pkgs, target_pkg)

  def intern(args) when is_list(args) do
    case args do
      [name, pkg | _] -> ExLisp.Package.intern(name, pkg)
      [name] -> ExLisp.Package.intern(name)
      name -> ExLisp.Package.intern(name)
    end
  end

  def intern(name), do: ExLisp.Package.intern(name)
  def intern(name, pkg), do: ExLisp.Package.intern(name, pkg)

  def find_symbol(args) when is_list(args) do
    case args do
      [name, pkg | _] -> ExLisp.Package.find_symbol(name, pkg)
      [name] -> ExLisp.Package.find_symbol(name)
      name -> ExLisp.Package.find_symbol(name)
    end
  end

  def find_symbol(name), do: ExLisp.Package.find_symbol(name)
  def find_symbol(name, pkg), do: ExLisp.Package.find_symbol(name, pkg)

  def unintern(args) when is_list(args) do
    case args do
      [sym, pkg] -> ExLisp.Package.unintern(sym, pkg)
      [sym] -> ExLisp.Package.unintern(sym)
      _ -> ExLisp.Condition.error(:program_error, "UNINTERN requires one or two arguments")
    end
  end

  def unintern(sym), do: ExLisp.Package.unintern(sym)
  def unintern(sym, pkg), do: ExLisp.Package.unintern(sym, pkg)

  def symbol_package(args) when is_list(args) do
    case args do
      [sym | _] -> ExLisp.Package.symbol_package(sym)
      sym -> ExLisp.Package.symbol_package(sym)
    end
  end

  def symbol_package(sym), do: ExLisp.Package.symbol_package(sym)

  def provide(_args), do: :t
  def require(_args), do: :t

  # --- Quicklisp / ASDF ---

  def quickload(args) when is_list(args) do
    case args do
      [system | _] -> ExLisp.Quicklisp.quickload(system)
      system -> ExLisp.Quicklisp.quickload(system)
    end
  end

  def quickload(system), do: ExLisp.Quicklisp.quickload(system)

  def system_apropos(args) when is_list(args) do
    case args do
      [query | _] -> ExLisp.Quicklisp.system_apropos(query)
      [] -> raise ArgumentError, "system-apropos requires a query"
    end
  end

  def system_apropos(query), do: ExLisp.Quicklisp.system_apropos(query)

  def where_is_system(args) when is_list(args) do
    case args do
      [system | _] -> ExLisp.Quicklisp.where_is_system(system)
      system -> ExLisp.Quicklisp.where_is_system(system)
    end
  end

  def where_is_system(system), do: ExLisp.Quicklisp.where_is_system(system)

  # --- Documentation ---

  def documentation(args) when is_list(args) do
    case args do
      [x, doc_type | _] -> documentation(x, doc_type)
      [x] -> documentation(x, :function)
      _ -> nil
    end
  end

  def documentation(%ExLisp.Package{}, _doc_type), do: nil

  def documentation(x, doc_type) do
    key = ExLisp.Env.normalize_name(x)
    doc_k = ExLisp.Env.normalize_name(doc_type)

    case get_symbol_prop(key, :"documentation_#{doc_k}") do
      nil -> get_symbol_prop(key, :documentation)
      doc -> doc
    end
  end

  def set_documentation(x, doc_type, string) do
    key = ExLisp.Env.normalize_name(x)
    doc_k = ExLisp.Env.normalize_name(doc_type)
    set_symbol_prop(key, :"documentation_#{doc_k}", string)
    set_symbol_prop(key, :documentation, string)
    string
  end

  def ql_uninstall(args) when is_list(args) do
    case args do
      [system | _] -> ExLisp.Quicklisp.uninstall(system)
      system -> ExLisp.Quicklisp.uninstall(system)
    end
  end

  def ql_uninstall(system), do: ExLisp.Quicklisp.uninstall(system)

  def asdf_find_system(args) when is_list(args) do
    case args do
      [system | _] -> ExLisp.ASDF.find_system(system)
      system -> ExLisp.ASDF.find_system(system)
    end
  end

  def asdf_find_system(system), do: ExLisp.ASDF.find_system(system)

  def asdf_component_pathname([system]), do: asdf_component_pathname(system)

  def asdf_component_pathname(system) do
    case system do
      %{source_directory: path} -> ExLisp.Pathname.pathname(path)
      %{pathname: path} when not is_nil(path) -> ExLisp.Pathname.pathname(path)
      %{name: name} -> name |> asdf_system_source_directory() |> ExLisp.Pathname.pathname()
      _ -> system |> asdf_system_source_directory() |> ExLisp.Pathname.pathname()
    end
  end

  def asdf_system_source_directory(args) when is_list(args) do
    case args do
      [system | _] -> ExLisp.ASDF.system_source_directory(system)
      system -> ExLisp.ASDF.system_source_directory(system)
    end
  end

  def asdf_system_source_directory(system), do: ExLisp.ASDF.system_source_directory(system)

  def asdf_system_relative_pathname(args) when is_list(args) do
    case args do
      [system, path | _] -> ExLisp.ASDF.system_relative_pathname(system, path)
      _ -> nil
    end
  end

  def asdf_system_relative_pathname(system, path),
    do: ExLisp.ASDF.system_relative_pathname(system, path)

  # --- Hex.pm ---

  def hex_install(args) when is_list(args) do
    case args do
      [pkg, req | _] when is_binary(req) ->
        ExLisp.Hex.install(pkg, req)

      [pkg, opts | _] when is_list(opts) ->
        ExLisp.Hex.install(pkg, opts)

      [pkg] ->
        ExLisp.Hex.install(pkg)

      packages ->
        ExLisp.Hex.install(packages)
    end
  end

  def hex_install(package), do: ExLisp.Hex.install(package)

  def hex_install(package, req_or_opts), do: ExLisp.Hex.install(package, req_or_opts)

  def hex_search(args) when is_list(args) do
    case args do
      [query | _] -> ExLisp.Hex.search(query)
      [] -> raise ArgumentError, "hex-search requires a query"
    end
  end

  def hex_search(query), do: ExLisp.Hex.search(query)

  def hex_info(args) when is_list(args) do
    case args do
      [package | _] -> ExLisp.Hex.info(package)
      package -> ExLisp.Hex.info(package)
    end
  end

  def hex_info(package), do: ExLisp.Hex.info(package)

  def hex_where_is_package(args) when is_list(args) do
    case args do
      [package | _] -> ExLisp.Hex.where_is_package(package)
      package -> ExLisp.Hex.where_is_package(package)
    end
  end

  def hex_where_is_package(package), do: ExLisp.Hex.where_is_package(package)

  # --- SBCL / System exit ---

  @doc """
  SBCL-compatible quit function.
  Terminates the process with the specified exit code (default: 0).
  Accepts keyword arguments :unix-status or :code, or a single integer.
  """
  def quit(args \\ [])

  def quit(args) when is_list(args) do
    code = parse_quit_code(args)
    System.halt(code)
  end

  def quit(code) when is_integer(code) do
    System.halt(code)
  end

  def quit(_), do: System.halt(0)

  defp parse_quit_code([]), do: 0
  defp parse_quit_code([code]) when is_integer(code), do: code
  defp parse_quit_code([code | _]) when is_integer(code), do: code

  defp parse_quit_code(args) when is_list(args) do
    opts = parse_lisp_keywords(args)

    cond do
      Keyword.has_key?(opts, :unix_status) ->
        val = Keyword.get(opts, :unix_status)
        if is_integer(val), do: val, else: 0

      Keyword.has_key?(opts, :"unix-status") ->
        val = Keyword.get(opts, :"unix-status")
        if is_integer(val), do: val, else: 0

      Keyword.has_key?(opts, :code) ->
        val = Keyword.get(opts, :code)
        if is_integer(val), do: val, else: 0

      Keyword.has_key?(opts, :status) ->
        val = Keyword.get(opts, :status)
        if is_integer(val), do: val, else: 0

      true ->
        0
    end
  end

  defp parse_quit_code(_), do: 0

  # --- Condition & Restart system ---

  def make_condition(args) when is_list(args) do
    case args do
      [type | initargs] -> ExLisp.Condition.make_condition(type, initargs)
      _ -> ExLisp.Condition.error(:program_error, "MAKE-CONDITION requires a condition type")
    end
  end

  def make_condition(type), do: ExLisp.Condition.make_condition(type, [])

  def signal(args) when is_list(args) do
    case args do
      [datum | rest] -> ExLisp.Condition.signal(datum, rest)
      datum -> ExLisp.Condition.signal(datum, [])
    end
  end

  def signal(datum), do: ExLisp.Condition.signal(datum, [])

  def restart_name(args) when is_list(args) do
    case args do
      [r | _] -> ExLisp.Condition.restart_name(r)
      r -> ExLisp.Condition.restart_name(r)
    end
  end

  def restart_name(r), do: ExLisp.Condition.restart_name(r)

  def find_restart(args) when is_list(args) do
    case args do
      [name, condition | _] -> ExLisp.Condition.find_restart(name, condition)
      [name] -> ExLisp.Condition.find_restart(name)
      name -> ExLisp.Condition.find_restart(name)
    end
  end

  def find_restart(name), do: ExLisp.Condition.find_restart(name)
  def find_restart(name, condition), do: ExLisp.Condition.find_restart(name, condition)

  def compute_restarts(args \\ [])

  def compute_restarts(args) when is_list(args) do
    case args do
      [condition | _] -> ExLisp.Condition.compute_restarts(condition)
      _ -> ExLisp.Condition.compute_restarts(nil)
    end
  end

  def compute_restarts(condition), do: ExLisp.Condition.compute_restarts(condition)

  def invoke_restart(args) when is_list(args) do
    case args do
      [restart | rest_args] -> ExLisp.Condition.invoke_restart(restart, rest_args)
      restart -> ExLisp.Condition.invoke_restart(restart, [])
    end
  end

  def invoke_restart(restart), do: ExLisp.Condition.invoke_restart(restart, [])

  def invoke_restart_interactively(args) when is_list(args) do
    restart_or_name =
      case args do
        [restart | _] -> restart
        _ -> nil
      end

    restart =
      case restart_or_name do
        %{fun: _} = found -> found
        name -> ExLisp.Condition.find_restart(name)
      end

    if restart do
      interactive = restart[:interactive]

      values =
        cond do
          is_function(interactive) or match?(%ExLisp.Closure{}, interactive) ->
            invoke_fn(interactive, []) |> unwrap_mv_primary()

          true ->
            []
        end

      ExLisp.Condition.invoke_restart(restart, values)
    else
      raise RuntimeError, "Restart #{inspect(restart_or_name)} not found"
    end
  end

  def invoke_restart_interactively(restart) do
    invoke_restart_interactively([restart])
  end

  def abort(args \\ [])

  def abort(args) when is_list(args) do
    case args do
      [condition | _] -> ExLisp.Condition.abort(condition)
      _ -> ExLisp.Condition.abort(nil)
    end
  end

  def abort(condition), do: ExLisp.Condition.abort(condition)

  def continue(args \\ [])

  def continue(args) when is_list(args) do
    case args do
      [condition | _] -> ExLisp.Condition.continue(condition)
      _ -> ExLisp.Condition.continue(nil)
    end
  end

  def continue(condition), do: ExLisp.Condition.continue(condition)

  def muffle_warning(args \\ [])

  def muffle_warning(args) when is_list(args) do
    case args do
      [condition | _] -> ExLisp.Condition.muffle_warning(condition)
      _ -> ExLisp.Condition.muffle_warning(nil)
    end
  end

  def muffle_warning(condition), do: ExLisp.Condition.muffle_warning(condition)

  def store_value(args) when is_list(args) do
    case args do
      [val, condition | _] -> ExLisp.Condition.store_value(val, condition)
      [val] -> ExLisp.Condition.store_value(val, nil)
      val -> ExLisp.Condition.store_value(val, nil)
    end
  end

  def store_value(val), do: ExLisp.Condition.store_value(val, nil)
  def store_value(val, condition), do: ExLisp.Condition.store_value(val, condition)

  def use_value(args) when is_list(args) do
    case args do
      [val, condition | _] -> ExLisp.Condition.use_value(val, condition)
      [val] -> ExLisp.Condition.use_value(val, nil)
      val -> ExLisp.Condition.use_value(val, nil)
    end
  end

  def use_value(val), do: ExLisp.Condition.use_value(val, nil)
  def use_value(val, condition), do: ExLisp.Condition.use_value(val, condition)

  def type_error_datum(args) when is_list(args), do: ExLisp.Condition.type_error_datum(hd(args))
  def type_error_datum(c), do: ExLisp.Condition.type_error_datum(c)

  def type_error_expected_type(args) when is_list(args),
    do: ExLisp.Condition.type_error_expected_type(hd(args))

  def type_error_expected_type(c), do: ExLisp.Condition.type_error_expected_type(c)

  def unbound_variable_name(args) when is_list(args),
    do: ExLisp.Condition.unbound_variable_name(hd(args))

  def unbound_variable_name(c), do: ExLisp.Condition.unbound_variable_name(c)

  def undefined_function_name(args) when is_list(args),
    do: ExLisp.Condition.undefined_function_name(hd(args))

  def undefined_function_name(c), do: ExLisp.Condition.undefined_function_name(c)

  def stream_error_stream(args) when is_list(args),
    do: ExLisp.Condition.stream_error_stream(hd(args))

  def stream_error_stream(c), do: ExLisp.Condition.stream_error_stream(c)

  def file_error_pathname(args) when is_list(args),
    do: ExLisp.Condition.file_error_pathname(hd(args))

  def file_error_pathname(c), do: ExLisp.Condition.file_error_pathname(c)

  def package_error_package(args) when is_list(args),
    do: ExLisp.Condition.package_error_package(hd(args))

  def package_error_package(c), do: ExLisp.Condition.package_error_package(c)

  def arithmetic_error_operation(args) when is_list(args),
    do: ExLisp.Condition.arithmetic_error_operation(hd(args))

  def arithmetic_error_operation(c), do: ExLisp.Condition.arithmetic_error_operation(c)

  def arithmetic_error_operands(args) when is_list(args),
    do: ExLisp.Condition.arithmetic_error_operands(hd(args))

  def arithmetic_error_operands(c), do: ExLisp.Condition.arithmetic_error_operands(c)

  def simple_condition_format_control(args) when is_list(args),
    do: ExLisp.Condition.simple_condition_format_control(hd(args))

  def simple_condition_format_control(c), do: ExLisp.Condition.simple_condition_format_control(c)

  def simple_condition_format_arguments(args) when is_list(args),
    do: ExLisp.Condition.simple_condition_format_arguments(hd(args))

  def simple_condition_format_arguments(c),
    do: ExLisp.Condition.simple_condition_format_arguments(c)

  # --- Time functions ---
  def get_internal_real_time do
    :erlang.system_time(:microsecond)
  end

  def get_internal_real_time([]), do: get_internal_real_time()

  def get_internal_run_time do
    :erlang.system_time(:microsecond)
  end

  def get_internal_run_time([]), do: get_internal_run_time()

  def get_universal_time do
    :erlang.system_time(:second) + 719_528 * 86_400
  end

  def get_universal_time([]), do: get_universal_time()

  def internal_time_units_per_second, do: 1_000_000
  def internal_time_units_per_second([]), do: internal_time_units_per_second()

  def encode_universal_time(args) when is_list(args) do
    case args do
      [second, minute, hour, date, month, year] ->
        encode_universal_time(second, minute, hour, date, month, year)

      [second, minute, hour, date, month, year, timezone] ->
        encode_universal_time(second, minute, hour, date, month, year, timezone)

      _ ->
        raise ArgumentError,
              "encode-universal-time expects second, minute, hour, date, month, year, and optional timezone"
    end
  end

  def encode_universal_time(second, minute, hour, date, month, year, timezone \\ nil)
      when is_integer(second) and is_integer(minute) and is_integer(hour) and is_integer(date) and
             is_integer(month) and is_integer(year) do
    datetime = {{year, month, date}, {hour, minute, second}}

    unless :calendar.valid_date({year, month, date}) and second in 0..59 and minute in 0..59 and
             hour in 0..23 do
      raise ArgumentError, "invalid date or time for encode-universal-time"
    end

    gregorian_seconds =
      if is_nil(timezone) do
        datetime
        |> :calendar.local_time_to_universal_time_dst()
        |> List.first()
        |> :calendar.datetime_to_gregorian_seconds()
      else
        :calendar.datetime_to_gregorian_seconds(datetime) +
          timezone_seconds(timezone)
      end

    gregorian_seconds - 59_958_230_400
  end

  def decode_universal_time(args) when is_list(args) do
    case args do
      [universal_time] ->
        decode_universal_time(universal_time)

      [universal_time, timezone] ->
        decode_universal_time(universal_time, timezone)

      _ ->
        raise ArgumentError, "decode-universal-time expects universal-time and optional timezone"
    end
  end

  def decode_universal_time(universal_time, timezone \\ nil) when is_integer(universal_time) do
    gregorian_seconds = universal_time + 59_958_230_400
    utc_datetime = :calendar.gregorian_seconds_to_datetime(gregorian_seconds)

    {datetime, daylight_p, decoded_timezone} =
      if is_nil(timezone) do
        local_datetime = :calendar.universal_time_to_local_time(utc_datetime)
        utc_seconds = :calendar.datetime_to_gregorian_seconds(utc_datetime)
        local_seconds = :calendar.datetime_to_gregorian_seconds(local_datetime)
        offset_seconds = utc_seconds - local_seconds
        candidates = :calendar.local_time_to_universal_time_dst(local_datetime)
        daylight_p = local_dst_p?(candidates, utc_datetime)
        {local_datetime, daylight_p, offset_seconds / 3600}
      else
        local_datetime =
          :calendar.gregorian_seconds_to_datetime(gregorian_seconds - timezone_seconds(timezone))

        {local_datetime, nil, timezone}
      end

    {{year, month, date}, {hour, minute, second}} = datetime
    weekday = :calendar.day_of_the_week(year, month, date) - 1

    [:_values_, [second, minute, hour, date, month, year, weekday, daylight_p, decoded_timezone]]
  end

  def get_decoded_time do
    get_universal_time()
    |> decode_universal_time()
  end

  def get_decoded_time([]), do: get_decoded_time()

  defp timezone_seconds(timezone) when is_number(timezone), do: Kernel.trunc(timezone * 3600)

  defp timezone_seconds(%ExLisp.Ratio{} = timezone) do
    Kernel.trunc(ExLisp.Ratio.to_float(timezone) * 3600)
  end

  defp timezone_seconds(timezone),
    do: raise(ArgumentError, "timezone must be a number, got: #{inspect(timezone)}")

  defp local_dst_p?([_standard], _utc_datetime), do: nil
  defp local_dst_p?([], _utc_datetime), do: nil

  defp local_dst_p?([_standard, second | _rest], utc_datetime) do
    lisp_bool(second == utc_datetime)
  end

  # --- Readtables ---
  def readtablep(args) when is_list(args) do
    case args do
      [rt | _] -> ExLisp.Readtable.readtablep(rt)
      rt -> ExLisp.Readtable.readtablep(rt)
    end
  end

  def readtablep(rt), do: ExLisp.Readtable.readtablep(rt)

  def copy_readtable(args \\ [])

  def copy_readtable(nil), do: ExLisp.Readtable.copy_readtable(nil, nil)

  def copy_readtable(args) when is_list(args) do
    case args do
      [from, to | _] -> ExLisp.Readtable.copy_readtable(from, to)
      [from] -> ExLisp.Readtable.copy_readtable(from, nil)
      _ -> ExLisp.Readtable.copy_readtable(nil, nil)
    end
  end

  def copy_readtable({:readtable, _} = readtable),
    do: ExLisp.Readtable.copy_readtable(readtable, nil)

  def copy_readtable(from, to), do: ExLisp.Readtable.copy_readtable(from, to)

  def set_macro_character(args) when is_list(args) do
    case args do
      [char, func, non_term, rt | _] ->
        ExLisp.Readtable.set_macro_character(char, func, non_term, rt)

      [char, func, non_term] ->
        ExLisp.Readtable.set_macro_character(char, func, non_term, nil)

      [char, func] ->
        ExLisp.Readtable.set_macro_character(char, func, nil, nil)

      _ ->
        nil
    end
  end

  def set_macro_character(char, func),
    do: ExLisp.Readtable.set_macro_character(char, func, nil, nil)

  def set_macro_character(char, func, non_term),
    do: ExLisp.Readtable.set_macro_character(char, func, non_term, nil)

  def set_macro_character(char, func, non_term, rt),
    do: ExLisp.Readtable.set_macro_character(char, func, non_term, rt)

  def get_macro_character(args) when is_list(args) do
    case args do
      [char, rt | _] -> ExLisp.Readtable.get_macro_character(char, rt)
      [char] -> ExLisp.Readtable.get_macro_character(char, nil)
      char -> ExLisp.Readtable.get_macro_character(char, nil)
    end
  end

  def get_macro_character(char), do: ExLisp.Readtable.get_macro_character(char, nil)
  def get_macro_character(char, rt), do: ExLisp.Readtable.get_macro_character(char, rt)

  def make_dispatch_macro_character(args) when is_list(args) do
    case args do
      [char, non_term, rt | _] ->
        ExLisp.Readtable.make_dispatch_macro_character(char, non_term, rt)

      [char, non_term] ->
        ExLisp.Readtable.make_dispatch_macro_character(char, non_term, nil)

      [char] ->
        ExLisp.Readtable.make_dispatch_macro_character(char, nil, nil)

      char ->
        ExLisp.Readtable.make_dispatch_macro_character(char, nil, nil)
    end
  end

  def make_dispatch_macro_character(char),
    do: ExLisp.Readtable.make_dispatch_macro_character(char, nil, nil)

  def make_dispatch_macro_character(char, non_term),
    do: ExLisp.Readtable.make_dispatch_macro_character(char, non_term, nil)

  def make_dispatch_macro_character(char, non_term, rt),
    do: ExLisp.Readtable.make_dispatch_macro_character(char, non_term, rt)

  def set_dispatch_macro_character(args) when is_list(args) do
    case args do
      [disp, sub, func, rt | _] ->
        ExLisp.Readtable.set_dispatch_macro_character(disp, sub, func, rt)

      [disp, sub, func] ->
        ExLisp.Readtable.set_dispatch_macro_character(disp, sub, func, nil)

      _ ->
        nil
    end
  end

  def set_dispatch_macro_character(disp, sub, func),
    do: ExLisp.Readtable.set_dispatch_macro_character(disp, sub, func, nil)

  def set_dispatch_macro_character(disp, sub, func, rt),
    do: ExLisp.Readtable.set_dispatch_macro_character(disp, sub, func, rt)

  def get_dispatch_macro_character(args) when is_list(args) do
    case args do
      [disp, sub, rt | _] -> ExLisp.Readtable.get_dispatch_macro_character(disp, sub, rt)
      [disp, sub] -> ExLisp.Readtable.get_dispatch_macro_character(disp, sub, nil)
      _ -> nil
    end
  end

  def get_dispatch_macro_character(disp, sub),
    do: ExLisp.Readtable.get_dispatch_macro_character(disp, sub, nil)

  def get_dispatch_macro_character(disp, sub, rt),
    do: ExLisp.Readtable.get_dispatch_macro_character(disp, sub, rt)

  def set_syntax_from_char(args) when is_list(args) do
    case args do
      [to_char, from_char, to_rt, from_rt | _] ->
        ExLisp.Readtable.set_syntax_from_char(to_char, from_char, to_rt, from_rt)

      [to_char, from_char, to_rt] ->
        ExLisp.Readtable.set_syntax_from_char(to_char, from_char, to_rt, nil)

      [to_char, from_char] ->
        ExLisp.Readtable.set_syntax_from_char(to_char, from_char, nil, nil)

      _ ->
        nil
    end
  end

  def set_syntax_from_char(to_char, from_char),
    do: ExLisp.Readtable.set_syntax_from_char(to_char, from_char, nil, nil)

  def set_syntax_from_char(to_char, from_char, to_rt),
    do: ExLisp.Readtable.set_syntax_from_char(to_char, from_char, to_rt, nil)

  def set_syntax_from_char(to_char, from_char, to_rt, from_rt),
    do: ExLisp.Readtable.set_syntax_from_char(to_char, from_char, to_rt, from_rt)

  def readtable_case(args) when is_list(args) do
    case args do
      [rt] -> ExLisp.Readtable.readtable_case(rt)
      _ -> ExLisp.Condition.error(:program_error, "READTABLE-CASE requires one argument")
    end
  end

  def readtable_case(rt), do: ExLisp.Readtable.readtable_case(rt)

  def set_readtable_case(args) when is_list(args) do
    case args do
      [rt, new_case | _] -> ExLisp.Readtable.set_readtable_case(rt, new_case)
      _ -> :upcase
    end
  end

  def set_readtable_case(rt, new_case), do: ExLisp.Readtable.set_readtable_case(rt, new_case)

  # --- Streams ---
  def streamp(args) when is_list(args), do: ExLisp.Stream.streamp(args)
  def streamp(s), do: ExLisp.Stream.streamp(s)

  def open_stream_p(args) when is_list(args) do
    case args do
      [stream] -> ExLisp.Stream.open_stream_p(stream)
      _ -> ExLisp.Condition.error(:program_error, "OPEN-STREAM-P requires one argument")
    end
  end

  def open_stream_p(s), do: ExLisp.Stream.open_stream_p(s)

  def input_stream_p(args) when is_list(args) do
    case args do
      [stream] -> ExLisp.Stream.input_stream_p(stream)
      _ -> ExLisp.Condition.error(:program_error, "INPUT-STREAM-P requires one argument")
    end
  end

  def input_stream_p(s), do: ExLisp.Stream.input_stream_p(s)

  def output_stream_p(args) when is_list(args) do
    case args do
      [stream] -> ExLisp.Stream.output_stream_p(stream)
      _ -> ExLisp.Condition.error(:program_error, "OUTPUT-STREAM-P requires one argument")
    end
  end

  def output_stream_p(s), do: ExLisp.Stream.output_stream_p(s)

  def interactive_stream_p(args) when is_list(args) do
    case args do
      [stream] -> ExLisp.Stream.interactive_stream_p(stream)
      _ -> ExLisp.Condition.error(:program_error, "INTERACTIVE-STREAM-P requires one argument")
    end
  end

  def interactive_stream_p(s), do: ExLisp.Stream.interactive_stream_p(s)

  def stream_element_type(args) when is_list(args) do
    case args do
      [stream] -> ExLisp.Stream.stream_element_type(stream)
      _ -> ExLisp.Condition.error(:program_error, "STREAM-ELEMENT-TYPE requires one argument")
    end
  end

  def stream_element_type(s), do: ExLisp.Stream.stream_element_type(s)

  def open(args) when is_list(args) do
    case args do
      [filespec | opts] ->
        ExLisp.Stream.open(filespec, opts)

      [] ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "OPEN requires a pathspec"
        )
    end
  end

  def open(filespec), do: ExLisp.Stream.open(filespec, [])
  def open(filespec, opts), do: ExLisp.Stream.open(filespec, opts)

  def close(args) when is_list(args), do: ExLisp.Stream.close(args)
  def close(s), do: ExLisp.Stream.close(s, [])
  def close(s, opts), do: ExLisp.Stream.close(s, opts)

  def make_broadcast_stream(args \\ [])

  def make_broadcast_stream(args) when is_list(args),
    do: ExLisp.Stream.make_broadcast_stream(args)

  def make_broadcast_stream(s), do: ExLisp.Stream.make_broadcast_stream([s])

  def broadcast_stream_streams(args) when is_list(args),
    do: ExLisp.Stream.broadcast_stream_streams(args)

  def broadcast_stream_streams(s), do: ExLisp.Stream.broadcast_stream_streams(s)

  def make_concatenated_stream(args \\ [])

  def make_concatenated_stream(args) when is_list(args),
    do: ExLisp.Stream.make_concatenated_stream(args)

  def make_concatenated_stream(s), do: ExLisp.Stream.make_concatenated_stream([s])

  def concatenated_stream_streams(args) when is_list(args),
    do: ExLisp.Stream.concatenated_stream_streams(args)

  def concatenated_stream_streams(s), do: ExLisp.Stream.concatenated_stream_streams(s)

  def make_two_way_stream(args) when is_list(args) do
    case args do
      [in_s, out_s] ->
        ExLisp.Stream.make_two_way_stream(in_s, out_s)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          "MAKE-TWO-WAY-STREAM requires input and output streams"
        )
    end
  end

  def make_two_way_stream(_input) do
    ExLisp.Condition.error(
      :program_error,
      "MAKE-TWO-WAY-STREAM requires input and output streams"
    )
  end

  def make_two_way_stream(in_s, out_s), do: ExLisp.Stream.make_two_way_stream(in_s, out_s)

  def two_way_stream_input_stream(args) when is_list(args),
    do: ExLisp.Stream.two_way_stream_input_stream(args)

  def two_way_stream_input_stream(s), do: ExLisp.Stream.two_way_stream_input_stream(s)

  def two_way_stream_output_stream(args) when is_list(args),
    do: ExLisp.Stream.two_way_stream_output_stream(args)

  def two_way_stream_output_stream(s), do: ExLisp.Stream.two_way_stream_output_stream(s)

  def make_echo_stream(args) when is_list(args) do
    case args do
      [in_s, out_s] -> ExLisp.Stream.make_echo_stream(in_s, out_s)
      _ -> ExLisp.Condition.error(:program_error, "MAKE-ECHO-STREAM requires two arguments")
    end
  end

  def make_echo_stream(in_s, out_s), do: ExLisp.Stream.make_echo_stream(in_s, out_s)

  def echo_stream_input_stream(args) when is_list(args),
    do: ExLisp.Stream.echo_stream_input_stream(args)

  def echo_stream_input_stream(s), do: ExLisp.Stream.echo_stream_input_stream(s)

  def echo_stream_output_stream(args) when is_list(args),
    do: ExLisp.Stream.echo_stream_output_stream(args)

  def echo_stream_output_stream(s), do: ExLisp.Stream.echo_stream_output_stream(s)

  def make_synonym_stream(args) when is_list(args) do
    case args do
      [sym] -> ExLisp.Stream.make_synonym_stream(sym)
      _ -> ExLisp.Condition.error(:program_error, "MAKE-SYNONYM-STREAM requires one argument")
    end
  end

  def make_synonym_stream(sym), do: ExLisp.Stream.make_synonym_stream(sym)

  def synonym_stream_symbol(args) when is_list(args),
    do: ExLisp.Stream.synonym_stream_symbol(args)

  def synonym_stream_symbol(s), do: ExLisp.Stream.synonym_stream_symbol(s)

  def read_char, do: ExLisp.Stream.read_char(nil, :t, nil)

  def read_char(args) when is_list(args) do
    case args do
      [s, e, v | _] -> ExLisp.Stream.read_char(s, e, v)
      [s, e] -> ExLisp.Stream.read_char(s, e, nil)
      [s] -> ExLisp.Stream.read_char(s, :t, nil)
      [] -> ExLisp.Stream.read_char(nil, :t, nil)
    end
  end

  def read_char(s), do: ExLisp.Stream.read_char(s, :t, nil)
  def read_char(s, e), do: ExLisp.Stream.read_char(s, e, nil)
  def read_char(s, e, v), do: ExLisp.Stream.read_char(s, e, v)

  def unread_char(args) when is_list(args) do
    case args do
      [c, s | _] -> ExLisp.Stream.unread_char(c, s)
      [c] -> ExLisp.Stream.unread_char(c, nil)
      _ -> nil
    end
  end

  def unread_char(c), do: ExLisp.Stream.unread_char(c, nil)
  def unread_char(c, s), do: ExLisp.Stream.unread_char(c, s)

  def peek_char, do: ExLisp.Stream.peek_char(nil, nil, :t, nil)

  def peek_char(args) when is_list(args) do
    case args do
      [t, s, e, v] -> ExLisp.Stream.peek_char(t, s, e, v)
      [t, s, e] -> ExLisp.Stream.peek_char(t, s, e, nil)
      [t, s] -> ExLisp.Stream.peek_char(t, s, :t, nil)
      [t] -> ExLisp.Stream.peek_char(t, nil, :t, nil)
      [] -> ExLisp.Stream.peek_char(nil, nil, :t, nil)
      _ -> ExLisp.Condition.error(:program_error, "PEEK-CHAR accepts at most five arguments")
    end
  end

  def peek_char(t), do: ExLisp.Stream.peek_char(t, nil, :t, nil)
  def peek_char(t, s), do: ExLisp.Stream.peek_char(t, s, :t, nil)
  def peek_char(t, s, e), do: ExLisp.Stream.peek_char(t, s, e, nil)
  def peek_char(t, s, e, v), do: ExLisp.Stream.peek_char(t, s, e, v)

  def read_line, do: ExLisp.Stream.read_line_mv(nil, :t, nil)

  def read_line(args) when is_list(args) do
    case args do
      [s, e, v, r] -> ExLisp.Stream.read_line_mv(s, e, v, r)
      [s, e, v] -> ExLisp.Stream.read_line_mv(s, e, v)
      [s, e] -> ExLisp.Stream.read_line_mv(s, e, nil)
      [s] -> ExLisp.Stream.read_line_mv(s, :t, nil)
      [] -> ExLisp.Stream.read_line_mv(nil, :t, nil)
      _ -> ExLisp.Condition.error(:program_error, "READ-LINE accepts at most four arguments")
    end
  end

  def read_line(s), do: ExLisp.Stream.read_line_mv(s, :t, nil)
  def read_line(s, e), do: ExLisp.Stream.read_line_mv(s, e, nil)
  def read_line(s, e, v), do: ExLisp.Stream.read_line_mv(s, e, v)
  def read_line(s, e, v, r), do: ExLisp.Stream.read_line_mv(s, e, v, r)

  def read_line_mv, do: ExLisp.Stream.read_line_mv(nil, :t, nil)

  def read_line_mv(args) when is_list(args) do
    case args do
      [s, e, v | _] -> ExLisp.Stream.read_line_mv(s, e, v)
      [s, e] -> ExLisp.Stream.read_line_mv(s, e, nil)
      [s] -> ExLisp.Stream.read_line_mv(s, :t, nil)
      [] -> ExLisp.Stream.read_line_mv(nil, :t, nil)
    end
  end

  def read_line_mv(s), do: ExLisp.Stream.read_line_mv(s, :t, nil)
  def read_line_mv(s, e), do: ExLisp.Stream.read_line_mv(s, e, nil)
  def read_line_mv(s, e, v), do: ExLisp.Stream.read_line_mv(s, e, v)
  def read_line_mv(s, e, v, r), do: ExLisp.Stream.read_line_mv(s, e, v, r)

  def read_sequence(args) when is_list(args) do
    case args do
      [seq, s | opts] -> ExLisp.Stream.read_sequence(seq, s, opts)
      _ -> ExLisp.Condition.error(:program_error, "READ-SEQUENCE requires at least 2 arguments")
    end
  end

  def read_sequence(seq, s), do: ExLisp.Stream.read_sequence(seq, s, [])
  def read_sequence(seq, s, opts), do: ExLisp.Stream.read_sequence(seq, s, opts)

  def write_char(args) when is_list(args) do
    case args do
      [c, s | _] -> ExLisp.Stream.write_char(c, s)
      [c] -> ExLisp.Stream.write_char(c, nil)
      _ -> nil
    end
  end

  def write_char(c), do: ExLisp.Stream.write_char(c, nil)
  def write_char(c, s), do: ExLisp.Stream.write_char(c, s)

  def write_string(args) when is_list(args) do
    case args do
      [str, s | opts] -> ExLisp.Stream.write_string(str, s, opts)
      [str] -> ExLisp.Stream.write_string(str, nil, [])
      _ -> ExLisp.Condition.error(:program_error, "WRITE-STRING requires a string")
    end
  end

  def write_string(str), do: ExLisp.Stream.write_string(str, nil, [])
  def write_string(str, s), do: ExLisp.Stream.write_string(str, s, [])
  def write_string(str, s, opts), do: ExLisp.Stream.write_string(str, s, opts)

  def write_line(args) when is_list(args) do
    case args do
      [str, s | opts] -> ExLisp.Stream.write_line(str, s, opts)
      [str] -> ExLisp.Stream.write_line(str, nil, [])
      _ -> ExLisp.Condition.error(:program_error, "WRITE-LINE requires a string")
    end
  end

  def write_line(str), do: ExLisp.Stream.write_line(str, nil, [])
  def write_line(str, s), do: ExLisp.Stream.write_line(str, s, [])
  def write_line(str, s, opts), do: ExLisp.Stream.write_line(str, s, opts)

  def write_sequence(args) when is_list(args) do
    case args do
      [seq, s | opts] ->
        ExLisp.Stream.write_sequence(seq, s, opts)

      _ ->
        ExLisp.Condition.error(
          :program_error,
          format_control: "WRITE-SEQUENCE requires at least 2 arguments"
        )
    end
  end

  def write_sequence(seq, s), do: ExLisp.Stream.write_sequence(seq, s, [])
  def write_sequence(seq, s, opts), do: ExLisp.Stream.write_sequence(seq, s, opts)

  def terpri, do: ExLisp.Stream.terpri(nil)
  def terpri([]), do: ExLisp.Stream.terpri(nil)
  def terpri([s | _]), do: ExLisp.Stream.terpri(s)
  def terpri(s), do: ExLisp.Stream.terpri(s)

  def fresh_line, do: ExLisp.Stream.fresh_line(nil)
  def fresh_line([]), do: ExLisp.Stream.fresh_line(nil)
  def fresh_line([s | _]), do: ExLisp.Stream.fresh_line(s)
  def fresh_line(s), do: ExLisp.Stream.fresh_line(s)

  def finish_output, do: ExLisp.Stream.finish_output(nil)
  def finish_output([]), do: ExLisp.Stream.finish_output(nil)
  def finish_output([s]), do: ExLisp.Stream.finish_output(s)

  def finish_output(args) when is_list(args),
    do: ExLisp.Condition.error(:program_error, "FINISH-OUTPUT accepts at most one argument")

  def finish_output(s), do: ExLisp.Stream.finish_output(s)

  def force_output, do: ExLisp.Stream.force_output(nil)
  def force_output([]), do: ExLisp.Stream.force_output(nil)
  def force_output([s]), do: ExLisp.Stream.force_output(s)

  def force_output(args) when is_list(args),
    do: ExLisp.Condition.error(:program_error, "FORCE-OUTPUT accepts at most one argument")

  def force_output(s), do: ExLisp.Stream.force_output(s)

  def clear_output, do: ExLisp.Stream.clear_output(nil)
  def clear_output([]), do: ExLisp.Stream.clear_output(nil)
  def clear_output([s]), do: ExLisp.Stream.clear_output(s)

  def clear_output(args) when is_list(args),
    do: ExLisp.Condition.error(:program_error, "CLEAR-OUTPUT accepts at most one argument")

  def clear_output(s), do: ExLisp.Stream.clear_output(s)

  def listen, do: ExLisp.Stream.listen(nil)
  def listen([]), do: ExLisp.Stream.listen(nil)
  def listen([s | _]), do: ExLisp.Stream.listen(s)
  def listen(s), do: ExLisp.Stream.listen(s)

  def clear_input, do: ExLisp.Stream.clear_input(nil)
  def clear_input([]), do: ExLisp.Stream.clear_input(nil)
  def clear_input([s]), do: ExLisp.Stream.clear_input(s)

  def clear_input(args) when is_list(args),
    do: ExLisp.Condition.error(:program_error, "CLEAR-INPUT accepts at most one argument")

  def clear_input(s), do: ExLisp.Stream.clear_input(s)

  def file_position(args) when is_list(args) do
    case args do
      [s, pos | _] -> ExLisp.Stream.file_position(s, pos)
      [s] -> ExLisp.Stream.file_position(s, nil)
      _ -> nil
    end
  end

  def file_position(s), do: ExLisp.Stream.file_position(s, nil)
  def file_position(s, pos), do: ExLisp.Stream.file_position(s, pos)

  def file_length(s), do: ExLisp.Stream.file_length(s)

  # --- Pathnames ---
  def pathname(args) when is_list(args), do: ExLisp.Pathname.pathname(args)
  def pathname(p), do: ExLisp.Pathname.pathname(p)

  def pathnamep(args) when is_list(args), do: ExLisp.Pathname.pathnamep(args)
  def pathnamep(p), do: ExLisp.Pathname.pathnamep(p)

  def make_pathname(args \\ []), do: ExLisp.Pathname.make_pathname(args)

  def pathname_host(args) when is_list(args), do: ExLisp.Pathname.pathname_host(args)
  def pathname_host(p), do: ExLisp.Pathname.pathname_host(p)

  def pathname_device(args) when is_list(args), do: ExLisp.Pathname.pathname_device(args)
  def pathname_device(p), do: ExLisp.Pathname.pathname_device(p)

  def pathname_directory(args) when is_list(args), do: ExLisp.Pathname.pathname_directory(args)
  def pathname_directory(p), do: ExLisp.Pathname.pathname_directory(p)

  def pathname_name(args) when is_list(args), do: ExLisp.Pathname.pathname_name(args)
  def pathname_name(p), do: ExLisp.Pathname.pathname_name(p)

  def pathname_type(args) when is_list(args), do: ExLisp.Pathname.pathname_type(args)
  def pathname_type(p), do: ExLisp.Pathname.pathname_type(p)

  def pathname_version(args) when is_list(args), do: ExLisp.Pathname.pathname_version(args)
  def pathname_version(p), do: ExLisp.Pathname.pathname_version(p)

  def namestring(args) when is_list(args), do: ExLisp.Pathname.namestring(args)
  def namestring(p), do: ExLisp.Pathname.namestring(p)

  def file_namestring(args) when is_list(args), do: ExLisp.Pathname.file_namestring(args)
  def file_namestring(p), do: ExLisp.Pathname.file_namestring(p)

  def directory_namestring(args) when is_list(args),
    do: ExLisp.Pathname.directory_namestring(args)

  def directory_namestring(p), do: ExLisp.Pathname.directory_namestring(p)

  def host_namestring(args) when is_list(args), do: ExLisp.Pathname.host_namestring(args)
  def host_namestring(p), do: ExLisp.Pathname.host_namestring(p)

  def enough_namestring(args) when is_list(args) do
    case args do
      [p, d | _] -> ExLisp.Pathname.enough_namestring(p, d)
      [p] -> ExLisp.Pathname.enough_namestring(p, nil)
      _ -> ""
    end
  end

  def enough_namestring(p), do: ExLisp.Pathname.enough_namestring(p, nil)
  def enough_namestring(p, d), do: ExLisp.Pathname.enough_namestring(p, d)

  def parse_namestring(args) when is_list(args), do: ExLisp.Pathname.parse_namestring(args)
  def parse_namestring(thing), do: ExLisp.Pathname.parse_namestring(thing)

  def parse_namestring_mv(args) when is_list(args), do: ExLisp.Pathname.parse_namestring_mv(args)
  def parse_namestring_mv(thing), do: ExLisp.Pathname.parse_namestring_mv(thing)

  def merge_pathnames(args) when is_list(args), do: ExLisp.Pathname.merge_pathnames(args)
  def merge_pathnames(p), do: ExLisp.Pathname.merge_pathnames(p, nil, :newest)
  def merge_pathnames(p, def_p), do: ExLisp.Pathname.merge_pathnames(p, def_p, :newest)
  def merge_pathnames(p, def_p, def_v), do: ExLisp.Pathname.merge_pathnames(p, def_p, def_v)

  def truename(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.truename(filespec)
      _ -> raise ArgumentError, "truename requires 1 argument"
    end
  end

  def truename(filespec), do: ExLisp.Pathname.truename(filespec)

  def probe_file(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.probe_file(filespec)
      _ -> nil
    end
  end

  def probe_file(filespec), do: ExLisp.Pathname.probe_file(filespec)

  def file_author(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.file_author(filespec)
      _ -> nil
    end
  end

  def file_author(filespec), do: ExLisp.Pathname.file_author(filespec)

  def file_write_date(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.file_write_date(filespec)
      _ -> nil
    end
  end

  def file_write_date(filespec), do: ExLisp.Pathname.file_write_date(filespec)

  def delete_file(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.delete_file(filespec)
      _ -> raise ArgumentError, "delete-file requires 1 argument"
    end
  end

  def delete_file(filespec), do: ExLisp.Pathname.delete_file(filespec)

  def rename_file(old, new), do: ExLisp.Pathname.rename_file(old, new)

  def ensure_directories_exist(args) when is_list(args) do
    case args do
      [filespec | _] -> ExLisp.Pathname.ensure_directories_exist(filespec)
      _ -> raise ArgumentError, "ensure-directories-exist requires 1 argument"
    end
  end

  def ensure_directories_exist(filespec),
    do: ExLisp.Pathname.ensure_directories_exist(filespec)

  def directory, do: ExLisp.Pathname.directory("*")

  def directory(args) when is_list(args) do
    case args do
      [spec | _] -> ExLisp.Pathname.directory(spec)
      _ -> ExLisp.Pathname.directory("*")
    end
  end

  def directory(spec), do: ExLisp.Pathname.directory(spec)

  def user_homedir_pathname, do: ExLisp.Pathname.user_homedir_pathname()
  def user_homedir_pathname(_), do: ExLisp.Pathname.user_homedir_pathname()

  def wild_pathname_p(args) when is_list(args) do
    case args do
      [p, field | _] -> ExLisp.Pathname.wild_pathname_p(p, field)
      [p] -> ExLisp.Pathname.wild_pathname_p(p, nil)
      _ -> nil
    end
  end

  def wild_pathname_p(p), do: ExLisp.Pathname.wild_pathname_p(p, nil)
  def wild_pathname_p(p, field), do: ExLisp.Pathname.wild_pathname_p(p, field)

  def pathname_match_p(args) when is_list(args) do
    case args do
      [p, wild | _] -> ExLisp.Pathname.pathname_match_p(p, wild)
      _ -> nil
    end
  end

  def pathname_match_p(p, wild), do: ExLisp.Pathname.pathname_match_p(p, wild)

  # --- Concurrency & BEAM/OTP ---

  def spawn(args) when is_list(args) do
    case args do
      [f] when is_function(f, 0) ->
        Kernel.spawn(f)

      [f] when is_function(f) ->
        cond do
          is_function(f, 0) -> Kernel.spawn(f)
          is_function(f, 1) -> Kernel.spawn(fn -> f.([]) end)
          true -> raise ArgumentError, "spawn requires a nullary or unary function"
        end

      [%ExLisp.Closure{fun: f}] ->
        cond do
          is_function(f, 0) -> Kernel.spawn(f)
          is_function(f, 1) -> Kernel.spawn(fn -> f.([]) end)
          true -> raise ArgumentError, "spawn requires a nullary or unary function"
        end

      [%ExLisp.Closure{fun: f} | call_args] when is_list(call_args) ->
        Kernel.spawn(fn ->
          f.(call_args)
        end)

      [f | call_args] when is_function(f) and is_list(call_args) ->
        Kernel.spawn(fn ->
          if :erlang.fun_info(f, :arity) == {:arity, length(call_args)} do
            Kernel.apply(f, call_args)
          else
            f.(call_args)
          end
        end)

      [sym | call_args] when is_atom(sym) ->
        fun = ExLisp.Env.get_fun(sym)

        if fun do
          spawn([fun | call_args])
        else
          raise ArgumentError, "Undefined function for spawn: #{inspect(sym)}"
        end

      _ ->
        raise ArgumentError, "Invalid arguments to spawn: #{inspect(args)}"
    end
  end

  def spawn(f) when is_function(f, 0), do: Kernel.spawn(f)

  def spawn(f) when is_function(f) do
    cond do
      is_function(f, 0) -> Kernel.spawn(f)
      is_function(f, 1) -> Kernel.spawn(fn -> f.([]) end)
      true -> raise ArgumentError, "spawn requires a nullary or unary function"
    end
  end

  def spawn(%ExLisp.Closure{fun: f}) do
    cond do
      is_function(f, 0) -> Kernel.spawn(f)
      is_function(f, 1) -> Kernel.spawn(fn -> f.([]) end)
      true -> raise ArgumentError, "spawn requires a nullary or unary function"
    end
  end

  def spawn(sym) when is_atom(sym) do
    fun = ExLisp.Env.get_fun(sym)

    if fun do
      spawn(fun)
    else
      raise ArgumentError, "Undefined function for spawn: #{inspect(sym)}"
    end
  end

  def send(pid, msg) when is_pid(pid) do
    Kernel.send(pid, msg)
    msg
  end

  def send([pid, msg]), do: send(pid, msg)

  def self, do: Kernel.self()
  def self([]), do: Kernel.self()

  def receive_msg do
    receive do
      msg -> msg
    end
  end

  def receive_msg(args) when is_list(args) do
    case args do
      [timeout, default_val | _] -> receive_msg(timeout, default_val)
      [timeout] -> receive_msg(timeout, nil)
      [] -> receive_msg()
    end
  end

  def receive_msg(timeout, default_val) do
    case timeout do
      :infinity ->
        receive do
          msg -> msg
        end

      n when is_number(n) ->
        ms = Kernel.trunc(n)

        receive do
          msg -> msg
        after
          ms -> default_val
        end

      _ ->
        receive do
          msg -> msg
        end
    end
  end

  def process_alive_p(%ExLisp.SBCLProcess{} = proc), do: ExLisp.SBCLCompat.process_alive_p(proc)

  def process_alive_p(pid) when is_pid(pid) do
    if Process.alive?(pid), do: :t, else: nil
  end

  def process_alive_p([obj]), do: process_alive_p(obj)
  def process_alive_p(_), do: nil

  def pidp([x]), do: pidp(x)
  def pidp(x) when is_pid(x), do: :t
  def pidp(_), do: nil

  def sleep(seconds) when is_number(seconds) do
    Process.sleep(Kernel.trunc(seconds * 1000))
    nil
  end

  def sleep([seconds]), do: sleep(seconds)

  # --- REPL / DX Utilities ---

  def time_eval(fun) when is_function(fun, 0) do
    {:reductions, r0} = :erlang.process_info(Kernel.self(), :reductions)
    {:memory, m0} = :erlang.process_info(Kernel.self(), :memory)
    start_time = :erlang.monotonic_time(:microsecond)

    res = fun.()

    end_time = :erlang.monotonic_time(:microsecond)
    {:reductions, r1} = :erlang.process_info(Kernel.self(), :reductions)
    {:memory, m1} = :erlang.process_info(Kernel.self(), :memory)

    elapsed_sec = (end_time - start_time) / 1_000_000.0
    reductions = max(0, r1 - r0)
    mem_diff = max(0, m1 - m0)

    IO.puts("""
    Evaluation took:
      #{:erlang.float_to_binary(elapsed_sec, decimals: 6)} seconds of real time
      #{reductions} reductions
      #{mem_diff} bytes of process memory
    """)

    res
  end

  def room do
    mem = :erlang.memory()
    total = Keyword.get(mem, :total, 0)
    procs = Keyword.get(mem, :processes, 0)
    atom = Keyword.get(mem, :atom, 0)
    binary = Keyword.get(mem, :binary, 0)
    code = Keyword.get(mem, :code, 0)
    ets = Keyword.get(mem, :ets, 0)

    IO.puts("""
    Memory usage:
      Total:      #{total} bytes (#{Float.round(total / 1024 / 1024, 2)} MB)
      Processes:  #{procs} bytes
      Atoms:      #{atom} bytes
      Binary:     #{binary} bytes
      Code:       #{code} bytes
      ETS:        #{ets} bytes
    """)

    nil
  end

  def room([]), do: room()

  def describe(args) when is_list(args) do
    case args do
      [obj | _] -> describe(obj)
      obj -> describe(obj)
    end
  end

  def describe(obj) do
    IO.puts(do_describe(obj))
    nil
  end

  defp do_describe(obj) when is_atom(obj) do
    is_bound = ExLisp.Env.has_var?(obj)
    is_fn = ExLisp.Env.has_fun?(obj) or BuiltinFunction.builtin?(obj)
    is_macro = ExLisp.Env.has_macro?(obj)
    doc_fn = documentation(obj, :function)
    doc_var = documentation(obj, :variable)

    """
    Symbol: #{inspect(obj)}
      Bound variable: #{if is_bound, do: "YES (value: #{inspect(ExLisp.Env.get_var(obj))})", else: "NO"}
      #{if doc_var, do: "  Variable doc: #{doc_var}\n", else: ""}Function:       #{if is_fn, do: "YES", else: "NO"}
      #{if doc_fn, do: "  Function doc: #{doc_fn}\n", else: ""}Macro:          #{if is_macro, do: "YES", else: "NO"}
    """
    |> String.trim_trailing()
  end

  defp do_describe(obj) when is_function(obj) do
    info = :erlang.fun_info(obj)
    name = Keyword.get(info, :name)
    arity = Keyword.get(info, :arity)
    "Function: #{inspect(obj)}\n  Name: #{name}\n  Arity: #{arity}"
  end

  defp do_describe(%ExLisp.Closure{name: name, fun: fun}) do
    info = if is_function(fun), do: :erlang.fun_info(fun), else: []
    arity = Keyword.get(info, :arity)
    "ExLisp Closure: #{inspect(name)}\n  Arity: #{arity}"
  end

  defp do_describe(obj) when is_pid(obj) do
    alive = if Process.alive?(obj), do: "alive", else: "dead"
    "PID: #{inspect(obj)} (#{alive})"
  end

  defp do_describe(%ExLisp.Ratio{numerator: n, denominator: d}) do
    "Ratio: #{n}/#{d} (float: #{n / d})"
  end

  defp do_describe({:complex, r, i}) do
    "Complex number: #{r} + #{i}i"
  end

  defp do_describe(obj) when is_integer(obj) do
    "Integer: #{obj} (hex: #{Integer.to_string(obj, 16)}, binary: #{Integer.to_string(obj, 2)})"
  end

  defp do_describe(obj) when is_float(obj) do
    "Float: #{obj}"
  end

  defp do_describe(obj) when is_binary(obj) do
    "String: #{inspect(obj)} (length: #{String.length(obj)})"
  end

  defp do_describe(obj) when is_list(obj) do
    "List of length #{length(obj)}: #{inspect(obj)}"
  end

  defp do_describe(obj) when is_map(obj) do
    "Map/Hash-Table with #{map_size(obj)} entries: #{inspect(obj)}"
  end

  defp do_describe(%ExLisp.Thread{name: name, pid: pid}) do
    alive = if Process.alive?(pid), do: "alive", else: "dead"
    "Thread: #{inspect(name)} [PID: #{inspect(pid)}] (#{alive})"
  end

  defp do_describe(%ExLisp.Mutex{name: name, agent: agent}) do
    owner = ExLisp.SBCLCompat.mutex_value(%ExLisp.Mutex{name: name, agent: agent})
    "Mutex: #{inspect(name)} (owner: #{inspect(owner)})"
  end

  defp do_describe(%ExLisp.Semaphore{name: name}) do
    "Semaphore: #{inspect(name)}"
  end

  defp do_describe(%ExLisp.SBCLProcess{program: prog, status: status}) do
    "Process: #{inspect(prog)} (status: #{status})"
  end

  defp do_describe(obj) do
    "Object: #{inspect(obj)}"
  end

  # --- SBCL Compatibility Layer Functions ---

  def make_thread(args), do: ExLisp.SBCLCompat.make_thread(args)
  def join_thread(args), do: ExLisp.SBCLCompat.join_thread(args)
  def thread_alive_p(args), do: ExLisp.SBCLCompat.thread_alive_p(args)
  def thread_p(args), do: ExLisp.SBCLCompat.thread_p(args)
  def current_thread, do: ExLisp.SBCLCompat.current_thread()
  def current_thread(args), do: ExLisp.SBCLCompat.current_thread(args)
  def main_thread, do: ExLisp.SBCLCompat.main_thread()
  def main_thread(args), do: ExLisp.SBCLCompat.main_thread(args)
  def main_thread_p(args), do: ExLisp.SBCLCompat.main_thread_p(args)
  def thread_name(args), do: ExLisp.SBCLCompat.thread_name(args)
  def list_all_threads, do: ExLisp.SBCLCompat.list_all_threads()
  def list_all_threads(args), do: ExLisp.SBCLCompat.list_all_threads(args)
  def destroy_thread(args), do: ExLisp.SBCLCompat.destroy_thread(args)
  def thread_yield, do: ExLisp.SBCLCompat.thread_yield()
  def thread_yield(args), do: ExLisp.SBCLCompat.thread_yield(args)

  def make_mutex(args), do: ExLisp.SBCLCompat.make_mutex(args)
  def make_mutex, do: ExLisp.SBCLCompat.make_mutex([])
  def mutex_p(args), do: ExLisp.SBCLCompat.mutex_p(args)
  def grab_mutex(args), do: ExLisp.SBCLCompat.grab_mutex(args)
  def release_mutex(args), do: ExLisp.SBCLCompat.release_mutex(args)
  def mutex_name(args), do: ExLisp.SBCLCompat.mutex_name(args)
  def mutex_value(args), do: ExLisp.SBCLCompat.mutex_value(args)
  def mutex_owner(args), do: ExLisp.SBCLCompat.mutex_owner(args)
  def holding_mutex_p(args), do: ExLisp.SBCLCompat.holding_mutex_p(args)

  def make_semaphore(args), do: ExLisp.SBCLCompat.make_semaphore(args)
  def make_semaphore, do: ExLisp.SBCLCompat.make_semaphore([])
  def semaphore_p(args), do: ExLisp.SBCLCompat.semaphore_p(args)
  def semaphore_name(args), do: ExLisp.SBCLCompat.semaphore_name(args)
  def semaphore_count(args), do: ExLisp.SBCLCompat.semaphore_count(args)
  def wait_on_semaphore(args), do: ExLisp.SBCLCompat.wait_on_semaphore(args)
  def try_semaphore(args), do: ExLisp.SBCLCompat.try_semaphore(args)
  def signal_semaphore(args), do: ExLisp.SBCLCompat.signal_semaphore(args)

  def posix_getenv(args), do: ExLisp.SBCLCompat.posix_getenv(args)
  def sb_posix_setenv(args), do: ExLisp.SBCLCompat.sb_posix_setenv(args)
  def sb_posix_unsetenv(args), do: ExLisp.SBCLCompat.sb_posix_unsetenv(args)
  def run_program(args), do: ExLisp.SBCLCompat.run_program(args)
  def process_exit_code(args), do: ExLisp.SBCLCompat.process_exit_code(args)
  def process_p(args), do: ExLisp.SBCLCompat.process_p(args)
  def process_pid(args), do: ExLisp.SBCLCompat.process_pid(args)
  def process_status(args), do: ExLisp.SBCLCompat.process_status(args)
  def process_output(args), do: ExLisp.SBCLCompat.process_output(args)
  def process_error(args), do: ExLisp.SBCLCompat.process_error(args)
  def process_kill(args), do: ExLisp.SBCLCompat.process_kill(args)
  def process_wait(args), do: ExLisp.SBCLCompat.process_wait(args)
  def process_close(args), do: ExLisp.SBCLCompat.process_close(args)
  def sb_ext_gc(args), do: ExLisp.SBCLCompat.sb_ext_gc(args)
  def sb_ext_gc, do: ExLisp.SBCLCompat.sb_ext_gc([])
  def bytes_consed_between_gcs, do: ExLisp.SBCLCompat.bytes_consed_between_gcs()
  def bytes_consed_between_gcs(args), do: ExLisp.SBCLCompat.bytes_consed_between_gcs(args)
  def get_time_of_day, do: ExLisp.SBCLCompat.get_time_of_day()
  def get_time_of_day(args), do: ExLisp.SBCLCompat.get_time_of_day(args)
  def native_namestring(args), do: ExLisp.SBCLCompat.native_namestring(args)
  def native_pathname(args), do: ExLisp.SBCLCompat.native_pathname(args)
  def posix_environ, do: ExLisp.SBCLCompat.posix_environ()
  def posix_environ(args), do: ExLisp.SBCLCompat.posix_environ(args)
  def posix_getcwd, do: ExLisp.SBCLCompat.posix_getcwd()
  def posix_getcwd(args), do: ExLisp.SBCLCompat.posix_getcwd(args)
  def posix_getpid, do: ExLisp.SBCLCompat.posix_getpid()
  def posix_getpid(args), do: ExLisp.SBCLCompat.posix_getpid(args)
  def posix_getuid, do: ExLisp.SBCLCompat.posix_getuid()
  def posix_getuid(args), do: ExLisp.SBCLCompat.posix_getuid(args)
  def posix_getgid, do: ExLisp.SBCLCompat.posix_getgid()
  def posix_getgid(args), do: ExLisp.SBCLCompat.posix_getgid(args)
  def posix_chdir(args), do: ExLisp.SBCLCompat.posix_chdir(args)

  def apropos_list(args) when is_list(args) do
    case args do
      [query | _] -> apropos_list(query)
      query -> apropos_list(query)
    end
  end

  def apropos_list(query) do
    q_str = to_string_val(query) |> String.downcase()

    all_terms =
      for {{tag, name}, _} <- :persistent_term.get(),
          tag in [:exlisp_var, :exlisp_fun, :exlisp_macro],
          is_atom(name) do
        name
      end

    all_builtins = BuiltinFunction.builtins()

    (all_terms ++ all_builtins)
    |> Enum.uniq()
    |> Enum.filter(fn sym ->
      s = sym |> Atom.to_string() |> String.downcase()
      String.contains?(s, q_str)
    end)
    |> Enum.sort()
  end

  def apropos(args) when is_list(args) do
    case args do
      [query | _] -> apropos(query)
      query -> apropos(query)
    end
  end

  def apropos(query) do
    syms = apropos_list(query)

    if syms == [] do
      IO.puts("No matching symbols found for #{inspect(query)}.")
    else
      IO.puts("Matching symbols for #{inspect(query)}:")

      for sym <- syms do
        kinds = []
        kinds = if ExLisp.Env.has_var?(sym), do: ["variable" | kinds], else: kinds
        kinds = if ExLisp.Env.has_fun?(sym), do: ["function" | kinds], else: kinds
        kinds = if ExLisp.Env.has_macro?(sym), do: ["macro" | kinds], else: kinds
        kinds = if BuiltinFunction.builtin?(sym), do: ["builtin" | kinds], else: kinds
        kinds_str = if kinds == [], do: "symbol", else: Enum.join(Enum.reverse(kinds), ", ")
        doc = documentation(sym, :function) || documentation(sym, :variable)
        doc_str = if doc, do: " - #{doc}", else: ""
        IO.puts("  #{Atom.to_string(sym) |> String.upcase()} [#{kinds_str}]#{doc_str}")
      end
    end

    nil
  end

  # --- Remaining Common Lisp compatibility entry points ---

  def pprint(object, stream \\ nil), do: ExLisp.PPrint.pprint(object, stream)
  def pprint_dispatch(object, table \\ nil), do: ExLisp.PPrint.pprint_dispatch(object, table)

  def copy_pprint_dispatch(table \\ nil),
    do: ExLisp.PPrint.copy_pprint_dispatch(table)

  def set_pprint_dispatch(type, fun, priority \\ 0, table \\ nil),
    do: ExLisp.PPrint.set_pprint_dispatch(type, fun, priority, table)

  def pprint_exit_if_list_exhausted(list),
    do: ExLisp.PPrint.pprint_exit_if_list_exhausted(list)

  def pprint_fill(stream, list, colon_p \\ nil, at_sign_p \\ nil),
    do: ExLisp.PPrint.pprint_fill(stream, list, colon_p, at_sign_p)

  def pprint_indent(relative_to, amount, stream \\ nil),
    do: ExLisp.PPrint.pprint_indent(relative_to, amount, stream)

  def pprint_linear(stream, list, colon_p \\ nil, at_sign_p \\ nil),
    do: ExLisp.PPrint.pprint_linear(stream, list, colon_p, at_sign_p)

  def pprint_logical_block(
        stream,
        list,
        prefix \\ "",
        per_line_prefix \\ "",
        suffix \\ "",
        fun \\ nil
      ),
      do:
        ExLisp.PPrint.pprint_logical_block(
          stream,
          list,
          prefix,
          per_line_prefix,
          suffix,
          fun
        )

  def pprint_newline(kind \\ :linear, stream \\ nil),
    do: ExLisp.PPrint.pprint_newline(kind, stream)

  def pprint_pop(list \\ nil), do: ExLisp.PPrint.pprint_pop(list)

  def pprint_tab(kind, column, increment, stream \\ nil),
    do: ExLisp.PPrint.pprint_tab(kind, column, increment, stream)

  def pprint_tabular(stream, list, colon_p \\ nil, at_sign_p \\ nil, tabsize \\ 8),
    do: ExLisp.PPrint.pprint_tabular(stream, list, colon_p, at_sign_p, tabsize)

  def formatter(control), do: ExLisp.PPrint.formatter(control)
  def print_object(object, stream \\ nil), do: ExLisp.PPrint.print_object(object, stream)

  def print_unreadable_object(object, stream \\ nil, opts \\ [], body \\ nil),
    do: ExLisp.PPrint.print_unreadable_object(object, stream, opts, body)

  def print_not_readable_object(condition),
    do: ExLisp.Condition.get_slot(condition, :object)

  def describe_object(object, stream \\ nil) do
    output = do_describe(object)
    if stream, do: ExLisp.Stream.write_string(output, stream), else: IO.puts(output)
    nil
  end

  def call_method(method, args \\ []), do: ExLisp.CLOS.call_method(method, args)

  def read_byte(stream) do
    unless ExLisp.Stream.streamp(stream) == :t do
      ExLisp.Condition.error(:type_error, datum: stream, expected_type: :stream)
    end

    ExLisp.Stream.read_byte(stream, :t, nil)
  end

  def read_byte(stream, eof_error_p), do: ExLisp.Stream.read_byte(stream, eof_error_p, nil)

  def read_byte(stream, eof_error_p, eof_value),
    do: ExLisp.Stream.read_byte(stream, eof_error_p, eof_value)

  def write_byte(_byte),
    do: ExLisp.Condition.error(:program_error, "WRITE-BYTE requires a stream")

  def write_byte(byte, stream) do
    unless ExLisp.Stream.streamp(stream) == :t do
      ExLisp.Condition.error(:type_error, datum: stream, expected_type: :stream)
    end

    ExLisp.Stream.write_byte(byte, stream)
  end

  def read_char_no_hang(
        stream \\ nil,
        eof_error_p \\ :t,
        eof_value \\ nil,
        recursive_p \\ nil
      ),
      do: ExLisp.Stream.read_char_no_hang(stream, eof_error_p, eof_value, recursive_p)

  def file_string_length(stream, string, opts \\ []),
    do: ExLisp.Stream.file_string_length(stream, string, opts)

  def stream_external_format(stream), do: ExLisp.Stream.stream_external_format(stream)

  def do_symbols(pkg \\ nil, fun \\ nil, result \\ nil),
    do: ExLisp.Package.do_symbols(pkg, fun, result)

  def do_external_symbols(pkg \\ nil, fun \\ nil, result \\ nil),
    do: ExLisp.Package.do_external_symbols(pkg, fun, result)

  def do_all_symbols(fun, result \\ nil), do: ExLisp.Package.do_all_symbols(fun, result)

  def with_package_iterator(packages, types, fun),
    do: ExLisp.Package.with_package_iterator(packages, types, fun)

  def find_all_symbols(name), do: ExLisp.Package.find_all_symbols(name)

  def package_iterator(packages \\ nil, types \\ [:internal, :external, :inherited]),
    do: ExLisp.Package.package_iterator(packages, types)

  def logical_pathname(path), do: ExLisp.Pathname.logical_pathname(path)
  def logical_pathname_p(path), do: ExLisp.Pathname.logical_pathname_p(path)

  def logical_pathname_translations(host),
    do: ExLisp.Pathname.logical_pathname_translations(host)

  def logical_pathname_translations(host, translations),
    do: ExLisp.Pathname.logical_pathname_translations(host, translations)

  def load_logical_pathname_translations(host),
    do: ExLisp.Pathname.load_logical_pathname_translations(host)

  def translate_logical_pathname(path),
    do: ExLisp.Pathname.translate_logical_pathname(path)

  def translate_pathname(source, from, to),
    do: ExLisp.Pathname.translate_pathname(source, from, to)

  def change_class(instance, class, initargs \\ []),
    do: ExLisp.CLOS.change_class(instance, class, initargs)

  def initialize_instance(instance, initargs \\ []),
    do: ExLisp.CLOS.initialize_instance(instance, initargs)

  def reinitialize_instance(instance, initargs \\ []),
    do: ExLisp.CLOS.reinitialize_instance(instance, initargs)

  def shared_initialize(instance, slots \\ :t, initargs \\ []),
    do: ExLisp.CLOS.shared_initialize(instance, slots, initargs)

  def make_instances_obsolete(class), do: ExLisp.CLOS.make_instances_obsolete(class)

  def update_instance_for_different_class(previous, instance),
    do: ExLisp.CLOS.update_instance_for_different_class(previous, instance)

  def update_instance_for_redefined_class(instance, added, discarded, plist),
    do: ExLisp.CLOS.update_instance_for_redefined_class(instance, added, discarded, plist)

  def make_load_form(object, environment \\ nil),
    do: ExLisp.CLOS.make_load_form(object, environment)

  def make_load_form_saving_slots(object, environment \\ nil, args \\ []),
    do: ExLisp.CLOS.make_load_form_saving_slots(object, environment, args)

  def find_method(generic, qualifiers \\ [], specializers \\ [], errorp \\ :t),
    do: ExLisp.CLOS.find_method(generic, qualifiers, specializers, errorp)

  def remove_method(generic, method), do: ExLisp.CLOS.remove_method(generic, method)
  def add_method(generic, method), do: ExLisp.CLOS.add_method(generic, method)
  def generic_function_methods(generic), do: ExLisp.CLOS.generic_function_methods(generic)
  def method_qualifiers(method), do: ExLisp.CLOS.method_qualifiers(method)
  def method_specializers(method), do: ExLisp.CLOS.method_specializers(method)
  def method_generic_function(method), do: ExLisp.CLOS.method_generic_function(method)
  def method_function(method), do: ExLisp.CLOS.method_function(method)
  def generic_function_name(generic), do: ExLisp.CLOS.generic_function_name(generic)

  def generic_function_lambda_list(generic),
    do: ExLisp.CLOS.generic_function_lambda_list(generic)

  def function_keywords(method), do: ExLisp.CLOS.function_keywords(method)
  def function_lambda_expression(fun), do: ExLisp.CLOS.function_lambda_expression(fun)
  def type_of(value), do: ExLisp.Env.type_of(value)
  def constantp(value, environment \\ nil), do: ExLisp.Env.constantp(value, environment)

  def compile_file_pathname(input_file, output_file \\ nil),
    do: ExLisp.Env.compile_file_pathname(input_file, output_file)

  def lisp_implementation_type, do: ExLisp.Env.lisp_implementation_type()
  def lisp_implementation_version, do: ExLisp.Env.lisp_implementation_version()
  def short_site_name, do: ExLisp.Env.short_site_name()
  def long_site_name, do: ExLisp.Env.long_site_name()
  def machine_type, do: ExLisp.Env.machine_type()
  def machine_version, do: ExLisp.Env.machine_version()
  def machine_instance, do: ExLisp.Env.machine_instance()
  def software_type, do: ExLisp.Env.software_type()
  def software_version, do: ExLisp.Env.software_version()
  def invoke_debugger(condition), do: ExLisp.Condition.invoke_debugger(condition)
  def trace(names \\ []), do: ExLisp.Development.trace(names)
  def untrace(names \\ []), do: ExLisp.Development.untrace(names)
  def step(form, args \\ []), do: ExLisp.Development.step(form, args)
  def disassemble(function), do: ExLisp.Development.disassemble(function)

  def read_delimited_list(char, stream \\ nil, recursive_p \\ nil) do
    ExLisp.Reader.read_delimited_list(char, stream, recursive_p)
  end

  def read_preserving_whitespace(
        stream \\ nil,
        eof_error_p \\ :t,
        eof_value \\ nil,
        recursive_p \\ nil
      ),
      do: ExLisp.Reader.read_preserving_whitespace(stream, eof_error_p, eof_value, recursive_p)

  def allocate_instance(class), do: ExLisp.CLOS.allocate_instance(class)

  def copy_structure({:struct, _name, tid} = structure) do
    clone = :ets.new(:lisp_struct, [:set, :public])

    :ets.tab2list(tid)
    |> Enum.each(fn {slot, _val} ->
      put_struct_slot(clone, slot, get_struct_slot(structure, slot))
    end)

    put_elem(structure, 2, clone)
  end

  def copy_structure({:instance, class, tid}) do
    clone = :ets.new(:lisp_instance, [:set, :public])
    :ets.tab2list(tid) |> Enum.each(&:ets.insert(clone, &1))
    {:instance, class, clone}
  end

  def copy_structure(other), do: other

  def compute_applicable_methods(generic, args),
    do: ExLisp.CLOS.compute_applicable_methods(generic, args)

  def float(number), do: float(number, 0.0)
  def float(%ExLisp.Ratio{numerator: n, denominator: d}, _prototype), do: n / d
  def float(number, _prototype), do: number * 1.0

  def hash_table_rehash_size({:hash_table, _, _}), do: 1.5
  def hash_table_rehash_threshold({:hash_table, _, _}), do: 1.0

  def hash_table_size({:hash_table, _, tid}) do
    case :ets.info(tid, :memory) do
      nil -> 0
      words -> max(:ets.info(tid, :size) || 0, words)
    end
  end

  def hash_table_size(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :hash_table)

  def hash_table_test({:hash_table, test, _}), do: normalize_hash_test(test)

  def hash_table_test(other),
    do: ExLisp.Condition.error(:type_error, datum: other, expected_type: :hash_table)

  def hash_table_iterator({:hash_table, _, tid}) do
    entries = local_hash_entries(tid)
    index = :atomics.new(1, [])

    fn ->
      position = :atomics.add_get(index, 1, 1) - 1

      case Enum.fetch(entries, position) do
        {:ok, {key, value}} -> [:_values_, [:t, key, value]]
        :error -> [:_values_, [nil]]
      end
    end
  end

  def random_state_p({:random_state, _}), do: :t
  def random_state_p(:":*random_state*:"), do: :t
  def random_state_p(_), do: nil

  def get_setf_expansion(place, _environment \\ nil) do
    case place do
      [name | args] ->
        case ExLisp.Env.get_setf_expander(name) do
          nil -> default_setf_expansion(name, args, place)
          expander -> invoke_setf_expander(expander, args, place)
        end

      _ ->
        store = gensym("G")
        [:_values_, [[], [], [store], [:setq, place, store], place]]
    end
  end

  defp invoke_setf_expander(expander, args, whole) do
    case ExLisp.Macro.invoke_macro(expander, args, whole) do
      [:_values_, values] -> [:_values_, values]
      [:_values_ | values] -> [:_values_, values]
      values -> [:_values_, values]
    end
  end

  defp default_setf_expansion(name, args, place) do
    store = gensym("G")
    temps = Enum.map(args, fn _ -> gensym("T") end)
    setter = [:funcall, [:function, [:setf, name]], store | temps]
    getter = if is_list(place), do: [name | temps], else: place

    [:_values_, [temps, args, [store], setter, getter]]
  end

  def break(message \\ "", args \\ []) do
    ExLisp.Condition.error(:simple_error, args: [format_control: message, format_arguments: args])
  end

  def dribble(path \\ nil) do
    case Process.get(:exlisp_dribble_file) do
      nil when is_binary(path) ->
        File.write!(path, "")
        Process.put(:exlisp_dribble_file, path)
        path

      nil ->
        nil

      previous ->
        Process.delete(:exlisp_dribble_file)
        previous
    end
  end

  def ed(_file \\ nil), do: nil

  def y_or_n_p(control \\ "Yes or no? ", args \\ []) do
    IO.write(apply_format(control, args) <> " [y/n] ")
    read_yes_no()
  end

  def yes_or_no_p(control \\ "Yes or no? ", args \\ []) do
    IO.write(apply_format(control, args) <> " [yes/no] ")
    read_yes_no()
  end

  defp read_yes_no do
    case IO.gets("") |> String.trim() |> String.downcase() do
      response when response in ["y", "yes"] -> :t
      _ -> nil
    end
  end

  defp apply_format(control, args) do
    case ExLisp.CLFormat.format(control, args) do
      output when is_binary(output) -> output
      _ -> to_string_val(control)
    end
  end

  def ensure_generic_function(name, lambda_list \\ [], options \\ []),
    do: ExLisp.CLOS.ensure_generic_function(name, lambda_list, options)

  def invalid_method_error(method, control \\ "", args \\ []),
    do:
      ExLisp.Condition.error(:invalid_method_error,
        method: method,
        format_control: control,
        format_arguments: args
      )

  def method_combination_error(control \\ "", args \\ []),
    do:
      ExLisp.Condition.error(:method_combination_error,
        format_control: control,
        format_arguments: args
      )

  def no_applicable_method(generic, args \\ []),
    do: ExLisp.Condition.error(:no_applicable_method, generic_function: generic, arguments: args)

  def no_next_method(method, args \\ []),
    do: ExLisp.Condition.error(:no_next_method, method: method, arguments: args)

  def slot_missing(class, object, slot, operation, new_value \\ nil),
    do:
      ExLisp.Condition.error(:slot_missing,
        class: class,
        object: object,
        slot: slot,
        operation: operation,
        new_value: new_value
      )

  def slot_unbound(class, instance, slot),
    do: ExLisp.Condition.error(:unbound_slot, class: class, instance: instance, name: slot)

  def unbound_slot_instance(condition),
    do: ExLisp.Condition.get_slot(condition, :instance)
end
