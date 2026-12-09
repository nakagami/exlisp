defmodule ExLisp.Evaluator do
  @moduledoc """
  Direct AST interpreter/evaluator for ExLisp.
  Evaluates Lisp AST expressions without compiling temporary BEAM modules,
  providing orders-of-magnitude faster execution for interactive and dynamic forms.
  """

  alias ExLisp.Builtins
  alias ExLisp.Env
  alias ExLisp.MutableCons

  @compound_dispatch_names [
    :+,
    :-,
    :*,
    :/,
    :"1+",
    :"1-",
    :<,
    :<=,
    :>,
    :>=,
    :=,
    :"/=",
    :car,
    :cdr,
    :cons,
    :not,
    :null,
    :eq,
    :eql,
    :equal,
    :aref,
    :svref,
    :funcall,
    :quote,
    :function,
    :progn,
    :prog1,
    :prog2,
    :if,
    :when,
    :unless,
    :cond,
    :case,
    :ecase,
    :ccase,
    :typecase,
    :etypecase,
    :ctypecase,
    :and,
    :or,
    :let,
    :"let*",
    :let_star,
    :setq,
    :setf,
    :psetq,
    :psetf,
    :incf,
    :decf,
    :push,
    :pushnew,
    :pop,
    :remf,
    :rotatef,
    :shiftf,
    :destructuring_bind,
    :"destructuring-bind",
    :defvar,
    :defparameter,
    :defconstant,
    :defun,
    :defmacro,
    :define_symbol_macro,
    :"define-symbol-macro",
    :lambda,
    :block,
    :return_from,
    :return,
    :loop,
    :dotimes,
    :dolist,
    :do,
    :"do*",
    :do_star,
    :prog,
    :"prog*",
    :prog_star,
    :tagbody,
    :go,
    :progv,
    :multiple_value_bind,
    :"multiple-value-bind",
    :multiple_value_prog1,
    :multiple_value_list,
    :nth_value,
    :multiple_value_call,
    :multiple_value_setq,
    :"multiple-value-setq",
    :flet,
    :labels,
    :macrolet,
    :symbol_macrolet,
    :with_accessors,
    :"with-accessors",
    :with_slots,
    :"with-slots",
    :do_symbols,
    :"do-symbols",
    :do_all_symbols,
    :"do-all-symbols",
    :catch,
    :throw,
    :unwind_protect,
    :"unwind-protect",
    :locally,
    :eval_when,
    :load_time_value,
    :"load-time-value",
    :ignore_errors,
    :"ignore-errors",
    :handler_bind,
    :"handler-bind",
    :handler_case,
    :"handler-case",
    :restart_bind,
    :"restart-bind",
    :restart_case,
    :"restart-case",
    :with_simple_restart,
    :"with-simple-restart",
    :define_condition,
    :"define-condition",
    :with_open_file,
    :"with-open-file",
    :defstruct,
    :defclass,
    :defgeneric,
    :defmethod,
    :call_next_method,
    :"call-next-method",
    :next_method_p,
    :"next-method-p",
    :check_type,
    :"check-type",
    :assert,
    :the,
    :deftype,
    :time,
    :in_package,
    :provide,
    :require,
    :defsystem,
    :eval
  ]
  @compound_dispatch_ops MapSet.new(
                           @compound_dispatch_names ++
                             Enum.map(@compound_dispatch_names, fn name ->
                               String.to_atom("_cl_#{name}_")
                             end) ++
                             [:_cl_1plus_, :_cl_1minus_]
                         )

  @doc """
  Evaluates an AST expression in the given lexical environment.
  """
  def eval(ast, env \\ %{})

  # Literals
  def eval({:lit, val}, _env), do: val
  def eval({:lit, _pos, val}, _env), do: val
  def eval({:atom, _pos, val}, _env), do: val
  def eval({:integer, _pos, val}, _env), do: val
  def eval({:float, _pos, val}, _env), do: val
  def eval({:string, _pos, val}, _env) when is_list(val), do: List.to_string(val)
  def eval({:string, _pos, val}, _env), do: to_string(val)

  def eval({:bin, _pos, [{:bin_element, _, {:string, _, chars}, _, _}]}, _env),
    do: to_string(chars)

  def eval({:char, _pos, code}, _env), do: ExLisp.Character.new(code)
  def eval({nil, _pos}, _env), do: nil

  def eval(val, _env) when is_integer(val) or is_float(val) or is_binary(val), do: val
  def eval(%ExLisp.Ratio{} = val, _env), do: val
  def eval(%ExLisp.Character{} = val, _env), do: val
  def eval({:reader_macro, _pos, inner}, env), do: eval(inner, env)
  def eval({:reader_object, _id, inner}, env), do: eval(inner, env)

  def eval({:keyword, _pos, kw}, _env),
    do: ExLisp.Package.remember_symbol_package(kw, "KEYWORD")

  def eval(nil, _env), do: nil
  def eval(:t, _env), do: :t
  def eval(:T, _env), do: :t
  def eval([], _env), do: nil
  def eval({:list, _pos, []}, _env), do: nil

  # Quoted forms
  def eval({:quoted, _pos, elements}, env) when is_list(elements) do
    Enum.map(elements, fn el ->
      eval(el, env) |> Builtins.unwrap_mv_primary()
    end)
  end

  def eval({:quoted, _pos, element}, _env) do
    eval_quote_node(element)
  end

  def eval({:vector, _pos, _elements} = node, _env) do
    eval_quote_node(node)
  end

  def eval({:dotted_list, _pos, elements, tail}, env) do
    eval({:list, 1, [{:id, 1, ["list*"]} | elements ++ [tail]]}, env)
  end

  # Backquote
  def eval({:backquote, _pos, inner}, env) do
    expanded = ExLisp.Macro.expand_backquote(inner)
    eval(expanded, env)
  end

  def eval({:comma, _pos, inner}, env), do: eval(inner, env)
  def eval({:comma_at, _pos, inner}, env), do: eval(inner, env)

  # Identifier / Variable lookup
  def eval({:id, _pos, parts} = id_node, env) when is_list(parts) do
    sym_name = LispBeam.extract_symbol_name(id_node)
    eval_symbol(sym_name, env)
  end

  def eval({:id, _pos, name}, env) when is_binary(name) do
    sym_name = LispBeam.extract_symbol_name(name)
    eval_symbol(sym_name, env)
  end

  def eval(sym, env) when is_atom(sym) do
    eval_symbol(sym, env)
  end

  # Function call or special form: `(op ...)`
  def eval({:list, _pos, [op_node | args]} = full_form, env) do
    eval_compound(op_node, args, full_form, env)
  end

  # Fallback
  def eval(other, _env), do: other

  # --- Symbol evaluation ---

  defp handler_case_param_specs(params_node) do
    params =
      case params_node do
        {:list, _, values} -> values
        values when is_list(values) -> values
        _ -> []
      end

    {required, aux, _mode} =
      Enum.reduce(params, {[], [], :required}, fn node, {required, aux, mode} ->
        symbol = LispBeam.extract_symbol_name(node)

        cond do
          symbol in [:"&aux", :aux] ->
            {required, aux, :aux}

          mode == :aux ->
            case node do
              {:list, _, [var_node, init_node]} ->
                {required, aux ++ [{LispBeam.extract_symbol_name(var_node), init_node}], mode}

              _ ->
                {required, aux ++ [{symbol, {:lit, nil}}], mode}
            end

          true ->
            {required ++ [symbol], aux, mode}
        end
      end)

    {required, aux}
  end

  defp bind_required_params(env, vars, vals) do
    Enum.zip(vars, vals)
    |> Enum.reduce(env, fn {var, val}, acc -> bind_lexical(acc, var, val) end)
  end

  defp eval_symbol(sym, env) when is_atom(sym) do
    value =
      case env do
        %{^sym => binding} ->
          case binding do
            {:box, ref} ->
              case :erlang.get(ref) do
                :undefined -> Env.get_var_normalized(sym)
                val -> val
              end

            {:box, ref, default_val} ->
              case :erlang.get(ref) do
                :undefined -> default_val
                val -> val
              end

            {:mutated, v_name} ->
              case :erlang.get(v_name) do
                :undefined -> Env.get_var_normalized(sym)
                val -> val
              end

            val ->
              val
          end

        %{{:symbol_macro, ^sym} => expansion} ->
          eval(expansion, env)

        _ ->
          if sym in [nil, :t, :T] do
            if sym == nil, do: nil, else: :t
          else
            case Env.get_symbol_macro_normalized(sym) do
              :__not_found__ ->
                cond do
                  keyword_symbol?(sym) ->
                    sym

                  true ->
                    case :erlang.get(sym) do
                      :undefined ->
                        Env.get_var_normalized(sym)

                      val ->
                        val
                    end
                end

              expansion ->
                eval(expansion, env)
            end
          end
      end

    case value do
      value when is_list(value) ->
        value
        |> ExLisp.MutableCons.resolve_cell()
        |> ExLisp.MutableString.resolve()

      value when is_binary(value) ->
        ExLisp.MutableString.resolve(value)

      value ->
        value
    end
  end

  defp keyword_symbol?(sym) when is_atom(sym) do
    case :erlang.atom_to_binary(sym, :utf8) do
      <<?:, _::binary>> -> true
      _ -> false
    end
  end

  # --- Compound form evaluation ---

  defp eval_compound(op_node, args, full_form, env) do
    op = cached_operator(op_node) |> normalize_qualified_op()

    case direct_global_fun(op, env) do
      {:ok, fun} -> eval_known_call(op, fun, args, env)
      :error -> eval_compound_dispatched(op, op_node, args, full_form, env)
    end
  end

  defp cached_operator(op_node) do
    cache_key = {:"$exlisp_operator$", op_node}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        op = LispBeam.extract_op_name(op_node)
        Process.put(cache_key, op)
        op

      op ->
        op
    end
  end

  defp eval_compound_dispatched(op, op_node, args, full_form, env) do
    case op do
      # Direct fast paths for builtins (when not shadowed by flet/labels)
      op when op in [:+, :"_cl_+_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.add_two(a, b)

          [a_node] ->
            eval(a_node, env) |> Builtins.unwrap_mv_primary()

          [] ->
            0

          [a_node, b_node, c_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.add_two(Builtins.add_two(a, b), c)

          _ ->
            Enum.reduce(args, 0, fn node, acc ->
              Builtins.add_two(acc, eval(node, env) |> Builtins.unwrap_mv_primary())
            end)
        end

      op when op in [:-, :"_cl_-_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.sub_two(a, b)

          [a_node] ->
            Builtins.negate_num(eval(a_node, env) |> Builtins.unwrap_mv_primary())

          [a_node, b_node, c_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.sub_two(Builtins.sub_two(a, b), c)

          [a_node | rest] ->
            init = eval(a_node, env) |> Builtins.unwrap_mv_primary()

            Enum.reduce(rest, init, fn node, acc ->
              Builtins.sub_two(acc, eval(node, env) |> Builtins.unwrap_mv_primary())
            end)

          [] ->
            ExLisp.Condition.error(:program_error, "- requires at least 1 argument")
        end

      op when op in [:*, :"_cl_*_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.mul_two(a, b)

          [a_node] ->
            eval(a_node, env) |> Builtins.unwrap_mv_primary()

          [] ->
            1

          [a_node, b_node, c_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.mul_two(Builtins.mul_two(a, b), c)

          _ ->
            Enum.reduce(args, 1, fn node, acc ->
              Builtins.mul_two(acc, eval(node, env) |> Builtins.unwrap_mv_primary())
            end)
        end

      op when op in [:/, :"_cl_/_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.divide_two(a, b)

          [a_node] ->
            Builtins.divide_two(1, eval(a_node, env) |> Builtins.unwrap_mv_primary())

          [a_node, b_node, c_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
            c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.divide_two(Builtins.divide_two(a, b), c)

          [a_node | rest] ->
            init = eval(a_node, env) |> Builtins.unwrap_mv_primary()

            Enum.reduce(rest, init, fn node, acc ->
              Builtins.divide_two(acc, eval(node, env) |> Builtins.unwrap_mv_primary())
            end)

          [] ->
            ExLisp.Condition.error(:program_error, "/ requires at least 1 argument")
        end

      op when op in [:"1+", :"1+", :_cl_1plus_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            if is_integer(a), do: a + 1, else: Builtins.add_two(a, 1)

          _ ->
            ExLisp.Condition.error(:program_error, "1+ requires one argument")
        end

      op when op in [:"1-", :"1_", :_cl_1minus_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            if is_integer(a), do: a - 1, else: Builtins.sub_two(a, 1)

          _ ->
            ExLisp.Condition.error(:program_error, "1- requires one argument")
        end

      op when op in [:<, :"_cl_<_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a < b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:<, [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:<=, :"_cl_<=_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a <= b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:<=, [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:>, :"_cl_>_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a > b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:>, [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:>=, :"_cl_>=_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a >= b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:>=, [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:=, :"_cl_=_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a == b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:=, [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:"/=", :"_cl_/=_"] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
            b = eval(b_node, env) |> Builtins.unwrap_mv_primary()

            if is_number(a) and is_number(b),
              do: if(a != b, do: :t, else: nil),
              else: Builtins.dispatch_builtin(:"/=", [a, b])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:car, :_cl_car_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node] -> Builtins.car(eval(a_node, env) |> Builtins.unwrap_mv_primary())
          _ -> eval_call(op, args, env)
        end

      op when op in [:cdr, :_cl_cdr_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node] -> Builtins.cdr(eval(a_node, env) |> Builtins.unwrap_mv_primary())
          _ -> eval_call(op, args, env)
        end

      op when op in [:cons, :_cl_cons_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            Builtins.cons(
              eval(a_node, env) |> Builtins.unwrap_mv_primary(),
              eval(b_node, env) |> Builtins.unwrap_mv_primary()
            )

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:not, :_cl_not_, :null, :_cl_null_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node] -> Builtins.not_fn(eval(a_node, env) |> Builtins.unwrap_mv_primary())
          _ -> eval_call(op, args, env)
        end

      op when op in [:eq, :_cl_eq_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            Builtins.eq(
              eval(a_node, env) |> Builtins.unwrap_mv_primary(),
              eval(b_node, env) |> Builtins.unwrap_mv_primary()
            )

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:eql, :_cl_eql_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            Builtins.eql(
              eval(a_node, env) |> Builtins.unwrap_mv_primary(),
              eval(b_node, env) |> Builtins.unwrap_mv_primary()
            )

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:equal, :_cl_equal_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [a_node, b_node] ->
            Builtins.equal(
              eval(a_node, env) |> Builtins.unwrap_mv_primary(),
              eval(b_node, env) |> Builtins.unwrap_mv_primary()
            )

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:aref, :_cl_aref_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [arr_node, idx_node] ->
            arr = eval(arr_node, env) |> Builtins.unwrap_mv_primary()
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.aref([arr, idx])

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:svref, :_cl_svref_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [vec_node, idx_node] ->
            vec = eval(vec_node, env) |> Builtins.unwrap_mv_primary()
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            Builtins.svref(vec, idx)

          _ ->
            eval_call(op, args, env)
        end

      op when op in [:funcall, :_cl_funcall_] and not is_map_key(env, {:fun, op}) ->
        case args do
          [fn_node | arg_nodes] ->
            fun = eval(fn_node, env) |> Builtins.unwrap_mv_primary()
            eval_args = Enum.map(arg_nodes, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
            Builtins.invoke_fn(fun, eval_args)

          _ ->
            eval_call(op, args, env)
        end

      # Special operators & special forms
      op when op in [:quote, :_cl_quote_] ->
        case args do
          [quoted_node] -> eval_quote_node(quoted_node)
          _ -> special_form_program_error(:quote)
        end

      op when op in [:function, :_cl_function_] ->
        eval_function(args, env)

      op when op in [:progn, :_cl_progn_] ->
        eval_progn(args, env)

      op when op in [:prog1, :_cl_prog1_] ->
        case args do
          [first | rest] ->
            res = eval(first, env) |> Builtins.unwrap_mv_primary()
            eval_progn(rest, env)
            res

          [] ->
            special_form_program_error(:prog1)
        end

      op when op in [:prog2, :_cl_prog2_] ->
        case args do
          [first, second | rest] ->
            eval(first, env)
            res = eval(second, env) |> Builtins.unwrap_mv_primary()
            eval_progn(rest, env)
            res

          _ ->
            special_form_program_error(:prog2)
        end

      op when op in [:if, :_cl_if_] ->
        case args do
          [test_node, then_node] ->
            test_val = eval(test_node, env) |> Builtins.unwrap_mv_primary()

            if Builtins.truthy?(test_val) do
              eval(then_node, env)
            else
              nil
            end

          [test_node, then_node, else_node] ->
            test_val = eval(test_node, env) |> Builtins.unwrap_mv_primary()

            if Builtins.truthy?(test_val) do
              eval(then_node, env)
            else
              eval(else_node, env)
            end

          _ ->
            special_form_program_error(:if)
        end

      op when op in [:when, :_cl_when_] ->
        case args do
          [test_node | body] ->
            test_val = eval(test_node, env) |> Builtins.unwrap_mv_primary()
            if Builtins.truthy?(test_val), do: eval_progn(body, env), else: nil

          _ ->
            special_form_program_error(:when)
        end

      op when op in [:unless, :_cl_unless_] ->
        case args do
          [test_node | body] ->
            test_val = eval(test_node, env) |> Builtins.unwrap_mv_primary()
            unless Builtins.truthy?(test_val), do: eval_progn(body, env), else: nil

          _ ->
            special_form_program_error(:unless)
        end

      op when op in [:cond, :_cl_cond_] ->
        eval_cond(args, env)

      op when op in [:case, :_cl_case_] ->
        if args == [],
          do: special_form_program_error(:case),
          else: eval_case(args, false, env)

      op when op in [:ecase, :_cl_ecase_, :ccase, :_cl_ccase_] ->
        if args == [],
          do: special_form_program_error(:ecase),
          else: eval_case(args, true, env)

      op when op in [:typecase, :_cl_typecase_] ->
        if args == [],
          do: special_form_program_error(:typecase),
          else: eval_typecase(args, false, env)

      op when op in [:etypecase, :_cl_etypecase_, :ctypecase, :_cl_ctypecase_] ->
        if args == [],
          do: special_form_program_error(:etypecase),
          else: eval_typecase(args, true, env)

      op when op in [:and, :_cl_and_] ->
        eval_and(args, env)

      op when op in [:or, :_cl_or_] ->
        eval_or(args, env)

      op when op in [:let, :_cl_let_] ->
        validate_bindings_form!(:let, args)
        eval_let(args, env)

      op when op in [:"let*", :_cl_let_star_, :let_star] ->
        validate_bindings_form!(:"let*", args)
        eval_let_star(args, env)

      op when op in [:setq, :_cl_setq_] ->
        validate_pair_form!(:setq, args)
        eval_setq(args, env)

      op when op in [:setf, :_cl_setf_] ->
        validate_pair_form!(:setf, args)
        eval_setf(args, env)

      op when op in [:psetq, :_cl_psetq_] ->
        validate_pair_form!(:psetq, args)
        eval_psetq(args, env)

      op when op in [:psetf, :_cl_psetf_] ->
        validate_pair_form!(:psetf, args)
        eval_psetf(args, env)

      op when op in [:incf, :_cl_incf_] ->
        eval_incf(args, env)

      op when op in [:decf, :_cl_decf_] ->
        eval_decf(args, env)

      op when op in [:push, :_cl_push_] ->
        eval_push(args, env)

      op when op in [:pushnew, :_cl_pushnew_] ->
        validate_pushnew_form!(args)
        eval_pushnew(args, env)

      op when op in [:pop, :_cl_pop_] ->
        eval_pop(args, env)

      op when op in [:remf, :_cl_remf_] ->
        eval_remf(args, env)

      op when op in [:rotatef, :_cl_rotatef_] ->
        eval_rotatef(args, env)

      op when op in [:shiftf, :_cl_shiftf_] ->
        eval_shiftf(args, env)

      op when op in [:destructuring_bind, :"destructuring-bind", :_cl_destructuring_bind_] ->
        if length(args) >= 2,
          do: eval_destructuring_bind(args, env),
          else: special_form_program_error(:"destructuring-bind")

      op when op in [:defvar, :_cl_defvar_] ->
        case args do
          [var_node | rest] ->
            var_sym = LispBeam.extract_symbol_name(var_node)

            {val_node, doc_str} =
              case rest do
                [val, doc | _] -> {val, extract_docstring(doc)}
                [val] -> {val, nil}
                [] -> {nil, nil}
              end

            if doc_str, do: Builtins.set_documentation(var_sym, :variable, doc_str)
            Env.proclaim_special(var_sym)

            if not Env.has_var?(var_sym) and val_node != nil do
              val = eval(val_node, env) |> Builtins.unwrap_mv_primary()
              Env.put_var(var_sym, val)
            else
              Env.put_var_if_unbound(var_sym, :unbound)
            end

            var_sym

          _ ->
            special_form_program_error(:defvar)
        end

      op when op in [:defparameter, :_cl_defparameter_, :defconstant, :_cl_defconstant_] ->
        case args do
          [var_node, val_node | rest] ->
            var_sym = LispBeam.extract_symbol_name(var_node)

            doc_str =
              case rest do
                [doc | _] -> extract_docstring(doc)
                _ -> nil
              end

            if doc_str, do: Builtins.set_documentation(var_sym, :variable, doc_str)
            val = eval(val_node, env) |> Builtins.unwrap_mv_primary()

            if op in [:defconstant, :_cl_defconstant_] do
              Env.put_constant(var_sym, val)
            else
              Env.put_var(var_sym, val)
            end

            if op in [:defparameter, :_cl_defparameter_], do: Env.proclaim_special(var_sym)
            var_sym

          _ ->
            nil
        end

      op when op in [:defun, :_cl_defun_] ->
        case args do
          [name_node, params_node | body_nodes] ->
            fun_sym = LispBeam.extract_symbol_name(name_node)

            {doc_str, effective_body} =
              case body_nodes do
                [doc | rest] when rest != [] ->
                  case extract_docstring(doc) do
                    str when is_binary(str) -> {str, rest}
                    _ -> {nil, body_nodes}
                  end

                _ ->
                  {nil, body_nodes}
              end

            if doc_str, do: Builtins.set_documentation(fun_sym, :function, doc_str)
            closure = create_closure(params_node, effective_body, env, fun_sym)
            Env.put_fun(fun_sym, closure)

            defun_name_node =
              case name_node do
                {:id, _, _} -> name_node
                _ -> {:id, 1, [Atom.to_string(fun_sym)]}
              end

            Env.put_fun_ast(
              fun_sym,
              {:list, 1, [{:id, 1, ["defun"]}, defun_name_node, params_node | effective_body]}
            )

            fun_sym

          _ ->
            special_form_program_error(:defun)
        end

      op when op in [:defmacro, :_cl_defmacro_] ->
        case args do
          [name_node, params_node | body_nodes] ->
            macro_sym = LispBeam.extract_symbol_name(name_node)
            lambda_ast = ExLisp.Macro.build_macro_lambda(params_node, body_nodes)
            macro_fun = eval(lambda_ast, env)
            Env.put_macro(macro_sym, macro_fun)
            macro_sym

          _ ->
            nil
        end

      op when op in [:define_symbol_macro, :_cl_define_symbol_macro_, :"define-symbol-macro"] ->
        case args do
          [name_node, expansion] ->
            symbol = LispBeam.extract_symbol_name(name_node)
            Env.put_symbol_macro(symbol, expansion)

          _ ->
            nil
        end

      op
      when op in [
             :define_compiler_macro,
             :_cl_define_compiler_macro_,
             :"define-compiler-macro"
           ] ->
        case args do
          [name_node, params_node | body_nodes] ->
            name = LispBeam.extract_symbol_name(name_node)
            lambda_ast = ExLisp.Macro.build_macro_lambda(params_node, body_nodes)
            Env.put_compiler_macro(name, eval(lambda_ast, env))

          _ ->
            nil
        end

      op when op in [:lambda, :_cl_lambda_] ->
        case args do
          [params_node | body_nodes] ->
            create_closure(params_node, body_nodes, env, nil)

          _ ->
            nil
        end

      op when op in [:block, :_cl_block_] ->
        case args do
          [name_node | body_nodes] ->
            block_name = LispBeam.extract_symbol_name(name_node)
            tag = {:block, block_name, make_ref()}
            new_env = Map.put(env, {:block, block_name}, tag)

            try do
              eval_progn(body_nodes, new_env)
            catch
              {:block_return, ^tag, val} -> val
            end

          _ ->
            special_form_program_error(:block)
        end

      op when op in [:return_from, :_cl_return_from_] ->
        case args do
          [name_node] ->
            block_name = LispBeam.extract_symbol_name(name_node)

            case Map.get(env, {:block, block_name}) do
              nil -> throw({:lisp_return, block_name, nil})
              tag -> throw({:block_return, tag, nil})
            end

          [name_node, val_node] ->
            block_name = LispBeam.extract_symbol_name(name_node)

            case Map.get(env, {:block, block_name}) do
              nil ->
                throw({:lisp_return, block_name, eval(val_node, env)})

              tag ->
                throw({:block_return, tag, eval(val_node, env)})
            end

          _ ->
            special_form_program_error(:return_from)
        end

      op when op in [:return, :_cl_return_] ->
        case Map.get(env, {:block, nil}) do
          nil ->
            val =
              case args do
                [] -> nil
                [single] -> eval(single, env)
                _ -> eval_progn(args, env)
              end

            throw({:lisp_return, nil, val})

          tag ->
            val =
              case args do
                [] -> nil
                [single] -> eval(single, env)
                _ -> eval_progn(args, env)
              end

            throw({:block_return, tag, val})
        end

      op when op in [:loop, :_cl_loop_] ->
        eval_loop(args, env)

      op when op in [:dotimes, :_cl_dotimes_] ->
        validate_iteration_form!(:dotimes, args)
        eval_dotimes(args, env)

      op when op in [:dolist, :_cl_dolist_] ->
        validate_iteration_form!(:dolist, args)
        eval_dolist(args, env)

      op when op in [:do, :_cl_do_] ->
        expanded = LispBeam.expand_do(args)
        eval(expanded, env)

      op when op in [:"do*", :_cl_do_star_, :do_star] ->
        expanded = LispBeam.expand_do_star(args)
        eval(expanded, env)

      op when op in [:prog, :_cl_prog_] ->
        case args do
          [bindings | body] ->
            tag = {:block, nil, make_ref()}
            block_env = Map.put(env, {:block, nil}, tag)
            {decls, tagbody_body} = LispBeam.split_declarations(body)

            try do
              eval_let(
                [bindings | decls ++ [{:list, 1, [{:id, 1, ["tagbody"]} | tagbody_body]}]],
                block_env
              )

              nil
            catch
              {:block_return, ^tag, val} -> val
            end

          _ ->
            nil
        end

      op when op in [:"prog*", :_cl_prog_star_, :prog_star] ->
        case args do
          [bindings | body] ->
            tag = {:block, nil, make_ref()}
            block_env = Map.put(env, {:block, nil}, tag)
            {decls, tagbody_body} = LispBeam.split_declarations(body)

            try do
              eval_let_star(
                [bindings | decls ++ [{:list, 1, [{:id, 1, ["tagbody"]} | tagbody_body]}]],
                block_env
              )

              nil
            catch
              {:block_return, ^tag, val} -> val
            end

          _ ->
            nil
        end

      op when op in [:tagbody, :_cl_tagbody_] ->
        eval_tagbody(args, env)

      op when op in [:go, :_cl_go_] ->
        case args do
          [tag_node | _] ->
            tag = LispBeam.extract_symbol_name(tag_node)
            tagbody_id = Map.get(env, {:tag, tag})
            throw({:lisp_go, tagbody_id, tag})

          _ ->
            nil
        end

      op when op in [:progv, :_cl_progv_] ->
        case args do
          [syms_node, vals_node | body_nodes] ->
            syms = eval(syms_node, env) |> Builtins.unwrap_mv_primary()
            vals = eval(vals_node, env) |> Builtins.unwrap_mv_primary()
            syms_list = if syms in [nil, []], do: [], else: List.wrap(syms)
            vals_list = if vals in [nil, []], do: [], else: List.wrap(vals)

            norm_syms =
              Enum.map(syms_list, &Builtins.unwrap_mv_primary/1)
              |> Enum.map(&LispBeam.extract_symbol_name/1)

            norm_vals = Enum.map(vals_list, &Builtins.unwrap_mv_primary/1)

            ExLisp.Env.progv(norm_syms, norm_vals, fn ->
              eval_progn(body_nodes, env)
            end)

          _ ->
            nil
        end

      op when op in [:multiple_value_bind, :_cl_multiple_value_bind_, :"multiple-value-bind"] ->
        case args do
          [vars_node, val_form | body_nodes] ->
            {decls, actual_body} = LispBeam.split_declarations(body_nodes)
            specials = LispBeam.extract_special_vars(decls)
            var_names = LispBeam.extract_param_names(vars_node)
            mv_res = eval(rewrite_mv_form(val_form), env)
            vals_list = extract_values(mv_res)

            padded_vals =
              vals_list ++ List.duplicate(nil, max(0, length(var_names) - length(vals_list)))

            paired = Enum.zip(var_names, padded_vals)

            {special_pairs, lexical_pairs} =
              Enum.split_with(paired, fn {var, _} -> var in specials end)

            new_env =
              Enum.reduce(lexical_pairs, env, fn {var, val}, acc ->
                ref = make_ref()
                :erlang.put(ref, val)
                Map.put(acc, var, {:box, ref})
              end)
              |> Map.drop(specials)

            if special_pairs != [] do
              Env.with_special_bindings(special_pairs, fn ->
                eval_progn(actual_body, new_env)
              end)
            else
              eval_progn(actual_body, new_env)
            end

          _ ->
            nil
        end

      op when op in [:multiple_value_prog1, :_cl_multiple_value_prog1_] ->
        case args do
          [first_node | rest_nodes] ->
            res = eval(first_node, env)
            eval_progn(rest_nodes, env)
            res

          _ ->
            nil
        end

      op when op in [:multiple_value_list, :_cl_multiple_value_list_] ->
        case args do
          [form | _] ->
            res = eval(rewrite_mv_form(form), env)
            extract_values(res)

          _ ->
            []
        end

      op when op in [:nth_value, :_cl_nth_value_] ->
        case args do
          [n_node, form | _] ->
            n = eval(n_node, env) |> Builtins.unwrap_mv_primary()
            res = eval(rewrite_mv_form(form), env)
            Enum.at(extract_values(res), n, nil)

          _ ->
            nil
        end

      op when op in [:multiple_value_call, :_cl_multiple_value_call_] ->
        case args do
          [fn_node | form_nodes] ->
            fun = eval(fn_node, env)

            all_args =
              Enum.flat_map(form_nodes, fn f -> extract_values(eval(rewrite_mv_form(f), env)) end)

            Builtins.invoke_fn(fun, all_args)

          _ ->
            nil
        end

      op when op in [:multiple_value_setq, :_cl_multiple_value_setq_, :"multiple-value-setq"] ->
        case args do
          [vars_node, form] ->
            place_nodes =
              case vars_node do
                {:list, _, nodes} -> nodes
                {:quoted, _, nodes} -> nodes
                nodes when is_list(nodes) -> nodes
                _ -> []
              end

            setters =
              Enum.map(place_nodes, fn place ->
                {_getter, setter} = get_setf_expansion(place, env)
                setter
              end)

            mv_res = eval(rewrite_mv_form(form), env)
            vals_list = extract_values(mv_res)

            padded =
              vals_list ++ List.duplicate(nil, max(0, length(setters) - length(vals_list)))

            setters
            |> Enum.zip(padded)
            |> Enum.each(fn {setter, val} ->
              invoke_setf_setter(setter, val, Builtins.unwrap_mv_primary(val))
            end)

            List.first(vals_list)

          _ ->
            special_form_program_error(:"multiple-value-setq")
        end

      op when op in [:flet, :_cl_flet_] ->
        eval_flet(args, env)

      op when op in [:labels, :_cl_labels_] ->
        eval_labels(args, env)

      op when op in [:macrolet, :_cl_macrolet_] ->
        eval_macrolet(args, env)

      op when op in [:symbol_macrolet, :_cl_symbol_macrolet_] ->
        eval_symbol_macrolet(args, env)

      op when op in [:with_accessors, :_cl_with_accessors_, :"with-accessors"] ->
        eval_with_accessors(args, env)

      op when op in [:with_slots, :_cl_with_slots_, :"with-slots"] ->
        eval_with_slots(args, env)

      op
      when op in [
             :with_hash_table_iterator,
             :_cl_with_hash_table_iterator_,
             :"with-hash-table-iterator"
           ] ->
        eval_with_hash_table_iterator(args, env)

      op
      when op in [
             :with_package_iterator,
             :_cl_with_package_iterator_,
             :"with-package-iterator"
           ] ->
        eval_with_package_iterator(args, env)

      op when op in [:do_symbols, :_cl_do_symbols_, :"do-symbols"] ->
        eval_do_symbols(args, :present, env)

      op
      when op in [
             :do_external_symbols,
             :_cl_do_external_symbols_,
             :"do-external-symbols"
           ] ->
        eval_do_symbols(args, :external, env)

      op when op in [:do_all_symbols, :_cl_do_all_symbols_, :"do-all-symbols"] ->
        eval_do_all_symbols(args, env)

      op when op in [:catch, :_cl_catch_] ->
        case args do
          [tag_node | body] ->
            tag_val = eval(tag_node, env) |> Builtins.unwrap_mv_primary()
            active_tags = Process.get(:exlisp_active_catch_tags, [])
            Process.put(:exlisp_active_catch_tags, [tag_val | active_tags])

            try do
              eval_progn(body, env)
            catch
              {:lisp_throw, thrown_tag, val} ->
                if catch_tag_equal?(thrown_tag, tag_val) do
                  val
                else
                  throw({:lisp_throw, thrown_tag, val})
                end
            after
              Process.put(:exlisp_active_catch_tags, active_tags)
            end

          _ ->
            special_form_program_error(:catch)
        end

      op when op in [:throw, :_cl_throw_] ->
        tag_val =
          case args do
            [tag_node | _] -> eval(tag_node, env) |> Builtins.unwrap_mv_primary()
            _ -> nil
          end

        val =
          case args do
            [_, val_node | _] -> eval(val_node, env)
            _ -> nil
          end

        active_tags = Process.get(:exlisp_active_catch_tags, [])

        if Enum.any?(active_tags, &catch_tag_equal?(tag_val, &1)) do
          throw({:lisp_throw, tag_val, val})
        else
          ExLisp.Condition.make_condition(:control_error,
            format_control: "Attempt to throw to non-existent tag: ~S",
            format_arguments: [tag_val]
          )
          |> ExLisp.Condition.error()
        end

      op when op in [:unwind_protect, :_cl_unwind_protect_, :"unwind-protect"] ->
        case args do
          [protected_node | cleanup_nodes] ->
            try do
              eval(protected_node, env)
            after
              eval_progn(cleanup_nodes, env)
            end

          _ ->
            special_form_program_error(:"unwind-protect")
        end

      op when op in [:locally, :_cl_locally_] ->
        {decls, body_nodes} = LispBeam.split_declarations(args)
        specials = LispBeam.extract_special_vars(decls)
        new_env = Enum.reduce(specials, env, fn var, acc -> Map.delete(acc, var) end)
        eval_progn(body_nodes, new_env)

      op when op in [:eval_when, :_cl_eval_when_] ->
        case args do
          [situations | body] ->
            if eval_when_executes?(situations) do
              eval_progn(body, env)
            else
              nil
            end

          _ ->
            nil
        end

      op when op in [:load_time_value, :_cl_load_time_value_, :"load-time-value"] ->
        case args do
          [form] -> eval(form, env)
          [form, _read_only_p] -> eval(form, env)
          _ -> special_form_program_error(:"load-time-value")
        end

      op when op in [:ignore_errors, :_cl_ignore_errors_, :"ignore-errors"] ->
        ExLisp.Condition.run_handler_case(
          fn -> eval_progn(args, env) end,
          [{:error, fn condition -> [:_values_, [nil, condition]] end}]
        )

      op when op in [:handler_bind, :_cl_handler_bind_, :"handler-bind"] ->
        eval_handler_bind(args, env)

      op when op in [:handler_case, :_cl_handler_case_, :"handler-case"] ->
        eval_handler_case(args, env)

      op when op in [:restart_bind, :_cl_restart_bind_, :"restart-bind"] ->
        eval_restart_bind(args, env)

      op when op in [:restart_case, :_cl_restart_case_, :"restart-case"] ->
        eval_restart_case(args, env)

      op when op in [:with_simple_restart, :_cl_with_simple_restart_, :"with-simple-restart"] ->
        expanded = LispBeam.expand_with_simple_restart(args)
        eval(expanded, env)

      op when op in [:define_condition, :_cl_define_condition_, :"define-condition"] ->
        eval_define_condition(args, env)

      op when op in [:with_open_file, :_cl_with_open_file_, :"with-open-file"] ->
        eval_with_open_file(args, env)

      op when op in [:with_open_stream, :_cl_with_open_stream_, :"with-open-stream"] ->
        eval_with_open_stream(args, env)

      op
      when op in [
             :with_input_from_string,
             :_cl_with_input_from_string_,
             :"with-input-from-string"
           ] ->
        eval_with_input_from_string(args, env)

      op
      when op in [:with_output_to_string, :_cl_with_output_to_string_, :"with-output-to-string"] ->
        eval_with_output_to_string(args, env)

      op
      when op in [
             :"uiop:with-temporary-file",
             :"uiop.with-temporary-file",
             :"uiop:with_temporary_file",
             :"uiop.with_temporary_file"
           ] ->
        eval_with_temporary_file(args, env)

      op
      when op in [
             :with_mutex,
             :_cl_with_mutex_,
             :"with-mutex",
             :"sb-thread:with-mutex",
             :"sb-thread.with-mutex",
             :"sb-thread:with_mutex",
             :"sb-thread.with_mutex",
             :"sb_thread:with_mutex",
             :"sb_thread.with_mutex",
             :_sb_thread_with_mutex_
           ] ->
        eval_with_mutex(args, env)

      op when op in [:defstruct, :_cl_defstruct_] ->
        eval_defstruct(args, env)

      op when op in [:defclass, :_cl_defclass_] ->
        eval_defclass(args, env)

      op when op in [:defgeneric, :_cl_defgeneric_] ->
        eval_defgeneric(args, env)

      op when op in [:defmethod, :_cl_defmethod_] ->
        eval_defmethod(args, env)

      op when op in [:call_next_method, :_cl_call_next_method_, :"call-next-method"] ->
        case args do
          [] ->
            ExLisp.CLOS.call_next_method()

          _ ->
            eval_args = Enum.map(args, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
            ExLisp.CLOS.call_next_method(eval_args)
        end

      op when op in [:next_method_p, :_cl_next_method_p_, :"next-method-p"] ->
        ExLisp.CLOS.next_method_p()

      op when op in [:check_type, :_cl_check_type_, :"check-type"] ->
        case args do
          [place_node, typespec_node | _] ->
            val = eval(place_node, env) |> Builtins.unwrap_mv_primary()
            typespec = eval_quote_node(typespec_node)

            unless Builtins.truthy?(ExLisp.Type.typep(val, typespec)) do
              condition =
                ExLisp.Condition.make_condition(:type_error,
                  datum: val,
                  expected_type: typespec
                )

              {_getter, setter} = get_setf_expansion(place_node, env)
              tag = make_ref()

              restart = %{
                name: :store_value,
                fun: fn new_value ->
                  setter.(new_value)
                  throw({:store_value_invoked, tag})
                end,
                report: "Supply a new value for #{inspect(place_node)}",
                test: nil
              }

              try do
                ExLisp.Condition.push_restarts([restart], fn ->
                  ExLisp.Condition.error(condition)
                end)
              catch
                {:store_value_invoked, ^tag} -> :ok
              end
            end

            nil

          _ ->
            nil
        end

      op when op in [:assert, :_cl_assert_] ->
        case args do
          [test_node | rest_args] ->
            datum =
              case rest_args do
                [_places, datum | _] -> eval(datum, env)
                _ -> :simple_error
              end

            eval_assert_loop(test_node, datum, env)

            nil

          _ ->
            nil
        end

      op when op in [:the, :_cl_the_] ->
        case args do
          [typespec_node, val_node] ->
            val = eval(val_node, env)
            typespec = eval_quote_node(typespec_node)

            validate_the_result!(val, typespec)

            val

          _ ->
            special_form_program_error(:the)
        end

      op when op in [:deftype, :_cl_deftype_] ->
        case args do
          [name_node, params_node | body_nodes] ->
            name_sym = LispBeam.extract_symbol_name(name_node)
            params = extract_deftype_params(params_node)
            ExLisp.Type.define_deftype(name_sym, params, body_nodes)
            name_sym

          _ ->
            nil
        end

      op when op in [:time, :_cl_time_] ->
        case args do
          [inner_expr | _] ->
            Builtins.time_eval(fn -> eval(inner_expr, env) end)

          _ ->
            nil
        end

      op when op in [:in_package, :_cl_in_package_] ->
        case args do
          [pkg_node | _] ->
            pkg_name = defpackage_designator(pkg_node)
            ExLisp.Package.in_package(pkg_name)

          _ ->
            nil
        end

      op
      when op in [:declaim, :_cl_declaim_, :proclaim, :_cl_proclaim_, :declare, :_cl_declare_] ->
        declaration = {:list, 1, [{:id, 1, [to_string(op)]} | args]}

        LispBeam.extract_special_vars([declaration])
        |> Enum.each(&Env.proclaim_special/1)

        :t

      op
      when op in [
             :define_setf_expander,
             :_cl_define_setf_expander_,
             :defsetf,
             :_cl_defsetf_,
             :define_modify_macro,
             :_cl_define_modify_macro_
           ] ->
        case op do
          op when op in [:define_setf_expander, :_cl_define_setf_expander_] ->
            eval_define_setf_expander(args, env)

          op when op in [:defsetf, :_cl_defsetf_] ->
            eval_defsetf(args, env)

          _ ->
            case args do
              [name_node | _] -> LispBeam.extract_symbol_name(name_node)
              _ -> :t
            end
        end

      op
      when op in [
             :with_standard_io_syntax,
             :_cl_with_standard_io_syntax_,
             :with_compilation_unit,
             :_cl_with_compilation_unit_
           ] ->
        eval_progn(args, env)

      op
      when op in [
             :with_condition_restarts,
             :_cl_with_condition_restarts_,
             :"with-condition-restarts"
           ] ->
        case args do
          [condition_node, restarts_node | body] ->
            condition = eval(condition_node, env) |> Builtins.unwrap_mv_primary()
            restarts = eval(restarts_node, env) |> Builtins.unwrap_mv_primary()

            ExLisp.Condition.with_condition_restarts(condition, restarts, fn ->
              eval_progn(body, env)
            end)

          _ ->
            nil
        end

      op
      when op in [
             :defpackage,
             :_cl_defpackage_,
             :"uiop:define-package",
             :"uiop.define-package",
             :"uiop:define_package",
             :"uiop.define_package"
           ] ->
        case args do
          [pkg_node | opt_nodes] ->
            pkg_name = defpackage_designator(pkg_node)

            opts_ast =
              Enum.map(opt_nodes, fn
                {:list, _, opt_elems} ->
                  Enum.map(opt_elems, &defpackage_designator/1)
                  |> Enum.reject(&(&1 == ""))

                {:quoted, _, opt_elems} ->
                  Enum.map(opt_elems, &defpackage_designator/1)
                  |> Enum.reject(&(&1 == ""))

                {:dotted_list, _, opt_elems, _tail} ->
                  Enum.map(opt_elems, &defpackage_designator/1)
                  |> Enum.reject(&(&1 == ""))

                other ->
                  other
              end)

            ExLisp.Package.defpackage(pkg_name, opts_ast)

          _ ->
            nil
        end

      op when op in [:provide, :_cl_provide_, :require, :_cl_require_] ->
        case args do
          [pkg_node | _] -> LispBeam.extract_symbol_name(pkg_node)
          _ -> :t
        end

      op when op in [:defsystem, :_cl_defsystem_] ->
        case args do
          [name_node | options] ->
            if Process.get(:exlisp_asdf_definitions) do
              ExLisp.ASDF.capture_defsystem(name_node, options)
            else
              :t
            end

          _ ->
            :t
        end

      op when op in [:eval, :_cl_eval_] ->
        case args do
          [arg_node] ->
            lisp_form = eval(arg_node, env) |> Builtins.unwrap_mv_primary()

            case lisp_form do
              [op | args]
              when op in [:"1-", :"1_", :_cl_1minus_] and
                     (args == [] or length(args) != 1) ->
                ExLisp.Condition.error(:program_error, "1- requires one argument")

              _ ->
                :ok
            end

            ast = ExLisp.Macro.lisp_data_to_ast(lisp_form)
            eval(ast, %{})

          _ ->
            ExLisp.Condition.error(:program_error, "EVAL requires one form")
        end

      _ ->
        cond do
          # Macro call
          Map.has_key?(env, {:macro, op}) ->
            macro_fun = Map.get(env, {:macro, op})
            expand_macro_in_package(op, macro_fun, args, full_form, env)

          Env.has_macro?(op) ->
            macro_fun = Env.get_macro(op)
            expand_macro_in_package(op, macro_fun, args, full_form, env)

          # Function / Builtin / Remote / Lambda call
          true ->
            case LispBeam.normalize_remote_op(op_node) do
              {:remote, mod, fun} ->
                eval_args = Enum.map(args, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
                apply(mod, fun, eval_args)

              _ ->
                cond do
                  match?({:list, _, _}, op_node) or match?({:quoted, _, _}, op_node) ->
                    fun = eval(op_node, env)
                    eval_args = Enum.map(args, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
                    Builtins.invoke_fn(fun, eval_args)

                  true ->
                    eval_call(op, args, env)
                end
            end
        end
    end
  end

  defp direct_global_fun(op, env) do
    if MapSet.member?(@compound_dispatch_ops, op) or
         is_map_key(env, {:fun, op}) or
         is_map_key(env, {:macro, op}) do
      :error
    else
      case :persistent_term.get({:exlisp_fun, op}, :__not_found__) do
        :__not_found__ ->
          :error

        fun ->
          if :persistent_term.get({:exlisp_macro, op}, :__not_found__) == :__not_found__,
            do: {:ok, fun},
            else: :error
      end
    end
  end

  defp normalize_qualified_op(op) when is_atom(op) do
    cache_key = {:"$exlisp_qualified_op$", op}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        result =
          case :binary.match(Atom.to_string(op), [".", ":"]) do
            {index, length} ->
              text = Atom.to_string(op)
              package = :binary.part(text, 0, index)

              if package in ["cl", "common-lisp", "common_lisp"] do
                text
                |> :binary.part(index + length, byte_size(text) - index - length)
                |> String.trim_leading(":")
                |> String.replace("-", "_")
                |> String.to_atom()
              else
                op
              end

            :nomatch ->
              op
          end

        Process.put(cache_key, result)
        result

      result ->
        result
    end
  end

  defp normalize_qualified_op(op), do: op

  # --- Macro expansion helper ---

  defp apply_macro(macro_fun, args, full_form) do
    cache_key = {:"$macro_cache$", macro_fun, full_form}

    case :erlang.get(cache_key) do
      :undefined ->
        lisp_args = Enum.map(args, &ExLisp.Macro.ast_to_lisp_data/1)
        lisp_whole = ExLisp.Macro.ast_to_lisp_data(full_form)

        expanded_data =
          case macro_fun do
            %ExLisp.Closure{fun: fun} ->
              fun.([lisp_args, lisp_whole])

            fun when is_function(fun, 2) ->
              fun.(lisp_args, lisp_whole)

            fun when is_function(fun, 1) ->
              fun.([lisp_args, lisp_whole])

            _ ->
              raise "Invalid macro function: #{inspect(macro_fun)}"
          end
          |> Builtins.unwrap_mv_primary()

        expanded_ast = ExLisp.Macro.lisp_data_to_ast(expanded_data)
        :erlang.put(cache_key, expanded_ast)
        expanded_ast

      cached_ast ->
        cached_ast
    end
  end

  defp expand_macro_in_package(op, macro_fun, args, full_form, env) do
    package =
      case macro_fun do
        %ExLisp.Closure{package: package_name} when not is_nil(package_name) ->
          ExLisp.Package.find_package(package_name)

        _ ->
          op
          |> Atom.to_string()
          |> String.split(~r/[:.]/, parts: 2)
          |> case do
            [package_name, _symbol_name] ->
              ExLisp.Package.find_package(String.upcase(package_name) |> String.replace("_", "-"))

            _ ->
              nil
          end
      end

    if package do
      previous = ExLisp.Package.current_package()
      previous_callsite = Process.get(:exlisp_macro_callsite_package, :undefined)

      effective_callsite =
        if previous_callsite == :undefined, do: previous, else: previous_callsite

      try do
        Process.put(:exlisp_macro_callsite_package, effective_callsite)
        ExLisp.Package.set_current_package(package)
        expanded = apply_macro(macro_fun, args, full_form)
        eval(expanded, env)
      after
        ExLisp.Package.set_current_package(previous)

        if previous_callsite == :undefined do
          Process.delete(:exlisp_macro_callsite_package)
        else
          Process.put(:exlisp_macro_callsite_package, previous_callsite)
        end
      end
    else
      expanded = apply_macro(macro_fun, args, full_form)
      eval(expanded, env)
    end
  end

  # --- Function / Call evaluation ---

  defp eval_call(op, [], env) do
    invoke_call(op, [], env)
  end

  defp eval_call(op, [a_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    invoke_call(op, [a], env)
  end

  defp eval_call(op, [a_node, b_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
    invoke_call(op, [a, b], env)
  end

  defp eval_call(op, [a_node, b_node, c_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
    c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
    invoke_call(op, [a, b, c], env)
  end

  defp eval_call(op, args, env) do
    eval_args =
      Enum.map(args, fn arg ->
        eval(arg, env) |> Builtins.unwrap_mv_primary()
      end)

    invoke_call(op, eval_args, env)
  end

  defp eval_known_call(op, fun, [], _env) do
    invoke_known_call(op, fun, [])
  end

  defp eval_known_call(op, fun, [a_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    invoke_known_call(op, fun, [a])
  end

  defp eval_known_call(op, fun, [a_node, b_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
    invoke_known_call(op, fun, [a, b])
  end

  defp eval_known_call(op, fun, [a_node, b_node, c_node], env) do
    a = eval(a_node, env) |> Builtins.unwrap_mv_primary()
    b = eval(b_node, env) |> Builtins.unwrap_mv_primary()
    c = eval(c_node, env) |> Builtins.unwrap_mv_primary()
    invoke_known_call(op, fun, [a, b, c])
  end

  defp eval_known_call(op, fun, args, env) do
    eval_args =
      Enum.map(args, fn arg ->
        eval(arg, env) |> Builtins.unwrap_mv_primary()
      end)

    invoke_known_call(op, fun, eval_args)
  end

  defp invoke_known_call(op, fun, args) do
    if Process.get(:exlisp_jit_disabled, false) do
      ExLisp.Runtime.invoke_fn(fun, args)
    else
      ExLisp.JIT.invoke_normalized(op, fun, args)
    end
  end

  defp invoke_call(op, args, env) do
    case env do
      %{{:fun, ^op} => fun_val} ->
        Builtins.invoke_fn(fun_val, args)

      _ ->
        case :persistent_term.get({:exlisp_fun, op}, :__not_found__) do
          :__not_found__ ->
            case BuiltinFunction.visible_canonical_name(op) do
              {:ok, canonical} ->
                Builtins.dispatch_builtin(canonical, args)

              :error ->
                case inherited_builtin_name(op) do
                  {:ok, inherited} ->
                    Builtins.dispatch_builtin(inherited, args)

                  :error ->
                    case Env.get_fun_or_nil_normalized(op) do
                      nil ->
                        if op == nil do
                          raise RuntimeError, "Invalid function: nil"
                        else
                          Builtins.invoke_fn(op, args)
                        end

                      fun ->
                        if Process.get(:exlisp_jit_disabled, false) do
                          ExLisp.Runtime.invoke_fn(fun, args)
                        else
                          ExLisp.JIT.invoke_normalized(op, fun, args)
                        end
                    end
                end
            end

          fun_val ->
            if Process.get(:exlisp_jit_disabled, false) do
              ExLisp.Runtime.invoke_fn(fun_val, args)
            else
              ExLisp.JIT.invoke_normalized(op, fun_val, args)
            end
        end
    end
  end

  defp inherited_builtin_name(op) when is_atom(op) do
    case String.split(Atom.to_string(op), ".", parts: 2) do
      [package, name] ->
        package_name = String.upcase(package) |> String.replace("_", "-")

        if package_name in ["COMMON-LISP", "CL"] do
          BuiltinFunction.canonical_name(name)
        else
          :error
        end

      _ ->
        :error
    end
  end

  defp inherited_builtin_name(_), do: :error

  # --- Progn / Sequence evaluation ---

  def eval_progn([], _env), do: nil
  def eval_progn([single], env), do: eval(single, env)

  def eval_progn([first | rest], env) do
    eval(first, env)
    eval_progn(rest, env)
  end

  defp eval_when_executes?({:list, _, situations}) do
    Enum.any?(
      situations,
      &(LispBeam.extract_symbol_name(&1) in [:execute, :load, :load_toplevel])
    )
  end

  defp eval_when_executes?(_), do: false

  # --- Cond ---

  defp eval_cond([], _env), do: nil

  defp eval_cond([clause | rest], env) do
    case clause do
      {:list, _, [test_node | body_nodes]} ->
        do_eval_cond_clause(test_node, body_nodes, rest, env)

      [test_node | body_nodes] ->
        do_eval_cond_clause(test_node, body_nodes, rest, env)

      _ ->
        eval_cond(rest, env)
    end
  end

  defp do_eval_cond_clause(test_node, body_nodes, rest_clauses, env) do
    test_res = eval(test_node, env)
    test_val = Builtins.unwrap_mv_primary(test_res)

    if Builtins.truthy?(test_val) do
      if body_nodes == [] do
        test_val
      else
        eval_progn(body_nodes, env)
      end
    else
      eval_cond(rest_clauses, env)
    end
  end

  # --- Case / Ecase ---

  defp eval_case([key_node | clauses], is_error, env) do
    key_val = eval(key_node, env) |> Builtins.unwrap_mv_primary()

    matched =
      Enum.find_value(clauses, fn clause ->
        case clause do
          {:list, _, [keys_node | body_nodes]} ->
            match_case_clause(key_val, keys_node, body_nodes, env)

          [keys_node | body_nodes] ->
            match_case_clause(key_val, keys_node, body_nodes, env)

          _ ->
            nil
        end
      end)

    case matched do
      {:matched, val} ->
        val

      nil ->
        if is_error do
          raise RuntimeError, "No case match for #{inspect(key_val)}"
        else
          nil
        end
    end
  end

  defp match_case_clause(key_val, keys_node, body_nodes, env) do
    case keys_node do
      {:list, _, key_list} ->
        keys = Enum.map(key_list, &eval_quote_node/1)

        if Enum.any?(keys, &(Builtins.case_eql(key_val, &1) == :t)) do
          {:matched, eval_progn(body_nodes, env)}
        else
          nil
        end

      other ->
        case eval_quote_node(other) do
          nil ->
            nil

          k when k in [:t, :otherwise, :_] ->
            {:matched, eval_progn(body_nodes, env)}

          k ->
            if Builtins.case_eql(key_val, k) == :t do
              {:matched, eval_progn(body_nodes, env)}
            else
              nil
            end
        end
    end
  end

  # --- Typecase / Etypecase ---

  defp eval_typecase([key_node | clauses], is_error, env) do
    key_val = eval(key_node, env) |> Builtins.unwrap_mv_primary()

    matched =
      Enum.find_value(clauses, fn clause ->
        case clause do
          {:list, _, [type_spec | body_nodes]} ->
            match_typecase_clause(key_val, type_spec, body_nodes, env)

          [type_spec | body_nodes] ->
            match_typecase_clause(key_val, type_spec, body_nodes, env)

          _ ->
            nil
        end
      end)

    case matched do
      {:matched, val} ->
        val

      nil ->
        if is_error do
          raise RuntimeError, "No typecase match for #{inspect(key_val)}"
        else
          nil
        end
    end
  end

  defp match_typecase_clause(key_val, type_spec, body_nodes, env) do
    type_name = LispBeam.extract_symbol_name(type_spec)

    if type_name in [:t, :otherwise, :_] or
         Builtins.truthy?(ExLisp.Type.typep(key_val, eval_quote_node(type_spec))) do
      {:matched, eval_progn(body_nodes, env)}
    else
      nil
    end
  end

  # --- And / Or ---

  defp eval_and([], _env), do: :t
  defp eval_and([single], env), do: eval(single, env)

  defp eval_and([first | rest], env) do
    res = eval(first, env)
    val = Builtins.unwrap_mv_primary(res)

    if Builtins.truthy?(val) do
      eval_and(rest, env)
    else
      val
    end
  end

  defp eval_or([], _env), do: nil
  defp eval_or([single], env), do: eval(single, env)

  defp eval_or([first | rest], env) do
    res = eval(first, env)
    val = Builtins.unwrap_mv_primary(res)

    if Builtins.truthy?(val) do
      val
    else
      eval_or(rest, env)
    end
  end

  # --- Let / Let* ---

  defp eval_let([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    bindings = LispBeam.extract_bindings(bindings_node)

    {special_bindings, lexical_bindings} =
      Enum.split_with(bindings, fn {var, _} -> var in specials or Env.specialp(var) end)

    evaluated_lexical =
      Enum.map(lexical_bindings, fn {var, init_node} ->
        val = eval(init_node, env) |> Builtins.unwrap_mv_primary()
        {var, val}
      end)

    evaluated_special =
      Enum.map(special_bindings, fn {var, init_node} ->
        val = eval(init_node, env) |> Builtins.unwrap_mv_primary()
        {var, val}
      end)

    new_env =
      Enum.reduce(evaluated_lexical, env, fn {var, val}, acc ->
        ref = make_ref()
        :erlang.put(ref, val)
        Map.put(acc, var, {:box, ref})
      end)
      |> Map.drop(specials)

    if evaluated_special != [] do
      Env.with_special_bindings(evaluated_special, fn ->
        eval_progn(actual_body, new_env)
      end)
    else
      eval_progn(actual_body, new_env)
    end
  end

  defp eval_let([], _env), do: nil

  defp eval_let_star([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    bindings = LispBeam.extract_bindings(bindings_node)
    do_eval_let_star(bindings, actual_body, env, specials)
  end

  defp eval_let_star([], _env), do: nil

  defp do_eval_let_star([], actual_body, env, _specials), do: eval_progn(actual_body, env)

  defp do_eval_let_star([{var, init_node} | rest], actual_body, env, specials) do
    val = eval(init_node, env) |> Builtins.unwrap_mv_primary()

    if var in specials or Env.specialp(var) do
      new_env = Map.delete(env, var)

      Env.with_special_bindings([{var, val}], fn ->
        do_eval_let_star(rest, actual_body, new_env, specials)
      end)
    else
      ref = make_ref()
      :erlang.put(ref, val)
      new_env = Map.put(env, var, {:box, ref})
      do_eval_let_star(rest, actual_body, new_env, specials)
    end
  end

  defp special_earmuff?(var) when is_atom(var) do
    name = Atom.to_string(var)
    String.starts_with?(name, "*") and String.ends_with?(name, "*")
  end

  defp special_earmuff?(_), do: false

  # --- Setq / Setf / Mutators ---

  defp eval_setq([var_node, val_node], env) do
    var_sym = LispBeam.extract_symbol_name(var_node)

    case symbol_macro_expansion(var_sym, env) do
      nil ->
        val = eval(val_node, env) |> Builtins.unwrap_mv_primary()

        case Map.get(env, var_sym) do
          {:box, ref} -> :erlang.put(ref, val)
          {:box, ref, _default} -> :erlang.put(ref, val)
          _ -> Env.set_var(var_sym, val)
        end

        val

      expansion ->
        eval_setf_pair(expansion, val_node, env)
    end
  end

  defp eval_setq(args, env) do
    pairs = Enum.chunk_every(args, 2)

    Enum.reduce(pairs, nil, fn
      [var_node, val_node], _acc ->
        var_sym = LispBeam.extract_symbol_name(var_node)

        case symbol_macro_expansion(var_sym, env) do
          nil ->
            val = eval(val_node, env) |> Builtins.unwrap_mv_primary()

            case Map.get(env, var_sym) do
              {:box, ref} -> :erlang.put(ref, val)
              {:box, ref, _default} -> :erlang.put(ref, val)
              _ -> Env.set_var(var_sym, val)
            end

            val

          expansion ->
            eval_setf_pair(expansion, val_node, env)
        end

      [var_node], _acc ->
        var_sym = LispBeam.extract_symbol_name(var_node)

        case Map.get(env, var_sym) do
          box when is_tuple(box) and elem(box, 0) == :box -> :erlang.put(elem(box, 1), nil)
          _ -> Env.set_var(var_sym, nil)
        end

        nil
    end)
  end

  defp is_cxr?(op) do
    str =
      to_string(op)
      |> String.downcase()
      |> String.replace_prefix("_cl_", "")
      |> String.replace_suffix("_", "")

    if String.starts_with?(str, "c") and String.ends_with?(str, "r") and String.length(str) >= 4 and
         String.length(str) <= 6 do
      middle = String.slice(str, 1..-2//1)
      chars = String.to_charlist(middle)
      Enum.all?(chars, fn c -> c in [?a, ?d] end)
    else
      false
    end
  end

  defp expand_cxr_place(op, place_args, pos) do
    str =
      to_string(op)
      |> String.downcase()
      |> String.replace_prefix("_cl_", "")
      |> String.replace_suffix("_", "")

    middle = String.slice(str, 1..-2//1)
    chars = String.to_charlist(middle)

    Enum.reduce(Enum.reverse(chars), hd(place_args), fn
      ?a, acc -> {:list, pos, [{:id, pos, ["car"]}, acc]}
      ?d, acc -> {:list, pos, [{:id, pos, ["cdr"]}, acc]}
    end)
  end

  defp is_nth_alias?(op) do
    op in [
      :first,
      :_cl_first_,
      :rest,
      :_cl_rest_,
      :second,
      :_cl_second_,
      :third,
      :_cl_third_,
      :fourth,
      :_cl_fourth_,
      :fifth,
      :_cl_fifth_,
      :sixth,
      :_cl_sixth_,
      :seventh,
      :_cl_seventh_,
      :eighth,
      :_cl_eighth_,
      :ninth,
      :_cl_ninth_,
      :tenth,
      :_cl_tenth_
    ]
  end

  defp expand_nth_alias_place(op, place_args, pos) do
    clean_op =
      to_string(op)
      |> String.downcase()
      |> String.replace_prefix("_cl_", "")
      |> String.replace_suffix("_", "")
      |> String.to_atom()

    case clean_op do
      :first -> {:list, pos, [{:id, pos, ["car"]} | place_args]}
      :rest -> {:list, pos, [{:id, pos, ["cdr"]} | place_args]}
      :second -> {:list, pos, [{:id, pos, ["cadr"]} | place_args]}
      :third -> {:list, pos, [{:id, pos, ["caddr"]} | place_args]}
      :fourth -> {:list, pos, [{:id, pos, ["cadddr"]} | place_args]}
      :fifth -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 4} | place_args]}
      :sixth -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 5} | place_args]}
      :seventh -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 6} | place_args]}
      :eighth -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 7} | place_args]}
      :ninth -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 8} | place_args]}
      :tenth -> {:list, pos, [{:id, pos, ["nth"]}, {:lit, 1, 9} | place_args]}
    end
  end

  defp get_setf_expansion(place, env) do
    case place do
      {:id, _pos, _} ->
        var_sym = LispBeam.extract_symbol_name(place)

        case symbol_macro_expansion(var_sym, env) do
          expansion when expansion != nil ->
            get_setf_expansion(expansion, env)

          nil ->
            getter = fn -> eval(place, env) end

            setter = fn unwrapped ->
              case Map.get(env, var_sym) do
                box when is_tuple(box) and elem(box, 0) == :box ->
                  :erlang.put(elem(box, 1), unwrapped)

                _ ->
                  Env.set_var(var_sym, unwrapped)
              end

              unwrapped
            end

            {getter, setter}
        end

      var_sym when is_atom(var_sym) ->
        case symbol_macro_expansion(var_sym, env) do
          expansion when expansion != nil ->
            get_setf_expansion(expansion, env)

          nil ->
            getter = fn -> eval(place, env) end

            setter = fn unwrapped ->
              case Map.get(env, var_sym) do
                box when is_tuple(box) and elem(box, 0) == :box ->
                  :erlang.put(elem(box, 1), unwrapped)

                _ ->
                  Env.set_var(var_sym, unwrapped)
              end

              unwrapped
            end

            {getter, setter}
        end

      {:list, _pos, [{:id, _, [p]} | forms]} when p in ["progn", "PROGN"] and forms != [] ->
        init_forms = Enum.drop(forms, -1)
        last_form = List.last(forms)
        Enum.each(init_forms, fn f -> eval(f, env) end)
        get_setf_expansion(last_form, env)

      {:list, pos, [op_node | place_args]} ->
        op = LispBeam.extract_op_name(op_node)

        cond do
          op in [:the, :_cl_the_] ->
            get_setf_expansion(List.last(place_args), env)

          op in [:apply, :_cl_apply_] ->
            apply_setf_expansion(place_args, env)

          is_cxr?(op) ->
            expanded = expand_cxr_place(op, place_args, pos)
            get_setf_expansion(expanded, env)

          is_nth_alias?(op) ->
            expanded = expand_nth_alias_place(op, place_args, pos)
            get_setf_expansion(expanded, env)

          op in [:car, :_cl_car_] ->
            [target_node | _] = place_args
            {target_getter, target_setter} = get_setf_expansion(target_node, env)
            getter = fn -> Builtins.car(target_getter.()) end

            setter = fn unwrapped ->
              cur = target_getter.()
              Builtins.rplaca(cur, unwrapped)
              target_setter.(MutableCons.resolve(cur))
              unwrapped
            end

            {getter, setter}

          op in [:cdr, :_cl_cdr_] ->
            [target_node | _] = place_args
            {target_getter, target_setter} = get_setf_expansion(target_node, env)
            getter = fn -> Builtins.cdr(target_getter.()) end

            setter = fn unwrapped ->
              cur = target_getter.()
              Builtins.rplacd(cur, unwrapped)
              target_setter.(MutableCons.resolve(cur))
              unwrapped
            end

            {getter, setter}

          op in [:nth, :_cl_nth_] ->
            [idx_node, target_node | _] = place_args
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            {target_getter, target_setter} = get_setf_expansion(target_node, env)
            getter = fn -> Builtins.nth(idx, target_getter.()) end

            setter = fn unwrapped ->
              cur = target_getter.()
              ExLisp.MutableCons.set_nth(idx, cur, unwrapped)
              target_setter.(MutableCons.resolve(cur))
              unwrapped
            end

            {getter, setter}

          op in [:getf, :_cl_getf_] ->
            [target_node, ind_node | rest_args] = place_args
            {target_getter, target_setter} = get_setf_expansion(target_node, env)
            ind = eval(ind_node, env) |> Builtins.unwrap_mv_primary()

            def_val =
              if rest_args != [],
                do: eval(hd(rest_args), env) |> Builtins.unwrap_mv_primary(),
                else: nil

            getter = fn -> Builtins.getf(target_getter.(), ind, def_val) end

            setter = fn unwrapped ->
              cur = target_getter.()
              new_target = Builtins.put_plist(cur, ind, unwrapped)
              target_setter.(new_target)
              unwrapped
            end

            {getter, setter}

          op in [:char, :_cl_char_, :schar, :_cl_schar_] ->
            [str_node, idx_node | _] = place_args
            {str_getter, str_setter} = get_setf_expansion(str_node, env)
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.char(str_getter.(), idx) end

            setter = fn unwrapped ->
              cur = str_getter.()
              new_target = Builtins.set_char_update_seq(cur, idx, unwrapped)
              str_setter.(new_target)
              unwrapped
            end

            {getter, setter}

          op in [:elt, :_cl_elt_] ->
            [seq_node, idx_node | _] = place_args
            {seq_getter, seq_setter} = get_setf_expansion(seq_node, env)
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.elt(seq_getter.(), idx) end

            setter = fn unwrapped ->
              cur = seq_getter.()
              new_target = Builtins.set_elt_update_seq(cur, idx, unwrapped)
              seq_setter.(new_target)
              unwrapped
            end

            {getter, setter}

          op in [:subseq, :_cl_subseq_] ->
            case place_args do
              [seq_node, start_node] ->
                {seq_getter, seq_setter} = get_setf_expansion(seq_node, env)
                start_idx = eval(start_node, env) |> Builtins.unwrap_mv_primary()
                getter = fn -> Builtins.subseq(seq_getter.(), start_idx) end

                setter = fn unwrapped ->
                  cur = seq_getter.()
                  new_target = Builtins.set_subseq_update_seq(cur, start_idx, nil, unwrapped)
                  seq_setter.(new_target)
                  unwrapped
                end

                {getter, setter}

              [seq_node, start_node, end_node | _] ->
                {seq_getter, seq_setter} = get_setf_expansion(seq_node, env)
                start_idx = eval(start_node, env) |> Builtins.unwrap_mv_primary()
                end_idx = eval(end_node, env) |> Builtins.unwrap_mv_primary()
                getter = fn -> Builtins.subseq(seq_getter.(), start_idx, end_idx) end

                setter = fn unwrapped ->
                  cur = seq_getter.()
                  new_target = Builtins.set_subseq_update_seq(cur, start_idx, end_idx, unwrapped)
                  seq_setter.(new_target)
                  unwrapped
                end

                {getter, setter}
            end

          op in [:ldb, :_cl_ldb_] ->
            [bytespec_node, target_place | _] = place_args
            bytespec = eval(bytespec_node, env) |> Builtins.unwrap_mv_primary()
            {target_getter, target_setter} = get_setf_expansion(target_place, env)
            getter = fn -> Builtins.ldb(bytespec, target_getter.()) end

            setter = fn unwrapped ->
              cur = target_getter.()
              cur_int = if is_integer(cur), do: cur, else: 0
              new_target = Builtins.dpb(unwrapped, bytespec, cur_int)
              target_setter.(new_target)
              unwrapped
            end

            {getter, setter}

          op in [:mask_field, :_cl_mask_field_, :"mask-field"] ->
            [bytespec_node, target_place | _] = place_args
            bytespec = eval(bytespec_node, env) |> Builtins.unwrap_mv_primary()
            {target_getter, target_setter} = get_setf_expansion(target_place, env)
            getter = fn -> Builtins.mask_field(bytespec, target_getter.()) end

            setter = fn unwrapped ->
              cur = target_getter.()
              target_setter.(Builtins.deposit_field(unwrapped, bytespec, cur))
              unwrapped
            end

            {getter, setter}

          op in [:readtable_case, :_cl_readtable_case_, :"readtable-case"] ->
            readtable =
              case place_args do
                [node | _] -> eval(node, env) |> Builtins.unwrap_mv_primary()
                [] -> ExLisp.Readtable.current_readtable()
              end

            getter = fn -> ExLisp.Readtable.readtable_case(readtable) end

            setter = fn unwrapped ->
              ExLisp.Readtable.set_readtable_case(readtable, unwrapped)
              unwrapped
            end

            {getter, setter}

          op in [:get, :_cl_get_] ->
            case place_args do
              [sym_node, ind_node, def_node | _] ->
                sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
                ind = eval(ind_node, env) |> Builtins.unwrap_mv_primary()
                _def_val = eval(def_node, env)
                getter = fn -> Builtins.get(sym, ind) end
                setter = fn unwrapped -> Builtins.set_get(sym, ind, unwrapped) end
                {getter, setter}

              [sym_node, ind_node | _] ->
                sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
                ind = eval(ind_node, env) |> Builtins.unwrap_mv_primary()
                getter = fn -> Builtins.get(sym, ind) end
                setter = fn unwrapped -> Builtins.set_get(sym, ind, unwrapped) end
                {getter, setter}
            end

          op in [:gethash, :_cl_gethash_] ->
            [key_node, tbl_node | default_nodes] = place_args
            key = eval(key_node, env) |> Builtins.unwrap_mv_primary()
            tbl = eval(tbl_node, env) |> Builtins.unwrap_mv_primary()
            Enum.each(default_nodes, &eval(&1, env))
            getter = fn -> Builtins.gethash(key, tbl) end
            setter = fn unwrapped -> Builtins.set_gethash(key, tbl, unwrapped) end
            {getter, setter}

          op in [:aref, :_cl_aref_, :bit, :_cl_bit_, :sbit, :_cl_sbit_] ->
            [arr_node | idx_nodes] = place_args
            {arr_getter, arr_setter} = get_setf_expansion(arr_node, env)
            idxs = Enum.map(idx_nodes, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
            getter = fn -> Builtins.aref([arr_getter.() | idxs]) end

            setter = fn unwrapped ->
              arr = arr_getter.()
              updated = Builtins.set_aref(arr, idxs, unwrapped)

              if is_binary(arr) do
                arr_setter.(updated)
              end

              unwrapped
            end

            {getter, setter}

          op in [:svref, :_cl_svref_] ->
            [vec_node, idx_node | _] = place_args
            vec = eval(vec_node, env) |> Builtins.unwrap_mv_primary()
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.svref(vec, idx) end
            setter = fn unwrapped -> Builtins.set_svref(vec, idx, unwrapped) end
            {getter, setter}

          op in [:row_major_aref, :_cl_row_major_aref_, :"row-major-aref"] ->
            [arr_node, idx_node | _] = place_args
            arr = eval(arr_node, env) |> Builtins.unwrap_mv_primary()
            idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.row_major_aref(arr, idx) end
            setter = fn unwrapped -> Builtins.set_row_major_aref(arr, idx, unwrapped) end
            {getter, setter}

          op in [:symbol_value, :_cl_symbol_value_, :"symbol-value"] ->
            [sym_node | _] = place_args
            sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.symbol_value(sym) end
            setter = fn unwrapped -> Builtins.set_symbol_value(sym, unwrapped) end
            {getter, setter}

          op in [:symbol_plist, :_cl_symbol_plist_, :"symbol-plist"] ->
            [sym_node | _] = place_args
            sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.symbol_plist(sym) end
            setter = fn unwrapped -> Builtins.set_symbol_plist(sym, unwrapped) end
            {getter, setter}

          op in [:find_class, :_cl_find_class_, :"find-class"] ->
            [name_node | error_nodes] = place_args
            name = eval(name_node, env) |> Builtins.unwrap_mv_primary()
            Enum.each(error_nodes, &eval(&1, env))
            getter = fn -> ExLisp.CLOS.find_class(name) end

            setter = fn unwrapped ->
              ExLisp.CLOS.set_find_class(name, unwrapped)
              unwrapped
            end

            {getter, setter}

          op in [:macro_function, :_cl_macro_function_] ->
            [name_node | environment_nodes] = place_args
            name = eval(name_node, env) |> Builtins.unwrap_mv_primary()
            Enum.each(environment_nodes, &eval(&1, env))
            getter = fn -> Builtins.macro_function(name) end

            setter = fn unwrapped ->
              if is_nil(unwrapped) do
                Env.delete_macro(name)
              else
                Env.put_macro(name, unwrapped)
              end

              unwrapped
            end

            {getter, setter}

          op in [:symbol_function, :_cl_symbol_function_, :"symbol-function"] ->
            [sym_node | _] = place_args
            sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.symbol_function(sym) end
            setter = fn unwrapped -> Builtins.set_symbol_function(sym, unwrapped) end
            {getter, setter}

          op in [:fdefinition, :_cl_fdefinition_] ->
            [sym_node | _] = place_args
            sym = eval(sym_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.fdefinition(sym) end
            setter = fn unwrapped -> Builtins.set_fdefinition(sym, unwrapped) end
            {getter, setter}

          op in [:fill_pointer, :_cl_fill_pointer_, :"fill-pointer"] ->
            [arr_node | _] = place_args
            arr = eval(arr_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> Builtins.fill_pointer(arr) end
            setter = fn unwrapped -> Builtins.set_fill_pointer(arr, unwrapped) end
            {getter, setter}

          op in [:slot_value, :_cl_slot_value_, :"slot-value"] ->
            [obj_node, slot_node | _] = place_args
            obj = eval(obj_node, env) |> Builtins.unwrap_mv_primary()
            slot = eval(slot_node, env) |> Builtins.unwrap_mv_primary()
            getter = fn -> ExLisp.CLOS.slot_value(obj, slot) end
            setter = fn unwrapped -> ExLisp.CLOS.set_slot_value(obj, slot, unwrapped) end
            {getter, setter}

          op in [:documentation, :_cl_documentation_] ->
            case place_args do
              [target_node, type_node] ->
                target = eval(target_node, env) |> Builtins.unwrap_mv_primary()
                type = eval(type_node, env) |> Builtins.unwrap_mv_primary()
                getter = fn -> Builtins.documentation(target, type) end
                setter = fn unwrapped -> Builtins.set_documentation(target, type, unwrapped) end
                {getter, setter}

              [target_node] ->
                target = eval(target_node, env) |> Builtins.unwrap_mv_primary()
                getter = fn -> Builtins.documentation(target, :function) end

                setter = fn unwrapped ->
                  Builtins.set_documentation(target, :function, unwrapped)
                end

                {getter, setter}
            end

          true ->
            cond do
              Env.has_setf_expander?(op) ->
                runtime_setf_expansion(op, place_args, place, env)

              Map.has_key?(env, {:macro, op}) ->
                macro_fun = Map.get(env, {:macro, op})
                expanded = apply_macro(macro_fun, place_args, place)
                get_setf_expansion(expanded, env)

              Env.has_macro?(op) ->
                macro_fun = Env.get_macro(op)
                expanded = apply_macro(macro_fun, place_args, place)
                get_setf_expansion(expanded, env)

              true ->
                getter = fn -> eval(place, env) end
                setter = fn unwrapped -> do_fallback_setf_place(place, unwrapped, env) end
                {getter, setter}
            end
        end

      other ->
        getter = fn -> eval(other, env) end
        setter = fn unwrapped -> do_fallback_setf_place(other, unwrapped, env) end
        {getter, setter}
    end
  end

  defp runtime_setf_expansion(op, place_args, place, env) do
    data_args = Enum.map(place_args, &ExLisp.Macro.ast_to_lisp_data/1)
    whole = ExLisp.Macro.ast_to_lisp_data(place)
    result = ExLisp.Macro.invoke_macro(Env.get_setf_expander(op), data_args, whole)

    values =
      case result do
        [:_values_, items] -> items
        [:_values_ | items] -> items
        items when is_list(items) -> items
        _ -> raise RuntimeError, "invalid setf expansion for #{inspect(op)}"
      end

    case values do
      [temps, value_forms, stores, setter, getter] ->
        {bound_env, temp_setters} =
          Enum.zip(temps, value_forms)
          |> Enum.reduce({env, []}, fn {temp, value_form}, {acc, setters} ->
            value_ast = ExLisp.Macro.lisp_data_to_ast(value_form)
            value = eval(value_ast, acc) |> Builtins.unwrap_mv_primary()
            ref = make_ref()
            :erlang.put(ref, value)
            symbol = LispBeam.extract_symbol_name(temp)

            setter =
              case propagatable_setf_setter(value_ast, acc) do
                nil -> nil
                found -> found
              end

            {Map.put(acc, symbol, {:box, ref}), [{symbol, ref, value, setter} | setters]}
          end)

        getter = fn ->
          getter
          |> ExLisp.Macro.lisp_data_to_ast()
          |> eval(bound_env)
          |> Builtins.unwrap_mv_primary()
        end

        setter = fn raw_value, primary_value ->
          values =
            case raw_value do
              [:_values_, items] -> items
              [:_values_ | items] -> items
              _ -> [primary_value]
            end

          store_env =
            case stores do
              [store] ->
                Map.put(bound_env, LispBeam.extract_symbol_name(store), primary_value)

              _ ->
                Enum.zip(stores, values)
                |> Enum.reduce(bound_env, fn {store, item}, acc ->
                  Map.put(acc, LispBeam.extract_symbol_name(store), item)
                end)
            end

          result =
            setter
            |> ExLisp.Macro.lisp_data_to_ast()
            |> eval(store_env)

          Enum.each(temp_setters, fn {_symbol, ref, initial, target} ->
            raw_value = :erlang.get(ref)
            value = ExLisp.MutableCons.resolve(raw_value)
            :erlang.put(ref, value)

            if target && value != initial do
              case target do
                {:custom_place, place} ->
                  propagate_setf_replacement(place, initial, value, store_env)

                setter ->
                  invoke_setf_setter(setter, value, Builtins.unwrap_mv_primary(value))
              end
            end
          end)

          result
        end

        {getter, setter}

      _ ->
        raise RuntimeError, "invalid setf expansion for #{inspect(op)}"
    end
  end

  defp apply_setf_expansion([function_node | argument_nodes], env) do
    operation =
      case function_node do
        {:list, _, [{:id, _, [operator]}, name]} when operator in ["function", "FUNCTION"] ->
          LispBeam.extract_symbol_name(name)

        {:list, _, [{:id, _, [operator]}, name]} when operator in ["quote", "QUOTE"] ->
          LispBeam.extract_symbol_name(name)

        {:id, _, _} = symbol ->
          LispBeam.extract_symbol_name(symbol)

        _ ->
          nil
      end

    if is_nil(operation) or argument_nodes == [] do
      raise RuntimeError, "apply place requires a named accessor"
    end

    evaluated =
      Enum.map(argument_nodes, fn node ->
        eval(node, env) |> Builtins.unwrap_mv_primary()
      end)

    [last | prefix_reversed] = Enum.reverse(evaluated)

    spread =
      if last in [nil, []] or is_list(last),
        do: last || [],
        else: raise(ArgumentError, "apply final argument is not a list")

    arguments = Enum.reverse(prefix_reversed) ++ spread
    op_node = {:id, 1, [Atom.to_string(operation)]}
    literal_args = Enum.map(arguments, &{:lit, 1, &1})
    get_setf_expansion({:list, 1, [op_node | literal_args]}, env)
  end

  defp apply_setf_expansion(_, _env), do: raise(RuntimeError, "invalid apply place")

  defp propagatable_setf_setter({:id, _, _} = place, env) do
    {_getter, setter} = get_setf_expansion(place, env)
    setter
  end

  defp propagatable_setf_setter({:list, _, [op_node | forms]}, env)
       when elem(op_node, 0) == :id and hd(elem(op_node, 2)) in ["progn", "PROGN"] do
    case List.last(forms) do
      nil -> nil
      place -> propagatable_setf_setter(place, env)
    end
  end

  defp propagatable_setf_setter({:list, _, [op_node | _]} = place, _env) do
    if Env.has_setf_expander?(LispBeam.extract_op_name(op_node)) do
      {:custom_place, place}
    end
  end

  defp propagatable_setf_setter(_, _), do: nil

  defp propagate_setf_replacement({:list, _, [_op_node | argument_nodes]} = place, old, new, env) do
    Enum.find_value(Enum.reverse(argument_nodes), fn argument ->
      current = eval(argument, env) |> Builtins.unwrap_mv_primary()
      {changed, replacement} = replace_setf_subtree(current, old, new)

      if changed do
        case argument do
          {:list, _, [op_node | _]} ->
            if Env.has_setf_expander?(LispBeam.extract_op_name(op_node)) do
              propagate_setf_replacement(argument, current, replacement, env)
            else
              {_getter, setter} = get_setf_expansion(argument, env)
              invoke_setf_setter(setter, replacement, replacement)
            end

          _ ->
            {_getter, setter} = get_setf_expansion(argument, env)
            invoke_setf_setter(setter, replacement, replacement)
        end

        replacement
      end
    end)

    place
  end

  defp replace_setf_subtree(current, old, new) when current == old, do: {true, new}

  defp replace_setf_subtree([head | tail], old, new) do
    case replace_setf_subtree(head, old, new) do
      {true, replacement} ->
        {true, [replacement | tail]}

      {false, ^head} ->
        case replace_setf_subtree(tail, old, new) do
          {true, replacement} -> {true, [head | replacement]}
          {false, ^tail} -> {false, [head | tail]}
        end
    end
  end

  defp replace_setf_subtree(current, _old, _new), do: {false, current}

  defp eval_setf([place, val_node], env) do
    eval_setf_pair(place, val_node, env)
  end

  defp eval_setf(args, env) do
    pairs = Enum.chunk_every(args, 2)

    Enum.reduce(pairs, nil, fn
      [place, val_node], _acc ->
        eval_setf_pair(place, val_node, env)

      [place], _acc ->
        do_eval_setf_place(place, nil, env)
    end)
  end

  defp eval_setf_pair({:id, _pos, _} = place, val_node, env) do
    var_sym = LispBeam.extract_symbol_name(place)

    case symbol_macro_expansion(var_sym, env) do
      expansion when expansion != nil ->
        eval_setf_pair(expansion, val_node, env)

      nil ->
        val = eval(val_node, env)
        unwrapped = Builtins.unwrap_mv_primary(val)

        case Map.get(env, var_sym) do
          box when is_tuple(box) and elem(box, 0) == :box ->
            :erlang.put(elem(box, 1), unwrapped)

          _ ->
            Env.set_var(var_sym, unwrapped)
        end

        Builtins.unwrap_mv_primary(val)
    end
  end

  defp eval_setf_pair(var_sym, val_node, env) when is_atom(var_sym) do
    case symbol_macro_expansion(var_sym, env) do
      expansion when expansion != nil ->
        eval_setf_pair(expansion, val_node, env)

      nil ->
        val = eval(val_node, env)
        unwrapped = Builtins.unwrap_mv_primary(val)

        case Map.get(env, var_sym) do
          box when is_tuple(box) and elem(box, 0) == :box ->
            :erlang.put(elem(box, 1), unwrapped)

          _ ->
            Env.set_var(var_sym, unwrapped)
        end

        Builtins.unwrap_mv_primary(val)
    end
  end

  defp eval_setf_pair({:list, _pos, [op_node, vec_node, idx_node]}, val_node, env)
       when elem(op_node, 0) == :id and hd(elem(op_node, 2)) in ["svref", "SVREF", "_cl_svref_"] do
    vec = eval(vec_node, env) |> Builtins.unwrap_mv_primary()
    idx = eval(idx_node, env) |> Builtins.unwrap_mv_primary()
    val = eval(val_node, env)
    unwrapped = Builtins.unwrap_mv_primary(val)
    Builtins.set_svref(vec, idx, unwrapped)
    val
  end

  defp eval_setf_pair(place, val_node, env) do
    case place do
      {:list, _pos, [op_node | _]} ->
        if setf_values_place?(op_node) do
          {_getter, setter} = prepare_setf_expansion(place, env)
          val = eval(val_node, env)
          invoke_setf_setter(setter, val, Builtins.unwrap_mv_primary(val))
        else
          {_getter, setter} = get_setf_expansion(place, env)
          val = eval(val_node, env)
          unwrapped = Builtins.unwrap_mv_primary(val)
          invoke_setf_setter(setter, val, unwrapped)
        end

      _ ->
        {_getter, setter} = get_setf_expansion(place, env)
        val = eval(val_node, env)
        unwrapped = Builtins.unwrap_mv_primary(val)
        setter.(unwrapped)
    end
  end

  defp setf_values_place?(op_node) do
    LispBeam.extract_op_name(op_node) in [:values, :VALUES, :_cl_values_]
  end

  defp do_eval_setf_place(place, val, env) do
    unwrapped = Builtins.unwrap_mv_primary(val)

    case place do
      {:list, _pos, [op_node | _]} ->
        if setf_values_place?(op_node) do
          vals = extract_values(val)
          place_args = elem(place, 2) |> tl()

          Enum.zip(
            place_args,
            vals ++ List.duplicate(nil, max(0, length(place_args) - length(vals)))
          )
          |> Enum.each(fn {p, v} -> do_eval_setf_place(p, v, env) end)

          Enum.take(vals, length(place_args)) |> Builtins.values()
        else
          {_getter, setter} = get_setf_expansion(place, env)
          invoke_setf_setter(setter, val, unwrapped)
          val
        end

      _ ->
        {_getter, setter} = get_setf_expansion(place, env)
        invoke_setf_setter(setter, val, unwrapped)
        val
    end
  end

  defp invoke_setf_setter(setter, value, primary) when is_function(setter, 2),
    do: setter.(value, primary)

  defp invoke_setf_setter(setter, _value, primary), do: setter.(primary)

  defp symbol_macro_expansion(symbol, env) do
    case env do
      %{{:symbol_macro, ^symbol} => expansion} ->
        expansion

      %{^symbol => _binding} ->
        nil

      _ ->
        Env.get_symbol_macro(symbol)
    end
  end

  defp do_fallback_setf_place(place, unwrapped, env) do
    case place do
      {:list, _pos, [op_node | place_args]} ->
        raw_op = LispBeam.extract_op_name(op_node)
        op = Env.normalize_name(local_operator_name(raw_op))
        setf_fn_sym = :"setf_#{op}"

        cond do
          Env.has_fun?(setf_fn_sym) ->
            args = [
              unwrapped
              | Enum.map(place_args, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
            ]

            Builtins.invoke_fn(Env.get_fun(setf_fn_sym), args)

          true ->
            [struct_node | _] = place_args
            struct_val = eval(struct_node, env) |> Builtins.unwrap_mv_primary()

            slot_name =
              case struct_val do
                {:struct, s_name, _tid} ->
                  s_prefix = "#{s_name}_"
                  op_str = to_string(op)

                  if String.starts_with?(op_str, s_prefix) do
                    String.replace_prefix(op_str, s_prefix, "") |> String.to_atom()
                  else
                    op
                  end

                _ ->
                  op
              end

            Builtins.set_struct_slot(struct_val, slot_name, unwrapped)
            unwrapped
        end

      _ ->
        unwrapped
    end
  end

  defp local_operator_name(op) when is_atom(op) do
    op
    |> Atom.to_string()
    |> String.split(~r/[:.]/, parts: 2)
    |> List.last()
    |> String.replace("-", "_")
    |> String.to_atom()
  end

  defp local_operator_name(op), do: op

  defp eval_psetq(args, env) do
    pairs = Enum.chunk_every(args, 2)

    evaluated =
      Enum.map(pairs, fn
        [var_node, val_node] ->
          {_getter, setter} = prepare_setf_expansion(var_node, env)
          val = eval(val_node, env) |> Builtins.unwrap_mv_primary()
          {setter, val}

        [var_node] ->
          {_getter, setter} = prepare_setf_expansion(var_node, env)
          {setter, nil}
      end)

    Enum.each(evaluated, fn {setter, val} ->
      invoke_setf_setter(setter, val, Builtins.unwrap_mv_primary(val))
    end)

    nil
  end

  defp eval_psetf(args, env) do
    pairs = Enum.chunk_every(args, 2)

    evaluated =
      Enum.map(pairs, fn
        [place, val_node] ->
          {_getter, setter} = prepare_setf_expansion(place, env)
          val = eval(val_node, env)
          {setter, val}

        [place] ->
          {_getter, setter} = prepare_setf_expansion(place, env)
          {setter, nil}
      end)

    Enum.each(evaluated, fn {setter, val} ->
      invoke_setf_setter(setter, val, Builtins.unwrap_mv_primary(val))
    end)

    nil
  end

  defp eval_incf(args, env) do
    case args do
      [place_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        old = getter.() |> Builtins.unwrap_mv_primary()
        new = Builtins.add_two(old, 1)
        setter.(new)
        new

      [place_node, delta_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        delta = eval(delta_node, env) |> Builtins.unwrap_mv_primary()
        old = getter.() |> Builtins.unwrap_mv_primary()
        new = Builtins.add_two(old, delta)
        setter.(new)
        new

      _ ->
        special_form_program_error(:incf)
    end
  end

  defp eval_decf(args, env) do
    case args do
      [place_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        old = getter.() |> Builtins.unwrap_mv_primary()
        new = Builtins.sub_two(old, 1)
        setter.(new)
        new

      [place_node, delta_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        delta = eval(delta_node, env) |> Builtins.unwrap_mv_primary()
        old = getter.() |> Builtins.unwrap_mv_primary()
        new = Builtins.sub_two(old, delta)
        setter.(new)
        new

      _ ->
        special_form_program_error(:decf)
    end
  end

  defp eval_push(args, env) do
    case args do
      [item_node, place_node] ->
        item_val = eval(item_node, env) |> Builtins.unwrap_mv_primary()
        {getter, setter} = get_setf_expansion(place_node, env)
        cur_val = getter.() |> Builtins.unwrap_mv_primary()
        new_list = [item_val | if(cur_val in [nil, []], do: [], else: cur_val)]
        setter.(new_list)
        new_list

      _ ->
        special_form_program_error(:push)
    end
  end

  defp eval_pushnew(args, env) do
    case args do
      [item_node, place_node | rest_opts] ->
        item_val = eval(item_node, env) |> Builtins.unwrap_mv_primary()
        {getter, setter} = get_setf_expansion(place_node, env)
        opt_vals = Enum.map(rest_opts, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
        cur_val = getter.() |> Builtins.unwrap_mv_primary()
        validate_list_place!(cur_val, :pushnew)
        new_list = Builtins.adjoin([item_val, cur_val | opt_vals])
        setter.(new_list)
        new_list

      _ ->
        nil
    end
  end

  defp eval_pop(args, env) do
    case args do
      [place_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        cur_val = getter.() |> Builtins.unwrap_mv_primary()
        validate_list_place!(cur_val, :pop)

        case cur_val do
          [head | tail] ->
            setter.(tail)
            head

          _ ->
            setter.(nil)
            nil
        end

      _ ->
        special_form_program_error(:pop)
    end
  end

  defp eval_remf(args, env) do
    case args do
      [place_node, ind_node] ->
        {getter, setter} = get_setf_expansion(place_node, env)
        ind_val = eval(ind_node, env) |> Builtins.unwrap_mv_primary()
        cur_val = getter.() |> Builtins.unwrap_mv_primary()
        validate_list_place!(cur_val, :remf)
        [new_plist, removed] = Builtins.rem_plist(cur_val, ind_val)

        if removed != nil and removed != false do
          setter.(new_plist)
        end

        removed

      _ ->
        special_form_program_error(:remf)
    end
  end

  defp eval_rotatef(args, env) do
    if length(args) > 1 do
      expansions = Enum.map(args, &prepare_setf_expansion(&1, env))

      vals =
        Enum.map(expansions, fn {getter, _setter} -> getter.() |> Builtins.unwrap_mv_primary() end)

      rotated_vals = tl(vals) ++ [hd(vals)]

      Enum.zip(expansions, rotated_vals)
      |> Enum.each(fn {{_getter, setter}, value} ->
        invoke_setf_setter(setter, value, value)
      end)
    end

    nil
  end

  defp eval_shiftf(args, env) do
    if length(args) > 1 do
      places = Enum.drop(args, -1)
      expansions = Enum.map(places, &prepare_setf_expansion(&1, env))

      place_values =
        Enum.map(expansions, fn {getter, _setter} -> getter.() |> Builtins.unwrap_mv_primary() end)

      final_values = eval(List.last(args), env)

      shifted_values = tl(place_values) ++ [final_values]

      Enum.zip(expansions, shifted_values)
      |> Enum.each(fn {{_getter, setter}, value} ->
        invoke_setf_setter(setter, value, Builtins.unwrap_mv_primary(value))
      end)

      hd(place_values)
    else
      special_form_program_error(:shiftf)
    end
  end

  defp prepare_setf_expansion({:list, _, [op_node | place_nodes]} = place, env) do
    if setf_values_place?(op_node) do
      expansions = Enum.map(place_nodes, &prepare_setf_expansion(&1, env))

      getter = fn ->
        values =
          Enum.map(expansions, fn {get, _set} -> get.() |> Builtins.unwrap_mv_primary() end)

        Builtins.values(values)
      end

      setter = fn raw, _primary ->
        values = extract_values(raw)
        padded = values ++ List.duplicate(nil, max(0, length(expansions) - length(values)))

        Enum.zip(expansions, padded)
        |> Enum.each(fn {{_get, set}, value} ->
          invoke_setf_setter(set, value, Builtins.unwrap_mv_primary(value))
        end)

        Builtins.values(Enum.take(padded, length(expansions)))
      end

      {getter, setter}
    else
      get_setf_expansion(place, env)
    end
  end

  defp prepare_setf_expansion(place, env), do: get_setf_expansion(place, env)

  defp eval_destructuring_bind([params_node, form_node | body_nodes], env) do
    val = eval(form_node, env)
    raw_args_sym = :__destruct_val__
    {bindings, _} = ExLisp.Macro.build_bindings(params_node, raw_args_sym, raw_args_sym)
    let_star = {:list, 1, [{:id, 1, ["let*"]}, {:list, 1, bindings} | body_nodes]}
    ref = make_ref()
    :erlang.put(ref, val)
    eval(let_star, Map.put(env, raw_args_sym, {:box, ref}))
  end

  # --- Loop constructs ---

  defp eval_loop(args, env) do
    if ExLisp.Loop.extended_loop?(args) do
      expanded = ExLisp.Loop.expand(args)
      eval(expanded, env)
    else
      tag = {:block, nil, make_ref()}
      new_env = Map.put(env, {:block, nil}, tag)

      try do
        eval_infinite_loop(args, new_env)
      catch
        {:block_return, ^tag, val} -> val
      end
    end
  end

  defp eval_infinite_loop(body, env) do
    eval_progn(body, env)
    eval_infinite_loop(body, env)
  end

  defp eval_dotimes(args, env) do
    case args do
      [{:list, _, [var_node, count_node | res_nodes]} | body_nodes] ->
        var_sym = LispBeam.extract_symbol_name(var_node)
        count = eval(count_node, env) |> Builtins.unwrap_mv_primary()

        res_node =
          case res_nodes do
            [r | _] -> r
            [] -> {:lit, nil}
          end

        tag = {:block, nil, make_ref()}
        block_env = Map.put(env, {:block, nil}, tag)
        var_ref = make_ref()
        loop_env = Map.put(block_env, var_sym, {:box, var_ref})

        try do
          if Enum.any?(body_nodes, &is_tag_elem?/1) do
            do_eval_dotimes_tagbody(0, count, var_ref, body_nodes, loop_env)
          else
            do_eval_dotimes(0, count, var_ref, body_nodes, loop_env)
          end

          :erlang.put(var_ref, count)
          eval(res_node, loop_env)
        catch
          {:block_return, ^tag, val} -> val
        end

      _ ->
        nil
    end
  end

  defp do_eval_dotimes(i, count, _var_ref, _body_nodes, _env) when i >= count, do: nil

  defp do_eval_dotimes(i, count, var_ref, body_nodes, env) do
    :erlang.put(var_ref, i)
    eval_progn(body_nodes, env)
    do_eval_dotimes(i + 1, count, var_ref, body_nodes, env)
  end

  defp do_eval_dotimes_tagbody(i, count, _var_ref, _body_nodes, _env) when i >= count, do: nil

  defp do_eval_dotimes_tagbody(i, count, var_ref, body_nodes, env) do
    :erlang.put(var_ref, i)
    eval_tagbody(body_nodes, env)
    do_eval_dotimes_tagbody(i + 1, count, var_ref, body_nodes, env)
  end

  defp eval_dolist(args, env) do
    case args do
      [{:list, _, [var_node, list_node | res_nodes]} | body_nodes] ->
        var_sym = LispBeam.extract_symbol_name(var_node)
        list_val = eval(list_node, env) |> Builtins.unwrap_mv_primary()

        res_node =
          case res_nodes do
            [r | _] -> r
            [] -> {:lit, nil}
          end

        tag = {:block, nil, make_ref()}
        block_env = Map.put(env, {:block, nil}, tag)
        var_ref = make_ref()
        loop_env = Map.put(block_env, var_sym, {:box, var_ref})

        items =
          case list_val do
            nil -> []
            l when is_list(l) -> l
            _ -> []
          end

        try do
          if Enum.any?(body_nodes, &is_tag_elem?/1) do
            Enum.each(items, fn item ->
              :erlang.put(var_ref, item)
              eval_tagbody(body_nodes, loop_env)
            end)
          else
            Enum.each(items, fn item ->
              :erlang.put(var_ref, item)
              eval_progn(body_nodes, loop_env)
            end)
          end

          :erlang.put(var_ref, nil)
          eval(res_node, loop_env)
        catch
          {:block_return, ^tag, val} -> val
        end

      _ ->
        nil
    end
  end

  defp eval_tagbody(elements, env) do
    raw_segments =
      Enum.reduce(elements, [{:__start__, []}], fn elem, acc ->
        if is_tag_elem?(elem) do
          tag = LispBeam.extract_symbol_name(elem)
          [{tag, []} | acc]
        else
          [{current_tag, exprs} | rest] = acc
          [{current_tag, [elem | exprs]} | rest]
        end
      end)
      |> Enum.map(fn {tag, exprs} -> {tag, Enum.reverse(exprs)} end)
      |> Enum.reverse()

    tag_order = Enum.map(raw_segments, &elem(&1, 0))
    tag_map = Map.new(raw_segments)
    tagbody_id = make_ref()

    tagbody_env =
      Enum.reduce(tag_order, env, fn tag, acc ->
        Map.put(acc, {:tag, tag}, tagbody_id)
      end)

    next_tag_map =
      tag_order
      |> Enum.chunk_every(2, 1, [nil])
      |> Enum.map(fn [curr, next] -> {curr, next} end)
      |> Map.new()

    run_tagbody_loop(:__start__, next_tag_map, tag_map, tagbody_env, tagbody_id)
    nil
  end

  defp is_tag_elem?({:list, _, _}), do: false
  defp is_tag_elem?({:quoted, _, _}), do: false
  defp is_tag_elem?(_), do: true

  defp run_tagbody_loop(nil, _next_tag_map, _tag_map, _env, _tagbody_id), do: nil

  defp run_tagbody_loop(current_tag, next_tag_map, tag_map, env, tagbody_id) do
    exprs = Map.get(tag_map, current_tag, [])
    next_tag = Map.get(next_tag_map, current_tag)

    try do
      eval_progn(exprs, env)
      run_tagbody_loop(next_tag, next_tag_map, tag_map, env, tagbody_id)
    catch
      {:lisp_go, ^tagbody_id, target_tag} ->
        run_tagbody_loop(target_tag, next_tag_map, tag_map, env, tagbody_id)

      {:lisp_go, nil, target_tag} ->
        if Map.has_key?(tag_map, target_tag) do
          run_tagbody_loop(target_tag, next_tag_map, tag_map, env, tagbody_id)
        else
          throw({:lisp_go, nil, target_tag})
        end
    end
  end

  # --- Condition & Error System ---

  defp eval_handler_bind([bindings_node | body_nodes], env) do
    binding_pairs =
      case bindings_node do
        {:list, _, list} -> list
        list when is_list(list) -> list
        _ -> []
      end

    handlers =
      Enum.map(binding_pairs, fn
        {:list, _, [type_node, fn_node | _]} ->
          {condition_type_spec(type_node, env), eval(fn_node, env)}

        [type_node, fn_node | _] ->
          {condition_type_spec(type_node, env), eval(fn_node, env)}
      end)

    ExLisp.Condition.push_handlers(handlers, fn -> eval_progn(body_nodes, env) end)
  end

  defp condition_type_spec(type_node, env) do
    case type_node do
      {:id, _, _} -> LispBeam.extract_symbol_name(type_node)
      {:keyword, _, _} -> LispBeam.extract_symbol_name(type_node)
      {:lit, value} when is_atom(value) -> LispBeam.extract_symbol_name(value)
      atom when is_atom(atom) -> atom
      _ -> eval(type_node, env)
    end
  end

  defp eval_handler_case([expr_node | clauses], env) do
    {no_error_clause, normal_clauses} =
      Enum.split_with(clauses, fn
        {:list, _, [type_spec | _]} ->
          LispBeam.extract_symbol_name(type_spec) in [:no_error, :_cl_no_error_, :":no-error"]

        [type_spec | _] ->
          LispBeam.extract_symbol_name(type_spec) in [:no_error, :_cl_no_error_, :":no-error"]

        _ ->
          false
      end)

    no_error_fn =
      case no_error_clause do
        [{:list, _, [_no_err_sym, params_node | body_nodes]} | _] ->
          {var_names, aux_specs} = handler_case_param_specs(params_node)

          fn result ->
            vals = extract_values(result)

            if length(vals) != length(var_names) do
              ExLisp.Condition.error(:program_error, "HANDLER-CASE argument count mismatch")
            end

            call_env = bind_required_params(env, var_names, vals)

            call_env =
              Enum.reduce(aux_specs, call_env, fn {var, init}, acc ->
                bind_lexical(acc, var, eval(init, acc))
              end)

            {_declarations, actual_body} = LispBeam.split_declarations(body_nodes)
            eval_progn(actual_body, call_env)
          end

        _ ->
          nil
      end

    parsed_clauses =
      Enum.map(normal_clauses, fn
        {:list, _, [type_spec, params_node | body_nodes]} ->
          type_name = condition_type_spec(type_spec, env)

          param_var =
            case params_node do
              {:list, _, [p | _]} -> LispBeam.extract_symbol_name(p)
              [p | _] -> LispBeam.extract_symbol_name(p)
              p when p != nil and p != [] -> LispBeam.extract_symbol_name(p)
              _ -> nil
            end

          handler_fn = fn cond_obj ->
            {declarations, actual_body} = LispBeam.split_declarations(body_nodes)
            specials = LispBeam.extract_special_vars(declarations)

            call_env =
              if param_var && param_var not in specials do
                ref = make_ref()
                :erlang.put(ref, cond_obj)
                Map.put(env, param_var, {:box, ref})
              else
                Map.delete(env, param_var)
              end

            if param_var in specials do
              Env.with_special_bindings([{param_var, cond_obj}], fn ->
                eval_progn(actual_body, call_env)
              end)
            else
              eval_progn(actual_body, call_env)
            end
          end

          {type_name, handler_fn}
      end)

    ExLisp.Condition.run_handler_case(fn -> eval(expr_node, env) end, parsed_clauses, no_error_fn)
  end

  defp eval_restart_bind([bindings_node | body_nodes], env) do
    binding_pairs =
      case bindings_node do
        {:list, _, list} -> list
        list when is_list(list) -> list
        _ -> []
      end

    restarts =
      Enum.map(binding_pairs, fn
        {:list, _, [name_node, fn_node | option_nodes]} ->
          build_restart_binding(name_node, fn_node, option_nodes, env)

        [name_node, fn_node | option_nodes] ->
          build_restart_binding(name_node, fn_node, option_nodes, env)
      end)

    ExLisp.Condition.push_restarts(restarts, fn -> eval_progn(body_nodes, env) end)
  end

  defp build_restart_binding(name_node, fn_node, option_nodes, env) do
    options =
      option_nodes
      |> Enum.chunk_every(2)
      |> Enum.reduce(%{}, fn
        [key_node, value_node], acc ->
          key =
            LispBeam.extract_symbol_name(key_node)
            |> Atom.to_string()
            |> String.trim_leading(":")
            |> String.to_atom()

          Map.put(acc, key, eval(value_node, env))

        _, acc ->
          acc
      end)

    %{
      name: LispBeam.extract_symbol_name(name_node),
      fun: eval(fn_node, env),
      expected_arity: restart_function_arity(fn_node),
      report: Map.get(options, :report_function),
      test: Map.get(options, :test_function),
      interactive: Map.get(options, :interactive_function)
    }
  end

  defp restart_function_arity(
         {:list, _, [{:id, _, [function_op]}, {:list, _, [{:id, _, [lambda_op]}, params | _]}]}
       )
       when function_op in ["function", "FUNCTION"] and lambda_op in ["lambda", "LAMBDA"] do
    case params do
      {:list, _, values} -> length(values)
      values when is_list(values) -> length(values)
      _ -> nil
    end
  end

  defp restart_function_arity(_), do: nil

  defp eval_restart_case([expr_node | clauses], env) do
    parsed_clauses =
      Enum.map(clauses, fn clause ->
        {name_node, params_node, rest_nodes} =
          case clause do
            {:list, _, [n, p | r]} -> {n, p, r}
            [n, p | r] -> {n, p, r}
            {:list, _, [n]} -> {n, nil, []}
            [n] -> {n, nil, []}
          end

        name = LispBeam.extract_symbol_name(name_node)
        {options, handler_body} = parse_restart_case_options(rest_nodes)

        handler_fn = fn args ->
          args_list = if is_list(args), do: args, else: [args]
          call_env = bind_restart_case_params(env, params_node, args_list)
          {_declarations, actual_body} = LispBeam.split_declarations(handler_body)
          eval_progn(actual_body, call_env)
        end

        report_val =
          case Keyword.get(options, :report) do
            nil -> nil
            rep_node when is_binary(rep_node) -> rep_node
            rep_node -> eval_function_designator(rep_node, env)
          end

        test_val =
          case Keyword.get(options, :test) do
            nil -> nil
            test_node -> eval_function_designator(test_node, env)
          end

        interactive_val =
          case Keyword.get(options, :interactive) do
            nil -> nil
            interactive_node -> eval_function_designator(interactive_node, env)
          end

        %{
          name: name,
          fun: handler_fn,
          expects_arg_list: true,
          report: report_val,
          test: test_val,
          interactive: interactive_val
        }
      end)

    ExLisp.Condition.run_restart_case(fn -> eval(expr_node, env) end, parsed_clauses)
  end

  defp eval_function_designator({:id, _, _} = node, env) do
    symbol = LispBeam.extract_symbol_name(node)

    case Map.get(env, {:fun, symbol}) do
      nil -> symbol
      function -> function
    end
  end

  defp eval_function_designator(node, env), do: eval(node, env)

  defp bind_restart_case_params(env, params_node, args) do
    params =
      case params_node do
        {:list, _, values} -> values
        values when is_list(values) -> values
        _ -> []
      end

    {call_env, _remaining, _mode} =
      Enum.reduce(params, {env, args, :required}, fn node, {call_env, remaining, mode} ->
        symbol = LispBeam.extract_symbol_name(node)

        cond do
          symbol == :"&optional" ->
            {call_env, remaining, :optional}

          symbol == :"&rest" ->
            {call_env, remaining, :rest}

          symbol == :"&key" ->
            {call_env, remaining, :key}

          symbol == :"&aux" ->
            {call_env, remaining, :aux}

          mode == :required ->
            case remaining do
              [value | rest] -> {bind_lexical(call_env, symbol, value), rest, mode}
              [] -> {bind_lexical(call_env, symbol, nil), remaining, mode}
            end

          mode == :optional ->
            case node do
              {:list, _, [var_node | defaults]} ->
                var = LispBeam.extract_symbol_name(var_node)
                default_node = List.first(defaults) || {:lit, nil}

                case remaining do
                  [value | rest] -> {bind_lexical(call_env, var, value), rest, mode}
                  [] -> {bind_lexical(call_env, var, eval(default_node, call_env)), [], mode}
                end

              _ ->
                case remaining do
                  [value | rest] -> {bind_lexical(call_env, symbol, value), rest, mode}
                  [] -> {bind_lexical(call_env, symbol, nil), [], mode}
                end
            end

          mode == :rest ->
            {bind_lexical(call_env, symbol, remaining), [], :after_rest}

          mode == :key ->
            var =
              case node do
                {:list, _, [var_node | _]} -> LispBeam.extract_symbol_name(var_node)
                _ -> symbol
              end

            key = var |> Atom.to_string() |> String.trim_leading("&") |> String.to_atom()
            value = parse_keyword_argument(remaining, key)
            {bind_lexical(call_env, var, value), remaining, mode}

          mode == :aux ->
            case node do
              {:list, _, [var_node, init_node]} ->
                var = LispBeam.extract_symbol_name(var_node)
                {bind_lexical(call_env, var, eval(init_node, call_env)), remaining, mode}

              _ ->
                {bind_lexical(call_env, symbol, nil), remaining, mode}
            end

          true ->
            {call_env, remaining, mode}
        end
      end)

    call_env
  end

  defp parse_keyword_argument(args, key) do
    args
    |> Enum.chunk_every(2)
    |> Enum.find_value(fn
      [key_node, value] ->
        atom = LispBeam.extract_symbol_name(key_node)
        normalized = atom |> Atom.to_string() |> String.trim_leading(":") |> String.to_atom()
        if atom == key or normalized == key, do: value

      _ ->
        nil
    end)
  end

  defp parse_restart_case_options(nodes) do
    do_parse_restart_case_options(nodes, [])
  end

  defp do_parse_restart_case_options([], acc), do: {Enum.reverse(acc), []}

  defp do_parse_restart_case_options([node, val | rest], acc) do
    key_name =
      case node do
        {:keyword, _, kw} -> to_string(kw)
        {:id, _, [kw]} -> to_string(kw)
        {:lit, kw} -> to_string(kw)
        {:atom, _, kw} -> to_string(kw)
        kw when is_atom(kw) or is_binary(kw) -> to_string(kw)
        _ -> nil
      end

    if key_name && (String.starts_with?(key_name, ":") or match?({:keyword, _, _}, node)) do
      key = key_name |> String.trim_leading(":") |> String.to_atom()
      do_parse_restart_case_options(rest, [{key, val} | acc])
    else
      {Enum.reverse(acc), [node, val | rest]}
    end
  end

  defp do_parse_restart_case_options(body_nodes, acc), do: {Enum.reverse(acc), body_nodes}

  defp eval_assert_loop(test_node, datum, env) do
    value = eval(test_node, env) |> Builtins.unwrap_mv_primary()

    if Builtins.truthy?(value) do
      :ok
    else
      ExLisp.Condition.cerror("Continue after the assertion", datum)
      eval_assert_loop(test_node, datum, env)
    end
  end

  defp catch_tag_equal?(left, right) do
    Builtins.eq(left, right) == :t or Builtins.equal(left, right) == :t
  end

  defp eval_define_condition([name_node, parents_node | rest_nodes], _env) do
    cond_name = LispBeam.extract_symbol_name(name_node)

    parents =
      case parents_node do
        {:list, _, p_list} ->
          Enum.map(p_list, &LispBeam.extract_symbol_name/1)

        {:quoted, _, p_list} when is_list(p_list) ->
          Enum.map(p_list, &LispBeam.extract_symbol_name/1)

        nil ->
          [:condition]

        _ ->
          [LispBeam.extract_symbol_name(parents_node)]
      end

    slot_nodes =
      case rest_nodes do
        [{:list, _pos, slots} | _] -> slots
        [slots | _] when is_list(slots) -> slots
        _ -> []
      end

    raw_slots =
      Enum.map(slot_nodes, fn
        {:list, _pos, [s_name_node | s_opts]} ->
          [LispBeam.extract_symbol_name(s_name_node) | Enum.map(s_opts, &eval_quote_node/1)]

        s_name_node ->
          LispBeam.extract_symbol_name(s_name_node)
      end)

    options_nodes =
      case rest_nodes do
        [_slots | opts] -> opts
        _ -> []
      end

    raw_opts =
      Enum.map(options_nodes, fn
        {:list, _pos, [opt_k | opt_v]} ->
          [LispBeam.extract_symbol_name(opt_k) | Enum.map(opt_v, &eval_quote_node/1)]

        opt ->
          LispBeam.extract_symbol_name(opt)
      end)

    ExLisp.Condition.define_condition(cond_name, parents, raw_slots, raw_opts)
    cond_name
  end

  # --- Streams & Files ---

  defp eval_with_open_file(args, env) do
    case args do
      [{:list, _, [stream_var_node, filespec_node | options]} | body_nodes] ->
        {_declarations, actual_body} = LispBeam.split_declarations(body_nodes)
        stream_var = LispBeam.extract_symbol_name(stream_var_node)
        filespec = eval(filespec_node, env) |> Builtins.unwrap_mv_primary()
        opt_args = Enum.map(options, &(eval(&1, env) |> Builtins.unwrap_mv_primary()))
        stream = Builtins.open(filespec, opt_args)
        ref = make_ref()
        :erlang.put(ref, stream)
        normalized_stream_var = ExLisp.Env.normalize_name(stream_var)
        stream_binding_key = {:exlisp_special_stream, normalized_stream_var}
        previous_stream_binding = Process.get(stream_binding_key)
        Process.put(stream_binding_key, stream)

        try do
          if special_earmuff?(stream_var) do
            Env.with_special_bindings([{stream_var, stream}], fn ->
              eval_progn(actual_body, Map.delete(env, stream_var))
            end)
          else
            call_env = Map.put(env, stream_var, {:box, ref})
            eval_progn(actual_body, call_env)
          end
        after
          if previous_stream_binding do
            Process.put(stream_binding_key, previous_stream_binding)
          else
            Process.delete(stream_binding_key)
          end

          Builtins.close(stream)
        end

      _ ->
        nil
    end
  end

  defp eval_with_open_stream(args, env) do
    case args do
      [{:list, _, [var_node, stream_node]} | body_nodes] ->
        {_declarations, actual_body} = LispBeam.split_declarations(body_nodes)
        var_sym = LispBeam.extract_symbol_name(var_node)
        stream = eval(stream_node, env) |> Builtins.unwrap_mv_primary()
        ref = make_ref()
        :erlang.put(ref, stream)
        previous_terminal_io = Process.get(:exlisp_terminal_io_stream)
        normalized_stream_var = ExLisp.Env.normalize_name(var_sym)
        stream_binding_key = {:exlisp_special_stream, normalized_stream_var}
        previous_stream_binding = Process.get(stream_binding_key)
        Process.put(stream_binding_key, stream)

        if special_earmuff?(var_sym) and String.contains?(Atom.to_string(var_sym), "terminal_io") do
          Process.put(:exlisp_terminal_io_stream, stream)
        end

        try do
          if special_earmuff?(var_sym) do
            Env.with_special_bindings([{var_sym, stream}], fn ->
              eval_progn(actual_body, Map.delete(env, var_sym))
            end)
          else
            call_env = Map.put(env, var_sym, {:box, ref})
            eval_progn(actual_body, call_env)
          end
        after
          if previous_terminal_io do
            Process.put(:exlisp_terminal_io_stream, previous_terminal_io)
          else
            Process.delete(:exlisp_terminal_io_stream)
          end

          if previous_stream_binding do
            Process.put(stream_binding_key, previous_stream_binding)
          else
            Process.delete(stream_binding_key)
          end

          Builtins.close(stream)
        end

      _ ->
        nil
    end
  end

  defp eval_with_input_from_string(args, env) do
    case args do
      [{:list, _, [var_node, string_node | option_nodes]} | body_nodes] ->
        var_sym = LispBeam.extract_symbol_name(var_node)
        str_val = eval(string_node, env) |> Builtins.unwrap_mv_primary()
        {_option_decls, actual_body} = LispBeam.split_declarations(body_nodes)

        option_pairs =
          option_nodes
          |> Enum.chunk_every(2)
          |> Enum.reduce([], fn
            [key_node, value_node], acc ->
              key = LispBeam.extract_symbol_name(key_node)
              [{key, eval(value_node, env) |> Builtins.unwrap_mv_primary()} | acc]

            _, acc ->
              acc
          end)
          |> Enum.reverse()

        options = Map.new(option_pairs)
        start_idx = Map.get(options, :start, 0) || 0
        end_idx = Map.get(options, :end)
        index_present = Map.has_key?(options, :index)
        stream = Builtins.make_string_input_stream(str_val, start_idx, end_idx)
        ref = make_ref()
        :erlang.put(ref, stream)
        previous_standard_input = Process.get(:exlisp_standard_input_stream)
        Process.put(:exlisp_standard_input_stream, stream)
        stream_binding_key = {:exlisp_special_stream, ExLisp.Env.normalize_name(var_sym)}
        previous_stream_binding = Process.get(stream_binding_key)
        Process.put(stream_binding_key, stream)

        try do
          result =
            if special_earmuff?(var_sym) do
              Env.with_special_bindings([{var_sym, stream}], fn ->
                eval_progn(actual_body, Map.delete(env, var_sym))
              end)
            else
              call_env = Map.put(env, var_sym, {:box, ref})
              eval_progn(actual_body, call_env)
            end

          if index_present do
            index_ast =
              option_nodes
              |> Enum.chunk_every(2)
              |> Enum.find_value(fn
                [key_node, value_node] ->
                  if LispBeam.extract_symbol_name(key_node) == :index, do: value_node

                _ ->
                  nil
              end)

            if index_ast do
              {_getter, setter} = get_setf_expansion(index_ast, env)
              setter.(ExLisp.Stream.file_position(stream))
            end
          end

          result
        after
          if previous_standard_input do
            Process.put(:exlisp_standard_input_stream, previous_standard_input)
          else
            Process.delete(:exlisp_standard_input_stream)
          end

          if previous_stream_binding do
            Process.put(stream_binding_key, previous_stream_binding)
          else
            Process.delete(stream_binding_key)
          end

          Builtins.close(stream)
        end

      _ ->
        nil
    end
  end

  defp eval_with_output_to_string(args, env) do
    case args do
      [{:list, _, [var_node | stream_options]} | body_nodes] ->
        var_sym = LispBeam.extract_symbol_name(var_node)
        {_option_decls, actual_body} = LispBeam.split_declarations(body_nodes)

        target =
          case stream_options do
            [target_node | _] ->
              eval(target_node, env) |> Builtins.unwrap_mv_primary()

            [] ->
              nil
          end

        stream_options
        |> Enum.drop(1)
        |> Enum.chunk_every(2)
        |> Enum.each(fn
          [_key_node, value_node] -> eval(value_node, env) |> Builtins.unwrap_mv_primary()
          _ -> :ok
        end)

        stream = Builtins.make_string_output_stream()
        ref = make_ref()
        :erlang.put(ref, stream)
        stream_binding_key = {:exlisp_special_stream, ExLisp.Env.normalize_name(var_sym)}
        previous_stream_binding = Process.get(stream_binding_key)
        Process.put(stream_binding_key, stream)

        try do
          result =
            if special_earmuff?(var_sym) do
              Env.with_special_bindings([{var_sym, stream}], fn ->
                eval_progn(actual_body, Map.delete(env, var_sym))
              end)
            else
              call_env = Map.put(env, var_sym, {:box, ref})
              eval_progn(actual_body, call_env)
            end

          output = Builtins.get_output_stream_string(stream)

          if is_nil(target) do
            output
          else
            String.to_charlist(output)
            |> Enum.each(fn code ->
              case Builtins.vector_push(ExLisp.Character.new(code), target) do
                nil -> raise ArgumentError, "Output string has no remaining capacity"
                _ -> :ok
              end
            end)

            result
          end
        after
          if previous_stream_binding do
            Process.put(stream_binding_key, previous_stream_binding)
          else
            Process.delete(stream_binding_key)
          end

          Builtins.close(stream)
        end

      _ ->
        nil
    end
  end

  defp eval_with_temporary_file([options_node | body_nodes], env) do
    options =
      case options_node do
        {:list, _, values} -> values
        values when is_list(values) -> values
        _ -> []
      end

    {stream_var, pathname_var, keep?} =
      options
      |> Enum.chunk_every(2)
      |> Enum.reduce({nil, nil, false}, fn
        [key_node, value_node], {stream, pathname, keep} ->
          case LispBeam.extract_symbol_name(key_node) do
            :stream -> {LispBeam.extract_symbol_name(value_node), pathname, keep}
            :pathname -> {stream, LispBeam.extract_symbol_name(value_node), keep}
            :keep -> {stream, pathname, eval(value_node, env) not in [nil, false]}
            _ -> {stream, pathname, keep}
          end

        _, acc ->
          acc
      end)

    path =
      Path.join(
        System.tmp_dir!(),
        "exlisp-#{System.unique_integer([:positive, :monotonic])}.tmp"
      )

    File.touch!(path)
    stream = ExLisp.Stream.open(path, [:direction, :output, :if_exists, :supersede])

    temp_env =
      [{stream_var, stream}, {pathname_var, ExLisp.Pathname.pathname(path)}]
      |> Enum.reject(fn {name, _value} -> is_nil(name) end)
      |> Enum.reduce(env, fn {name, value}, acc -> bind_lexical(acc, name, value) end)

    try do
      eval_progn(body_nodes, temp_env)
    after
      ExLisp.Stream.close(stream)
      unless keep?, do: File.rm(path)
    end
  end

  defp eval_with_mutex(args, env) do
    case args do
      [{:list, _, [mutex_node | _opts]} | body_nodes] ->
        mutex = eval(mutex_node, env) |> Builtins.unwrap_mv_primary()
        ExLisp.SBCLCompat.grab_mutex(mutex)

        try do
          eval_progn(body_nodes, env)
        after
          ExLisp.SBCLCompat.release_mutex(mutex)
        end

      _ ->
        nil
    end
  end

  # --- CLOS & Structs ---

  defp eval_defstruct([name_spec | slot_specs], env) do
    {struct_name, constructor_specs, conc_name} =
      case name_spec do
        {:list, _pos, [name | options]} ->
          struct_name = LispBeam.extract_symbol_name(name)

          {struct_name, Enum.filter(options, &defstruct_constructor_option?/1),
           defstruct_conc_name(options, :"#{struct_name}_")}

        _ ->
          struct_name = LispBeam.extract_symbol_name(name_spec)
          {struct_name, [], :"#{struct_name}_"}
      end

    parsed_slots =
      Enum.map(slot_specs, fn
        {:list, _pos, [slot_name]} ->
          {LispBeam.extract_symbol_name(slot_name), {:lit, nil}}

        {:list, _pos, [slot_name, default_val | _]} ->
          {LispBeam.extract_symbol_name(slot_name), default_val}

        slot_name ->
          {LispBeam.extract_symbol_name(slot_name), {:lit, nil}}
      end)

    if constructor_specs == [] do
      make_fn = fn passed_args ->
        defaults = materialize_struct_defaults(parsed_slots, passed_args, env)
        Builtins.make_struct(struct_name, defaults, passed_args)
      end

      Env.put_fun(:"make_#{struct_name}", ExLisp.Closure.new(make_fn, :"make_#{struct_name}"))
    else
      Enum.each(constructor_specs, fn spec ->
        define_struct_constructor(struct_name, parsed_slots, spec, env)
      end)
    end

    # <struct>-p
    p_fn = fn [s | _] ->
      case s do
        {:struct, ^struct_name, _} -> :t
        _ -> nil
      end
    end

    Env.put_fun(:"#{struct_name}_p", ExLisp.Closure.new(p_fn, :"#{struct_name}_p"))

    # copy-<struct>
    copy_fn = fn [s | _] -> Builtins.copy_struct(s) end
    Env.put_fun(:"copy_#{struct_name}", ExLisp.Closure.new(copy_fn, :"copy_#{struct_name}"))

    # <struct>-<slot> accessors
    Enum.each(parsed_slots, fn {slot, _} ->
      acc_fn = fn [s | _] -> Builtins.get_struct_slot(s, slot) end

      if conc_name != nil do
        accessor_name = :"#{conc_name}#{slot}"
        Env.put_fun(accessor_name, ExLisp.Closure.new(acc_fn, accessor_name))
      end
    end)

    struct_name
  end

  defp materialize_struct_defaults(slots, passed_args, env) do
    supplied = passed_args |> Builtins.parse_lisp_keywords() |> Keyword.keys() |> MapSet.new()

    Enum.map(slots, fn {slot, default_node} ->
      value =
        if MapSet.member?(supplied, slot) do
          nil
        else
          eval(default_node, env)
        end

      {slot, value}
    end)
  end

  defp defstruct_constructor_option?({:list, _, [option | _]}) do
    LispBeam.extract_symbol_name(option) == :constructor
  end

  defp defstruct_constructor_option?(_), do: false

  defp defstruct_conc_name(options, default) do
    case Enum.find(options, fn
           {:list, _, [option | _]} ->
             LispBeam.extract_symbol_name(option) == :conc_name

           _ ->
             false
         end) do
      {:list, _, [_option, prefix]} ->
        case LispBeam.extract_symbol_name(prefix) do
          nil -> nil
          name -> name
        end

      nil ->
        default
    end
  end

  defp define_struct_constructor(
         struct_name,
         slots,
         {:list, _, [_option]},
         env
       ) do
    define_struct_constructor_name(struct_name, slots, :"make_#{struct_name}", :keyword, env)
  end

  defp define_struct_constructor(_struct_name, _slots, {:list, _, [_option, nil]}, _env),
    do: :ok

  defp define_struct_constructor(
         _struct_name,
         _slots,
         {:list, _, [_option, {:lit, nil}]},
         _env
       ),
       do: :ok

  defp define_struct_constructor(
         struct_name,
         slots,
         {:list, _, [_option, name_node | params]},
         env
       ) do
    constructor_name = LispBeam.extract_symbol_name(name_node)

    parameter_nodes =
      case params do
        [{:list, _, parameter_list}] -> parameter_list
        [{:lit, nil}] -> []
        [nil] -> []
        [] -> :keyword
        _ -> params
      end

    define_struct_constructor_name(struct_name, slots, constructor_name, parameter_nodes, env)
  end

  defp define_struct_constructor_name(
         struct_name,
         slots,
         constructor_name,
         parameter_nodes,
         env
       ) do
    constructor =
      case parameter_nodes do
        :keyword ->
          fn passed_args ->
            defaults = materialize_struct_defaults(slots, passed_args, env)
            Builtins.make_struct(struct_name, defaults, passed_args)
          end

        nodes ->
          {required, keyword, aux} = parse_constructor_parameters(nodes)

          fn passed_args ->
            {required_values, keyword_args} = Enum.split(passed_args, length(required))
            provided = Builtins.parse_lisp_keywords(keyword_args)

            required_pairs =
              required
              |> Enum.zip(required_values)
              |> Enum.map(fn {name, value} ->
                {normalize_constructor_name(name), value}
              end)

            keyword_pairs =
              Enum.map(keyword, fn {name, default_node} ->
                normalized = normalize_constructor_name(name)

                {normalized,
                 if(
                   Keyword.has_key?(provided, normalized),
                   do: Keyword.fetch!(provided, normalized),
                   else: if(default_node, do: eval(default_node, env), else: nil)
                 )}
              end)

            aux_pairs =
              Enum.map(aux, fn {name, default_node} ->
                {normalize_constructor_name(name),
                 if(default_node, do: eval(default_node, env), else: nil)}
              end)

            kwargs =
              Enum.flat_map(required_pairs ++ keyword_pairs ++ aux_pairs, fn {name, value} ->
                [name, value]
              end)

            defaults = materialize_struct_defaults(slots, kwargs, env)
            Builtins.make_struct(struct_name, defaults, kwargs)
          end
      end

    Env.put_fun(
      constructor_name,
      ExLisp.Closure.new(constructor, constructor_name)
    )
  end

  defp parse_constructor_parameters(nodes) do
    Enum.reduce(nodes, {:required, [], [], []}, fn node, {mode, required, keyword, aux} ->
      name = if match?({:list, _, _}, node), do: elem(node, 2) |> hd(), else: node
      marker = LispBeam.extract_symbol_name(node)

      cond do
        marker == :"&key" ->
          {:key, required, keyword, aux}

        marker == :"&aux" ->
          {:aux, required, keyword, aux}

        mode == :required ->
          {mode, required ++ [LispBeam.extract_symbol_name(name)], keyword, aux}

        mode == :key ->
          {mode, required, keyword ++ [constructor_parameter_pair(node)], aux}

        mode == :aux ->
          {mode, required, keyword, aux ++ [constructor_parameter_pair(node)]}
      end
    end)
    |> then(fn {_mode, required, keyword, aux} -> {required, keyword, aux} end)
  end

  defp constructor_parameter_pair({:list, _, [name, default | _]}),
    do: {LispBeam.extract_symbol_name(name), default}

  defp constructor_parameter_pair(name), do: {LispBeam.extract_symbol_name(name), nil}

  defp normalize_constructor_name(name),
    do: name |> Atom.to_string() |> String.replace("-", "_") |> String.to_atom()

  defp eval_defclass([name_node, superclasses_node | rest], _env) do
    name = LispBeam.extract_symbol_name(name_node)

    supers =
      case superclasses_node do
        {:list, _, s_list} -> Enum.map(s_list, &LispBeam.extract_symbol_name/1)
        _ -> []
      end

    slots =
      case rest do
        [{:list, _, s_nodes} | _] -> s_nodes
        _ -> []
      end

    options =
      case rest do
        [_slots | opts] -> opts
        _ -> []
      end

    ExLisp.CLOS.register_class(name, supers, slots, options)
    name
  end

  defp eval_defgeneric([name_node, params_node | options], env) do
    name = LispBeam.extract_symbol_name(name_node)

    {method_options, generic_options} =
      Enum.split_with(options, fn
        {:list, _, [{:id, _, [option]} | _]} ->
          String.downcase(option) == "method"

        {:list, _, [{:keyword, _, option} | _]} ->
          option |> Atom.to_string() |> String.trim_leading(":") |> String.downcase() == "method"

        {:list, _, [{:lit, option} | _]} ->
          option |> Atom.to_string() |> String.trim_leading(":") |> String.downcase() == "method"

        _ ->
          false
      end)

    normalized_options =
      Enum.flat_map(generic_options, fn
        {:list, _, [key_node, value_node | _]} ->
          key = LispBeam.extract_symbol_name(key_node)

          if Atom.to_string(key) |> String.ends_with?("method_combination") do
            [{:method_combination, LispBeam.extract_symbol_name(value_node)}]
          else
            []
          end

        _ ->
          []
      end)

    ExLisp.CLOS.register_generic(name, params_node, normalized_options)

    Enum.each(method_options, fn
      {:list, _, [_method_node | rest]} ->
        eval_defmethod([name_node | rest], env)

      _ ->
        :ok
    end)

    name
  end

  defp eval_defmethod(args, env) do
    {name_node, qualifier, params_node, body_nodes} = extract_qualifier_and_rest(args)
    method_name = LispBeam.extract_symbol_name(name_node)

    param_list =
      case params_node do
        {:list, _pos, elems} -> elems
        elems when is_list(elems) -> elems
        _ -> []
      end

    {_param_names, raw_specializers} = parse_method_params(param_list, env)

    method_closure =
      create_closure(clean_method_params(params_node), body_nodes, env, method_name)

    method_fun =
      ExLisp.Closure.new(
        fn passed_args -> Builtins.invoke_fn(method_closure, passed_args) end,
        method_name,
        package: ExLisp.Package.current_package()
      )

    ExLisp.CLOS.register_method(method_name, qualifier, raw_specializers, method_fun)
    ExLisp.CLOS.generic_function_methods(method_name) |> List.first()
  end

  defp extract_qualifier_and_rest(args) do
    case args do
      [name_node, qual_node, params_node | body] ->
        case extract_qualifier(qual_node) do
          {:ok, q} -> {name_node, q, params_node, body}
          :error -> {name_node, nil, qual_node, [params_node | body]}
        end

      [name_node, params_node | body] ->
        {name_node, nil, params_node, body}

      [name_node] ->
        {name_node, nil, {:list, 1, []}, []}
    end
  end

  defp extract_qualifier(node) do
    case node do
      {:lit, kw} when is_atom(kw) ->
        str = kw |> Atom.to_string() |> String.trim_leading(":") |> String.downcase()
        if str in ["before", "after", "around"], do: {:ok, String.to_atom(str)}, else: :error

      {:keyword, _, kw} ->
        str = kw |> Atom.to_string() |> String.trim_leading(":") |> String.downcase()
        if str in ["before", "after", "around"], do: {:ok, String.to_atom(str)}, else: :error

      {:id, _, [str_id]} ->
        str = str_id |> String.trim_leading(":") |> String.downcase()
        {:ok, String.to_atom(str)}

      _ ->
        :error
    end
  end

  defp parse_method_params(param_list, env) do
    param_list
    |> Enum.take_while(fn node ->
      LispBeam.extract_symbol_name(node)
      |> case do
        marker when marker in [:"&optional", :"&rest", :"&key", :"&aux", :"&allow_other_keys"] ->
          false

        _ ->
          true
      end
    end)
    |> Enum.map(fn
      {:list, _pos, [p, {:list, _, [{:id, _, [eql_name]}, val_node]} | _]}
      when eql_name in ["eql", "EQL"] ->
        p_name = LispBeam.extract_symbol_name(p)
        val = eval(val_node, env) |> Builtins.unwrap_mv_primary()
        {p_name, {:eql, val}}

      {:list, _pos, [p, spec_node | _]} ->
        p_name = LispBeam.extract_symbol_name(p)
        spec = LispBeam.extract_symbol_name(spec_node)
        {p_name, spec}

      p ->
        p_name = LispBeam.extract_symbol_name(p)
        {p_name, :t}
    end)
    |> Enum.reduce({[], []}, fn {p_name, raw_spec}, {p_acc, raw_acc} ->
      {p_acc ++ [p_name], raw_acc ++ [raw_spec]}
    end)
  end

  defp clean_method_params({:list, pos, params}) do
    {cleaned, _required} =
      Enum.reduce(params, {[], true}, fn parameter, {acc, required?} ->
        marker =
          LispBeam.extract_symbol_name(parameter) in [
            :"&optional",
            :"&rest",
            :"&key",
            :"&aux",
            :"&allow_other_keys"
          ]

        cleaned =
          case {required?, parameter} do
            {true, {:list, _parameter_pos, [parameter_node, _specializer | _]}} ->
              parameter_node

            _ ->
              parameter
          end

        {[cleaned | acc], required? and not marker}
      end)

    {:list, pos, Enum.reverse(cleaned)}
  end

  defp clean_method_params(params), do: params

  defp extract_deftype_params({:list, _pos, elems}),
    do: Enum.map(elems, &extract_symbol_or_spec/1)

  defp extract_deftype_params({:quoted, _pos, elems}),
    do: Enum.map(elems, &extract_symbol_or_spec/1)

  defp extract_deftype_params([]), do: []
  defp extract_deftype_params(nil), do: []
  defp extract_deftype_params(other), do: [extract_symbol_or_spec(other)]

  defp extract_symbol_or_spec({:list, _pos, [var, def_val | _]}) do
    [LispBeam.extract_symbol_name(var), eval_ast_to_lit(def_val)]
  end

  defp extract_symbol_or_spec(node), do: LispBeam.extract_symbol_name(node)

  defp eval_ast_to_lit({:lit, v}), do: v
  defp eval_ast_to_lit({:id, _, [s]}), do: String.to_atom(s)
  defp eval_ast_to_lit({:quoted, _, node}), do: eval_ast_to_lit(node)
  defp eval_ast_to_lit(_), do: :*

  # --- Flet / Labels / Macrolet / Symbol-macrolet ---

  defp eval_flet([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    fn_defs = LispBeam.extract_fn_bindings(bindings_node)

    closures =
      Enum.map(fn_defs, fn {name, params_node, fn_body} ->
        closure = create_closure(params_node, fn_body, env, name)
        {{:fun, name}, closure}
      end)

    new_env = Map.merge(env, Map.new(closures)) |> Map.drop(specials)
    eval_progn(actual_body, new_env)
  end

  defp eval_flet([], _env), do: nil

  defp eval_labels([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    fn_defs = LispBeam.extract_fn_bindings(bindings_node)
    dispatcher_ref = make_ref()

    closures =
      Enum.map(fn_defs, fn {name, _params, _} ->
        wrapper = fn args_list ->
          actual_env = :erlang.get(dispatcher_ref)
          fun = Map.get(actual_env, {:fun, name})
          Builtins.invoke_fn(fun, args_list)
        end

        {{:fun, name}, ExLisp.Closure.new(wrapper, name)}
      end)

    rec_env = Map.merge(env, Map.new(closures))

    actual_closures =
      Enum.map(fn_defs, fn {name, params_node, fn_body} ->
        closure = create_closure(params_node, fn_body, rec_env, name)
        {{:fun, name}, closure}
      end)

    final_env = Map.merge(rec_env, Map.new(actual_closures)) |> Map.drop(specials)
    :erlang.put(dispatcher_ref, final_env)

    try do
      eval_progn(actual_body, final_env)
    after
      :erlang.erase(dispatcher_ref)
    end
  end

  defp eval_labels([], _env), do: nil

  defp eval_macrolet([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    macro_defs = LispBeam.extract_fn_bindings(bindings_node)

    macro_bindings =
      Enum.map(macro_defs, fn {name, params_node, fn_body} ->
        lambda_ast = ExLisp.Macro.build_macro_lambda(params_node, fn_body)
        macro_fun = eval(lambda_ast, env)
        {{:macro, name}, macro_fun}
      end)

    new_env = Map.merge(env, Map.new(macro_bindings)) |> Map.drop(specials)
    eval_progn(actual_body, new_env)
  end

  defp eval_macrolet([], _env), do: nil

  defp eval_symbol_macrolet([bindings_node | body_nodes], env) do
    {decls, actual_body} = LispBeam.split_declarations(body_nodes)
    specials = LispBeam.extract_special_vars(decls)
    bindings = LispBeam.extract_bindings(bindings_node)

    macro_bindings =
      Enum.map(bindings, fn {sym, expansion_ast} ->
        {{:symbol_macro, sym}, expansion_ast}
      end)

    new_env = Map.merge(env, Map.new(macro_bindings)) |> Map.drop(specials)
    eval_progn(actual_body, new_env)
  end

  defp eval_symbol_macrolet([], _env), do: nil

  defp eval_with_accessors([slots_node, instance_node | body], env) do
    instance = eval(instance_node, env) |> Builtins.unwrap_mv_primary()
    temp_var = :"__with_accessors_#{System.unique_integer([:positive])}"
    base_env = bind_lexical(env, temp_var, instance)

    macros =
      LispBeam.extract_bindings(slots_node)
      |> Map.new(fn {variable, accessor_node} ->
        accessor = LispBeam.extract_symbol_name(accessor_node)

        expansion =
          {:list, 1,
           [
             {:id, 1, [Atom.to_string(accessor)]},
             {:id, 1, [Atom.to_string(temp_var)]}
           ]}

        {{:symbol_macro, variable}, expansion}
      end)

    eval_progn(body, Map.merge(base_env, macros))
  end

  defp eval_with_accessors(_, _env), do: nil

  defp eval_with_slots([slots_node, instance_node | body], env) do
    instance = eval(instance_node, env) |> Builtins.unwrap_mv_primary()
    temp_var = :"__with_slots_#{System.unique_integer([:positive])}"
    base_env = bind_lexical(env, temp_var, instance)

    macros =
      slot_bindings(slots_node)
      |> Map.new(fn {variable, slot} ->
        expansion =
          {:list, 1,
           [
             {:id, 1, ["slot-value"]},
             {:id, 1, [Atom.to_string(temp_var)]},
             {:list, 1, [{:id, 1, ["quote"]}, {:id, 1, [Atom.to_string(slot)]}]}
           ]}

        {{:symbol_macro, variable}, expansion}
      end)

    eval_progn(body, Map.merge(base_env, macros))
  end

  defp eval_with_slots(_, _env), do: nil

  defp eval_with_hash_table_iterator([binding_node | body], env) do
    case binding_node do
      {:list, _, [name_node, table_node]} ->
        name = LispBeam.extract_symbol_name(name_node)
        table = eval(table_node, env) |> Builtins.unwrap_mv_primary()
        iterator = Builtins.hash_table_iterator(table)
        {_declarations, actual_body} = LispBeam.split_declarations(body)
        hidden_name = :"__hash_iterator_#{System.unique_integer([:positive])}"
        macro = ExLisp.Closure.new(fn _ -> [hidden_name] end, name)
        ExLisp.Env.put_macro(name, macro)

        try do
          eval_progn(actual_body, Map.put(env, {:fun, hidden_name}, iterator))
        after
          ExLisp.Env.delete_macro(name)
        end

      _ ->
        nil
    end
  end

  defp eval_with_hash_table_iterator(_, _env), do: nil

  defp eval_define_setf_expander([name_node, params_node | body_nodes], env) do
    name = LispBeam.extract_symbol_name(name_node)
    {doc, effective_body} = extract_declaration_documentation(body_nodes)

    named_body = [
      {:list, 1, [{:id, 1, ["block"]}, {:id, 1, [to_string(name)]} | effective_body]}
    ]

    expander = eval(ExLisp.Macro.build_macro_lambda(params_node, named_body), env)
    Env.put_setf_expander(name, expander)
    if doc, do: Builtins.set_documentation(name, :setf, doc)
    name
  end

  defp eval_define_setf_expander(_, _env), do: nil

  defp eval_defsetf([accessor_node, {:id, _, _} = update_node | rest], _env) do
    name = LispBeam.extract_symbol_name(accessor_node)
    update = LispBeam.extract_symbol_name(update_node)
    doc = rest |> List.first() |> extract_docstring()

    expander =
      ExLisp.Closure.new(
        fn [access_args, whole] ->
          temps = Enum.map(access_args, fn _ -> Builtins.gensym("T") end)
          store = Builtins.gensym("S")
          setter = [update | temps ++ [store]]
          [:_values_, [temps, access_args, [store], setter, whole]]
        end,
        :"setf_expander_#{name}"
      )

    Env.put_setf_expander(name, expander)
    if doc, do: Builtins.set_documentation(name, :setf, doc)
    name
  end

  defp eval_defsetf([accessor_node, params_node, stores_node | body_nodes], env) do
    name = LispBeam.extract_symbol_name(accessor_node)
    params = setf_parameter_nodes(params_node)
    stores = setf_parameter_nodes(stores_node)
    {doc, effective_body} = extract_declaration_documentation(body_nodes)

    lambda =
      {:list, 1,
       [
         {:id, 1, ["lambda"]},
         {:list, 1, params ++ stores},
         {:list, 1, [{:id, 1, ["block"]}, {:id, 1, [to_string(name)]} | effective_body]}
       ]}

    body_fun = eval(lambda, env)

    expander =
      ExLisp.Closure.new(
        fn [access_args, whole] ->
          temps = Enum.map(access_args, fn _ -> Builtins.gensym("T") end)
          store_vars = Enum.map(stores, fn _ -> Builtins.gensym("S") end)
          setter = Builtins.invoke_fn(body_fun, temps ++ store_vars)
          [:_values_, [temps, access_args, store_vars, setter, whole]]
        end,
        :"setf_expander_#{name}"
      )

    Env.put_setf_expander(name, expander)
    if doc, do: Builtins.set_documentation(name, :setf, doc)
    name
  end

  defp eval_defsetf(_, _env), do: nil

  defp setf_parameter_nodes({:list, _, nodes}), do: nodes
  defp setf_parameter_nodes(nodes) when is_list(nodes), do: nodes
  defp setf_parameter_nodes(_), do: []

  defp extract_declaration_documentation(body_nodes) do
    {declarations, body} = LispBeam.split_declarations(body_nodes)

    case body do
      [doc_node | rest] ->
        case extract_docstring(doc_node) do
          doc when is_binary(doc) -> {doc, declarations ++ rest}
          nil -> {nil, body_nodes}
        end

      _ ->
        {nil, body_nodes}
    end
  end

  defp defpackage_designator({:lit, value}), do: value
  defp defpackage_designator({:lit, _pos, value}), do: value
  defp defpackage_designator({:atom, _pos, value}), do: value
  defp defpackage_designator({:keyword, _pos, value}), do: value
  defp defpackage_designator(node), do: LispBeam.extract_symbol_name(node)

  defp eval_with_package_iterator([binding_node | body], env) do
    case binding_node do
      {:list, _, [name_node, packages_node | type_nodes]} ->
        name = LispBeam.extract_symbol_name(name_node)
        packages = eval(packages_node, env) |> Builtins.unwrap_mv_primary()

        if type_nodes == [] do
          ExLisp.Condition.error(:program_error, "WITH-PACKAGE-ITERATOR requires symbol types")
        end

        types = Enum.map(type_nodes, &eval(&1, env))
        iterator = ExLisp.Package.package_iterator(packages, types)
        eval_progn(body, Map.put(env, {:fun, name}, iterator))

      _ ->
        nil
    end
  end

  defp eval_with_package_iterator(_, _env), do: nil

  defp eval_do_symbols([binding_node | body], type, env) do
    case symbol_iteration_bindings(binding_node) do
      {var, package_node, result_node} ->
        package = eval(package_node, env) |> Builtins.unwrap_mv_primary()
        {declarations, actual_body} = LispBeam.split_declarations(body)
        special_vars = declared_special_vars(declarations)
        iteration_env = Map.drop(env, special_vars)

        entries =
          ExLisp.Package.package_iterator(
            package,
            if(type == :present,
              do: [:internal, :external, :inherited],
              else: [:external]
            )
          )

        evaluate_symbol_iteration(entries, var, actual_body, result_node, iteration_env)

      :error ->
        nil
    end
  end

  defp eval_do_symbols(_, _, _), do: nil

  defp eval_do_all_symbols([binding_node | body], env) do
    case all_symbol_iteration_bindings(binding_node) do
      {var, result_node} ->
        {declarations, actual_body} = LispBeam.split_declarations(body)
        special_vars = declared_special_vars(declarations)
        iteration_env = Map.drop(env, special_vars)

        iterator =
          ExLisp.Package.package_iterator(ExLisp.Package.list_all_packages(), [
            :internal,
            :external
          ])

        evaluate_symbol_iteration(iterator, var, actual_body, result_node, iteration_env)

      _ ->
        nil
    end
  end

  defp eval_do_all_symbols(_, _), do: nil

  defp symbol_iteration_bindings({:list, _, [variable | rest]}) do
    case rest do
      [package, result] -> {LispBeam.extract_symbol_name(variable), package, result}
      [package] -> {LispBeam.extract_symbol_name(variable), package, {:lit, nil}}
      [] -> {LispBeam.extract_symbol_name(variable), nil, {:lit, nil}}
      _ -> :error
    end
  end

  defp symbol_iteration_bindings(_), do: :error

  defp all_symbol_iteration_bindings({:list, _, [variable]}) do
    {LispBeam.extract_symbol_name(variable), {:lit, nil}}
  end

  defp all_symbol_iteration_bindings({:list, _, [variable, result]}) do
    {LispBeam.extract_symbol_name(variable), result}
  end

  defp all_symbol_iteration_bindings(_), do: :error

  defp iterate_symbols(iterator, variable, body, env) do
    case iterator.() do
      [:_values_, [more, symbol | _]] when more in [:t, true] ->
        eval_tagbody(body, bind_lexical(env, variable, symbol))
        iterate_symbols(iterator, variable, body, env)

      _ ->
        nil
    end
  end

  defp evaluate_symbol_iteration(iterator, variable, body, result_node, env) do
    tag = {:block, nil, make_ref()}
    loop_env = Map.put(env, {:block, nil}, tag)

    try do
      iterate_symbols(iterator, variable, body, loop_env)
      eval(result_node, bind_lexical(loop_env, variable, nil))
    catch
      {:block_return, ^tag, val} -> val
    end
  end

  defp declared_special_vars(declarations) do
    declarations
    |> Enum.flat_map(fn
      {:list, _, [{:id, _, [op]} | declaration_nodes]} when op in ["declare", "DECLARE"] ->
        declaration_nodes

      _ ->
        []
    end)
    |> Enum.flat_map(fn
      {:list, _, [{:id, _, [op]} | vars]} when op in ["special", "SPECIAL"] ->
        Enum.map(vars, &LispBeam.extract_symbol_name/1)

      _ ->
        []
    end)
  end

  defp slot_bindings({:list, _, elements}), do: Enum.map(elements, &parse_slot_binding/1)

  defp slot_bindings(elements) when is_list(elements),
    do: Enum.map(elements, &parse_slot_binding/1)

  defp slot_bindings(_), do: []

  defp parse_slot_binding({:list, _, [variable, slot]}),
    do: {LispBeam.extract_symbol_name(variable), LispBeam.extract_symbol_name(slot)}

  defp parse_slot_binding(variable) do
    symbol = LispBeam.extract_symbol_name(variable)
    {symbol, symbol}
  end

  defp bind_lexical(env, name, value) do
    ref = make_ref()
    :erlang.put(ref, value)
    binding = {:box, ref}

    lexical_aliases(name)
    |> Enum.reduce(env, fn alias_name, acc -> Map.put(acc, alias_name, binding) end)
  end

  defp lexical_aliases(name) when is_atom(name) do
    str = Atom.to_string(name)

    [
      name,
      str |> String.replace("-", "_") |> String.to_atom(),
      str |> String.replace("_", "-") |> String.to_atom()
    ]
    |> Enum.uniq()
  end

  defp lexical_aliases(name), do: [name]

  # --- Function / Closure creation ---

  defp eval_function(args, env) do
    case args do
      [{:list, _pos, [lambda_op | lambda_args]}] ->
        if LispBeam.extract_op_name(lambda_op) in [:lambda, :_cl_lambda_] do
          case lambda_args do
            [params_node | body_nodes] -> create_closure(params_node, body_nodes, env, nil)
            _ -> nil
          end
        else
          fn_sym = LispBeam.extract_symbol_name(lambda_op)
          lookup_function_symbol(fn_sym, env)
        end

      [fn_node] ->
        fn_sym = LispBeam.extract_symbol_name(fn_node)
        lookup_function_symbol(fn_sym, env)

      _ ->
        nil
    end
  end

  defp lookup_function_symbol(fn_sym, env) when is_atom(fn_sym) do
    cond do
      Map.has_key?(env, {:fun, fn_sym}) ->
        Map.get(env, {:fun, fn_sym})

      true ->
        case BuiltinFunction.canonical_name(fn_sym) do
          {:ok, c} ->
            builtin_function_object(c)

          :error ->
            if Env.has_fun?(fn_sym) do
              Env.get_fun(fn_sym)
            else
              fn_sym
            end
        end
    end
  end

  defp builtin_function_object(name) do
    key = {:exlisp_builtin_function_object, name}

    case :persistent_term.get(key, nil) do
      nil ->
        function =
          ExLisp.Closure.new(
            fn args -> Builtins.invoke_fn(name, args) end,
            name,
            compiled: true
          )

        :persistent_term.put(key, function)
        function

      function ->
        function
    end
  end

  @doc """
  Creates a closure function wrapping parameter binding and body evaluation.
  """
  def create_closure(params_node, body_nodes, captured_env, name \\ nil) do
    body_nodes = prepare_load_time_values(body_nodes, captured_env)
    has_return = name != nil and body_has_block_return?(body_nodes, name)
    tag = if has_return, do: {:block, name, make_ref()}, else: nil
    snapshotted_env = snapshot_env(captured_env)
    lambda_ast = {:list, 1, [{:id, 1, ["lambda"]}, params_node | body_nodes]}

    if LispBeam.has_lambda_list_keywords?(params_node) do
      # Use Macro.build_bindings to expand &optional, &rest, &key, etc.
      args_sym = :__fn_args__
      {bindings, _} = ExLisp.Macro.build_bindings(params_node, args_sym, args_sym)

      let_star_body =
        {:list, 1,
         [
           {:id, 1, ["let*"]},
           {:list, 1, bindings}
           | body_nodes
         ]}

      fun =
        if has_return do
          fn passed_args ->
            ref = make_ref()
            :erlang.put(ref, passed_args)

            call_env =
              Map.put(snapshotted_env, args_sym, {:box, ref}) |> Map.put({:block, name}, tag)

            try do
              eval(let_star_body, call_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end
        else
          fn passed_args ->
            ref = make_ref()
            :erlang.put(ref, passed_args)
            call_env = Map.put(snapshotted_env, args_sym, {:box, ref})
            eval(let_star_body, call_env)
          end
        end

      ExLisp.Closure.new(fun, name,
        ast: lambda_ast,
        env: snapshotted_env,
        params: params_node,
        body: body_nodes,
        compiled: false
      )
    else
      param_names = LispBeam.extract_param_names(params_node)
      {decls, _actual_body} = LispBeam.split_declarations(body_nodes)

      special_names =
        declared_special_vars(decls)
        |> Enum.concat(Enum.filter(param_names, &Env.specialp/1))
        |> Enum.uniq()

      mutated_params = LispBeam.mutated_vars(body_nodes)

      boxed_params? =
        Enum.any?(param_names, &(&1 in special_names)) or
          Enum.any?(param_names, &MapSet.member?(mutated_params, &1))

      case {param_names, has_return} do
        {[], false} ->
          fn -> eval_progn(body_nodes, snapshotted_env) end

        {[], true} ->
          block_env = Map.put(snapshotted_env, {:block, name}, tag)

          fn ->
            try do
              eval_progn(body_nodes, block_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end

        {[p1], false} when not boxed_params? ->
          fn a ->
            call_env = Map.put(snapshotted_env, p1, a)
            eval_progn(body_nodes, call_env)
          end

        {[p1], true} when not boxed_params? ->
          fn a ->
            call_env = snapshotted_env |> Map.put(p1, a) |> Map.put({:block, name}, tag)

            try do
              eval_progn(body_nodes, call_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end

        {[p1, p2], false} when not boxed_params? ->
          fn a, b ->
            call_env = snapshotted_env |> Map.put(p1, a) |> Map.put(p2, b)
            eval_progn(body_nodes, call_env)
          end

        {[p1, p2], true} when not boxed_params? ->
          fn a, b ->
            call_env =
              snapshotted_env
              |> Map.put(p1, a)
              |> Map.put(p2, b)
              |> Map.put({:block, name}, tag)

            try do
              eval_progn(body_nodes, call_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end

        {[p1, p2, p3], false} when not boxed_params? ->
          fn a, b, c ->
            call_env =
              snapshotted_env
              |> Map.put(p1, a)
              |> Map.put(p2, b)
              |> Map.put(p3, c)

            eval_progn(body_nodes, call_env)
          end

        {[p1, p2, p3], true} when not boxed_params? ->
          fn a, b, c ->
            call_env =
              snapshotted_env
              |> Map.put(p1, a)
              |> Map.put(p2, b)
              |> Map.put(p3, c)
              |> Map.put({:block, name}, tag)

            try do
              eval_progn(body_nodes, call_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end

        {[p1, p2, p3, p4], false} when not boxed_params? ->
          fn a, b, c, d ->
            call_env =
              snapshotted_env
              |> Map.put(p1, a)
              |> Map.put(p2, b)
              |> Map.put(p3, c)
              |> Map.put(p4, d)

            eval_progn(body_nodes, call_env)
          end

        {[p1, p2, p3, p4], true} when not boxed_params? ->
          fn a, b, c, d ->
            call_env =
              snapshotted_env
              |> Map.put(p1, a)
              |> Map.put(p2, b)
              |> Map.put(p3, c)
              |> Map.put(p4, d)
              |> Map.put({:block, name}, tag)

            try do
              eval_progn(body_nodes, call_env)
            catch
              {:block_return, ^tag, val} -> val
            end
          end

        _ ->
          base_fun = fn passed_args ->
            norm_args = normalize_raw_args(passed_args)

            if length(norm_args) != length(param_names) do
              ExLisp.Condition.error(
                :program_error,
                "Invalid argument count for #{name || :lambda}: expected #{length(param_names)}, got #{length(norm_args)}"
              )
            end

            padded =
              norm_args ++ List.duplicate(nil, max(0, length(param_names) - length(norm_args)))

            bindings = Enum.zip(param_names, padded)

            call_env =
              Enum.reduce(bindings, snapshotted_env, fn {p_name, val}, acc ->
                ref = make_ref()
                :erlang.put(ref, val)
                Map.put(acc, p_name, {:box, ref})
              end)

            if has_return do
              block_env = Map.put(call_env, {:block, name}, tag)

              try do
                eval_progn(body_nodes, block_env)
              catch
                {:block_return, ^tag, val} -> val
              end
            else
              eval_progn(body_nodes, call_env)
            end
          end

          case length(param_names) do
            0 ->
              fn -> base_fun.([]) end

            1 ->
              fn a -> base_fun.([a]) end

            2 ->
              fn a, b -> base_fun.([a, b]) end

            3 ->
              fn a, b, c -> base_fun.([a, b, c]) end

            4 ->
              fn a, b, c, d -> base_fun.([a, b, c, d]) end

            5 ->
              fn a, b, c, d, e -> base_fun.([a, b, c, d, e]) end

            6 ->
              fn a, b, c, d, e, f -> base_fun.([a, b, c, d, e, f]) end

            7 ->
              fn a, b, c, d, e, f, g -> base_fun.([a, b, c, d, e, f, g]) end

            8 ->
              fn a, b, c, d, e, f, g, h -> base_fun.([a, b, c, d, e, f, g, h]) end

            _ ->
              ExLisp.Closure.new(base_fun, name,
                ast: lambda_ast,
                env: snapshotted_env,
                params: params_node,
                body: body_nodes,
                compiled: false
              )
          end
      end
    end
  end

  @doc false
  def prepare_load_time_values(nodes, env) when is_list(nodes) do
    Enum.map(nodes, &prepare_load_time_value(&1, env))
  end

  @doc false
  def prepare_load_time_value(
        {:list, pos, [{:id, op_pos, [op]} | args]},
        env
      )
      when op in ["load-time-value", "load_time_value", "LOAD-TIME-VALUE", "LOAD_TIME_VALUE"] do
    case args do
      [form | _] -> {:lit, eval(form, env)}
      _ -> {:list, pos, [{:id, op_pos, [op]}]}
    end
  end

  def prepare_load_time_value({:quoted, _, _} = quoted, _env), do: quoted

  def prepare_load_time_value({:list, pos, elements}, env) do
    {:list, pos, Enum.map(elements, &prepare_load_time_value(&1, env))}
  end

  def prepare_load_time_value({:dotted_list, pos, elements, tail}, env) do
    {:dotted_list, pos, Enum.map(elements, &prepare_load_time_value(&1, env)),
     prepare_load_time_value(tail, env)}
  end

  def prepare_load_time_value({:vector, pos, elements}, env) do
    {:vector, pos, Enum.map(elements, &prepare_load_time_value(&1, env))}
  end

  def prepare_load_time_value(other, _env), do: other

  defp validate_the_result!(val, [:values | specs]) do
    values = extract_values(val)

    unless values_typespec_match?(values, specs) do
      ExLisp.Condition.error(:type_error, datum: val, expected_type: [:values | specs])
    end
  end

  defp validate_the_result!(val, typespec) do
    unwrapped = Builtins.unwrap_mv_primary(val)

    unless ExLisp.Type.typep(unwrapped, typespec) do
      ExLisp.Condition.error(:type_error, datum: unwrapped, expected_type: typespec)
    end
  end

  defp values_typespec_match?(values, specs), do: match_values_types(values, specs, :required)

  defp match_values_types([], [], _mode), do: true
  defp match_values_types([], [:"&optional" | _], :required), do: true
  defp match_values_types([], [:"&rest", _], mode) when mode in [:required, :optional], do: true
  defp match_values_types(_values, [], _mode), do: false

  defp match_values_types(values, [:"&optional" | specs], :required),
    do: match_values_types(values, specs, :optional)

  defp match_values_types(values, [:"&rest", spec], _mode),
    do: Enum.all?(values, &ExLisp.Type.typep(&1, spec))

  defp match_values_types([], _specs, :required), do: false
  defp match_values_types([], _specs, :optional), do: true

  defp match_values_types([value | values], [spec | specs], mode) do
    ExLisp.Type.typep(value, spec) and match_values_types(values, specs, mode)
  end

  defp validate_bindings_form!(_name, [bindings | _]) when is_list(bindings), do: :ok

  defp validate_bindings_form!(_name, [{:list, _, _bindings} | _]), do: :ok

  defp validate_bindings_form!(name, _args), do: special_form_program_error(name)

  defp validate_pair_form!(name, args) do
    if rem(length(args), 2) != 0, do: special_form_program_error(name)
  end

  defp validate_pushnew_form!([_item, _place | options]) do
    if rem(length(options), 2) != 0, do: special_form_program_error(:pushnew)
  end

  defp validate_pushnew_form!(_args), do: special_form_program_error(:pushnew)

  defp validate_iteration_form!(_name, [{:list, _, [_var, _count]}, _body | _]), do: :ok
  defp validate_iteration_form!(_name, [{:list, _, [_var, _count, _result]}, _body | _]), do: :ok
  defp validate_iteration_form!(_name, [{:list, _, [_var, _count]}]), do: :ok
  defp validate_iteration_form!(_name, [{:list, _, [_var, _count, _result]}]), do: :ok
  defp validate_iteration_form!(name, _args), do: special_form_program_error(name)

  defp validate_list_place!(nil, _name), do: :ok
  defp validate_list_place!(value, _name) when is_list(value), do: :ok

  defp validate_list_place!(value, name) do
    ExLisp.Condition.error(:type_error,
      datum: value,
      expected_type: :list,
      format_control: "#{String.upcase(to_string(name))} requires a list-valued place"
    )
  end

  defp special_form_program_error(name) do
    ExLisp.Condition.error(:program_error, "Malformed #{String.upcase(to_string(name))} form")
  end

  defp body_has_block_return?([], _block_name), do: false

  defp body_has_block_return?([node | rest], block_name) do
    node_has_block_return?(node, block_name) or body_has_block_return?(rest, block_name)
  end

  defp node_has_block_return?({:list, _pos, [op_node | args]}, block_name) do
    op = LispBeam.extract_op_name(op_node)

    cond do
      op in [:return_from, :_cl_return_from_] ->
        case args do
          [target_node | _] ->
            target = LispBeam.extract_symbol_name(target_node)
            target == block_name or node_has_block_return?(args, block_name)

          _ ->
            false
        end

      op in [:return, :_cl_return_] ->
        block_name == nil or node_has_block_return?(args, block_name)

      op in [:defun, :_cl_defun_] ->
        false

      op in [:block, :_cl_block_] ->
        case args do
          [inner_name_node | inner_body] ->
            inner_name = LispBeam.extract_symbol_name(inner_name_node)

            if inner_name == block_name do
              false
            else
              body_has_block_return?(inner_body, block_name)
            end

          _ ->
            body_has_block_return?(args, block_name)
        end

      true ->
        body_has_block_return?(args, block_name)
    end
  end

  defp node_has_block_return?(list, block_name) when is_list(list) do
    body_has_block_return?(list, block_name)
  end

  defp node_has_block_return?(_other, _block_name), do: false

  defp snapshot_env(env) do
    Enum.into(env, %{}, fn
      {k, {:box, ref}} ->
        val =
          case :erlang.get(ref) do
            :undefined -> nil
            v -> v
          end

        {k, {:box, ref, val}}

      {k, {:box, ref, old_val}} ->
        val =
          case :erlang.get(ref) do
            :undefined -> old_val
            v -> v
          end

        {k, {:box, ref, val}}

      pair ->
        pair
    end)
  end

  defp rewrite_mv_form(form) do
    case form do
      {:list, pos, [{:id, id_pos, [op_name]} | form_args]} ->
        normalized = op_name |> String.downcase() |> String.replace("-", "_")

        case normalized do
          "gethash" ->
            {:list, pos, [{:id, id_pos, ["gethash_mv"]} | form_args]}

          "read_line" ->
            {:list, pos, [{:id, id_pos, ["read_line_mv"]} | form_args]}

          "parse_namestring" ->
            {:list, pos, [{:id, id_pos, ["parse_namestring_mv"]} | form_args]}

          _ ->
            form
        end

      {:quoted, pos, [{:id, id_pos, [op_name]} | form_args]} ->
        normalized = op_name |> String.downcase() |> String.replace("-", "_")

        case normalized do
          "gethash" ->
            {:quoted, pos, [{:id, id_pos, ["gethash_mv"]} | form_args]}

          "read_line" ->
            {:quoted, pos, [{:id, id_pos, ["read_line_mv"]} | form_args]}

          "parse_namestring" ->
            {:quoted, pos, [{:id, id_pos, ["parse_namestring_mv"]} | form_args]}

          _ ->
            form
        end

      _ ->
        form
    end
  end

  defp extract_docstring({:lit, doc}) when is_binary(doc), do: doc
  defp extract_docstring({:string, _pos, doc}) when is_list(doc), do: List.to_string(doc)
  defp extract_docstring({:string, _pos, doc}) when is_binary(doc), do: doc
  defp extract_docstring(doc) when is_binary(doc), do: doc
  defp extract_docstring(_), do: nil

  defp normalize_raw_args(nil), do: []
  defp normalize_raw_args([]), do: []
  defp normalize_raw_args([head | tail]), do: [head | normalize_raw_args(tail)]
  defp normalize_raw_args(other), do: [other]

  # --- Quote helpers ---

  defp eval_quote_node({:id, _pos, parts}) do
    Enum.join(parts, ".")
    |> LispBeam.normalize_quote_symbol()
    |> ExLisp.Package.register_read_symbol()
  end

  defp eval_quote_node({:lit, val}), do: val
  defp eval_quote_node({:lit, _pos, val}), do: val
  defp eval_quote_node({:atom, _pos, val}), do: val
  defp eval_quote_node({:integer, _pos, val}), do: val
  defp eval_quote_node({:float, _pos, val}), do: val
  defp eval_quote_node({:string, _pos, val}) when is_list(val), do: List.to_string(val)
  defp eval_quote_node({:string, _pos, val}), do: to_string(val)

  defp eval_quote_node({:bin, _pos, [{:bin_element, _, {:string, _, chars}, _, _}]}),
    do: to_string(chars)

  defp eval_quote_node({:char, _pos, code}), do: ExLisp.Character.new(code)
  defp eval_quote_node({nil, _pos}), do: nil

  defp eval_quote_node(val) when is_integer(val) or is_float(val) or is_binary(val), do: val
  defp eval_quote_node(%ExLisp.Ratio{} = val), do: val
  defp eval_quote_node(%ExLisp.Character{} = val), do: val
  defp eval_quote_node({:keyword, _pos, kw}), do: kw

  defp eval_quote_node({:reader_object, id, inner}),
    do: ExLisp.Reader.shared_object(id, eval_quote_node(inner))

  defp eval_quote_node({:reader_macro, _pos, inner}), do: LispBeam.evaluate_ast(inner)

  defp eval_quote_node({:vector, _pos, elements}) do
    eval_quote_elements(elements) |> Builtins.vector()
  end

  defp eval_quote_node({:quoted, _pos, elements}) when is_list(elements) do
    eval_quote_elements(elements)
  end

  defp eval_quote_node({:quoted, _pos, element}), do: eval_quote_node(element)
  defp eval_quote_node({:list, _pos, elements}), do: eval_quote_elements(elements)

  defp eval_quote_node({:dotted_list, _pos, elements, tail}) do
    head_vals = eval_quote_elements(elements)
    tail_val = eval_quote_node(tail)
    make_improper_list(head_vals, tail_val)
  end

  defp eval_quote_node([]), do: nil
  defp eval_quote_node(nil), do: nil
  defp eval_quote_node(other), do: other

  defp eval_quote_elements(elements) do
    Enum.map(elements, &eval_quote_node/1)
  end

  defp make_improper_list([], tail), do: tail
  defp make_improper_list([h | rest], tail), do: [h | make_improper_list(rest, tail)]

  # --- Values helpers ---

  defp extract_values([:_values_, vals]) when is_list(vals), do: vals
  defp extract_values([:_values_ | vals]) when is_list(vals), do: vals
  defp extract_values(single), do: [single]
end
