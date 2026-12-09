defmodule LispBeam do
  @moduledoc """
  Generates Erlang Abstract Format from ExLisp AST,
  compiles it to BEAM binaries, and executes it (with interactive REPL).
  """

  @doc """
  Starts the REPL (Read-Eval-Print Loop).
  """
  def start_repl do
    IO.puts("--- BEAM Lisp REPL ---")
    IO.puts("Exit with Ctrl+C or type 'exit'")
    repl_loop(1)
  end

  defp repl_loop(counter) do
    input = IO.gets("lisp(#{counter})> ")

    case String.trim(input) do
      "exit" ->
        IO.puts("Goodbye!")

      "" ->
        repl_loop(counter)

      code ->
        try do
          # 1. Read: parse with custom parser
          ast = ExLisp.LispParser.parse!(code)

          # 2. Eval: compile to BEAM & execute
          result = evaluate_ast(ast, counter)

          # 3. Print: output result
          IO.inspect(ExLisp.to_repl_display(result), label: "=>")
          repl_loop(counter + 1)
        rescue
          e ->
            IO.puts("Error: #{inspect(e)}")
            repl_loop(counter)
        end
    end
  end

  @doc """
  Dynamically compiles AST into a temporary BEAM module and executes it.
  Directly evaluates simple expressions (literals, constants, quotes, etc.) for performance.
  """
  def evaluate_ast(ast, _counter \\ nil) do
    ExLisp.Env.ensure_env()
    ast = ExLisp.Evaluator.prepare_load_time_value(ast, %{})

    case try_direct_eval(ast) do
      {:ok, val} ->
        val

      {:error, :not_simple} ->
        ExLisp.Evaluator.eval(ast)
    end
  end

  @doc """
  Directly evaluates simple expressions (literals, constants, quotes, simple variable references) without invoking compiler.
  """
  def try_direct_eval(ast) do
    case ast do
      {:lit, val} ->
        {:ok, val}

      val when is_integer(val) or is_float(val) or is_binary(val) ->
        {:ok, val}

      %ExLisp.Ratio{} = val ->
        {:ok, val}

      {:keyword, _pos, kw} ->
        {:ok, kw}

      {:quoted, _pos, elements} when is_list(elements) ->
        eval_quoted_elements(elements)

      {:quoted, _pos, element} ->
        eval_quote_node(element)

      {:list, _pos, [{:id, _p2, [q]}, quoted_node]} when q in ["quote", "QUOTE"] ->
        eval_quote_node(quoted_node)

      {:id, _pos, [name]} ->
        down = String.downcase(name)

        cond do
          down in ["nil", "n.i.l"] ->
            {:ok, nil}

          down == "t" ->
            {:ok, :t}

          String.starts_with?(name, ":") ->
            kw = String.trim_leading(name, ":") |> String.downcase() |> String.to_atom()
            {:ok, kw}

          true ->
            var_atom = down |> String.to_atom()

            if ExLisp.Env.has_var?(var_atom) do
              {:ok, ExLisp.Env.get_var(var_atom)}
            else
              {:error, :not_simple}
            end
        end

      nil ->
        {:ok, nil}

      :t ->
        {:ok, :t}

      _ ->
        {:error, :not_simple}
    end
  end

  defp eval_quote_node({:id, _pos, parts}) do
    {:ok, Enum.join(parts, ".") |> normalize_quote_symbol()}
  end

  defp eval_quote_node({:lit, val}), do: {:ok, val}
  defp eval_quote_node({:lit, _pos, val}), do: {:ok, val}

  defp eval_quote_node(val) when is_integer(val) or is_float(val) or is_binary(val),
    do: {:ok, val}

  defp eval_quote_node(%ExLisp.Ratio{} = val), do: {:ok, val}
  defp eval_quote_node({:keyword, _pos, kw}), do: {:ok, kw}

  defp eval_quote_node({:reader_object, id, inner}) do
    with {:ok, value} <- eval_quote_node(inner) do
      {:ok, ExLisp.Reader.shared_object(id, value)}
    end
  end

  defp eval_quote_node({:vector, _pos, elements}) do
    with {:ok, elem_vals} <- eval_quoted_elements(elements) do
      {:ok, ExLisp.Builtins.vector(elem_vals)}
    else
      _ -> {:error, :not_simple}
    end
  end

  defp eval_quote_node({:quoted, _pos, elements}) when is_list(elements),
    do: eval_quoted_elements(elements)

  defp eval_quote_node({:quoted, _pos, element}), do: eval_quote_node(element)
  defp eval_quote_node({:list, _pos, elements}), do: eval_quoted_elements(elements)

  defp eval_quote_node({:dotted_list, _pos, elements, tail}) do
    with {:ok, head_vals} <- eval_quoted_elements(elements),
         {:ok, tail_val} <- eval_quote_node(tail) do
      {:ok, make_eval_improper(head_vals, tail_val)}
    else
      _ -> {:error, :not_simple}
    end
  end

  defp eval_quote_node([]), do: {:ok, []}
  defp eval_quote_node(nil), do: {:ok, nil}
  defp eval_quote_node(_), do: {:error, :not_simple}

  defp make_eval_improper([], tail), do: tail
  defp make_eval_improper([h | rest], tail), do: [h | make_eval_improper(rest, tail)]

  defp eval_quoted_elements(elements) do
    results =
      Enum.reduce_while(elements, [], fn elem, acc ->
        case eval_quote_node(elem) do
          {:ok, val} -> {:cont, [val | acc]}
          {:error, _} -> {:halt, :error}
        end
      end)

    case results do
      :error -> {:error, :not_simple}
      list -> {:ok, Enum.reverse(list)}
    end
  end

  @doc """
  Evaluates multiple ASTs in batch.
  """
  def evaluate_asts(asts, counter \\ nil)
  def evaluate_asts([], _counter), do: nil

  def evaluate_asts(asts, counter) when is_list(asts) do
    ExLisp.Env.ensure_env()

    Enum.reduce(asts, nil, fn ast, _acc ->
      evaluate_ast(ast, counter)
    end)
  end

  @doc """
  Compiles and executes multiple ASTs via BEAM bytecode compilation.
  """
  def compile_and_eval_asts(asts, counter \\ nil)
  def compile_and_eval_asts([], _counter), do: nil

  def compile_and_eval_asts(asts, counter) when is_list(asts) do
    ExLisp.Env.ensure_env()

    chunks = chunk_by_macro_defs(asts)

    Enum.reduce(chunks, nil, fn chunk, _acc ->
      unique_id = counter || unique_id()
      module_name = Module.concat(["LispReplModule#{unique_id}"])
      module_atom = module_name

      compiled_exprs =
        case chunk do
          [] ->
            [{:atom, 1, nil}]

          [single] ->
            [compile_expr(single, MapSet.new())]

          multiple ->
            Enum.map(multiple, &compile_expr(&1, MapSet.new()))
        end

      erl_forms = [
        {:attribute, 1, :module, module_atom},
        {:attribute, 1, :export, [run: 0]},
        {:function, 1, :run, 0,
         [
           {:clause, 1, [], [], compiled_exprs}
         ]}
      ]

      case :compile.forms(erl_forms, [:binary, :return_errors]) do
        {:ok, ^module_atom, binary} ->
          :code.purge(module_atom)
          {:module, ^module_atom} = :code.load_binary(module_atom, ~c"nofile", binary)
          result = apply(module_name, :run, [])

          # Modules without function definitions or closures are safely purged immediately to prevent memory growth
          unless Enum.any?(chunk, &contains_closure_or_def?(ast_or_inner(&1))) do
            :code.delete(module_atom)
            :code.purge(module_atom)
          end

          result

        {:error, errors, warnings} ->
          raise "BEAM Compilation Failed: #{inspect(errors)} #{inspect(warnings)}"
      end
    end)
  end

  defp ast_or_inner(ast), do: ast

  defp contains_closure_or_def?(ast) do
    case ast do
      {:list, _pos, [op | rest]} ->
        name = extract_symbol_name(op)

        (is_atom(name) and
           Atom.to_string(name) in [
             "defun",
             "defmacro",
             "defmethod",
             "defgeneric",
             "defstruct",
             "defclass",
             "lambda",
             "flet",
             "labels",
             "function",
             "#",
             "#'"
           ]) or Enum.any?(rest, &contains_closure_or_def?/1)

      {:quoted, _pos, [op | rest]} ->
        name = extract_symbol_name(op)

        (is_atom(name) and
           Atom.to_string(name) in [
             "defun",
             "defmacro",
             "defmethod",
             "defgeneric",
             "defstruct",
             "defclass",
             "lambda",
             "flet",
             "labels",
             "function",
             "#",
             "#'"
           ]) or Enum.any?(rest, &contains_closure_or_def?/1)

      [op | rest] when is_list(rest) ->
        name =
          case op do
            a when is_atom(a) -> Atom.to_string(a) |> String.downcase()
            s when is_binary(s) -> String.downcase(s)
            _ -> ""
          end

        name in [
          "defun",
          "defmacro",
          "defmethod",
          "defgeneric",
          "defstruct",
          "defclass",
          "lambda",
          "flet",
          "labels",
          "function"
        ] or Enum.any?(rest, &contains_closure_or_def?/1)

      _ ->
        false
    end
  end

  defp chunk_by_macro_defs(asts) do
    {chunks, current} =
      Enum.reduce(asts, {[], []}, fn ast, {chunks_acc, current_acc} ->
        if macro_defining_ast?(ast) do
          new_chunks =
            if current_acc == [] do
              [[ast] | chunks_acc]
            else
              [[ast], Enum.reverse(current_acc) | chunks_acc]
            end

          {new_chunks, []}
        else
          {chunks_acc, [ast | current_acc]}
        end
      end)

    if current == [] do
      Enum.reverse(chunks)
    else
      Enum.reverse([Enum.reverse(current) | chunks])
    end
  end

  defp macro_defining_ast?(ast) do
    case ast do
      [:defmacro | _] ->
        true

      {:list, _pos, [{:id, _pos2, [name]} | _]} ->
        String.downcase(name) in [
          "defmacro",
          "eval-when",
          "load",
          "in-package",
          "in_package",
          "defpackage",
          "provide",
          "require"
        ]

      _ ->
        false
    end
  end

  # --- Transpilation from AST to Erlang Abstract Format ---

  def compile_expr(ast, local_env \\ MapSet.new())

  # Pass-through for nodes already in Erlang format
  def compile_expr({:atom, _line, _val} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:integer, _line, _val} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:float, _line, _val} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:bin, _line, _val} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:var, _line, _val} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:call, _line, _fn, _args} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:case, _line, _expr, _clauses} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:block, _line, _exprs} = erl_ast, _local_env), do: erl_ast
  def compile_expr({:cons, _line, _h, _t} = erl_ast, _local_env), do: erl_ast
  def compile_expr({nil, _line} = erl_ast, _local_env), do: erl_ast

  def compile_expr({:reader_macro, _line, inner}, local_env) do
    compile_expr(inner, local_env)
  end

  def compile_expr({:reader_object, _id, inner}, local_env) do
    compile_expr(inner, local_env)
  end

  # Array object
  def compile_expr({:array, _dims, _tid} = arr, _local_env) do
    elements = ExLisp.Builtins.seq_to_list(arr)

    compiled_elems =
      Enum.map(elements, fn elem -> compile_quote(ExLisp.Macro.lisp_data_to_ast(elem)) end)

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :vector}},
     [ast_cons_list(compiled_elems)]}
  end

  # AST literal
  def compile_expr({:lit, %ExLisp.Character{code: code}}, _local_env) do
    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Character}, {:atom, 1, :new}},
     [{:integer, 1, code}]}
  end

  def compile_expr({:lit, %ExLisp.Ratio{numerator: num, denominator: den}}, _local_env) do
    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Ratio}, {:atom, 1, :new}},
     [{:integer, 1, num}, {:integer, 1, den}]}
  end

  def compile_expr({:lit, val}, _local_env) when is_integer(val) do
    {:integer, 1, val}
  end

  def compile_expr({:lit, val}, _local_env) when is_float(val) do
    {:float, 1, val}
  end

  def compile_expr({:lit, val}, _local_env) when is_binary(val) do
    {:bin, 1, [{:bin_element, 1, {:string, 1, :erlang.binary_to_list(val)}, :default, :default}]}
  end

  def compile_expr({:lit, val}, _local_env) when is_atom(val) do
    case val do
      nil ->
        {:atom, 1, nil}

      :t ->
        {:atom, 1, :t}

      :T ->
        {:atom, 1, :t}

      _ ->
        atom_down = Atom.to_string(val) |> String.downcase() |> String.to_atom()
        {:atom, 1, atom_down}
    end
  end

  def compile_expr({:lit, val}, local_env) when is_list(val) do
    ast_cons_list(Enum.map(val, &compile_expr({:lit, &1}, local_env)))
  end

  def compile_expr({:lit, {:keyword, _pos, val}}, _local_env) do
    {:atom, 1, val}
  end

  def compile_expr({:lit, inner}, local_env) when is_tuple(inner) do
    compile_expr(inner, local_env)
  end

  # Keyword node
  def compile_expr({:keyword, _pos, val}, _local_env) do
    {:atom, 1, val}
  end

  # Identifier (variable reference, nil, t, etc.)
  def compile_expr({:id, _pos, parts}, local_env) when is_list(parts) do
    if length(parts) == 1 do
      [name] = parts
      down_name = String.downcase(name)

      cond do
        down_name in ["nil", "n.i.l"] ->
          {:atom, 1, nil}

        down_name in ["t"] ->
          {:atom, 1, :t}

        String.starts_with?(name, ":") ->
          trimmed = String.trim_leading(name, ":") |> String.downcase()

          clean_kw =
            case trimmed do
              "nil" -> :":nil"
              "t" -> :":t"
              _ -> String.to_atom(trimmed)
            end

          {:atom, 1, clean_kw}

        String.contains?(name, ".") or String.contains?(name, ":") ->
          case normalize_remote_op({:id, nil, parts}) do
            {:remote, mod, fun} ->
              {:call, 1, {:remote, 1, {:atom, 1, mod}, {:atom, 1, fun}}, []}

            _ ->
              compile_var_lookup(name, local_env)
          end

        true ->
          compile_var_lookup(down_name, local_env)
      end
    else
      case normalize_remote_op({:id, nil, parts}) do
        {:remote, mod, fun} ->
          {:call, 1, {:remote, 1, {:atom, 1, mod}, {:atom, 1, fun}}, []}

        _ ->
          joined_name = Enum.join(parts, ".")
          compile_var_lookup(joined_name, local_env)
      end
    end
  end

  # Raw value (fallback)
  def compile_expr(%ExLisp.Ratio{numerator: num, denominator: den}, _local_env) do
    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Ratio}, {:atom, 1, :new}},
     [{:integer, 1, num}, {:integer, 1, den}]}
  end

  def compile_expr({:complex, real, imaginary}, local_env) do
    {:tuple, 1,
     [
       {:atom, 1, :complex},
       compile_expr(real, local_env),
       compile_expr(imaginary, local_env)
     ]}
  end

  def compile_expr(val, _local_env) when is_integer(val) do
    {:integer, 1, val}
  end

  def compile_expr(val, _local_env) when is_float(val) do
    {:float, 1, val}
  end

  def compile_expr(val, _local_env) when is_binary(val) do
    {:bin, 1, [{:bin_element, 1, {:string, 1, :erlang.binary_to_list(val)}, :default, :default}]}
  end

  def compile_expr(val, _local_env) when is_atom(val) do
    case val do
      nil ->
        {:atom, 1, nil}

      :t ->
        {:atom, 1, :t}

      :T ->
        {:atom, 1, :t}

      _ ->
        atom_down = Atom.to_string(val) |> String.downcase() |> String.to_atom()
        {:atom, 1, atom_down}
    end
  end

  # Backquote form
  def compile_expr({:backquote, _pos, inner}, local_env) do
    expanded = ExLisp.Macro.expand_backquote(inner)
    compile_expr(expanded, local_env)
  end

  def compile_expr({:comma, _pos, inner}, local_env) do
    compile_expr(inner, local_env)
  end

  def compile_expr({:comma_at, _pos, inner}, local_env) do
    compile_expr(inner, local_env)
  end

  # Quoted list form (bracket [...]): {:quoted, _pos, elements}
  def compile_expr({:quoted, _pos, elements}, local_env) when is_list(elements) do
    ast_cons_list(Enum.map(elements, &compile_expr(&1, local_env)))
  end

  def compile_expr({:quoted, _pos, element}, _local_env) do
    compile_quote(element)
  end

  # Vector form: {:vector, _pos, elements}
  def compile_expr({:vector, _pos, _elements} = node, _local_env) do
    compile_quote(node)
  end

  # Empty list
  def compile_expr({:list, _pos, []}, _local_env), do: {nil, 1}
  def compile_expr([], _local_env), do: {nil, 1}

  # Dotted list form: {:dotted_list, pos, elements, tail}
  def compile_expr({:dotted_list, line, elements, tail}, local_env) do
    compile_expr({:list, line, [{:id, line, ["list*"]} | elements ++ [tail]]}, local_env)
  end

  # List form: {:list, _pos, [op | args]}
  def compile_expr({:list, _pos, [op | args]}, local_env) do
    compile_op(op, args, local_env)
  end

  # [op | args] list form
  def compile_expr([op | args], local_env) do
    compile_op(op, args, local_env)
  end

  defp compile_var_lookup(var_name, local_env) do
    var_atom = extract_symbol_name(var_name)

    renamed =
      Enum.find_value(local_env, fn
        {:renamed_var, ^var_atom, erl_name} -> erl_name
        _ -> nil
      end)

    value_expr =
      cond do
        renamed != nil ->
          {:var, 1, renamed}

        MapSet.member?(local_env, {:mutated, var_atom}) ->
          lex_var = :"V_lex_#{unique_id()}"

          {:case, 1,
           {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :get}},
            [{:atom, 1, var_atom}]},
           [
             {:clause, 1, [{:atom, 1, :undefined}], [], [{:var, 1, erl_var_name(var_atom)}]},
             {:clause, 1, [{:var, 1, lex_var}], [], [{:var, 1, lex_var}]}
           ]}

        MapSet.member?(local_env, var_atom) ->
          {:var, 1, erl_var_name(var_atom)}

        ExLisp.Env.has_symbol_macro?(var_atom) ->
          compile_expr(ExLisp.Env.get_symbol_macro(var_atom), local_env)

        var_atom == :_cl_1plus_ ->
          {:atom, 1, :"1+"}

        var_atom == :_cl_1minus_ ->
          {:atom, 1, :"1-"}

        var_atom == :_cl_lt_ ->
          {:atom, 1, :<}

        var_atom == :_cl_lte_ ->
          {:atom, 1, :<=}

        var_atom == :_cl_gt_ ->
          {:atom, 1, :>}

        var_atom == :_cl_gte_ ->
          {:atom, 1, :>=}

        var_atom == :_cl_string_eq_ ->
          {:atom, 1, :"string="}

        var_atom == :_cl_string_neq_ ->
          {:atom, 1, :"string/="}

        var_atom == :_cl_char_eq_ ->
          {:atom, 1, :"char="}

        true ->
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :get_var}},
           [{:atom, 1, var_atom}]}
      end

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.MutableCons}, {:atom, 1, :resolve_cell}},
     [value_expr]}
  end

  # --- Compilation of operators and special forms ---

  def compile_op(op, args, local_env \\ MapSet.new()) do
    case extract_op_name(op) do
      :defparameter ->
        compile_defparameter(args, local_env)

      :defvar ->
        compile_defvar(args, local_env)

      :defconstant ->
        compile_defconstant(args, local_env)

      :defun ->
        compile_defun(args, local_env)

      :defmacro ->
        compile_defmacro(args, local_env)

      :define_symbol_macro ->
        compile_define_symbol_macro(args)

      :define_compiler_macro ->
        compile_define_compiler_macro(args)

      :macrolet ->
        compile_macrolet(args, local_env)

      name when name in [:symbol_macrolet, :_cl_symbol_macrolet_] ->
        compile_symbol_macrolet(args, local_env)

      :_cl_backquote_ ->
        case args do
          [inner] -> compile_expr(ExLisp.Macro.expand_backquote(inner), local_env)
          _ -> {nil, 1}
        end

      :defstruct ->
        compile_defstruct(args, local_env)

      :defclass ->
        compile_defclass(args, local_env)

      :defgeneric ->
        compile_defgeneric(args, local_env)

      :defmethod ->
        compile_defmethod(args, local_env)

      name when name in [:time, :_cl_time_] ->
        case args do
          [inner_expr] ->
            compiled_inner = compile_expr(inner_expr, local_env)
            fun_ast = {:fun, 1, {:clauses, [{:clause, 1, [], [], [compiled_inner]}]}}

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :time_eval}},
             [fun_ast]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:call_next_method, :_cl_call_next_method_] ->
        case args do
          [] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :call_next_method}}, []}

          _ ->
            args_ast = ast_cons_list(Enum.map(args, &compile_expr(&1, local_env)))

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :call_next_method}},
             [args_ast]}
        end

      name when name in [:next_method_p, :_cl_next_method_p_] ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :next_method_p}}, []}

      :quote ->
        case args do
          [quoted_node] -> compile_quote(quoted_node)
          _ -> {nil, 1}
        end

      :function ->
        compile_function_form(args, local_env)

      :if ->
        compile_if(args, local_env)

      :car ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            h_var = :"V_h_#{unique_id()}"
            other_var = :"V_other_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:cons, 1, {:var, 1, h_var}, {:var, 1, :_}}], [],
                [{:var, 1, h_var}]},
               {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, nil}]},
               {:clause, 1, [{nil, 1}], [], [{:atom, 1, nil}]},
               {:clause, 1, [{:var, 1, other_var}], [],
                [
                  {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :car}},
                   [{:var, 1, other_var}]}
                ]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :cdr ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            t_var = :"V_t_#{unique_id()}"
            other_var = :"V_other_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:cons, 1, {:var, 1, :_}, {:var, 1, t_var}}], [],
                [{:var, 1, t_var}]},
               {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, nil}]},
               {:clause, 1, [{nil, 1}], [], [{:atom, 1, nil}]},
               {:clause, 1, [{:var, 1, other_var}], [],
                [
                  {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :cdr}},
                   [{:var, 1, other_var}]}
                ]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :cons ->
        case args do
          [car_node, cdr_node] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :cons}},
             [compile_expr(car_node, local_env), compile_expr(cdr_node, local_env)]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :list ->
        compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))
        args_cons = ast_cons_list(compiled_args)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :list}}, [args_cons]}

      name when name in [:not, :null] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)

            {:case, 1, c_arg,
             [
               {:clause, 1, [{nil, 1}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:atom, 1, false}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :consp ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:cons, 1, {:var, 1, :_}, {:var, 1, :_}}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :atom ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:cons, 1, {:var, 1, :_}, {:var, 1, :_}}], [], [{:atom, 1, nil}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, :t}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :eq ->
        case args do
          [arg1, arg2] ->
            c1 = compile_expr(arg1, local_env)
            c2 = compile_expr(arg2, local_env)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :eq}}, [c1, c2]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:"1+", :_cl_1plus_] ->
        case args do
          [arg] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :add_two}},
             [compile_expr(arg, local_env), {:integer, 1, 1}]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:"1-", :_cl_1minus_] ->
        case args do
          [arg] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :sub_two}},
             [compile_expr(arg, local_env), {:integer, 1, 1}]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:zerop, :_cl_zerop_] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            v = :"V_zp_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:integer, 1, 0}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:float, 1, 0.0}], [], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, v}], [[{:op, 1, :"=:=", {:var, 1, v}, {:integer, 1, 0}}]],
                [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, v}], [[{:op, 1, :"=:=", {:var, 1, v}, {:float, 1, 0.0}}]],
                [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:plusp, :_cl_plusp_] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            v = :"V_pp_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:var, 1, v}],
                [
                  [
                    {:call, 1, {:atom, 1, :is_number}, [{:var, 1, v}]},
                    {:op, 1, :>, {:var, 1, v}, {:integer, 1, 0}}
                  ]
                ], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, v}], [],
                [
                  {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :plusp}},
                   [{:var, 1, v}]}
                ]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:minusp, :_cl_minusp_] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            v = :"V_mp_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:var, 1, v}],
                [
                  [
                    {:call, 1, {:atom, 1, :is_number}, [{:var, 1, v}]},
                    {:op, 1, :<, {:var, 1, v}, {:integer, 1, 0}}
                  ]
                ], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, v}], [],
                [
                  {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :minusp}},
                   [{:var, 1, v}]}
                ]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:evenp, :_cl_evenp_] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            v = :"V_ep_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:var, 1, v}],
                [
                  [
                    {:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v}]},
                    {:op, 1, :"=:=", {:op, 1, :band, {:var, 1, v}, {:integer, 1, 1}},
                     {:integer, 1, 0}}
                  ]
                ], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name when name in [:oddp, :_cl_oddp_] ->
        case args do
          [arg] ->
            c_arg = compile_expr(arg, local_env)
            v = :"V_op_#{unique_id()}"

            {:case, 1, c_arg,
             [
               {:clause, 1, [{:var, 1, v}],
                [
                  [
                    {:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v}]},
                    {:op, 1, :"=:=", {:op, 1, :band, {:var, 1, v}, {:integer, 1, 1}},
                     {:integer, 1, 1}}
                  ]
                ], [{:atom, 1, :t}]},
               {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
             ]}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      :when ->
        compile_when(args, local_env)

      :unless ->
        compile_unless(args, local_env)

      :cond ->
        compile_cond(args, local_env)

      :progn ->
        compile_progn(args, local_env)

      name when name in [:prog, :_cl_prog_] ->
        case args do
          [bindings | body] ->
            {decls, tagbody_body} = split_declarations(body)

            compile_expr(
              {:list, 1,
               [
                 {:id, 1, ["block"]},
                 {:lit, nil},
                 {:list, 1,
                  [
                    {:id, 1, ["let"]},
                    bindings
                  ] ++
                    decls ++
                    [
                      {:list, 1, [{:id, 1, ["tagbody"]} | tagbody_body]}
                    ]}
               ]},
              local_env
            )

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:"prog*", :_cl_prog_star_, :prog_star] ->
        case args do
          [bindings | body] ->
            {decls, tagbody_body} = split_declarations(body)

            compile_expr(
              {:list, 1,
               [
                 {:id, 1, ["block"]},
                 {:lit, nil},
                 {:list, 1,
                  [
                    {:id, 1, ["let*"]},
                    bindings
                  ] ++
                    decls ++
                    [
                      {:list, 1, [{:id, 1, ["tagbody"]} | tagbody_body]}
                    ]}
               ]},
              local_env
            )

          _ ->
            {:atom, 1, nil}
        end

      :prog1 ->
        compile_prog1(args, local_env)

      :prog2 ->
        compile_prog2(args, local_env)

      :let ->
        compile_let(args, local_env)

      name when name in [:"let*", :_cl_let_star_] ->
        compile_let_star(args, local_env)

      :flet ->
        compile_flet(args, local_env)

      :labels ->
        compile_labels(args, local_env)

      :and ->
        compile_and(args, local_env)

      :or ->
        compile_or(args, local_env)

      :lambda ->
        compile_lambda(args, local_env)

      :setq ->
        compile_setq(args, local_env)

      :setf ->
        compile_setf(args, local_env)

      :dotimes ->
        compile_dotimes(args, local_env)

      :dolist ->
        compile_dolist(args, local_env)

      :loop ->
        compile_loop(args, local_env)

      name when name in [:block, :_cl_block_] ->
        compile_block(args, local_env)

      name when name in [:return, :_cl_return_] ->
        compile_return(args, local_env)

      name when name in [:return_from, :_cl_return_from_] ->
        compile_return_from(args, local_env)

      name when name in [:unwind_protect, :_cl_unwind_protect_, :"unwind-protect"] ->
        compile_unwind_protect(args, local_env)

      name when name in [:do, :_cl_do_] ->
        compile_do(args, local_env)

      name when name in [:"do*", :_cl_do_star_, :do_star] ->
        compile_do_star(args, local_env)

      name when name in [:tagbody, :_cl_tagbody_] ->
        compile_tagbody(args, local_env)

      name when name in [:go, :_cl_go_] ->
        compile_go(args, local_env)

      name when name in [:with_open_file, :_cl_with_open_file_, :"with-open-file"] ->
        compile_with_open_file(args, local_env)

      name when name in [:with_open_stream, :_cl_with_open_stream_, :"with-open-stream"] ->
        compile_with_open_stream(args, local_env)

      name
      when name in [
             :with_input_from_string,
             :_cl_with_input_from_string_,
             :"with-input-from-string"
           ] ->
        compile_with_input_from_string(args, local_env)

      name
      when name in [:with_output_to_string, :_cl_with_output_to_string_, :"with-output-to-string"] ->
        compile_with_output_to_string(args, local_env)

      name when name in [:locally, :_cl_locally_] ->
        compile_locally(args, local_env)

      name when name in [:ignore_errors, :_cl_ignore_errors_] ->
        compile_ignore_errors(args, local_env)

      name when name in [:handler_case, :_cl_handler_case_] ->
        compile_handler_case(args, local_env)

      name when name in [:handler_bind, :_cl_handler_bind_] ->
        compile_handler_bind(args, local_env)

      name when name in [:restart_case, :_cl_restart_case_] ->
        compile_restart_case(args, local_env)

      name when name in [:restart_bind, :_cl_restart_bind_] ->
        compile_restart_bind(args, local_env)

      name
      when name in [
             :with_simple_restart,
             :_cl_with_simple_restart_,
             :"with-simple-restart"
           ] ->
        compile_with_simple_restart(args, local_env)

      name
      when name in [
             :with_mutex,
             :_cl_with_mutex_,
             :"with-mutex",
             :"sb-thread:with-mutex",
             :"sb_thread:with_mutex",
             :_sb_thread_with_mutex_
           ] ->
        compile_with_mutex(args, local_env)

      name when name in [:define_condition, :_cl_define_condition_] ->
        compile_define_condition(args, local_env)

      name
      when name in [:declaim, :_cl_declaim_, :proclaim, :_cl_proclaim_, :declare, :_cl_declare_] ->
        {:atom, 1, :t}

      name
      when name in [
             :define_setf_expander,
             :_cl_define_setf_expander_,
             :defsetf,
             :_cl_defsetf_,
             :define_modify_macro,
             :_cl_define_modify_macro_,
             :define_compiler_macro,
             :_cl_define_compiler_macro_
           ] ->
        case args do
          [name_node | _] ->
            sym_name = extract_symbol_name(name_node)
            {:atom, 1, sym_name}

          _ ->
            {:atom, 1, :t}
        end

      name when name in [:eval_when, :_cl_eval_when_] ->
        case args do
          [situations | body_nodes] ->
            if eval_when_executes?(situations) do
              compile_progn(body_nodes, local_env)
            else
              {:atom, 1, nil}
            end

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:load_time_value, :_cl_load_time_value_, :"load-time-value"] ->
        case args do
          [form | _] ->
            value = ExLisp.Evaluator.eval(form)
            compile_expr({:lit, value}, local_env)

          _ ->
            {:atom, 1, nil}
        end

      name
      when name in [
             :defpackage,
             :_cl_defpackage_
           ] ->
        compile_defpackage(args, local_env)

      name
      when name in [
             :in_package,
             :_cl_in_package_
           ] ->
        compile_in_package(args, local_env)

      name
      when name in [
             :provide,
             :_cl_provide_,
             :require,
             :_cl_require_
           ] ->
        case args do
          [pkg_node | _] ->
            pkg_name = extract_symbol_name(pkg_node)
            {:atom, 1, pkg_name}

          _ ->
            {:atom, 1, :t}
        end

      name when name in [:defsystem, :_cl_defsystem_] ->
        {:atom, 1, :t}

      name when name in [:keywordp, :_cl_keywordp_] ->
        case args do
          [{:keyword, _, _}] ->
            {:atom, 1, :t}

          [{:list, _, [{:id, _, [q]}, {:keyword, _, _}]}] when q in ["quote", "QUOTE"] ->
            {:atom, 1, :t}

          _ ->
            compile_regular_op(op, args, local_env)
        end

      name
      when name in [
             :with_condition_restarts,
             :"with-condition-restarts",
             :_cl_with_condition_restarts_
           ] ->
        case args do
          [_cond_node, _restarts_node | body_nodes] ->
            compile_progn(body_nodes, local_env)

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:check_type, :_cl_check_type_] ->
        compile_check_type(args, local_env)

      name when name in [:assert, :_cl_assert_] ->
        case args do
          [test_node | _] ->
            compile_expr(
              {:list, 1,
               [
                 {:id, 1, ["unless"]},
                 test_node,
                 {:list, 1,
                  [
                    {:id, 1, ["error"]},
                    {:lit, "Assertion failed: ~S"},
                    {:list, 1, [{:id, 1, ["quote"]}, test_node]}
                  ]}
               ]},
              local_env
            )

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:deftype, :_cl_deftype_] ->
        compile_deftype(args, local_env)

      name when name in [:the, :_cl_the_] ->
        compile_the(args, local_env)

      name
      when name in [:symbol_macrolet, :"symbol-macrolet", :_cl_symbol_macrolet_] ->
        compile_symbol_macrolet(args, local_env)

      name when name in [:with_accessors, :"with-accessors", :_cl_with_accessors_] ->
        compile_with_accessors(args, local_env)

      name when name in [:with_slots, :"with-slots", :_cl_with_slots_] ->
        compile_with_slots(args, local_env)

      name
      when name in [
             :with_hash_table_iterator,
             :"with-hash-table-iterator",
             :_cl_with_hash_table_iterator_
           ] ->
        compile_with_iterator(args, :hash_table_iterator, local_env)

      name
      when name in [
             :with_package_iterator,
             :"with-package-iterator",
             :_cl_with_package_iterator_
           ] ->
        compile_with_package_iterator(args, local_env)

      name when name in [:do_symbols, :_cl_do_symbols_, :"do-symbols"] ->
        compile_do_symbols(args, :do_symbols, local_env)

      name
      when name in [
             :do_external_symbols,
             :_cl_do_external_symbols_,
             :"do-external-symbols"
           ] ->
        compile_do_symbols(args, :do_external_symbols, local_env)

      name when name in [:do_all_symbols, :_cl_do_all_symbols_, :"do-all-symbols"] ->
        compile_do_symbols(args, :do_all_symbols, local_env)

      name when name in [:destructuring_bind, :"destructuring-bind", :_cl_destructuring_bind_] ->
        compile_destructuring_bind(args, local_env)

      name
      when name in [:multiple_value_bind, :"multiple-value-bind", :_cl_multiple_value_bind_] ->
        compile_multiple_value_bind(args, local_env)

      name
      when name in [:multiple_value_call, :"multiple-value-call", :_cl_multiple_value_call_] ->
        compile_multiple_value_call(args, local_env)

      name
      when name in [:multiple_value_list, :"multiple-value-list", :_cl_multiple_value_list_] ->
        compile_multiple_value_list(args, local_env)

      name
      when name in [:multiple_value_setq, :"multiple-value-setq", :_cl_multiple_value_setq_] ->
        compile_multiple_value_setq(args, local_env)

      name
      when name in [:multiple_value_prog1, :"multiple-value-prog1", :_cl_multiple_value_prog1_] ->
        compile_multiple_value_prog1(args, local_env)

      name when name in [:nth_value, :"nth-value", :_cl_nth_value_] ->
        compile_nth_value(args, local_env)

      name when name in [:catch, :_cl_catch_] ->
        compile_catch(args, local_env)

      name when name in [:throw, :_cl_throw_] ->
        compile_throw(args, local_env)

      name when name in [:progv, :_cl_progv_] ->
        compile_progv(args, local_env)

      name when name in [:psetq, :_cl_psetq_] ->
        compile_psetq(args, local_env)

      name when name in [:psetf, :_cl_psetf_] ->
        compile_psetf(args, local_env)

      name when name in [:rotatef, :_cl_rotatef_] ->
        compile_rotatef(args, local_env)

      name when name in [:shiftf, :_cl_shiftf_] ->
        compile_shiftf(args, local_env)

      name when name in [:push, :_cl_push_] ->
        case args do
          [item_node, place_node | _] ->
            uid = unique_id()
            item_var = {:id, 1, ["__push_item_#{uid}"]}
            {bound_place, arg_bindings} = decompose_macro_place(place_node, "push")

            ast =
              {:list, 1,
               [
                 {:id, 1, ["let*"]},
                 {:list, 1, [{:list, 1, [item_var, item_node]} | arg_bindings]},
                 {:list, 1,
                  [
                    {:id, 1, ["setf"]},
                    bound_place,
                    {:list, 1, [{:id, 1, ["cons"]}, item_var, bound_place]}
                  ]}
               ]}

            compile_expr(ast, local_env)

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:pushnew, :_cl_pushnew_] ->
        case args do
          [item_node, place_node | rest_opts] ->
            uid = unique_id()
            item_var = {:id, 1, ["__pushnew_item_#{uid}"]}

            opt_vars =
              Enum.map(rest_opts, fn _ ->
                {:id, 1, ["__pushnew_opt_#{unique_id()}"]}
              end)

            opt_bindings =
              Enum.zip(opt_vars, rest_opts)
              |> Enum.map(fn {var, expr} -> {:list, 1, [var, expr]} end)

            {bound_place, arg_bindings} = decompose_macro_place(place_node, "pushnew")

            all_bindings =
              [{:list, 1, [item_var, item_node]} | arg_bindings ++ opt_bindings]

            ast =
              {:list, 1,
               [
                 {:id, 1, ["let*"]},
                 {:list, 1, all_bindings},
                 {:list, 1,
                  [
                    {:id, 1, ["setf"]},
                    bound_place,
                    {:list, 1, [{:id, 1, ["adjoin"]}, item_var, bound_place | opt_vars]}
                  ]}
               ]}

            compile_expr(ast, local_env)

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:remf, :_cl_remf_] ->
        case args do
          [place_node, indicator_node | _] ->
            ind_var = {:id, 1, ["__remf_ind_#{unique_id()}"]}
            tmp_res = {:id, 1, ["__remf_res_#{unique_id()}"]}

            tmp_plist =
              {:id, 1, ["__remf_plist_#{unique_id()}"]}

            tmp_removed =
              {:id, 1, ["__remf_rem_#{unique_id()}"]}

            case place_node do
              {:list, pos, [acc_op | acc_args]} ->
                arg_vars =
                  Enum.map(acc_args, fn _ ->
                    {:id, 1, ["__remf_arg_#{unique_id()}"]}
                  end)

                arg_bindings =
                  Enum.zip(arg_vars, acc_args)
                  |> Enum.map(fn {var, expr} -> {:list, 1, [var, expr]} end)

                bound_target = {:list, pos, [acc_op | arg_vars]}

                all_bindings =
                  arg_bindings ++
                    [{:list, 1, [ind_var, indicator_node]}] ++
                    [
                      {:list, 1,
                       [
                         tmp_res,
                         {:list, 1,
                          [
                            {:id, 1, ["_cl_rem_plist_"]},
                            bound_target,
                            ind_var
                          ]}
                       ]},
                      {:list, 1, [tmp_plist, {:list, 1, [{:id, 1, ["car"]}, tmp_res]}]},
                      {:list, 1, [tmp_removed, {:list, 1, [{:id, 1, ["cadr"]}, tmp_res]}]}
                    ]

                ast =
                  {:list, 1,
                   [
                     {:id, 1, ["let*"]},
                     {:list, 1, all_bindings},
                     {:list, 1, [{:id, 1, ["setf"]}, bound_target, tmp_plist]},
                     tmp_removed
                   ]}

                compile_expr(ast, local_env)

              _ ->
                all_bindings =
                  [{:list, 1, [ind_var, indicator_node]}] ++
                    [
                      {:list, 1,
                       [
                         tmp_res,
                         {:list, 1,
                          [
                            {:id, 1, ["_cl_rem_plist_"]},
                            place_node,
                            ind_var
                          ]}
                       ]},
                      {:list, 1, [tmp_plist, {:list, 1, [{:id, 1, ["car"]}, tmp_res]}]},
                      {:list, 1, [tmp_removed, {:list, 1, [{:id, 1, ["cadr"]}, tmp_res]}]}
                    ]

                ast =
                  {:list, 1,
                   [
                     {:id, 1, ["let*"]},
                     {:list, 1, all_bindings},
                     {:list, 1, [{:id, 1, ["setf"]}, place_node, tmp_plist]},
                     tmp_removed
                   ]}

                compile_expr(ast, local_env)
            end

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:pop, :_cl_pop_] ->
        case args do
          [place_node | _] ->
            uid = unique_id()
            tmp_val = {:id, 1, ["__pop_val_#{uid}"]}
            {bound_place, arg_bindings} = decompose_macro_place(place_node, "pop")

            ast =
              {:list, 1,
               [
                 {:id, 1, ["let*"]},
                 {:list, 1,
                  arg_bindings ++
                    [{:list, 1, [tmp_val, {:list, 1, [{:id, 1, ["car"]}, bound_place]}]}]},
                 {:list, 1,
                  [
                    {:id, 1, ["setf"]},
                    bound_place,
                    {:list, 1, [{:id, 1, ["cdr"]}, bound_place]}
                  ]},
                 tmp_val
               ]}

            compile_expr(ast, local_env)

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:incf, :_cl_incf_] ->
        case args do
          [place_node] ->
            compile_setf(
              [place_node, {:list, 1, [{:id, 1, ["+"]}, place_node, {:lit, 1}]}],
              local_env
            )

          [place_node, delta_node | _] ->
            compile_setf(
              [place_node, {:list, 1, [{:id, 1, ["+"]}, place_node, delta_node]}],
              local_env
            )

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:decf, :_cl_decf_] ->
        case args do
          [place_node] ->
            compile_setf(
              [place_node, {:list, 1, [{:id, 1, ["-"]}, place_node, {:lit, 1}]}],
              local_env
            )

          [place_node, delta_node | _] ->
            compile_setf(
              [place_node, {:list, 1, [{:id, 1, ["-"]}, place_node, delta_node]}],
              local_env
            )

          _ ->
            {:atom, 1, nil}
        end

      name when name in [:case, :_cl_case_] ->
        compile_case(args, local_env)

      name when name in [:ecase, :_cl_ecase_, :ccase, :_cl_ccase_] ->
        compile_ecase(args, local_env)

      name when name in [:typecase, :_cl_typecase_] ->
        compile_typecase(args, local_env)

      name when name in [:etypecase, :_cl_etypecase_, :ctypecase, :_cl_ctypecase_] ->
        compile_etypecase(args, local_env)

      _ ->
        case op do
          {:list, _pos, _} ->
            compiled_fn = compile_expr(op, local_env)
            compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))
            {:call, 1, compiled_fn, compiled_args}

          _ ->
            compile_regular_op_with_compiler_macro(op, args, local_env)
        end
    end
  end

  defp compile_regular_op_with_compiler_macro(op, args, local_env) do
    name = extract_op_name(op)

    shadowed? =
      is_atom(name) and
        (MapSet.member?(local_env, {:direct_fn, name}) or
           MapSet.member?(local_env, {:closure_fn, name}))

    if is_atom(name) and not shadowed? and ExLisp.Env.has_compiler_macro?(name) do
      full_form = {:list, 1, [op | args]}
      lisp_args = Enum.map(args, &ExLisp.Macro.ast_to_lisp_data/1)
      lisp_whole = ExLisp.Macro.ast_to_lisp_data(full_form)

      expanded =
        case ExLisp.Env.get_compiler_macro(name) do
          %ExLisp.Closure{fun: fun} -> fun.([lisp_args, lisp_whole])
          fun when is_function(fun, 2) -> fun.(lisp_args, lisp_whole)
          fun when is_function(fun, 1) -> fun.([lisp_args, lisp_whole])
        end

      expanded_ast = ExLisp.Macro.lisp_data_to_ast(expanded)

      if expanded_ast == full_form do
        compile_regular_op(op, args, local_env)
      else
        compile_expr(expanded_ast, local_env)
      end
    else
      compile_regular_op(op, args, local_env)
    end
  end

  # --- Quote compilation ---

  def compile_quote(ast) do
    case ast do
      {:reader_object, id, inner} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Reader}, {:atom, 1, :shared_object}},
         [{:integer, 1, id}, compile_quote(inner)]}

      {:lit, %ExLisp.Character{code: code}} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Character}, {:atom, 1, :new}},
         [{:integer, 1, code}]}

      {:lit, _pos, %ExLisp.Character{code: code}} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Character}, {:atom, 1, :new}},
         [{:integer, 1, code}]}

      %ExLisp.Character{code: code} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Character}, {:atom, 1, :new}},
         [{:integer, 1, code}]}

      {:lit, val} when is_integer(val) ->
        {:integer, 1, val}

      {:lit, _pos, val} when is_integer(val) ->
        {:integer, 1, val}

      {:lit, val} when is_float(val) ->
        {:float, 1, val}

      {:lit, _pos, val} when is_float(val) ->
        {:float, 1, val}

      {:lit, val} when is_binary(val) ->
        {:bin, 1,
         [{:bin_element, 1, {:string, 1, :erlang.binary_to_list(val)}, :default, :default}]}

      {:lit, _pos, val} when is_binary(val) ->
        {:bin, 1,
         [{:bin_element, 1, {:string, 1, :erlang.binary_to_list(val)}, :default, :default}]}

      {:lit, val} when is_atom(val) ->
        case val do
          nil ->
            {:atom, 1, nil}

          :t ->
            {:atom, 1, :t}

          :T ->
            {:atom, 1, :t}

          _ ->
            str = Atom.to_string(val)

            if String.starts_with?(str, ":") do
              {:atom, 1, val}
            else
              {:atom, 1, str |> String.downcase() |> String.to_atom()}
            end
        end

      {:lit, _pos, val} when is_atom(val) ->
        case val do
          nil ->
            {:atom, 1, nil}

          :t ->
            {:atom, 1, :t}

          :T ->
            {:atom, 1, :t}

          _ ->
            str = Atom.to_string(val)

            if String.starts_with?(str, ":") do
              {:atom, 1, val}
            else
              {:atom, 1, str |> String.downcase() |> String.to_atom()}
            end
        end

      {:keyword, _pos, val} ->
        {:atom, 1, val}

      {:id, _pos, parts} ->
        sym_str = Enum.join(parts, ".")
        atom = normalize_quote_symbol(sym_str)
        {:atom, 1, atom}

      {:vector, _pos, elements} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :vector}},
         [ast_cons_list(Enum.map(elements, &compile_quote/1))]}

      {:list, _pos, elements} ->
        ast_cons_list(Enum.map(elements, &compile_quote/1))

      {:dotted_list, _pos, elements, tail} ->
        ast_cons_list(Enum.map(elements, &compile_quote/1), compile_quote(tail))

      {:quoted, _pos, elements} when is_list(elements) ->
        ast_cons_list(Enum.map(elements, &compile_quote/1))

      {:quoted, _pos, element} ->
        compile_quote(element)

      [] ->
        {nil, 1}

      val when is_integer(val) ->
        {:integer, 1, val}

      val when is_float(val) ->
        {:float, 1, val}

      val when is_binary(val) ->
        {:bin, 1,
         [{:bin_element, 1, {:string, 1, :erlang.binary_to_list(val)}, :default, :default}]}

      val when is_atom(val) ->
        {:atom, 1, val}

      other ->
        compile_expr(other, MapSet.new())
    end
  end

  def normalize_quote_symbol(str) do
    cond do
      String.starts_with?(str, "|") ->
        String.to_atom(str)

      String.starts_with?(str, ":|") ->
        String.to_atom(str)

      String.starts_with?(str, "#:UNINTERNED_") ->
        String.to_atom(str)

      true ->
        down = String.downcase(str)

        case down do
          "nil" ->
            nil

          "t" ->
            :t

          "_cl_1plus_" ->
            :"1+"

          "_cl_1minus_" ->
            :"1-"

          "_cl_lt_" ->
            :<

          "_cl_lte_" ->
            :<=

          "_cl_gt_" ->
            :>

          "_cl_gte_" ->
            :>=

          "_cl_string_eq_" ->
            :"string="

          "_cl_string_neq_" ->
            :"string/="

          "_cl_string_lt_" ->
            :"string<"

          "_cl_string_lte_" ->
            :"string<="

          "_cl_string_gt_" ->
            :"string>"

          "_cl_string_gte_" ->
            :"string>="

          "_cl_char_eq_" ->
            :"char="

          "_cl_char_neq_" ->
            :"char/="

          "_cl_char_lt_" ->
            :"char<"

          "_cl_char_lte_" ->
            :"char<="

          "_cl_char_gt_" ->
            :"char>"

          "_cl_char_gte_" ->
            :"char>="

          "_cl_list_star_" ->
            :"list*"

          _ ->
            case String.split(down, ".", parts: 2) do
              [package, symbol] when package in ["cl", "common-lisp"] ->
                symbol |> String.replace("-", "_") |> String.to_atom()

              _ ->
                String.to_atom(down)
            end
        end
    end
  end

  # --- Function forms (#') ---

  defp compile_function_form(args, local_env) do
    case args do
      [{:list, _pos, [lambda_op | lambda_args]}] ->
        if extract_op_name(lambda_op) == :lambda do
          compile_lambda(lambda_args, local_env)
        else
          compile_function_symbol(lambda_op, local_env)
        end

      [fn_node] ->
        compile_function_symbol(fn_node, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  defp compile_function_symbol(fn_node, local_env) do
    fn_name = extract_symbol_name(fn_node)

    if is_atom(fn_name) and
         (MapSet.member?(local_env, fn_name) or
            MapSet.member?(local_env, {:direct_fn, fn_name}) or
            MapSet.member?(local_env, {:closure_fn, fn_name})) do
      {:var, 1, erl_var_name(fn_name)}
    else
      canonical =
        case BuiltinFunction.canonical_name(fn_name) do
          {:ok, c} -> c
          :error -> fn_name
        end

      {:atom, 1, canonical}
    end
  end

  # --- Control structures ---

  def compile_if([test_node, then_node | rest], local_env) do
    else_node = Enum.at(rest, 0, {:lit, nil})
    else_expr = compile_expr(else_node, local_env)
    then_expr = compile_expr(then_node, local_env)

    {:case, 1,
     {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
      [compile_expr(test_node, local_env)]},
     [
       {:clause, 1, [{:atom, 1, false}], [], [else_expr]},
       {:clause, 1, [{:atom, 1, true}], [], [then_expr]}
     ]}
  end

  def compile_if([test_node], local_env) do
    compile_if([test_node, {:lit, nil}], local_env)
  end

  def compile_when([test_node | body_nodes], local_env) do
    then_expr =
      case body_nodes do
        [] -> {:atom, 1, nil}
        [single] -> compile_expr(single, local_env)
        _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
      end

    {:case, 1,
     {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
      [compile_expr(test_node, local_env)]},
     [
       {:clause, 1, [{:atom, 1, false}], [], [{:atom, 1, nil}]},
       {:clause, 1, [{:atom, 1, true}], [], [then_expr]}
     ]}
  end

  def compile_unless([test_node | body_nodes], local_env) do
    then_expr =
      case body_nodes do
        [] -> {:atom, 1, nil}
        [single] -> compile_expr(single, local_env)
        _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
      end

    {:case, 1,
     {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
      [compile_expr(test_node, local_env)]},
     [
       {:clause, 1, [{:atom, 1, false}], [], [then_expr]},
       {:clause, 1, [{:atom, 1, true}], [], [{:atom, 1, nil}]}
     ]}
  end

  def compile_cond(clauses, local_env) do
    case clauses do
      [] ->
        {:atom, 1, nil}

      [clause | rest_clauses] ->
        case clause do
          {:list, _pos, [test_node | body_nodes]} ->
            test_op = extract_symbol_name(test_node)

            if test_op in [:t, :T] do
              case body_nodes do
                [] -> {:atom, 1, :t}
                [single] -> compile_expr(single, local_env)
                _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
              end
            else
              rest_compiled = compile_cond(rest_clauses, local_env)

              case body_nodes do
                [] ->
                  temp_var = :"V_cond_#{unique_id()}"

                  {:block, 1,
                   [
                     {:match, 1, {:var, 1, temp_var}, compile_expr(test_node, local_env)},
                     {:case, 1,
                      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
                       [{:var, 1, temp_var}]},
                      [
                        {:clause, 1, [{:atom, 1, false}], [], [rest_compiled]},
                        {:clause, 1, [{:atom, 1, true}], [],
                         [
                           {:call, 1,
                            {:remote, 1, {:atom, 1, ExLisp.Builtins},
                             {:atom, 1, :unwrap_mv_primary}}, [{:var, 1, temp_var}]}
                         ]}
                      ]}
                   ]}

                _ ->
                  then_body =
                    case body_nodes do
                      [single] -> compile_expr(single, local_env)
                      _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
                    end

                  {:case, 1,
                   {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
                    [compile_expr(test_node, local_env)]},
                   [
                     {:clause, 1, [{:atom, 1, false}], [], [rest_compiled]},
                     {:clause, 1, [{:atom, 1, true}], [], [then_body]}
                   ]}
              end
            end

          _ ->
            {:atom, 1, nil}
        end
    end
  end

  def compile_case([key_node | clauses], local_env) do
    key_var_sym = :"__case_key_#{unique_id()}"
    key_var_str = Atom.to_string(key_var_sym)
    key_var_ast = {:id, 1, [key_var_str]}

    cond_clauses =
      Enum.map(clauses, fn
        {:list, _pos, [keys_spec | body_nodes]} ->
          clause_body = if body_nodes == [], do: [{:lit, nil}], else: body_nodes

          case keys_spec do
            {:id, _pos2, [name]} when name in ["t", "otherwise"] ->
              {:list, 1, [{:id, 1, ["t"]} | clause_body]}

            {:lit, name} when name in [:t, :otherwise] ->
              {:list, 1, [{:id, 1, ["t"]} | clause_body]}

            {:id, _pos2, ["nil"]} ->
              {:list, 1, [{:lit, nil} | clause_body]}

            {:lit, nil} ->
              {:list, 1, [{:lit, nil} | clause_body]}

            {:list, _pos2, key_list} ->
              tests =
                Enum.map(key_list, fn
                  {:lit, s} when is_binary(s) ->
                    {:lit, nil}

                  s when is_binary(s) ->
                    {:lit, nil}

                  k ->
                    {:list, 1,
                     [{:id, 1, ["case-eql"]}, key_var_ast, {:list, 1, [{:id, 1, ["quote"]}, k]}]}
                end)

              case_test =
                case tests do
                  [] -> {:lit, nil}
                  [single_test] -> single_test
                  multiple -> {:list, 1, [{:id, 1, ["or"]} | multiple]}
                end

              {:list, 1, [case_test | clause_body]}

            {:lit, s} when is_binary(s) ->
              {:list, 1, [{:lit, nil} | clause_body]}

            s when is_binary(s) ->
              {:list, 1, [{:lit, nil} | clause_body]}

            single_key ->
              case_test =
                {:list, 1,
                 [
                   {:id, 1, ["case-eql"]},
                   key_var_ast,
                   {:list, 1, [{:id, 1, ["quote"]}, single_key]}
                 ]}

              {:list, 1, [case_test | clause_body]}
          end

        clause ->
          clause
      end)

    compile_expr(
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1,
          [{:list, 1, [key_var_ast, {:list, 1, [{:id, 1, ["nth-value"]}, {:lit, 0}, key_node]}]}]},
         {:list, 1, [{:id, 1, ["cond"]} | cond_clauses]}
       ]},
      local_env
    )
  end

  def compile_case([], _local_env), do: {:atom, 1, nil}

  def compile_ecase([key_node | clauses], local_env) do
    err_clause =
      {:list, 1,
       [
         {:id, 1, ["t"]},
         {:list, 1, [{:id, 1, ["error"]}, {:lit, "No case match"}]}
       ]}

    compile_case([key_node | clauses ++ [err_clause]], local_env)
  end

  def compile_ecase([], _local_env), do: {:atom, 1, nil}

  def compile_typecase([key_node | clauses], local_env) do
    key_var_sym = :"__typecase_key_#{unique_id()}"
    key_var_str = Atom.to_string(key_var_sym)
    key_var_ast = {:id, 1, [key_var_str]}

    cond_clauses =
      Enum.map(clauses, fn
        {:list, _pos, [type_spec | body_nodes]} ->
          type_name = extract_symbol_name(type_spec)

          if type_name in [:t, :otherwise, :_] do
            {:list, 1, [{:id, 1, ["t"]} | body_nodes]}
          else
            type_test =
              {:list, 1,
               [
                 {:id, 1, ["typep"]},
                 key_var_ast,
                 {:list, 1, [{:id, 1, ["quote"]}, type_spec]}
               ]}

            {:list, 1, [type_test | body_nodes]}
          end

        clause ->
          clause
      end)

    compile_expr(
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, [{:list, 1, [key_var_ast, key_node]}]},
         {:list, 1, [{:id, 1, ["cond"]} | cond_clauses]}
       ]},
      local_env
    )
  end

  def compile_typecase([], _local_env), do: {:atom, 1, nil}

  def compile_etypecase([key_node | clauses], local_env) do
    err_clause =
      {:list, 1,
       [
         {:id, 1, ["t"]},
         {:list, 1, [{:id, 1, ["error"]}, {:lit, "No typecase match"}]}
       ]}

    compile_typecase([key_node | clauses ++ [err_clause]], local_env)
  end

  def compile_etypecase([], _local_env), do: {:atom, 1, nil}

  def compile_check_type(args, local_env) do
    case args do
      [place_node, typespec_node | rest] ->
        type_str =
          case rest do
            [{:lit, s} | _] when is_binary(s) -> s
            _ -> nil
          end

        msg =
          if type_str do
            "The value of ~S is ~S, which is not #{type_str}"
          else
            "The value of ~S is ~S, which is not of type ~S"
          end

        err_args =
          if type_str do
            [{:list, 1, [{:id, 1, ["quote"]}, place_node]}, place_node]
          else
            [
              {:list, 1, [{:id, 1, ["quote"]}, place_node]},
              place_node,
              {:list, 1, [{:id, 1, ["quote"]}, typespec_node]}
            ]
          end

        ast =
          {:list, 1,
           [
             {:id, 1, ["unless"]},
             {:list, 1,
              [
                {:id, 1, ["typep"]},
                place_node,
                {:list, 1, [{:id, 1, ["quote"]}, typespec_node]}
              ]},
             {:list, 1, [{:id, 1, ["error"]}, {:lit, msg} | err_args]}
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_the(args, local_env) do
    case args do
      [typespec_node, value_node | _] ->
        temp_var = {:id, 1, ["__the_val_#{unique_id()}"]}

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, [{:list, 1, [temp_var, value_node]}]},
             {:list, 1,
              [
                {:id, 1, ["unless"]},
                {:list, 1,
                 [
                   {:id, 1, ["typep"]},
                   temp_var,
                   {:list, 1, [{:id, 1, ["quote"]}, typespec_node]}
                 ]},
                {:list, 1,
                 [
                   {:id, 1, ["error"]},
                   {:lit, "The value ~S is not of type ~S"},
                   temp_var,
                   {:list, 1, [{:id, 1, ["quote"]}, typespec_node]}
                 ]}
              ]},
             temp_var
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_deftype(args, _local_env) do
    case args do
      [name_node, params_node | body_nodes] ->
        name_sym = extract_symbol_name(name_node)
        params = extract_deftype_params(params_node)

        # Register in ETS table for compiler access
        ExLisp.Type.define_deftype(name_sym, params, body_nodes)

        {:atom, 1, name_sym}

      _ ->
        {:atom, 1, nil}
    end
  end

  defp extract_deftype_params({:list, _pos, elems}),
    do: Enum.map(elems, &extract_symbol_or_spec/1)

  defp extract_deftype_params({:quoted, _pos, elems}),
    do: Enum.map(elems, &extract_symbol_or_spec/1)

  defp extract_deftype_params([]), do: []
  defp extract_deftype_params(nil), do: []
  defp extract_deftype_params(other), do: [extract_symbol_or_spec(other)]

  defp extract_symbol_or_spec({:list, _pos, [var, def_val | _]}) do
    [extract_symbol_name(var), eval_ast_to_lit(def_val)]
  end

  defp extract_symbol_or_spec(node), do: extract_symbol_name(node)

  defp eval_ast_to_lit({:lit, v}), do: v
  defp eval_ast_to_lit({:id, _, [s]}), do: String.to_atom(s)
  defp eval_ast_to_lit({:quoted, _, node}), do: eval_ast_to_lit(node)
  defp eval_ast_to_lit(_), do: :*

  def compile_progn(forms, local_env) do
    case forms do
      [] -> {:atom, 1, nil}
      [single] -> compile_expr(single, local_env)
      _ -> {:block, 1, Enum.map(forms, &compile_expr(&1, local_env))}
    end
  end

  def compile_prog1([first | rest], local_env) do
    temp_var = :"V_prog1_#{unique_id()}"
    compiled_first = compile_expr(first, local_env)
    compiled_rest = Enum.map(rest, &compile_expr(&1, local_env))

    primary_call =
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :primary_val}},
       [{:var, 1, temp_var}]}

    {:block, 1,
     [{:match, 1, {:var, 1, temp_var}, compiled_first}] ++
       compiled_rest ++
       [primary_call]}
  end

  def compile_prog1([], _local_env), do: {:atom, 1, nil}

  def compile_prog2([first, second | rest], local_env) do
    temp_var = :"V_prog2_#{unique_id()}"
    compiled_first = compile_expr(first, local_env)
    compiled_second = compile_expr(second, local_env)
    compiled_rest = Enum.map(rest, &compile_expr(&1, local_env))

    primary_call =
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :primary_val}},
       [{:var, 1, temp_var}]}

    {:block, 1,
     [compiled_first, {:match, 1, {:var, 1, temp_var}, compiled_second}] ++
       compiled_rest ++
       [primary_call]}
  end

  def compile_prog2([first], local_env) do
    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :primary_val}},
     [compile_expr(first, local_env)]}
  end

  def compile_prog2([], _local_env), do: {:atom, 1, nil}

  def compile_locally(args, local_env) do
    {decls, body_nodes} = split_declarations(args)
    specials = extract_special_vars(decls)
    new_local_env = Enum.reduce(specials, local_env, &MapSet.delete(&2, &1))
    compile_progn(body_nodes, new_local_env)
  end

  # --- Variable binding (let, let*) ---

  def compile_let([bindings_node | body_nodes], local_env) do
    bindings = extract_bindings(bindings_node)
    {decls, actual_body_nodes} = split_declarations(body_nodes)
    specials = extract_special_vars(decls)
    mutated = find_mutated_vars([bindings_node | actual_body_nodes])

    compiled_vals =
      Enum.map(bindings, fn {_var, val_expr} ->
        compile_expr(val_expr, local_env)
      end)

    var_names = Enum.map(bindings, &elem(&1, 0))
    lexical_vars = Enum.reject(var_names, &(&1 in specials))

    new_local_env =
      Enum.reduce(lexical_vars, local_env, fn v, acc ->
        acc = acc |> MapSet.delete(v) |> MapSet.delete({:mutated, v})

        if MapSet.member?(mutated, v) do
          MapSet.put(acc, {:mutated, v})
        else
          MapSet.put(acc, v)
        end
      end)

    special_bindings =
      Enum.flat_map(bindings, fn {v, _val_expr} ->
        if v in specials do
          [{:tuple, 1, [{:atom, 1, v}, {:var, 1, erl_var_name(v)}]}]
        else
          []
        end
      end)

    raw_body =
      case actual_body_nodes do
        [] -> [{:atom, 1, nil}]
        _ -> Enum.map(actual_body_nodes, &compile_expr(&1, new_local_env))
      end

    compiled_body =
      if special_bindings != [] do
        bindings_list_ast = ast_cons_list(special_bindings)

        with_specials_call =
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :with_special_bindings}},
           [
             bindings_list_ast,
             {:fun, 1, {:clauses, [{:clause, 1, [], [], raw_body}]}}
           ]}

        [with_specials_call]
      else
        raw_body
      end

    mutated_vars = Enum.filter(lexical_vars, &MapSet.member?(mutated, &1))

    init_erases =
      Enum.map(mutated_vars, fn v ->
        {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :erase}}, [{:atom, 1, v}]}
      end)

    body_with_try =
      if init_erases != [] do
        [{:try, 1, compiled_body, [], [], init_erases}]
      else
        compiled_body
      end

    erl_params = Enum.map(var_names, fn v -> {:var, 1, erl_var_name(v)} end)

    {:call, 1, {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], body_with_try}]}},
     compiled_vals}
  end

  def compile_let([], _local_env), do: {:atom, 1, nil}

  def compile_symbol_macrolet([bindings_node | body_nodes], local_env) do
    bindings = extract_bindings(bindings_node)
    macro_map = Map.new(bindings)
    expanded_body = Enum.map(body_nodes, &substitute_symbol_macros(&1, macro_map))
    compile_progn(expanded_body, local_env)
  end

  def compile_symbol_macrolet([], _local_env), do: {:atom, 1, nil}

  def compile_with_accessors([bindings_node, instance_node | body], local_env) do
    temp = {:id, 1, ["__with_accessors_#{unique_id()}"]}

    macros =
      bindings_node
      |> extract_bindings()
      |> Enum.map(fn {variable, accessor_node} ->
        {:list, 1,
         [
           {:id, 1, [Atom.to_string(variable)]},
           {:list, 1, [accessor_node, temp]}
         ]}
      end)

    compile_expr(
      {:list, 1,
       [
         {:id, 1, ["let"]},
         {:list, 1, [{:list, 1, [temp, instance_node]}]},
         {:list, 1, [{:id, 1, ["symbol-macrolet"]}, {:list, 1, macros} | body]}
       ]},
      local_env
    )
  end

  def compile_with_accessors(_, _), do: {:atom, 1, nil}

  def compile_with_slots([bindings_node, instance_node | body], local_env) do
    temp = {:id, 1, ["__with_slots_#{unique_id()}"]}

    macros =
      compile_slot_bindings(bindings_node)
      |> Enum.map(fn {variable, slot} ->
        {:list, 1,
         [
           {:id, 1, [Atom.to_string(variable)]},
           {:list, 1,
            [
              {:id, 1, ["slot-value"]},
              temp,
              {:list, 1, [{:id, 1, ["quote"]}, {:id, 1, [Atom.to_string(slot)]}]}
            ]}
         ]}
      end)

    compile_expr(
      {:list, 1,
       [
         {:id, 1, ["let"]},
         {:list, 1, [{:list, 1, [temp, instance_node]}]},
         {:list, 1, [{:id, 1, ["symbol-macrolet"]}, {:list, 1, macros} | body]}
       ]},
      local_env
    )
  end

  def compile_with_slots(_, _), do: {:atom, 1, nil}

  def compile_with_iterator([binding_node | body], helper, local_env) do
    case binding_node do
      {:list, _, [name_node, input_node]} ->
        iterator = {:id, 1, ["__iterator_#{unique_id()}"]}

        compile_expr(
          {:list, 1,
           [
             {:id, 1, ["let"]},
             {:list, 1,
              [
                {:list, 1,
                 [
                   iterator,
                   {:list, 1, [{:id, 1, [Atom.to_string(helper)]}, input_node]}
                 ]}
              ]},
             {:list, 1,
              [
                {:id, 1, ["flet"]},
                {:list, 1,
                 [
                   {:list, 1,
                    [
                      name_node,
                      {:list, 1, []},
                      {:list, 1, [{:id, 1, ["funcall"]}, iterator]}
                    ]}
                 ]}
                | body
              ]}
           ]},
          local_env
        )

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_with_package_iterator([binding_node | body], local_env) do
    case binding_node do
      {:list, _, [name_node, packages_node | types]} ->
        iterator = {:id, 1, ["__package_iterator_#{unique_id()}"]}

        iterator_args =
          if types == [] do
            [packages_node]
          else
            [packages_node, {:list, 1, [{:id, 1, ["list"]} | types]}]
          end

        compile_expr(
          {:list, 1,
           [
             {:id, 1, ["let"]},
             {:list, 1,
              [
                {:list, 1,
                 [
                   iterator,
                   {:list, 1, [{:id, 1, ["package-iterator"]} | iterator_args]}
                 ]}
              ]},
             {:list, 1,
              [
                {:id, 1, ["flet"]},
                {:list, 1,
                 [
                   {:list, 1,
                    [
                      name_node,
                      {:list, 1, []},
                      {:list, 1, [{:id, 1, ["funcall"]}, iterator]}
                    ]}
                 ]}
                | body
              ]}
           ]},
          local_env
        )

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_do_symbols([binding_node | body], helper, local_env) do
    case binding_node do
      {:list, _, [variable | rest]} ->
        {package_node, result_node} =
          case rest do
            [package, result] -> {package, result}
            [package] -> {package, {:lit, nil}}
            [] -> {{:lit, nil}, {:lit, nil}}
            _ -> {{:lit, nil}, {:lit, nil}}
          end

        callback =
          {:list, 1,
           [
             {:id, 1, ["lambda"]},
             {:list, 1, [variable]},
             {:list, 1, [{:id, 1, ["progn"]} | body]}
           ]}

        args =
          case helper do
            :do_all_symbols -> [callback, result_node]
            _ -> [package_node, callback, result_node]
          end

        compile_expr({:list, 1, [{:id, 1, [Atom.to_string(helper)]} | args]}, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  defp compile_slot_bindings({:list, _, elements}),
    do: Enum.map(elements, &compile_slot_binding/1)

  defp compile_slot_bindings(elements) when is_list(elements),
    do: Enum.map(elements, &compile_slot_binding/1)

  defp compile_slot_bindings(_), do: []

  defp compile_slot_binding({:list, _, [variable, slot]}),
    do: {extract_symbol_name(variable), extract_symbol_name(slot)}

  defp compile_slot_binding(variable) do
    symbol = extract_symbol_name(variable)
    {symbol, symbol}
  end

  defp substitute_symbol_macros(ast, macro_map) when map_size(macro_map) == 0, do: ast

  defp substitute_symbol_macros({:id, _pos, [name]} = ast, macro_map) do
    sym = extract_symbol_name(name)

    case Map.fetch(macro_map, sym) do
      {:ok, expansion} -> expansion
      :error -> ast
    end
  end

  defp substitute_symbol_macros({:id, _pos, parts} = ast, macro_map) when is_list(parts) do
    sym = Enum.join(parts, ".") |> extract_symbol_name()

    case Map.fetch(macro_map, sym) do
      {:ok, expansion} -> expansion
      :error -> ast
    end
  end

  defp substitute_symbol_macros({:list, pos, [op | args] = elements}, macro_map) do
    op_sym = extract_symbol_name(op)

    case op_sym do
      :quote ->
        {:list, pos, elements}

      name when name in [:let, :"let*", :_cl_let_star_] ->
        case args do
          [bindings_node | body] ->
            bound_syms = extract_bindings(bindings_node) |> Enum.map(&elem(&1, 0))
            inner_macro_map = Map.drop(macro_map, bound_syms)

            expanded_bindings =
              case bindings_node do
                {:list, b_pos, b_elems} ->
                  {:list, b_pos,
                   Enum.map(b_elems, fn
                     {:list, p, [v, val | r]} ->
                       {:list, p, [v, substitute_symbol_macros(val, macro_map) | r]}

                     other ->
                       other
                   end)}

                other ->
                  other
              end

            expanded_body = Enum.map(body, &substitute_symbol_macros(&1, inner_macro_map))
            {:list, pos, [op, expanded_bindings | expanded_body]}

          _ ->
            {:list, pos, Enum.map(elements, &substitute_symbol_macros(&1, macro_map))}
        end

      _ ->
        {:list, pos, Enum.map(elements, &substitute_symbol_macros(&1, macro_map))}
    end
  end

  defp substitute_symbol_macros({:list, pos, elements}, macro_map) do
    {:list, pos, Enum.map(elements, &substitute_symbol_macros(&1, macro_map))}
  end

  defp substitute_symbol_macros({:quoted, pos, elements}, macro_map) when is_list(elements) do
    {:quoted, pos, Enum.map(elements, &substitute_symbol_macros(&1, macro_map))}
  end

  defp substitute_symbol_macros(other, _macro_map), do: other

  def compile_let_star([bindings_node | body_nodes], local_env) do
    bindings = extract_bindings(bindings_node)
    {decls, actual_body_nodes} = split_declarations(body_nodes)
    specials = extract_special_vars(decls)
    mutated = find_mutated_vars([bindings_node | actual_body_nodes])
    var_names = Enum.map(bindings, &elem(&1, 0))
    mutated_vars = Enum.filter(var_names, &MapSet.member?(mutated, &1))

    init_erases =
      Enum.map(mutated_vars, fn v ->
        {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :erase}}, [{:atom, 1, v}]}
      end)

    chained = compile_let_star_chain(bindings, actual_body_nodes, local_env, specials, mutated)

    if init_erases != [] do
      {:try, 1, [chained], [], [], init_erases}
    else
      chained
    end
  end

  def compile_let_star([], _local_env), do: {:atom, 1, nil}

  defp compile_let_star_chain([], body_nodes, local_env, _specials, _mutated) do
    case body_nodes do
      [] -> {:atom, 1, nil}
      [single] -> compile_expr(single, local_env)
      _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
    end
  end

  defp compile_let_star_chain(
         [{var_name, val_expr} | rest_bindings],
         body_nodes,
         local_env,
         specials,
         mutated
       ) do
    compiled_val = compile_expr(val_expr, local_env)

    new_local_env =
      cond do
        var_name in specials ->
          local_env |> MapSet.delete(var_name) |> MapSet.delete({:mutated, var_name})

        MapSet.member?(mutated, var_name) ->
          local_env |> MapSet.delete(var_name) |> MapSet.put({:mutated, var_name})

        true ->
          local_env |> MapSet.delete({:mutated, var_name}) |> MapSet.put(var_name)
      end

    rest_compiled =
      compile_let_star_chain(rest_bindings, body_nodes, new_local_env, specials, mutated)

    clause_body =
      if var_name in specials do
        bindings_list_ast =
          {:cons, 1, {:tuple, 1, [{:atom, 1, var_name}, {:var, 1, erl_var_name(var_name)}]},
           {nil, 1}}

        with_specials_call =
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :with_special_bindings}},
           [
             bindings_list_ast,
             {:fun, 1, {:clauses, [{:clause, 1, [], [], [rest_compiled]}]}}
           ]}

        [with_specials_call]
      else
        [rest_compiled]
      end

    {:call, 1,
     {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, erl_var_name(var_name)}], [], clause_body}]}},
     [compiled_val]}
  end

  def split_declarations(forms) do
    Enum.split_while(forms, fn
      {:list, _pos, [{:id, _pos2, [name]} | _]} ->
        String.downcase(name) == "declare"

      [:declare | _] ->
        true

      _ ->
        false
    end)
  end

  @doc false
  def mutated_vars(asts), do: find_mutated_vars(asts)

  defp find_mutated_vars(asts) when is_list(asts) do
    Enum.reduce(asts, MapSet.new(), fn ast, acc ->
      MapSet.union(acc, find_mutated_vars(ast))
    end)
  end

  defp find_mutated_vars({:list, _pos, [op | args] = elements}) do
    op_name = extract_symbol_name(op)

    this_mutated =
      case op_name do
        name when name in [:symbol_macrolet, :"symbol-macrolet", :_cl_symbol_macrolet_] ->
          case args do
            [bindings_node | body] ->
              bindings = extract_bindings(bindings_node)
              macro_map = Map.new(bindings)
              expanded_body = Enum.map(body, &substitute_symbol_macros(&1, macro_map))
              find_mutated_vars(expanded_body)

            _ ->
              MapSet.new()
          end

        name
        when name in [
               :setq,
               :_cl_setq_,
               :setf,
               :_cl_setf_,
               :psetq,
               :_cl_psetq_,
               :psetf,
               :_cl_psetf_
             ] ->
          Enum.chunk_every(args, 2)
          |> Enum.flat_map(fn
            [place | _] -> extract_place_vars(place)
            _ -> []
          end)
          |> MapSet.new()

        name
        when name in [
               :incf,
               :_cl_incf_,
               :decf,
               :_cl_decf_,
               :pop,
               :_cl_pop_,
               :remf,
               :_cl_remf_
             ] ->
          case args do
            [place | _] ->
              extract_place_vars(place) |> MapSet.new()

            _ ->
              MapSet.new()
          end

        name when name in [:push, :_cl_push_, :pushnew, :_cl_pushnew_] ->
          case args do
            [_, place | _] ->
              extract_place_vars(place) |> MapSet.new()

            _ ->
              MapSet.new()
          end

        name
        when name in [
               :multiple_value_setq,
               :"multiple-value-setq",
               :_cl_multiple_value_setq_
             ] ->
          case args do
            [{:list, _, vars} | _] ->
              Enum.flat_map(vars, &extract_place_vars/1)
              |> MapSet.new()

            _ ->
              MapSet.new()
          end

        name when name in [:rotatef, :_cl_rotatef_] ->
          Enum.flat_map(args, &extract_place_vars/1)
          |> MapSet.new()

        name when name in [:shiftf, :_cl_shiftf_] ->
          if length(args) > 1 do
            Enum.slice(args, 0..-2//1)
            |> Enum.flat_map(&extract_place_vars/1)
            |> MapSet.new()
          else
            MapSet.new()
          end

        _ ->
          MapSet.new()
      end

    Enum.reduce(elements, this_mutated, fn child, acc ->
      MapSet.union(acc, find_mutated_vars(child))
    end)
  end

  defp find_mutated_vars({:quoted, _pos, elements}) do
    find_mutated_vars(elements)
  end

  defp find_mutated_vars(_), do: MapSet.new()

  defp extract_place_vars(node) do
    case node do
      {:id, _pos, [name]} ->
        sym = extract_symbol_name(name)
        if is_atom(sym) and sym not in [nil, :t], do: [sym], else: []

      {:id, _pos, parts} when is_list(parts) ->
        sym = Enum.join(parts, ".") |> extract_symbol_name()
        if is_atom(sym) and sym not in [nil, :t], do: [sym], else: []

      {:list, _pos, [_op | place_args]} ->
        Enum.flat_map(place_args, &extract_place_vars/1)

      _ ->
        []
    end
  end

  def extract_special_vars(decls) do
    Enum.flat_map(decls, fn
      {:list, _pos, [{:id, _pos2, _} | decl_clauses]} ->
        Enum.flat_map(decl_clauses, fn
          {:list, _pos3, [{:id, _pos4, [name]} | vars]} ->
            if String.downcase(name) == "special" do
              Enum.map(vars, &extract_symbol_name/1)
            else
              []
            end

          _ ->
            []
        end)

      [:declare | decl_clauses] ->
        Enum.flat_map(decl_clauses, fn
          [:special | vars] ->
            Enum.map(vars, fn
              v when is_atom(v) -> v
              {:id, _, [n]} -> String.to_atom(String.downcase(n))
              _ -> nil
            end)
            |> Enum.reject(&is_nil/1)

          _ ->
            []
        end)

      _ ->
        []
    end)
  end

  def extract_bindings({:list, _pos, elements}),
    do: elements |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_binding/1)

  def extract_bindings({:quoted, _pos, elements}),
    do: elements |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_binding/1)

  def extract_bindings(elements) when is_list(elements),
    do: elements |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_binding/1)

  def extract_bindings(_), do: []

  defp parse_single_binding({:list, _pos, [var_node, val_node | _]}) do
    {extract_symbol_name(var_node), val_node}
  end

  defp parse_single_binding({:list, _pos, [var_node]}) do
    {extract_symbol_name(var_node), {:atom, 1, nil}}
  end

  defp parse_single_binding({:quoted, _pos, [var_node, val_node | _]}) do
    {extract_symbol_name(var_node), val_node}
  end

  defp parse_single_binding({:quoted, _pos, [var_node]}) do
    {extract_symbol_name(var_node), {:atom, 1, nil}}
  end

  defp parse_single_binding(var_node) do
    {extract_symbol_name(var_node), {:atom, 1, nil}}
  end

  # --- Local functions (flet, labels) ---

  def compile_flet([bindings_node | body_nodes], local_env) do
    fn_defs = extract_fn_bindings(bindings_node)

    fun_exprs =
      Enum.map(fn_defs, fn {fn_name, params_node, fn_body_nodes} ->
        {decls, actual_fn_body} = split_declarations(fn_body_nodes)
        specials = extract_special_vars(decls)

        if has_lambda_list_keywords?(params_node) do
          raw_args_sym = :__fn_args__
          {bindings, _} = ExLisp.Macro.build_bindings(params_node, raw_args_sym, raw_args_sym)

          let_star_body =
            {:list, 1,
             [
               {:id, 1, ["let*"]},
               {:list, 1, bindings}
             ] ++
               decls ++
               [
                 {:list, 1,
                  [{:id, 1, ["block"]}, {:id, 1, [Atom.to_string(fn_name)]} | actual_fn_body]}
               ]}

          fn_local_env = MapSet.put(local_env, raw_args_sym)
          compiled_body = [compile_expr(let_star_body, fn_local_env)]

          raw_fun =
            {:fun, 1,
             {:clauses,
              [{:clause, 1, [{:var, 1, erl_var_name(raw_args_sym)}], [], compiled_body}]}}

          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Closure}, {:atom, 1, :new}},
           [raw_fun, {:atom, 1, fn_name}, {:atom, 1, true}]}
        else
          param_names = extract_param_names(params_node)
          lexical_params = Enum.reject(param_names, &(&1 in specials))
          fn_local_env = MapSet.union(local_env, MapSet.new(lexical_params))

          special_bindings =
            Enum.flat_map(param_names, fn p ->
              if p in specials do
                [{:tuple, 1, [{:atom, 1, p}, {:var, 1, erl_var_name(p)}]}]
              else
                []
              end
            end)

          raw_fn_body =
            case actual_fn_body do
              [] -> [{:atom, 1, nil}]
              _ -> [compile_block([{:atom, 1, fn_name} | actual_fn_body], fn_local_env)]
            end

          compiled_fn_body =
            if special_bindings != [] do
              bindings_list_ast = ast_cons_list(special_bindings)

              with_specials_call =
                {:call, 1,
                 {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :with_special_bindings}},
                 [
                   bindings_list_ast,
                   {:fun, 1, {:clauses, [{:clause, 1, [], [], raw_fn_body}]}}
                 ]}

              [with_specials_call]
            else
              raw_fn_body
            end

          erl_params = Enum.map(param_names, fn p -> {:var, 1, erl_var_name(p)} end)
          {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], compiled_fn_body}]}}
        end
      end)

    fn_names = Enum.map(fn_defs, &elem(&1, 0))

    new_local_env =
      Enum.reduce(fn_defs, local_env, fn {name, params_node, _}, env ->
        if has_lambda_list_keywords?(params_node) do
          MapSet.put(env, {:closure_fn, name})
        else
          MapSet.put(env, {:direct_fn, name})
        end
      end)

    {_body_decls, actual_body_nodes} = split_declarations(body_nodes)

    compiled_body =
      case actual_body_nodes do
        [] -> [{:atom, 1, nil}]
        _ -> Enum.map(actual_body_nodes, &compile_expr(&1, new_local_env))
      end

    erl_fn_vars = Enum.map(fn_names, fn name -> {:var, 1, erl_var_name(name)} end)

    {:call, 1, {:fun, 1, {:clauses, [{:clause, 1, erl_fn_vars, [], compiled_body}]}}, fun_exprs}
  end

  def compile_flet([], _local_env), do: {:atom, 1, nil}

  def compile_labels([bindings_node | body_nodes], local_env) do
    fn_defs = extract_fn_bindings(bindings_node)

    case fn_defs do
      [] ->
        case body_nodes do
          [] -> {:atom, 1, nil}
          [single] -> compile_expr(single, local_env)
          _ -> {:block, 1, Enum.map(body_nodes, &compile_expr(&1, local_env))}
        end

      _ ->
        fn_names = Enum.map(fn_defs, &elem(&1, 0))
        all_fn_env = Enum.reduce(fn_names, local_env, &MapSet.put(&2, {:closure_fn, &1}))
        dispatcher_var = :"V_disp_#{unique_id()}"

        fn_wrappers =
          Enum.map(fn_defs, fn {name, _params_node, _} ->
            args_var = :"V_args_#{unique_id()}"

            call_dispatcher =
              {:call, 1, {:var, 1, dispatcher_var}, [{:atom, 1, name}, {:var, 1, args_var}]}

            raw_closure_fun =
              {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, args_var}], [], [call_dispatcher]}]}}

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Closure}, {:atom, 1, :new}},
             [raw_closure_fun, {:atom, 1, name}, {:atom, 1, true}]}
          end)

        dispatcher_clauses =
          Enum.map(fn_defs, fn {name, params_node, fn_body_nodes} ->
            args_var_sym = :"__fn_args_#{unique_id()}"

            fn_body_ast =
              if has_lambda_list_keywords?(params_node) do
                {bindings, _} =
                  ExLisp.Macro.build_bindings(params_node, args_var_sym, args_var_sym)

                {:list, 1,
                 [
                   {:id, 1, ["let*"]},
                   {:list, 1, bindings},
                   {:list, 1,
                    [{:id, 1, ["block"]}, {:id, 1, [Atom.to_string(name)]} | fn_body_nodes]}
                 ]}
              else
                param_names = extract_param_names(params_node)

                destruct =
                  Enum.with_index(param_names)
                  |> Enum.map(fn {p, idx} ->
                    {:list, 1,
                     [
                       {:id, 1, [Atom.to_string(p)]},
                       {:list, 1,
                        [{:id, 1, ["nth"]}, {:lit, idx}, {:id, 1, [Atom.to_string(args_var_sym)]}]}
                     ]}
                  end)

                {:list, 1,
                 [
                   {:id, 1, ["let*"]},
                   {:list, 1, destruct},
                   {:list, 1,
                    [{:id, 1, ["block"]}, {:id, 1, [Atom.to_string(name)]} | fn_body_nodes]}
                 ]}
              end

            fn_local_env = MapSet.put(all_fn_env, args_var_sym)
            compiled_clause_body = [compile_expr(fn_body_ast, fn_local_env)]

            wrapper_calls =
              {:call, 1,
               {:fun, 1,
                {:clauses,
                 [
                   {:clause, 1, Enum.map(fn_names, fn n -> {:var, 1, erl_var_name(n)} end), [],
                    compiled_clause_body}
                 ]}}, fn_wrappers}

            {:clause, 1, [{:atom, 1, name}, {:var, 1, erl_var_name(args_var_sym)}], [],
             [wrapper_calls]}
          end)

        dispatcher_fun =
          {:named_fun, 1, dispatcher_var, dispatcher_clauses}

        {_body_decls, actual_body_nodes} = split_declarations(body_nodes)

        compiled_body =
          case actual_body_nodes do
            [] -> [{:atom, 1, nil}]
            _ -> Enum.map(actual_body_nodes, &compile_expr(&1, all_fn_env))
          end

        erl_fn_vars = Enum.map(fn_names, fn name -> {:var, 1, erl_var_name(name)} end)

        {:call, 1,
         {:fun, 1,
          {:clauses,
           [
             {:clause, 1, [{:var, 1, dispatcher_var}], [],
              [
                {:call, 1, {:fun, 1, {:clauses, [{:clause, 1, erl_fn_vars, [], compiled_body}]}},
                 fn_wrappers}
              ]}
           ]}}, [dispatcher_fun]}
    end
  end

  def compile_labels([], _local_env), do: {:atom, 1, nil}

  def extract_fn_bindings({:list, _pos, elements}),
    do: Enum.map(elements, &parse_single_fn_binding/1)

  def extract_fn_bindings({:quoted, _pos, elements}),
    do: Enum.map(elements, &parse_single_fn_binding/1)

  def extract_fn_bindings(elements) when is_list(elements),
    do: Enum.map(elements, &parse_single_fn_binding/1)

  def extract_fn_bindings(_), do: []

  defp parse_single_fn_binding({:list, _pos, [name_node, params_node | body_nodes]}) do
    {extract_symbol_name(name_node), params_node, body_nodes}
  end

  defp parse_single_fn_binding({:quoted, _pos, [name_node, params_node | body_nodes]}) do
    {extract_symbol_name(name_node), params_node, body_nodes}
  end

  defp parse_single_fn_binding([name_node, params_node | body_nodes]) do
    {extract_symbol_name(name_node), params_node, body_nodes}
  end

  defp parse_single_fn_binding({:list, _pos, [name_node]}) do
    {extract_symbol_name(name_node), [], []}
  end

  defp parse_single_fn_binding({:quoted, _pos, [name_node]}) do
    {extract_symbol_name(name_node), [], []}
  end

  defp parse_single_fn_binding([name_node]) do
    {extract_symbol_name(name_node), [], []}
  end

  # --- Logical operations (and, or) ---

  def compile_and([], _local_env), do: {:atom, 1, :t}
  def compile_and([single], local_env), do: compile_expr(single, local_env)

  def compile_and([first | rest], local_env) do
    temp_var = :"V_and_#{unique_id()}"

    {:block, 1,
     [
       {:match, 1, {:var, 1, temp_var}, compile_expr(first, local_env)},
       {:case, 1,
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :truthy?}},
         [{:var, 1, temp_var}]},
        [
          {:clause, 1, [{:atom, 1, false}], [],
           [
             {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :unwrap_mv_primary}},
              [{:var, 1, temp_var}]}
           ]},
          {:clause, 1, [{:atom, 1, true}], [], [compile_and(rest, local_env)]}
        ]}
     ]}
  end

  def compile_or([], _local_env), do: {:atom, 1, nil}
  def compile_or([single], local_env), do: compile_expr(single, local_env)

  def compile_or([first | rest], local_env) do
    temp_var = :"V_or_#{unique_id()}"
    rest_compiled = compile_or(rest, local_env)

    {:case, 1, compile_expr(first, local_env),
     [
       {:clause, 1, [{:atom, 1, nil}], [], [rest_compiled]},
       {:clause, 1, [{:atom, 1, false}], [], [rest_compiled]},
       {:clause, 1, [{nil, 1}], [], [rest_compiled]},
       {:clause, 1, [{:cons, 1, {:atom, 1, :_values_}, {:cons, 1, {nil, 1}, {nil, 1}}}], [],
        [rest_compiled]},
       {:clause, 1,
        [
          {:cons, 1, {:atom, 1, :_values_},
           {:cons, 1, {:cons, 1, {:atom, 1, nil}, {:var, 1, :_}}, {:var, 1, :_}}}
        ], [], [rest_compiled]},
       {:clause, 1,
        [
          {:cons, 1, {:atom, 1, :_values_},
           {:cons, 1, {:cons, 1, {:atom, 1, false}, {:var, 1, :_}}, {:var, 1, :_}}}
        ], [], [rest_compiled]},
       {:clause, 1,
        [
          {:cons, 1, {:atom, 1, :_values_},
           {:cons, 1, {:cons, 1, {nil, 1}, {:var, 1, :_}}, {:var, 1, :_}}}
        ], [], [rest_compiled]},
       {:clause, 1, [{:var, 1, temp_var}], [],
        [
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :unwrap_mv_primary}},
           [{:var, 1, temp_var}]}
        ]}
     ]}
  end

  # --- Anonymous functions (lambda) ---

  def compile_lambda([params_node | body_nodes], local_env) do
    clean_local_env =
      Enum.reject(local_env, fn
        {:__tagbody_local__, _, _, _} -> true
        _ -> false
      end)
      |> MapSet.new()

    if has_lambda_list_keywords?(params_node) do
      raw_args_sym = :__fn_args__
      {bindings, _} = ExLisp.Macro.build_bindings(params_node, raw_args_sym, raw_args_sym)

      let_star_body =
        {:list, 1,
         [
           {:id, 1, ["let*"]},
           {:list, 1, bindings}
           | body_nodes
         ]}

      new_local_env = MapSet.put(clean_local_env, raw_args_sym)
      compiled_body = [compile_expr(let_star_body, new_local_env)]

      raw_fun =
        {:fun, 1,
         {:clauses, [{:clause, 1, [{:var, 1, erl_var_name(raw_args_sym)}], [], compiled_body}]}}

      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Closure}, {:atom, 1, :new}},
       [raw_fun, {:atom, 1, nil}, {:atom, 1, true}]}
    else
      param_names = extract_param_names(params_node)
      mutated = find_mutated_vars(body_nodes)

      new_local_env =
        Enum.reduce(param_names, clean_local_env, fn p, acc ->
          acc = acc |> MapSet.delete(p) |> MapSet.delete({:mutated, p})

          if MapSet.member?(mutated, p) do
            MapSet.put(acc, {:mutated, p})
          else
            MapSet.put(acc, p)
          end
        end)

      mutated_params = Enum.filter(param_names, &MapSet.member?(mutated, &1))

      init_erases =
        Enum.map(mutated_params, fn p ->
          {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :erase}}, [{:atom, 1, p}]}
        end)

      compiled_body =
        case body_nodes do
          [] -> init_erases ++ [{:atom, 1, nil}]
          _ -> init_erases ++ Enum.map(body_nodes, &compile_expr(&1, new_local_env))
        end

      erl_params = Enum.map(param_names, fn p -> {:var, 1, erl_var_name(p)} end)
      {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], compiled_body}]}}
    end
  end

  def compile_lambda([], _local_env), do: {:atom, 1, nil}

  # --- Variable assignment (setq, setf) ---

  def compile_setq(args, local_env) do
    pairs = Enum.chunk_every(args, 2)

    exprs =
      Enum.map(pairs, fn
        [var_node, val_node] ->
          var_name = extract_symbol_name(var_node)
          compiled_val = compile_expr(val_node, local_env)

          cond do
            MapSet.member?(local_env, var_name) or
                MapSet.member?(local_env, {:mutated, var_name}) ->
              {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
               [{:atom, 1, var_name}, compiled_val]}

            ExLisp.Env.has_symbol_macro?(var_name) ->
              compile_single_setf(ExLisp.Env.get_symbol_macro(var_name), val_node, local_env)

            true ->
              {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_var}},
               [{:atom, 1, var_name}, compiled_val]}
          end

        [var_node] ->
          var_name = extract_symbol_name(var_node)

          if MapSet.member?(local_env, var_name) or
               MapSet.member?(local_env, {:mutated, var_name}) do
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
             [{:atom, 1, var_name}, {:atom, 1, nil}]}
          else
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_var}},
             [{:atom, 1, var_name}, {:atom, 1, nil}]}
          end
      end)

    case exprs do
      [] -> {:atom, 1, nil}
      [single] -> single
      _ -> {:block, 1, exprs}
    end
  end

  def compile_setf(args, local_env) do
    case args do
      [place, val] ->
        compile_single_setf(place, val, local_env)

      pairs when is_list(pairs) and rem(length(pairs), 2) == 0 ->
        exprs =
          pairs
          |> Enum.chunk_every(2)
          |> Enum.map(fn [p, v] -> compile_single_setf(p, v, local_env) end)

        {:block, 1, exprs}

      _ ->
        compile_setq(args, local_env)
    end
  end

  defp decompose_macro_place(place_node, prefix) do
    case place_node do
      {:list, pos, [acc_op | acc_args]} ->
        case extract_op_name(acc_op) do
          name when name in [:getf, :_cl_getf_] ->
            case acc_args do
              [target_node | rest_args] ->
                arg_vars =
                  Enum.map(rest_args, fn _ ->
                    {:id, 1, ["__#{prefix}_arg_#{unique_id()}"]}
                  end)

                arg_bindings =
                  Enum.zip(arg_vars, rest_args)
                  |> Enum.map(fn {var, expr} -> {:list, 1, [var, expr]} end)

                bound_place = {:list, pos, [acc_op, target_node | arg_vars]}
                {bound_place, arg_bindings}

              _ ->
                {place_node, []}
            end

          name when name in [:nth, :_cl_nth_] ->
            case acc_args do
              [idx_node, target_node] ->
                idx_var =
                  {:id, 1, ["__#{prefix}_idx_#{unique_id()}"]}

                bound_place = {:list, pos, [acc_op, idx_var, target_node]}
                {bound_place, [{:list, 1, [idx_var, idx_node]}]}

              _ ->
                {place_node, []}
            end

          name when name in [:car, :_cl_car_, :cdr, :_cl_cdr_] ->
            {place_node, []}

          _ ->
            case expand_c_r_place(extract_op_name(acc_op), acc_args) do
              {:ok, _} ->
                {place_node, []}

              :error ->
                arg_vars =
                  Enum.map(acc_args, fn _ ->
                    {:id, 1, ["__#{prefix}_arg_#{unique_id()}"]}
                  end)

                arg_bindings =
                  Enum.zip(arg_vars, acc_args)
                  |> Enum.map(fn {var, expr} -> {:list, 1, [var, expr]} end)

                bound_place = {:list, pos, [acc_op | arg_vars]}
                {bound_place, arg_bindings}
            end
        end

      _ ->
        {place_node, []}
    end
  end

  defp decompose_place_target(target_node) do
    case target_node do
      {:id, _, _} ->
        {:var, target_node, []}

      {:list, _pos, [{:id, _, [p]} | forms]} when p in ["progn", "PROGN"] and forms != [] ->
        init_forms = Enum.drop(forms, -1)
        last_form = List.last(forms)
        dummy_var = {:id, 1, ["__place_init_#{unique_id()}"]}

        progn_binding =
          if init_forms == [] do
            []
          else
            [{:list, 1, [dummy_var, {:list, 1, [{:id, 1, ["progn"]} | init_forms]}]}]
          end

        {inner_kind, inner_target, inner_bindings} = decompose_place_target(last_form)
        {inner_kind, inner_target, progn_binding ++ inner_bindings}

      {:list, pos, [acc_op | acc_args]} ->
        arg_vars =
          Enum.map(acc_args, fn _ ->
            {:id, 1, ["__place_arg_#{unique_id()}"]}
          end)

        arg_bindings =
          Enum.zip(arg_vars, acc_args)
          |> Enum.map(fn {var, expr} -> {:list, 1, [var, expr]} end)

        bound_target = {:list, pos, [acc_op | arg_vars]}
        {:accessor, bound_target, arg_bindings}

      other ->
        var = {:id, 1, ["__place_expr_#{unique_id()}"]}
        {:expr, var, [{:list, 1, [var, other]}]}
    end
  end

  defp decompose_sub_arg(sub_arg) do
    case sub_arg do
      {:id, _, _} ->
        {[], sub_arg}

      {:list, _pos, [{:id, _, [p]} | forms]} when p in ["progn", "PROGN"] and forms != [] ->
        init_forms = Enum.drop(forms, -1)
        last_form = List.last(forms)

        progn_binding =
          if init_forms == [] do
            []
          else
            dummy_var =
              {:id, 1, ["__place_progn_#{unique_id()}"]}

            [{:list, 1, [dummy_var, {:list, 1, [{:id, 1, ["progn"]} | init_forms]}]}]
          end

        {last_bindings, last_var} = decompose_sub_arg(last_form)
        {progn_binding ++ last_bindings, last_var}

      _ ->
        temp_var = {:id, 1, ["__place_sub_#{unique_id()}"]}
        {[{:list, 1, [temp_var, sub_arg]}], temp_var}
    end
  end

  defp decompose_places(places) do
    Enum.reduce(places, {[], []}, fn place, {bindings_acc, rewritten_places_acc} ->
      case place do
        {:list, pos, [op_node | sub_args]} ->
          case extract_op_name(op_node) do
            name when name in [:values, :_cl_values_] ->
              {nested_bindings, nested_rewritten} = decompose_places(sub_args)

              {bindings_acc ++ nested_bindings,
               rewritten_places_acc ++ [{:list, pos, [op_node | nested_rewritten]}]}

            _ ->
              {sub_bindings, sub_vars} =
                Enum.reduce(sub_args, {[], []}, fn sub_arg, {b_acc, v_acc} ->
                  {b, v} = decompose_sub_arg(sub_arg)
                  {b_acc ++ b, v_acc ++ [v]}
                end)

              rewritten_place = {:list, pos, [op_node | sub_vars]}
              {bindings_acc ++ sub_bindings, rewritten_places_acc ++ [rewritten_place]}
          end

        other ->
          {bindings_acc, rewritten_places_acc ++ [other]}
      end
    end)
  end

  defp compile_setf_values(place_args, val_node, local_env) do
    {sub_bindings, rewritten_places} = decompose_places(place_args)
    mv_var = {:id, 1, ["__mv_setf_#{unique_id()}"]}
    mv_form = rewrite_mv_form(val_node)

    setf_exprs =
      Enum.with_index(rewritten_places)
      |> Enum.flat_map(fn {place_i, idx} ->
        val_expr =
          {:list, 1,
           [
             {:id, 1, ["if"]},
             {:list, 1,
              [
                {:id, 1, ["and"]},
                {:list, 1, [{:id, 1, ["consp"]}, mv_var]},
                {:list, 1,
                 [{:id, 1, ["eq"]}, {:list, 1, [{:id, 1, ["car"]}, mv_var]}, {:lit, :_values_}]}
              ]},
             {:list, 1,
              [
                {:id, 1, ["nth"]},
                {:lit, idx},
                {:list, 1, [{:id, 1, ["cadr"]}, mv_var]}
              ]},
             if(idx == 0, do: mv_var, else: {:lit, nil})
           ]}

        case place_i do
          {:list, _pos, [op_node | nested_places]} ->
            case extract_op_name(op_node) do
              name when name in [:values, :_cl_values_] ->
                case nested_places do
                  [] ->
                    []

                  [first_nested | rest_nested] ->
                    [{:list, 1, [{:id, 1, ["setf"]}, first_nested, val_expr]}] ++
                      Enum.map(rest_nested, fn rest_place ->
                        {:list, 1, [{:id, 1, ["setf"]}, rest_place, {:lit, nil}]}
                      end)
                end

              _ ->
                [{:list, 1, [{:id, 1, ["setf"]}, place_i, val_expr]}]
            end

          _ ->
            [{:list, 1, [{:id, 1, ["setf"]}, place_i, val_expr]}]
        end
      end)

    return_vals =
      Enum.with_index(rewritten_places)
      |> Enum.map(fn {_place_i, idx} ->
        {:list, 1,
         [
           {:id, 1, ["if"]},
           {:list, 1,
            [
              {:id, 1, ["and"]},
              {:list, 1, [{:id, 1, ["consp"]}, mv_var]},
              {:list, 1,
               [{:id, 1, ["eq"]}, {:list, 1, [{:id, 1, ["car"]}, mv_var]}, {:lit, :_values_}]}
            ]},
           {:list, 1,
            [
              {:id, 1, ["nth"]},
              {:lit, idx},
              {:list, 1, [{:id, 1, ["cadr"]}, mv_var]}
            ]},
           if(idx == 0, do: mv_var, else: {:lit, nil})
         ]}
      end)

    return_expr =
      case return_vals do
        [] -> {:lit, nil}
        [single] -> single
        multiple -> {:list, 1, [{:id, 1, ["values"]} | multiple]}
      end

    ast =
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, sub_bindings ++ [{:list, 1, [mv_var, mv_form]}]}
         | setf_exprs ++ [return_expr]
       ]}

    compile_expr(ast, local_env)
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

  defp compile_single_setf(place, val_node, local_env) do
    case place do
      {:list, _pos, [{:id, _, [p]} | forms]} when p in ["progn", "PROGN"] and forms != [] ->
        init_forms = Enum.drop(forms, -1)
        last_form = List.last(forms)

        compile_expr(
          {:list, 1,
           [
             {:id, 1, ["progn"]}
             | init_forms ++ [{:list, 1, [{:id, 1, ["setf"]}, last_form, val_node]}]
           ]},
          local_env
        )

      {:list, pos, [op_node | place_args]} ->
        op = extract_op_name(op_node)

        cond do
          is_cxr?(op) ->
            expanded = expand_cxr_place(op, place_args, pos)
            compile_single_setf(expanded, val_node, local_env)

          is_nth_alias?(op) ->
            expanded = expand_nth_alias_place(op, place_args, pos)
            compile_single_setf(expanded, val_node, local_env)

          true ->
            case op do
              name when name in [:documentation, :_cl_documentation_] ->
                case place_args do
                  [target_node, type_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
                     [
                       compile_expr(target_node, local_env),
                       compile_expr(type_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  [target_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
                     [
                       compile_expr(target_node, local_env),
                       {:atom, 1, :function},
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:values, :_cl_values_] ->
                compile_setf_values(place_args, val_node, local_env)

              name when name in [:car, :_cl_car_] ->
                case place_args do
                  [target_node] ->
                    case target_node do
                      {:list, _pos, [{:id, _, ["progn"]} | forms]} when forms != [] ->
                        init_forms = Enum.drop(forms, -1)
                        last_form = List.last(forms)

                        new_setf =
                          {:list, 1,
                           [
                             {:id, 1, ["setf"]},
                             {:list, 1, [{:id, 1, ["car"]}, last_form]},
                             val_node
                           ]}

                        compile_expr(
                          {:list, 1, [{:id, 1, ["progn"]} | init_forms ++ [new_setf]]},
                          local_env
                        )

                      _ ->
                        val_var =
                          {:id, 1, ["__setf_val_#{unique_id()}"]}

                        ast =
                          {:list, 1,
                           [
                             {:id, 1, ["let*"]},
                             {:list, 1, [{:list, 1, [val_var, val_node]}]},
                             {:list, 1,
                              [
                                {:id, 1, ["setf"]},
                                target_node,
                                {:list, 1,
                                 [
                                   {:id, 1, ["cons"]},
                                   val_var,
                                   {:list, 1, [{:id, 1, ["cdr"]}, target_node]}
                                 ]}
                              ]},
                             val_var
                           ]}

                        compile_expr(ast, local_env)
                    end

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:cdr, :_cl_cdr_] ->
                case place_args do
                  [target_node] ->
                    case target_node do
                      {:list, _pos, [{:id, _, ["progn"]} | forms]} when forms != [] ->
                        init_forms = Enum.drop(forms, -1)
                        last_form = List.last(forms)

                        new_setf =
                          {:list, 1,
                           [
                             {:id, 1, ["setf"]},
                             {:list, 1, [{:id, 1, ["cdr"]}, last_form]},
                             val_node
                           ]}

                        compile_expr(
                          {:list, 1, [{:id, 1, ["progn"]} | init_forms ++ [new_setf]]},
                          local_env
                        )

                      _ ->
                        val_var =
                          {:id, 1, ["__setf_val_#{unique_id()}"]}

                        ast =
                          {:list, 1,
                           [
                             {:id, 1, ["let*"]},
                             {:list, 1, [{:list, 1, [val_var, val_node]}]},
                             {:list, 1,
                              [
                                {:id, 1, ["setf"]},
                                target_node,
                                {:list, 1,
                                 [
                                   {:id, 1, ["cons"]},
                                   {:list, 1, [{:id, 1, ["car"]}, target_node]},
                                   val_var
                                 ]}
                              ]},
                             val_var
                           ]}

                        compile_expr(ast, local_env)
                    end

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:nth, :_cl_nth_] ->
                case place_args do
                  [idx_node, target_node] ->
                    case target_node do
                      {:list, _pos, [{:id, _, ["progn"]} | forms]} when forms != [] ->
                        init_forms = Enum.drop(forms, -1)
                        last_form = List.last(forms)

                        new_setf =
                          {:list, 1,
                           [
                             {:id, 1, ["setf"]},
                             {:list, 1, [{:id, 1, ["nth"]}, idx_node, last_form]},
                             val_node
                           ]}

                        compile_expr(
                          {:list, 1, [{:id, 1, ["progn"]} | init_forms ++ [new_setf]]},
                          local_env
                        )

                      _ ->
                        val_var =
                          {:id, 1, ["__setf_val_#{unique_id()}"]}

                        idx_var =
                          {:id, 1, ["__setf_idx_#{unique_id()}"]}

                        ast =
                          {:list, 1,
                           [
                             {:id, 1, ["let*"]},
                             {:list, 1,
                              [
                                {:list, 1, [idx_var, idx_node]},
                                {:list, 1, [val_var, val_node]}
                              ]},
                             {:list, 1,
                              [
                                {:id, 1, ["setf"]},
                                target_node,
                                {:list, 1,
                                 [
                                   {:id, 1, ["_cl_set_nth_"]},
                                   idx_var,
                                   target_node,
                                   val_var
                                 ]}
                              ]},
                             val_var
                           ]}

                        compile_expr(ast, local_env)
                    end

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:getf, :_cl_getf_] ->
                case place_args do
                  [target_node, indicator_node | default_rest] ->
                    default_node = List.first(default_rest)

                    val_var =
                      {:id, 1, ["__setf_val_#{unique_id()}"]}

                    ind_var =
                      {:id, 1, ["__setf_ind_#{unique_id()}"]}

                    def_bindings =
                      if default_node do
                        def_var =
                          {:id, 1, ["__setf_def_#{unique_id()}"]}

                        [{:list, 1, [def_var, default_node]}]
                      else
                        []
                      end

                    case target_node do
                      {:list, pos, [acc_op | acc_args]} ->
                        {arg_bindings, bound_args} =
                          Enum.reduce(acc_args, {[], []}, fn
                            {:list, _, [{:id, _, ["progn"]} | forms]} = _arg_progn, {b_acc, a_acc}
                            when forms != [] ->
                              init_forms = Enum.drop(forms, -1)
                              last_form = List.last(forms)

                              dummy_var =
                                {:id, 1, ["__setf_init_#{unique_id()}"]}

                              progn_init = {:list, 1, [{:id, 1, ["progn"]} | init_forms]}

                              {b_acc ++ [{:list, 1, [dummy_var, progn_init]}],
                               a_acc ++ [last_form]}

                            {:id, _, _} = arg_id, {b_acc, a_acc} ->
                              {b_acc, a_acc ++ [arg_id]}

                            other_arg, {b_acc, a_acc} ->
                              arg_var =
                                {:id, 1, ["__setf_arg_#{unique_id()}"]}

                              {b_acc ++ [{:list, 1, [arg_var, other_arg]}], a_acc ++ [arg_var]}
                          end)

                        bound_target = {:list, pos, [acc_op | bound_args]}

                        all_bindings =
                          arg_bindings ++
                            [{:list, 1, [ind_var, indicator_node]}] ++
                            def_bindings ++
                            [{:list, 1, [val_var, val_node]}]

                        ast =
                          {:list, 1,
                           [
                             {:id, 1, ["let*"]},
                             {:list, 1, all_bindings},
                             {:list, 1,
                              [
                                {:id, 1, ["setf"]},
                                bound_target,
                                {:list, 1,
                                 [
                                   {:id, 1, ["_cl_put_plist_"]},
                                   bound_target,
                                   ind_var,
                                   val_var
                                 ]}
                              ]},
                             val_var
                           ]}

                        compile_expr(ast, local_env)

                      _ ->
                        all_bindings =
                          [{:list, 1, [ind_var, indicator_node]}] ++
                            def_bindings ++
                            [{:list, 1, [val_var, val_node]}]

                        ast =
                          {:list, 1,
                           [
                             {:id, 1, ["let*"]},
                             {:list, 1, all_bindings},
                             {:list, 1,
                              [
                                {:id, 1, ["setf"]},
                                target_node,
                                {:list, 1,
                                 [
                                   {:id, 1, ["_cl_put_plist_"]},
                                   target_node,
                                   ind_var,
                                   val_var
                                 ]}
                              ]},
                             val_var
                           ]}

                        compile_expr(ast, local_env)
                    end

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:symbol_function, :_cl_symbol_function_, :fdefinition] ->
                case place_args do
                  [sym_node | _] ->
                    setter =
                      if name in [:fdefinition],
                        do: :set_fdefinition,
                        else: :set_symbol_function

                    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, setter}},
                     [compile_expr(sym_node, local_env), compile_expr(val_node, local_env)]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:symbol_value, :_cl_symbol_value_] ->
                case place_args do
                  [sym_node | _] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_symbol_value}},
                     [compile_expr(sym_node, local_env), compile_expr(val_node, local_env)]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              :gethash ->
                case place_args do
                  [key_node, table_node | _] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_gethash}},
                     [
                       compile_expr(key_node, local_env),
                       compile_expr(table_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:char, :_cl_char_, :schar, :_cl_schar_] ->
                case place_args do
                  [seq_node, idx_node] ->
                    {kind, target, target_bindings} = decompose_place_target(seq_node)

                    idx_var =
                      {:id, 1, ["__setf_char_idx_#{unique_id()}"]}

                    val_var =
                      {:id, 1, ["__setf_char_val_#{unique_id()}"]}

                    all_bindings =
                      target_bindings ++
                        [
                          {:list, 1, [idx_var, idx_node]},
                          {:list, 1, [val_var, val_node]}
                        ]

                    update_call =
                      {:list, 1,
                       [
                         {:id, 1, ["_cl_set_char_update_seq_"]},
                         target,
                         idx_var,
                         val_var
                       ]}

                    set_form =
                      case kind do
                        :var -> {:list, 1, [{:id, 1, ["setq"]}, target, update_call]}
                        :accessor -> {:list, 1, [{:id, 1, ["setf"]}, target, update_call]}
                        :expr -> update_call
                      end

                    ast =
                      {:list, 1,
                       [
                         {:id, 1, ["let*"]},
                         {:list, 1, all_bindings},
                         set_form,
                         val_var
                       ]}

                    compile_expr(ast, local_env)

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:elt, :_cl_elt_] ->
                case place_args do
                  [seq_node, idx_node] ->
                    {kind, target, target_bindings} = decompose_place_target(seq_node)

                    idx_var =
                      {:id, 1, ["__setf_elt_idx_#{unique_id()}"]}

                    val_var =
                      {:id, 1, ["__setf_elt_val_#{unique_id()}"]}

                    all_bindings =
                      target_bindings ++
                        [
                          {:list, 1, [idx_var, idx_node]},
                          {:list, 1, [val_var, val_node]}
                        ]

                    update_call =
                      {:list, 1,
                       [
                         {:id, 1, ["_cl_set_elt_update_seq_"]},
                         target,
                         idx_var,
                         val_var
                       ]}

                    set_form =
                      case kind do
                        :var -> {:list, 1, [{:id, 1, ["setq"]}, target, update_call]}
                        :accessor -> {:list, 1, [{:id, 1, ["setf"]}, target, update_call]}
                        :expr -> update_call
                      end

                    ast =
                      {:list, 1,
                       [
                         {:id, 1, ["let*"]},
                         {:list, 1, all_bindings},
                         set_form,
                         val_var
                       ]}

                    compile_expr(ast, local_env)

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:subseq, :_cl_subseq_] ->
                case place_args do
                  [seq_node, start_node] ->
                    {kind, target, target_bindings} = decompose_place_target(seq_node)

                    start_var =
                      {:id, 1, ["__setf_subseq_start_#{unique_id()}"]}

                    val_var =
                      {:id, 1, ["__setf_subseq_val_#{unique_id()}"]}

                    all_bindings =
                      target_bindings ++
                        [
                          {:list, 1, [start_var, start_node]},
                          {:list, 1, [val_var, val_node]}
                        ]

                    update_call =
                      {:list, 1,
                       [
                         {:id, 1, ["_cl_set_subseq_update_seq_"]},
                         target,
                         start_var,
                         val_var
                       ]}

                    set_form =
                      case kind do
                        :var -> {:list, 1, [{:id, 1, ["setq"]}, target, update_call]}
                        :accessor -> {:list, 1, [{:id, 1, ["setf"]}, target, update_call]}
                        :expr -> update_call
                      end

                    ast =
                      {:list, 1,
                       [
                         {:id, 1, ["let*"]},
                         {:list, 1, all_bindings},
                         set_form,
                         val_var
                       ]}

                    compile_expr(ast, local_env)

                  [seq_node, start_node, end_node] ->
                    {kind, target, target_bindings} = decompose_place_target(seq_node)

                    start_var =
                      {:id, 1, ["__setf_subseq_start_#{unique_id()}"]}

                    end_var =
                      {:id, 1, ["__setf_subseq_end_#{unique_id()}"]}

                    val_var =
                      {:id, 1, ["__setf_subseq_val_#{unique_id()}"]}

                    all_bindings =
                      target_bindings ++
                        [
                          {:list, 1, [start_var, start_node]},
                          {:list, 1, [end_var, end_node]},
                          {:list, 1, [val_var, val_node]}
                        ]

                    update_call =
                      {:list, 1,
                       [
                         {:id, 1, ["_cl_set_subseq_update_seq_"]},
                         target,
                         start_var,
                         end_var,
                         val_var
                       ]}

                    set_form =
                      case kind do
                        :var -> {:list, 1, [{:id, 1, ["setq"]}, target, update_call]}
                        :accessor -> {:list, 1, [{:id, 1, ["setf"]}, target, update_call]}
                        :expr -> update_call
                      end

                    ast =
                      {:list, 1,
                       [
                         {:id, 1, ["let*"]},
                         {:list, 1, all_bindings},
                         set_form,
                         val_var
                       ]}

                    compile_expr(ast, local_env)

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:row_major_aref, :_cl_row_major_aref_, :"row-major-aref"] ->
                case place_args do
                  [arr_node, idx_node] ->
                    arr_var = :"V_arr_#{unique_id()}"
                    idx_var = :"V_idx_#{unique_id()}"
                    val_var = :"V_val_#{unique_id()}"

                    {:block, 1,
                     [
                       {:match, 1, {:var, 1, arr_var}, compile_expr(arr_node, local_env)},
                       {:match, 1, {:var, 1, idx_var}, compile_expr(idx_node, local_env)},
                       {:match, 1, {:var, 1, val_var}, compile_expr(val_node, local_env)},
                       {:call, 1,
                        {:remote, 1, {:atom, 1, ExLisp.Builtins},
                         {:atom, 1, :set_row_major_aref}},
                        [{:var, 1, arr_var}, {:var, 1, idx_var}, {:var, 1, val_var}]}
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:svref, :_cl_svref_] ->
                case place_args do
                  [arr_node, idx_node] ->
                    arr_var = :"V_arr_#{unique_id()}"
                    idx_var = :"V_idx_#{unique_id()}"
                    val_var = :"V_val_#{unique_id()}"

                    {:block, 1,
                     [
                       {:match, 1, {:var, 1, arr_var}, compile_expr(arr_node, local_env)},
                       {:match, 1, {:var, 1, idx_var}, compile_expr(idx_node, local_env)},
                       {:match, 1, {:var, 1, val_var}, compile_expr(val_node, local_env)},
                       {:call, 1,
                        {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_svref}},
                        [{:var, 1, arr_var}, {:var, 1, idx_var}, {:var, 1, val_var}]}
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:aref, :_cl_aref_, :bit, :_cl_bit_, :sbit, :_cl_sbit_] ->
                case place_args do
                  [arr_node | idx_nodes] ->
                    {kind, target, target_bindings} = decompose_place_target(arr_node)

                    idx_vars =
                      Enum.map(idx_nodes, fn _ ->
                        {:id, 1, ["__setf_aref_idx_#{unique_id()}"]}
                      end)

                    val_var = {:id, 1, ["__setf_aref_val_#{unique_id()}"]}

                    idx_bindings =
                      Enum.zip(idx_vars, idx_nodes)
                      |> Enum.map(fn {var, node} -> {:list, 1, [var, node]} end)

                    all_bindings =
                      target_bindings ++ idx_bindings ++ [{:list, 1, [val_var, val_node]}]

                    update_call =
                      {:list, 1,
                       [
                         {:id, 1, ["_cl_set_aref_update_seq_"]},
                         target,
                         {:list, 1, [{:id, 1, ["list"]} | idx_vars]},
                         val_var
                       ]}

                    set_form =
                      case kind do
                        :var -> {:list, 1, [{:id, 1, ["setq"]}, target, update_call]}
                        :accessor -> {:list, 1, [{:id, 1, ["setf"]}, target, update_call]}
                        :expr -> update_call
                      end

                    compile_expr(
                      {:list, 1,
                       [
                         {:id, 1, ["let*"]},
                         {:list, 1, all_bindings},
                         set_form,
                         val_var
                       ]},
                      local_env
                    )

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:get, :_cl_get_] ->
                case place_args do
                  [sym_node, prop_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_symbol_prop}},
                     [
                       compile_expr(sym_node, local_env),
                       compile_expr(prop_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  [sym_node, prop_node, def_node] ->
                    sym_var = :"V_getsym_#{unique_id()}"
                    prop_var = :"V_getprop_#{unique_id()}"

                    {:block, 1,
                     [
                       {:match, 1, {:var, 1, sym_var}, compile_expr(sym_node, local_env)},
                       {:match, 1, {:var, 1, prop_var}, compile_expr(prop_node, local_env)},
                       compile_expr(def_node, local_env),
                       {:call, 1,
                        {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_symbol_prop}},
                        [
                          {:var, 1, sym_var},
                          {:var, 1, prop_var},
                          compile_expr(val_node, local_env)
                        ]}
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:symbol_plist, :_cl_symbol_plist_] ->
                case place_args do
                  [sym_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_symbol_plist}},
                     [
                       compile_expr(sym_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:slot_value, :_cl_slot_value_] ->
                case place_args do
                  [inst_node, slot_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_slot_value}},
                     [
                       compile_expr(inst_node, local_env),
                       compile_expr(slot_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              :ldb ->
                case place_args do
                  [bytespec_node, target_node] ->
                    dpb_call =
                      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :dpb}},
                       [
                         compile_expr(val_node, local_env),
                         compile_expr(bytespec_node, local_env),
                         compile_expr(target_node, local_env)
                       ]}

                    compile_single_setf(target_node, dpb_call, local_env)

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              :mask_field ->
                case place_args do
                  [bytespec_node, target_node] ->
                    deposit_call =
                      {:call, 1,
                       {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :deposit_field}},
                       [
                         compile_expr(val_node, local_env),
                         compile_expr(bytespec_node, local_env),
                         compile_expr(target_node, local_env)
                       ]}

                    compile_single_setf(target_node, deposit_call, local_env)

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:readtable_case, :_cl_readtable_case_] ->
                case place_args do
                  [readtable_node] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Readtable}, {:atom, 1, :set_readtable_case}},
                     [compile_expr(readtable_node, local_env), compile_expr(val_node, local_env)]}

                  [] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Readtable}, {:atom, 1, :set_readtable_case}},
                     [
                       {:call, 1,
                        {:remote, 1, {:atom, 1, ExLisp.Readtable},
                         {:atom, 1, :current_readtable}}, []},
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              name when name in [:fill_pointer, :_cl_fill_pointer_] ->
                case place_args do
                  [arr_node | _] ->
                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_fill_pointer}},
                     [
                       compile_expr(arr_node, local_env),
                       compile_expr(val_node, local_env)
                     ]}

                  _ ->
                    compile_setq([place, val_node], local_env)
                end

              accessor_name when is_atom(accessor_name) and length(place_args) == 1 ->
                case expand_c_r_place(accessor_name, place_args) do
                  {:ok, new_place} ->
                    compile_single_setf(new_place, val_node, local_env)

                  :error ->
                    # e.g. (person-name p) -> set_struct_slot(p, :name, val)
                    [target_node] = place_args
                    accessor_str = Atom.to_string(accessor_name)

                    slot_name =
                      case String.split(accessor_str, "_") do
                        [_struct_prefix | rest_parts] when rest_parts != [] ->
                          Enum.join(rest_parts, "_") |> String.to_atom()

                        _ ->
                          accessor_name
                      end

                    {:call, 1,
                     {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_struct_slot}},
                     [
                       compile_expr(target_node, local_env),
                       {:atom, 1, slot_name},
                       compile_expr(val_node, local_env)
                     ]}
                end

              _ ->
                case expand_c_r_place(extract_op_name(op_node), place_args) do
                  {:ok, new_place} ->
                    compile_single_setf(new_place, val_node, local_env)

                  :error ->
                    setf_fn_sym = :"setf_#{extract_op_name(op_node)}"

                    if is_atom(setf_fn_sym) and
                         (MapSet.member?(local_env, setf_fn_sym) or
                            ExLisp.Env.has_fun?(setf_fn_sym)) do
                      setf_call =
                        {:list, 1,
                         [{:id, 1, [Atom.to_string(setf_fn_sym)]}, val_node | place_args]}

                      compile_expr(setf_call, local_env)
                    else
                      compile_setq([place, val_node], local_env)
                    end
                end
            end
        end

      _ ->
        compile_setq([place, val_node], local_env)
    end
  end

  defp expand_c_r_place(name, [target_node]) when is_atom(name) do
    case target_node do
      {:list, _pos, [{:id, _, [p]} | forms]} when p in ["progn", "PROGN"] and forms != [] ->
        init_forms = Enum.drop(forms, -1)
        last_form = List.last(forms)

        case expand_c_r_place(name, [last_form]) do
          {:ok, expanded} ->
            {:ok, {:list, 1, [{:id, 1, ["progn"]} | init_forms ++ [expanded]]}}

          :error ->
            :error
        end

      _ ->
        str =
          name
          |> Atom.to_string()
          |> String.downcase()
          |> String.trim_leading(":")
          |> String.trim_leading("_cl_")
          |> String.trim_trailing("_")

        case str do
          "first" ->
            {:ok, {:list, 1, [{:id, 1, ["car"]}, target_node]}}

          "second" ->
            {:ok, {:list, 1, [{:id, 1, ["cadr"]}, target_node]}}

          "third" ->
            {:ok, {:list, 1, [{:id, 1, ["caddr"]}, target_node]}}

          "fourth" ->
            {:ok, {:list, 1, [{:id, 1, ["cadddr"]}, target_node]}}

          "fifth" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 4}, target_node]}}

          "sixth" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 5}, target_node]}}

          "seventh" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 6}, target_node]}}

          "eighth" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 7}, target_node]}}

          "ninth" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 8}, target_node]}}

          "tenth" ->
            {:ok, {:list, 1, [{:id, 1, ["nth"]}, {:lit, 9}, target_node]}}

          "rest" ->
            {:ok, {:list, 1, [{:id, 1, ["cdr"]}, target_node]}}

          "c" <> rest when byte_size(rest) >= 3 ->
            if String.ends_with?(rest, "r") do
              mid = binary_part(rest, 0, byte_size(rest) - 1)

              if Regex.match?(~r/^[ad]+$/, mid) and byte_size(mid) >= 2 do
                first_char = String.first(mid)
                rem_mid = String.slice(mid, 1..-1//1)
                first_op = if first_char == "a", do: "car", else: "cdr"
                rem_op = "c" <> rem_mid <> "r"

                {:ok,
                 {:list, 1, [{:id, 1, [first_op]}, {:list, 1, [{:id, 1, [rem_op]}, target_node]}]}}
              else
                :error
              end
            else
              :error
            end

          _ ->
            :error
        end
    end
  end

  defp expand_c_r_place(_, _), do: :error

  # --- Loop & control flow (loop, block, return, return-from, unwind-protect, do, tagbody, go, dotimes, dolist) ---

  def compile_block([name_node | body_nodes], local_env) do
    block_name = to_atom_symbol(name_node)
    unique_tag = :"__block_#{block_name}_#{unique_id()}"

    filtered_env =
      Enum.reject(local_env, fn
        {:__block__, ^block_name, _} -> true
        _ -> false
      end)
      |> MapSet.new()

    new_local_env = MapSet.put(filtered_env, {:__block__, block_name, unique_tag})

    compiled_body =
      case body_nodes do
        [] -> [{:atom, 1, nil}]
        _ -> Enum.map(body_nodes, &compile_expr(&1, new_local_env))
      end

    ret_var = :"V_ret_#{unique_id()}"

    {:try, 1, compiled_body, [],
     [
       {:clause, 1,
        [
          {:tuple, 1,
           [
             {:atom, 1, :throw},
             {:tuple, 1, [{:atom, 1, :lisp_return}, {:atom, 1, unique_tag}, {:var, 1, ret_var}]},
             {:var, 1, :_}
           ]}
        ], [], [{:var, 1, ret_var}]}
     ], []}
  end

  def compile_return_from([name_node | val_nodes], local_env) do
    block_name = to_atom_symbol(name_node)

    target_tag =
      Enum.find_value(local_env, block_name, fn
        {:__block__, ^block_name, tag} -> tag
        _ -> nil
      end)

    val_expr =
      case val_nodes do
        [] -> {:atom, 1, nil}
        [single] -> compile_expr(single, local_env)
        _ -> compile_progn(val_nodes, local_env)
      end

    {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :throw}},
     [{:tuple, 1, [{:atom, 1, :lisp_return}, {:atom, 1, target_tag}, val_expr]}]}
  end

  defp to_atom_symbol(node) do
    case node do
      nil ->
        nil

      {:atom, _, a} ->
        a

      {:lit, nil} ->
        nil

      {:lit, a} when is_atom(a) ->
        a |> Atom.to_string() |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      {:lit, i} when is_integer(i) ->
        String.to_atom("tag_#{i}")

      {:symbol, _, a} when is_atom(a) ->
        a |> Atom.to_string() |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      {:id, _, [s]} when is_binary(s) ->
        s |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      {:id, _, parts} when is_list(parts) ->
        Enum.join(parts, ".") |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      a when is_atom(a) ->
        a |> Atom.to_string() |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      i when is_integer(i) ->
        String.to_atom("tag_#{i}")

      s when is_binary(s) ->
        s |> String.downcase() |> String.replace("-", "_") |> String.to_atom()

      _ ->
        String.to_atom("#{inspect(node)}")
    end
  end

  def compile_return(args, local_env) do
    compile_return_from([{:atom, 1, nil} | args], local_env)
  end

  def compile_loop(body_nodes, local_env) do
    if ExLisp.Loop.extended_loop?(body_nodes) do
      expanded_ast = ExLisp.Loop.expand(body_nodes)
      compile_expr(expanded_ast, local_env)
    else
      # Implicit (block nil ...)
      block_name = nil
      unique_tag = :"__block_nil_#{unique_id()}"

      filtered_env =
        Enum.reject(local_env, fn
          {:__block__, ^block_name, _} -> true
          _ -> false
        end)
        |> MapSet.new()

      new_local_env = MapSet.put(filtered_env, {:__block__, block_name, unique_tag})

      loop_fun_name = :"Loop_#{unique_id()}"
      compiled_body = Enum.map(body_nodes, &compile_expr(&1, new_local_env))

      loop_clauses = [
        {:clause, 1, [], [], compiled_body ++ [{:call, 1, {:var, 1, loop_fun_name}, []}]}
      ]

      loop_call = {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses}, []}

      ret_var = :"V_ret_#{unique_id()}"

      {:try, 1, [loop_call], [],
       [
         {:clause, 1,
          [
            {:tuple, 1,
             [
               {:atom, 1, :throw},
               {:tuple, 1,
                [{:atom, 1, :lisp_return}, {:atom, 1, unique_tag}, {:var, 1, ret_var}]},
               {:var, 1, :_}
             ]}
          ], [], [{:var, 1, ret_var}]}
       ], []}
    end
  end

  def compile_unwind_protect([protected_node | cleanup_nodes], local_env) do
    protected_expr = compile_expr(protected_node, local_env)
    compiled_cleanups = Enum.map(cleanup_nodes, &compile_expr(&1, local_env))
    cleanups = if compiled_cleanups == [], do: [{:atom, 1, nil}], else: compiled_cleanups

    {:try, 1, [protected_expr], [], [], cleanups}
  end

  def compile_ignore_errors(forms, local_env) do
    compiled_forms =
      case forms do
        [] -> [{:atom, 1, nil}]
        _ -> Enum.map(forms, &compile_expr(&1, local_env))
      end

    {:try, 1, compiled_forms, [],
     [
       {:clause, 1,
        [
          {:tuple, 1,
           [
             {:atom, 1, :error},
             {:var, 1, :_},
             {:var, 1, :_}
           ]}
        ], [], [{:atom, 1, nil}]}
     ], []}
  end

  def compile_define_condition([name_node, parents_node | rest_nodes], local_env) do
    cond_name = extract_symbol_name(name_node)

    parents =
      case parents_node do
        {:list, _, p_list} -> Enum.map(p_list, &extract_symbol_name/1)
        {:quoted, _, p_list} when is_list(p_list) -> Enum.map(p_list, &extract_symbol_name/1)
        nil -> [:condition]
        _ -> [extract_symbol_name(parents_node)]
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
          [extract_symbol_name(s_name_node) | Enum.map(s_opts, &extract_slot_opt_value/1)]

        s_name_node ->
          extract_symbol_name(s_name_node)
      end)

    options_nodes =
      case rest_nodes do
        [_slots | opts] -> opts
        _ -> []
      end

    raw_opts =
      Enum.map(options_nodes, fn
        {:list, _pos, [opt_k | opt_v]} ->
          [extract_symbol_name(opt_k) | Enum.map(opt_v, &extract_slot_opt_value/1)]

        opt ->
          extract_symbol_name(opt)
      end)

    try do
      ExLisp.Condition.define_condition(cond_name, parents, raw_slots, raw_opts)
    rescue
      _ -> :ok
    end

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Condition}, {:atom, 1, :define_condition}},
     [
       {:atom, 1, cond_name},
       ast_cons_list(Enum.map(parents, &{:atom, 1, &1})),
       compile_raw_slots_ast(slot_nodes, local_env)
     ]}
  end

  def compile_handler_bind([bindings_node | body_nodes], local_env) do
    binding_pairs =
      case bindings_node do
        {:list, _, list} -> list
        {:quoted, _, list} when is_list(list) -> list
        list when is_list(list) -> list
        _ -> []
      end

    handlers_ast =
      Enum.map(binding_pairs, fn
        {:list, _, [type_node, fn_node | _]} ->
          type_name = extract_symbol_name(type_node)
          compiled_fn = compile_expr(fn_node, local_env)
          {:tuple, 1, [{:atom, 1, type_name}, compiled_fn]}

        [type_node, fn_node | _] ->
          type_name = extract_symbol_name(type_node)
          compiled_fn = compile_expr(fn_node, local_env)
          {:tuple, 1, [{:atom, 1, type_name}, compiled_fn]}

        _ ->
          nil
      end)
      |> Enum.reject(&is_nil/1)

    handlers_list_ast = ast_cons_list(handlers_ast)

    body_exprs =
      if body_nodes == [],
        do: [{:atom, 1, nil}],
        else: Enum.map(body_nodes, &compile_expr(&1, local_env))

    body_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], body_exprs}]}}

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Condition}, {:atom, 1, :push_handlers}},
     [handlers_list_ast, body_fun]}
  end

  def compile_handler_case([expr_node | clauses], local_env) do
    {no_error_clause, normal_clauses} =
      Enum.split_with(clauses, fn
        {:list, _, [type_spec | _]} ->
          extract_symbol_name(type_spec) in [:no_error, :_cl_no_error_, :":no-error"]

        [type_spec | _] ->
          extract_symbol_name(type_spec) in [:no_error, :_cl_no_error_, :":no-error"]

        _ ->
          false
      end)

    body_expr = compile_expr(expr_node, local_env)
    body_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], [body_expr]}]}}

    clauses_ast =
      Enum.map(normal_clauses, fn clause ->
        {type_spec, params_node, handler_body} =
          case clause do
            {:list, _, [t, p | b]} -> {t, p, b}
            [t, p | b] -> {t, p, b}
            {:list, _, [t]} -> {t, nil, []}
            [t] -> {t, nil, []}
          end

        type_name = extract_symbol_name(type_spec)

        err_var_name =
          case params_node do
            {:list, _, [v | _]} -> extract_symbol_name(v)
            v when not is_list(v) and v != nil -> extract_symbol_name(v)
            _ -> :_
          end

        erl_err_var =
          if err_var_name == :_, do: {:var, 1, :_}, else: {:var, 1, erl_var_name(err_var_name)}

        handler_env =
          if err_var_name == :_, do: local_env, else: MapSet.put(local_env, err_var_name)

        handler_exprs =
          if handler_body == [],
            do: [{:atom, 1, nil}],
            else: Enum.map(handler_body, &compile_expr(&1, handler_env))

        handler_fun = {:fun, 1, {:clauses, [{:clause, 1, [erl_err_var], [], handler_exprs}]}}

        {:tuple, 1, [{:atom, 1, type_name}, handler_fun]}
      end)

    clauses_list_ast = ast_cons_list(clauses_ast)

    no_error_ast =
      case no_error_clause do
        [{:list, _, [_, params_node | noerr_body]}] ->
          params =
            case params_node do
              {:list, _, ps} -> Enum.map(ps, &extract_symbol_name/1)
              ps when is_list(ps) -> Enum.map(ps, &extract_symbol_name/1)
              p when not is_nil(p) -> [extract_symbol_name(p)]
              _ -> []
            end

          erl_params =
            case params do
              [] -> [{:var, 1, :_}]
              [single] -> [{:var, 1, erl_var_name(single)}]
              _ -> [{:var, 1, :_}]
            end

          noerr_env = Enum.reduce(params, local_env, &MapSet.put(&2, &1))

          noerr_exprs =
            if noerr_body == [],
              do: [{:atom, 1, nil}],
              else: Enum.map(noerr_body, &compile_expr(&1, noerr_env))

          {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], noerr_exprs}]}}

        _ ->
          {:atom, 1, nil}
      end

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Condition}, {:atom, 1, :run_handler_case}},
     [body_fun, clauses_list_ast, no_error_ast]}
  end

  def compile_restart_bind([bindings_node | body_nodes], local_env) do
    binding_pairs =
      case bindings_node do
        {:list, _, list} -> list
        {:quoted, _, list} when is_list(list) -> list
        list when is_list(list) -> list
        _ -> []
      end

    restarts_ast =
      Enum.map(binding_pairs, fn
        {:list, _, [name_node, fn_node | _]} ->
          name = extract_symbol_name(name_node)
          compiled_fn = compile_expr(fn_node, local_env)

          {:map, 1,
           [
             {:map_field_assoc, 1, {:atom, 1, :name}, {:atom, 1, name}},
             {:map_field_assoc, 1, {:atom, 1, :fun}, compiled_fn}
           ]}

        [name_node, fn_node | _] ->
          name = extract_symbol_name(name_node)
          compiled_fn = compile_expr(fn_node, local_env)

          {:map, 1,
           [
             {:map_field_assoc, 1, {:atom, 1, :name}, {:atom, 1, name}},
             {:map_field_assoc, 1, {:atom, 1, :fun}, compiled_fn}
           ]}

        _ ->
          nil
      end)
      |> Enum.reject(&is_nil/1)

    restarts_list_ast = ast_cons_list(restarts_ast)

    body_exprs =
      if body_nodes == [],
        do: [{:atom, 1, nil}],
        else: Enum.map(body_nodes, &compile_expr(&1, local_env))

    body_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], body_exprs}]}}

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Condition}, {:atom, 1, :push_restarts}},
     [restarts_list_ast, body_fun]}
  end

  def compile_restart_case([expr_node | clauses], local_env) do
    body_expr = compile_expr(expr_node, local_env)
    body_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], [body_expr]}]}}

    clauses_ast =
      Enum.map(clauses, fn clause ->
        {name_node, params_node, rest_nodes} =
          case clause do
            {:list, _, [n, p | r]} -> {n, p, r}
            [n, p | r] -> {n, p, r}
            {:list, _, [n]} -> {n, nil, []}
            [n] -> {n, nil, []}
          end

        name = extract_symbol_name(name_node)
        {options, handler_body} = parse_restart_case_options(rest_nodes)

        params =
          case params_node do
            {:list, _, ps} -> Enum.map(ps, &extract_symbol_name/1)
            ps when is_list(ps) -> Enum.map(ps, &extract_symbol_name/1)
            nil -> []
            p -> [extract_symbol_name(p)]
          end

        erl_params = Enum.map(params, fn p -> {:var, 1, erl_var_name(p)} end)
        handler_env = Enum.reduce(params, local_env, &MapSet.put(&2, &1))

        handler_exprs =
          if handler_body == [],
            do: [{:atom, 1, nil}],
            else: Enum.map(handler_body, &compile_expr(&1, handler_env))

        handler_fun = {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], handler_exprs}]}}

        report_ast =
          case Keyword.get(options, :report) do
            nil ->
              {:atom, 1, nil}

            rep_node when is_binary(rep_node) ->
              {:bin, 1,
               [
                 {:bin_element, 1, {:string, 1, :erlang.binary_to_list(rep_node)}, :default,
                  :default}
               ]}

            rep_node ->
              compile_expr(rep_node, local_env)
          end

        test_ast =
          case Keyword.get(options, :test) do
            nil -> {:atom, 1, nil}
            test_node -> compile_expr(test_node, local_env)
          end

        {:map, 1,
         [
           {:map_field_assoc, 1, {:atom, 1, :name}, {:atom, 1, name}},
           {:map_field_assoc, 1, {:atom, 1, :fun}, handler_fun},
           {:map_field_assoc, 1, {:atom, 1, :report}, report_ast},
           {:map_field_assoc, 1, {:atom, 1, :test}, test_ast}
         ]}
      end)

    clauses_list_ast = ast_cons_list(clauses_ast)

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Condition}, {:atom, 1, :run_restart_case}},
     [body_fun, clauses_list_ast]}
  end

  def expand_with_simple_restart(args) do
    case args do
      [restart_spec | body_nodes] ->
        {name_node, format_args} =
          case restart_spec do
            {:list, _, [n | f_args]} -> {n, f_args}
            [n | f_args] -> {n, f_args}
            n -> {n, []}
          end

        name_str =
          case name_node do
            {:id, _, [s]} -> s
            a when is_atom(a) -> Atom.to_string(a)
            _ -> "continue"
          end

        report_opt =
          case format_args do
            [] ->
              []

            [fmt_ctrl | fmt_rest] ->
              [
                {:keyword, 1, ":report"},
                {:list, 1,
                 [
                   {:id, 1, ["lambda"]},
                   {:list, 1, [{:id, 1, ["stream"]}]},
                   {:list, 1, [{:id, 1, ["format"]}, {:id, 1, ["stream"]}, fmt_ctrl | fmt_rest]}
                 ]}
              ]
          end

        restart_clause =
          {:list, 1,
           [
             {:id, 1, [name_str]},
             {:list, 1, []}
             | report_opt ++
                 [
                   {:list, 1, [{:id, 1, ["values"]}, {:lit, nil}, {:lit, :t}]}
                 ]
           ]}

        body_expr_node =
          case body_nodes do
            [single] -> single
            _ -> {:list, 1, [{:id, 1, ["progn"]} | body_nodes]}
          end

        {:list, 1, [{:id, 1, ["restart-case"]}, body_expr_node, restart_clause]}

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_with_simple_restart(args, local_env) do
    compile_expr(expand_with_simple_restart(args), local_env)
  end

  def compile_with_mutex(args, local_env) do
    case args do
      [mutex_spec | body_nodes] ->
        {mutex_node, options} =
          case mutex_spec do
            {:list, _, [m | opts]} -> {m, opts}
            [m | opts] -> {m, opts}
            m -> {m, []}
          end

        uid = unique_id()
        mutex_var = {:id, 1, ["__mutex_#{uid}"]}
        got_var = {:id, 1, ["__mutex_got_#{uid}"]}

        grab_call =
          {:list, 1, [{:id, 1, ["sb-thread:grab-mutex"]}, mutex_var | options]}

        release_call =
          {:list, 1, [{:id, 1, ["sb-thread:release-mutex"]}, mutex_var]}

        body_expr =
          case body_nodes do
            [] -> {:lit, nil}
            [single] -> single
            _ -> {:list, 1, [{:id, 1, ["progn"]} | body_nodes]}
          end

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1,
              [
                {:list, 1, [mutex_var, mutex_node]},
                {:list, 1, [got_var, grab_call]}
              ]},
             {:list, 1,
              [
                {:id, 1, ["if"]},
                got_var,
                {:list, 1,
                 [
                   {:id, 1, ["unwind-protect"]},
                   body_expr,
                   release_call
                 ]},
                {:lit, nil}
              ]}
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  defp parse_restart_case_options(nodes) do
    do_parse_restart_opts(nodes, [])
  end

  defp do_parse_restart_opts([], acc), do: {acc, []}

  defp do_parse_restart_opts([{:keyword, _, kw_str}, v_node | rest], acc) do
    norm =
      kw_str
      |> String.trim_leading(":")
      |> String.downcase()
      |> String.replace("-", "_")

    if norm in ["report", "test", "interactive_function"] do
      do_parse_restart_opts(rest, [{String.to_atom(norm), v_node} | acc])
    else
      {acc, [{:keyword, 1, kw_str}, v_node | rest]}
    end
  end

  defp do_parse_restart_opts([k_node, v_node | rest], acc) do
    key_sym = extract_symbol_name(k_node)

    norm =
      key_sym
      |> Atom.to_string()
      |> String.trim_leading(":")
      |> String.downcase()
      |> String.replace("-", "_")

    if norm in ["report", "test", "interactive_function"] do
      do_parse_restart_opts(rest, [{String.to_atom(norm), v_node} | acc])
    else
      {acc, [k_node, v_node | rest]}
    end
  end

  defp do_parse_restart_opts(other, acc), do: {acc, other}

  defp wrap_block_nil(local_env, callback) do
    unique_tag = :"__block_nil_#{unique_id()}"

    filtered_env =
      Enum.reject(local_env, fn
        {:__block__, nil, _} -> true
        _ -> false
      end)
      |> MapSet.new()

    block_env = MapSet.put(filtered_env, {:__block__, nil, unique_tag})
    compiled_ast = callback.(block_env)
    ret_var = :"V_ret_#{unique_id()}"

    {:try, 1, [compiled_ast], [],
     [
       {:clause, 1,
        [
          {:tuple, 1,
           [
             {:atom, 1, :throw},
             {:tuple, 1, [{:atom, 1, :lisp_return}, {:atom, 1, unique_tag}, {:var, 1, ret_var}]},
             {:var, 1, :_}
           ]}
        ], [], [{:var, 1, ret_var}]}
     ], []}
  end

  def expand_do([bindings_node, test_clause | body_nodes]) do
    bindings = parse_do_bindings(bindings_node)
    {end_test_node, result_nodes} = parse_do_test_clause(test_clause)

    var_nodes = Enum.map(bindings, fn {v, _, _} -> to_id_node(v) end)
    init_nodes = Enum.map(bindings, &elem(&1, 1))
    step_nodes = Enum.map(bindings, &elem(&1, 2))

    loop_fn_sym = {:id, 1, ["__do_loop_#{unique_id()}"]}

    let_bindings =
      Enum.zip(var_nodes, init_nodes)
      |> Enum.map(fn {v_node, init_node} -> {:list, 1, [v_node, init_node]} end)

    result_expr =
      case result_nodes do
        [] -> {:atom, 1, nil}
        [single] -> single
        _ -> {:list, 1, [{:id, 1, ["progn"]} | result_nodes]}
      end

    recur_call = {:list, 1, [loop_fn_sym | step_nodes]}

    step_body =
      case body_nodes do
        [] ->
          recur_call

        _ ->
          {:list, 1,
           [
             {:id, 1, ["progn"]},
             {:list, 1, [{:id, 1, ["tagbody"]} | body_nodes]},
             recur_call
           ]}
      end

    if_expr = {:list, 1, [{:id, 1, ["if"]}, end_test_node, result_expr, step_body]}
    fn_def = {:list, 1, [loop_fn_sym, {:list, 1, var_nodes}, if_expr]}
    initial_call = {:list, 1, [loop_fn_sym | var_nodes]}

    {:list, 1,
     [
       {:id, 1, ["block"]},
       {:atom, 1, nil},
       {:list, 1,
        [
          {:id, 1, ["let"]},
          {:list, 1, let_bindings},
          {:list, 1,
           [
             {:id, 1, ["labels"]},
             {:list, 1, [fn_def]},
             initial_call
           ]}
        ]}
     ]}
  end

  def compile_do(args, local_env) do
    compile_expr(expand_do(args), local_env)
  end

  def expand_do_star([bindings_node, test_clause | body_nodes]) do
    bindings = parse_do_bindings(bindings_node)
    {end_test_node, result_nodes} = parse_do_test_clause(test_clause)

    var_nodes = Enum.map(bindings, fn {v, _, _} -> to_id_node(v) end)
    init_nodes = Enum.map(bindings, &elem(&1, 1))
    step_nodes = Enum.map(bindings, &elem(&1, 2))

    loop_fn_sym = {:id, 1, ["__do_star_loop_#{unique_id()}"]}

    let_bindings =
      Enum.zip(var_nodes, init_nodes)
      |> Enum.map(fn {v_node, init_node} -> {:list, 1, [v_node, init_node]} end)

    result_expr =
      case result_nodes do
        [] -> {:atom, 1, nil}
        [single] -> single
        _ -> {:list, 1, [{:id, 1, ["progn"]} | result_nodes]}
      end

    step_bindings =
      Enum.zip(var_nodes, step_nodes)
      |> Enum.map(fn {v_node, step_node} -> {:list, 1, [v_node, step_node]} end)

    recur_call =
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, step_bindings},
         {:list, 1, [loop_fn_sym | var_nodes]}
       ]}

    step_body =
      case body_nodes do
        [] ->
          recur_call

        _ ->
          {:list, 1,
           [
             {:id, 1, ["progn"]},
             {:list, 1, [{:id, 1, ["tagbody"]} | body_nodes]},
             recur_call
           ]}
      end

    if_expr = {:list, 1, [{:id, 1, ["if"]}, end_test_node, result_expr, step_body]}
    fn_def = {:list, 1, [loop_fn_sym, {:list, 1, var_nodes}, if_expr]}
    initial_call = {:list, 1, [loop_fn_sym | var_nodes]}

    {:list, 1,
     [
       {:id, 1, ["block"]},
       {:atom, 1, nil},
       {:list, 1,
        [
          {:id, 1, ["let*"]},
          {:list, 1, let_bindings},
          {:list, 1,
           [
             {:id, 1, ["labels"]},
             {:list, 1, [fn_def]},
             initial_call
           ]}
        ]}
     ]}
  end

  def compile_do_star(args, local_env) do
    compile_expr(expand_do_star(args), local_env)
  end

  defp to_id_node({:id, _, _} = n), do: n
  defp to_id_node(a) when is_atom(a), do: {:id, 1, [Atom.to_string(a)]}
  defp to_id_node(s) when is_binary(s), do: {:id, 1, [s]}
  defp to_id_node(other), do: {:id, 1, ["#{other}"]}

  defp parse_do_bindings({:list, _pos, elems}),
    do: elems |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_do_binding/1)

  defp parse_do_bindings({:quoted, _pos, elems}),
    do: elems |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_do_binding/1)

  defp parse_do_bindings(elems) when is_list(elems),
    do: elems |> Enum.reject(&(&1 in [nil, {:lit, nil}])) |> Enum.map(&parse_single_do_binding/1)

  defp parse_do_bindings(_), do: []

  defp parse_single_do_binding({:list, _pos, [v, init, step | _]}),
    do: {extract_symbol_name(v), init, step}

  defp parse_single_do_binding({:list, _pos, [v, init]}), do: {extract_symbol_name(v), init, v}

  defp parse_single_do_binding({:list, _pos, [v]}),
    do: {extract_symbol_name(v), {:atom, 1, nil}, v}

  defp parse_single_do_binding({:quoted, _pos, [v, init, step | _]}),
    do: {extract_symbol_name(v), init, step}

  defp parse_single_do_binding({:quoted, _pos, [v, init]}), do: {extract_symbol_name(v), init, v}

  defp parse_single_do_binding({:quoted, _pos, [v]}),
    do: {extract_symbol_name(v), {:atom, 1, nil}, v}

  defp parse_single_do_binding(v), do: {extract_symbol_name(v), {:atom, 1, nil}, v}

  defp parse_do_test_clause({:list, _pos, [test | results]}), do: {test, results}
  defp parse_do_test_clause({:quoted, _pos, [test | results]}), do: {test, results}
  defp parse_do_test_clause([test | results]), do: {test, results}
  defp parse_do_test_clause(test), do: {test, []}

  def compile_tagbody(elements, local_env) do
    segments = group_tagbody_segments(elements)
    unique_tag = :"__tagbody_#{unique_id()}"
    loop_fun_name = :"TagbodyLoop_#{unique_id()}"

    tag_set =
      Enum.map(segments, &elem(&1, 0))
      |> Enum.reject(&(&1 == :__start__))
      |> MapSet.new()

    filtered_env =
      Enum.reject(local_env, fn
        {:__tagbody_tag__, t, _} -> MapSet.member?(tag_set, t)
        {:__tagbody_tag__, t, _, _} -> MapSet.member?(tag_set, t)
        _ -> false
      end)
      |> MapSet.new()

    tagbody_env =
      Enum.reduce(tag_set, filtered_env, fn t, acc ->
        MapSet.put(acc, {:__tagbody_tag__, t, unique_tag})
      end)

    v_tag = :"V_tag_#{unique_id()}"
    v_next = :"V_next_#{unique_id()}"
    v_throw_dest = :"V_throw_dest_#{unique_id()}"
    v_dest_tag = :"V_dest_tag_#{unique_id()}"

    case_clauses =
      Enum.map(segments, fn {tag, expr_nodes, next_tag} ->
        compiled_exprs = Enum.map(expr_nodes, &compile_expr(&1, tagbody_env))

        next_val =
          if next_tag do
            {:tuple, 1, [{:atom, 1, :next}, {:atom, 1, next_tag}]}
          else
            {:atom, 1, :done}
          end

        {:clause, 1, [{:atom, 1, tag}], [], compiled_exprs ++ [next_val]}
      end) ++
        [
          {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, :done}]}
        ]

    case_expr = {:case, 1, {:var, 1, v_tag}, case_clauses}

    try_expr =
      {:try, 1, [case_expr], [],
       [
         {:clause, 1,
          [
            {:tuple, 1,
             [
               {:atom, 1, :throw},
               {:tuple, 1,
                [{:atom, 1, :lisp_go}, {:atom, 1, unique_tag}, {:var, 1, v_throw_dest}]},
               {:var, 1, :_}
             ]}
          ], [], [{:tuple, 1, [{:atom, 1, :next}, {:var, 1, v_throw_dest}]}]}
       ], []}

    dest_check_clause =
      {:clause, 1,
       [
         {:tuple, 1, [{:atom, 1, :next}, {:var, 1, v_dest_tag}]}
       ],
       [
         [
           {:op, 1, :"/=", {:var, 1, v_dest_tag}, {:atom, 1, nil}}
         ]
       ],
       [
         {:call, 1, {:var, 1, loop_fun_name}, [{:var, 1, v_dest_tag}]}
       ]}

    default_check_clause =
      {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}

    case_next_expr =
      {:case, 1, {:var, 1, v_next}, [dest_check_clause, default_check_clause]}

    loop_clauses = [
      {:clause, 1, [{:var, 1, v_tag}], [],
       [
         {:match, 1, {:var, 1, v_next}, try_expr},
         case_next_expr
       ]}
    ]

    first_tag =
      case segments do
        [{t, _, _} | _] -> t
        _ -> :__done__
      end

    {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses}, [{:atom, 1, first_tag}]}
  end

  defp group_tagbody_segments(elements) do
    # Break elements into [{tag, [exprs], next_tag}]
    raw_segments =
      Enum.reduce(elements, [{:__start__, []}], fn elem, acc ->
        if is_tag?(elem) do
          tag = to_atom_symbol(elem)
          [{tag, []} | acc]
        else
          [{current_tag, exprs} | rest] = acc
          [{current_tag, exprs ++ [elem]} | rest]
        end
      end)
      |> Enum.reverse()

    tags = Enum.map(raw_segments, &elem(&1, 0))
    next_tags = tl(tags) ++ [nil]

    Enum.zip(raw_segments, next_tags)
    |> Enum.map(fn {{tag, exprs}, next_t} -> {tag, exprs, next_t} end)
  end

  defp is_tag?({:list, _, _}), do: false
  defp is_tag?({:quoted, _, _}), do: false
  defp is_tag?(_), do: true

  def compile_go([tag_node | _], local_env) do
    tag = to_atom_symbol(tag_node)

    target_tagbody_id =
      Enum.find_value(local_env, fn
        {:__tagbody_tag__, ^tag, tagbody_id} -> tagbody_id
        _ -> nil
      end)

    {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :throw}},
     [{:tuple, 1, [{:atom, 1, :lisp_go}, {:atom, 1, target_tagbody_id}, {:atom, 1, tag}]}]}
  end

  # --- Loops (dotimes, dolist) ---

  def compile_dotimes([header | body_nodes], local_env) do
    wrap_block_nil(local_env, fn block_env ->
      {var_name, count_node, result_node} =
        case header do
          {:list, _pos, [v, c, r | _]} -> {extract_symbol_name(v), c, r}
          {:list, _pos, [v, c]} -> {extract_symbol_name(v), c, {:atom, 1, nil}}
          {:quoted, _pos, [v, c, r | _]} -> {extract_symbol_name(v), c, r}
          {:quoted, _pos, [v, c]} -> {extract_symbol_name(v), c, {:atom, 1, nil}}
          _ -> raise ArgumentError, "Invalid dotimes header: #{inspect(header)}"
        end

      mutated_in_body = find_mutated_vars(body_nodes)

      threaded_vars =
        Enum.filter(mutated_in_body, fn v ->
          (MapSet.member?(block_env, v) or MapSet.member?(block_env, {:mutated, v})) and
            v != var_name
        end)

      if can_thread_loop?(body_nodes, threaded_vars) do
        compile_threaded_dotimes(
          var_name,
          count_node,
          result_node,
          body_nodes,
          threaded_vars,
          block_env
        )
      else
        compile_standard_dotimes(var_name, count_node, result_node, body_nodes, block_env)
      end
    end)
  end

  defp compile_standard_dotimes(var_name, count_node, result_node, body_nodes, local_env) do
    loop_fun_name = :"Loop_#{unique_id()}"
    var_erl = erl_var_name(var_name)
    body_env = MapSet.put(local_env, var_name)

    compiled_body =
      if Enum.any?(body_nodes, &is_tag?/1) do
        [compile_tagbody(body_nodes, body_env)]
      else
        Enum.map(body_nodes, &compile_expr(&1, body_env))
      end

    loop_clauses = [
      {:clause, 1, [{:var, 1, var_erl}, {:var, 1, :V_limit}],
       [[{:op, 1, :>=, {:var, 1, var_erl}, {:var, 1, :V_limit}}]],
       [compile_expr(result_node, body_env)]},
      {:clause, 1, [{:var, 1, var_erl}, {:var, 1, :V_limit}], [],
       compiled_body ++
         [
           {:call, 1, {:var, 1, loop_fun_name},
            [{:op, 1, :+, {:var, 1, var_erl}, {:integer, 1, 1}}, {:var, 1, :V_limit}]}
         ]}
    ]

    {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses},
     [{:integer, 1, 0}, compile_expr(count_node, local_env)]}
  end

  defp compile_threaded_dotimes(
         var_name,
         count_node,
         result_node,
         body_nodes,
         threaded_vars,
         local_env
       ) do
    loop_fun_name = :"Loop_#{unique_id()}"
    var_erl = erl_var_name(var_name)

    initial_threaded_map = Map.new(threaded_vars, fn v -> {v, erl_var_name(v)} end)
    threaded_erl_params = Enum.map(threaded_vars, fn v -> {:var, 1, initial_threaded_map[v]} end)

    # Termination clause: I >= Limit
    result_env = make_threaded_env(local_env, initial_threaded_map) |> MapSet.put(var_name)

    sync_exprs =
      Enum.map(threaded_vars, fn v ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
         [{:atom, 1, v}, {:var, 1, initial_threaded_map[v]}]}
      end)

    compiled_result = compile_expr(result_node, result_env)
    term_body = sync_exprs ++ [compiled_result]

    term_clause =
      {:clause, 1, [{:var, 1, var_erl}, {:var, 1, :V_limit} | threaded_erl_params],
       [[{:op, 1, :>=, {:var, 1, var_erl}, {:var, 1, :V_limit}}]], term_body}

    # Continuation clause: I < Limit
    base_step_env = MapSet.put(local_env, var_name)

    {step_exprs, final_map} =
      compile_threaded_body(body_nodes, initial_threaded_map, base_step_env, threaded_vars)

    next_threaded_args = Enum.map(threaded_vars, fn v -> {:var, 1, final_map[v]} end)

    loop_call =
      {:call, 1, {:var, 1, loop_fun_name},
       [
         {:op, 1, :+, {:var, 1, var_erl}, {:integer, 1, 1}},
         {:var, 1, :V_limit} | next_threaded_args
       ]}

    step_clause =
      {:clause, 1, [{:var, 1, var_erl}, {:var, 1, :V_limit} | threaded_erl_params], [],
       step_exprs ++ [loop_call]}

    loop_clauses = [term_clause, step_clause]

    initial_threaded_args =
      Enum.map(threaded_vars, fn v ->
        compile_expr({:id, 1, [Atom.to_string(v)]}, local_env)
      end)

    {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses},
     [{:integer, 1, 0}, compile_expr(count_node, local_env) | initial_threaded_args]}
  end

  def compile_dolist([header | body_nodes], local_env) do
    wrap_block_nil(local_env, fn block_env ->
      {var_name, list_node, result_node} =
        case header do
          {:list, _pos, [v, l, r | _]} -> {extract_symbol_name(v), l, r}
          {:list, _pos, [v, l]} -> {extract_symbol_name(v), l, {:atom, 1, nil}}
          {:quoted, _pos, [v, l, r | _]} -> {extract_symbol_name(v), l, r}
          {:quoted, _pos, [v, l]} -> {extract_symbol_name(v), l, {:atom, 1, nil}}
          _ -> raise ArgumentError, "Invalid dolist header: #{inspect(header)}"
        end

      mutated_in_body = find_mutated_vars(body_nodes)

      threaded_vars =
        Enum.filter(mutated_in_body, fn v ->
          (MapSet.member?(block_env, v) or MapSet.member?(block_env, {:mutated, v})) and
            v != var_name
        end)

      if can_thread_loop?(body_nodes, threaded_vars) do
        compile_threaded_dolist(
          var_name,
          list_node,
          result_node,
          body_nodes,
          threaded_vars,
          block_env
        )
      else
        compile_standard_dolist(var_name, list_node, result_node, body_nodes, block_env)
      end
    end)
  end

  defp compile_standard_dolist(var_name, list_node, result_node, body_nodes, local_env) do
    loop_fun_name = :"Loop_#{unique_id()}"
    var_erl = erl_var_name(var_name)
    body_env = MapSet.put(local_env, var_name)

    compiled_body =
      if Enum.any?(body_nodes, &is_tag?/1) do
        [compile_tagbody(body_nodes, body_env)]
      else
        Enum.map(body_nodes, &compile_expr(&1, body_env))
      end

    compiled_result =
      [
        {:match, 1, {:var, 1, var_erl}, {:atom, 1, nil}},
        compile_expr(result_node, body_env)
      ]

    loop_clauses = [
      {:clause, 1, [{nil, 1}], [], compiled_result},
      {:clause, 1, [{:atom, 1, nil}], [], compiled_result},
      {:clause, 1, [{:cons, 1, {:var, 1, var_erl}, {:var, 1, :V_tail}}], [],
       compiled_body ++
         [
           {:call, 1, {:var, 1, loop_fun_name}, [{:var, 1, :V_tail}]}
         ]}
    ]

    {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses}, [compile_expr(list_node, local_env)]}
  end

  defp compile_threaded_dolist(
         var_name,
         list_node,
         result_node,
         body_nodes,
         threaded_vars,
         local_env
       ) do
    loop_fun_name = :"Loop_#{unique_id()}"
    var_erl = erl_var_name(var_name)

    initial_threaded_map = Map.new(threaded_vars, fn v -> {v, erl_var_name(v)} end)
    threaded_erl_params = Enum.map(threaded_vars, fn v -> {:var, 1, initial_threaded_map[v]} end)

    # Termination clause: [] or nil
    result_env = make_threaded_env(local_env, initial_threaded_map) |> MapSet.put(var_name)

    sync_exprs =
      Enum.map(threaded_vars, fn v ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
         [{:atom, 1, v}, {:var, 1, initial_threaded_map[v]}]}
      end)

    compiled_result = compile_expr(result_node, result_env)
    term_body = sync_exprs ++ [compiled_result]

    term_clause_nil =
      {:clause, 1, [{nil, 1} | threaded_erl_params], [], term_body}

    term_clause_atom_nil =
      {:clause, 1, [{:atom, 1, nil} | threaded_erl_params], [], term_body}

    # Continuation clause: [Head | Tail]
    base_step_env = MapSet.put(local_env, var_name)

    {step_exprs, final_map} =
      compile_threaded_body(body_nodes, initial_threaded_map, base_step_env, threaded_vars)

    next_threaded_args = Enum.map(threaded_vars, fn v -> {:var, 1, final_map[v]} end)

    loop_call =
      {:call, 1, {:var, 1, loop_fun_name}, [{:var, 1, :V_tail} | next_threaded_args]}

    step_clause =
      {:clause, 1, [{:cons, 1, {:var, 1, var_erl}, {:var, 1, :V_tail}} | threaded_erl_params], [],
       step_exprs ++ [loop_call]}

    loop_clauses = [term_clause_nil, term_clause_atom_nil, step_clause]

    initial_threaded_args =
      Enum.map(threaded_vars, fn v ->
        compile_expr({:id, 1, [Atom.to_string(v)]}, local_env)
      end)

    {:call, 1, {:named_fun, 1, loop_fun_name, loop_clauses},
     [compile_expr(list_node, local_env) | initial_threaded_args]}
  end

  defp make_threaded_env(base_env, var_map) do
    keys = Map.keys(var_map) |> MapSet.new()

    cleaned_env =
      Enum.reject(base_env, fn
        {:mutated, v} -> MapSet.member?(keys, v)
        {:renamed_var, v, _} -> MapSet.member?(keys, v)
        v when is_atom(v) -> MapSet.member?(keys, v)
        _ -> false
      end)
      |> MapSet.new()

    Enum.reduce(var_map, cleaned_env, fn {v, erl_name}, acc ->
      MapSet.put(acc, {:renamed_var, v, erl_name})
    end)
  end

  defp can_thread_loop?(body_nodes, threaded_vars) do
    threaded_vars != [] and
      Enum.all?(body_nodes, &flat_threadable_expr?(&1, MapSet.new(threaded_vars)))
  end

  defp flat_threadable_expr?({:list, _pos, [op | args]}, threaded_set) do
    op_name = extract_symbol_name(op)

    case op_name do
      name when name in [:setq, :_cl_setq_] ->
        pairs = Enum.chunk_every(args, 2)

        Enum.all?(pairs, fn
          [var_node, val_node] ->
            v = extract_symbol_name(var_node)
            MapSet.member?(threaded_set, v) and not contains_disallowed_loop_forms?(val_node)

          _ ->
            false
        end)

      name when name in [:incf, :_cl_incf_, :decf, :_cl_decf_] ->
        case args do
          [var_node | rest] ->
            v = extract_symbol_name(var_node)

            MapSet.member?(threaded_set, v) and
              Enum.all?(rest, &(not contains_disallowed_loop_forms?(&1)))

          _ ->
            false
        end

      name
      when name in [
             :block,
             :return_from,
             :tagbody,
             :go,
             :catch,
             :throw,
             :unwind_protect,
             :flet,
             :labels,
             :lambda,
             :defun,
             :defmacro
           ] ->
        false

      _ ->
        not contains_disallowed_loop_forms?({:list, 0, [op | args]})
    end
  end

  defp flat_threadable_expr?(other, _threaded_set) do
    not contains_disallowed_loop_forms?(other)
  end

  defp contains_disallowed_loop_forms?({:list, _pos, [op | _args] = elements}) do
    op_name = extract_symbol_name(op)

    cond do
      op_name in [
        :block,
        :return_from,
        :tagbody,
        :go,
        :catch,
        :throw,
        :unwind_protect,
        :flet,
        :labels,
        :lambda,
        :defun,
        :defmacro,
        :setq,
        :_cl_setq_,
        :setf,
        :_cl_setf_,
        :psetq,
        :_cl_psetq_,
        :incf,
        :_cl_incf_,
        :decf,
        :_cl_decf_,
        :pop,
        :_cl_pop_,
        :push,
        :_cl_push_
      ] ->
        true

      true ->
        Enum.any?(elements, &contains_disallowed_loop_forms?/1)
    end
  end

  defp contains_disallowed_loop_forms?({:quoted, _pos, _}), do: false

  defp contains_disallowed_loop_forms?(list) when is_list(list),
    do: Enum.any?(list, &contains_disallowed_loop_forms?/1)

  defp contains_disallowed_loop_forms?(_), do: false

  defp compile_threaded_body(body_nodes, initial_map, base_env, threaded_vars) do
    threaded_set = MapSet.new(threaded_vars)

    Enum.reduce(body_nodes, {[], initial_map}, fn expr, {exprs_acc, cur_map} ->
      env = make_threaded_env(base_env, cur_map)

      case expr do
        {:list, _pos, [op | args]} ->
          op_name = extract_symbol_name(op)

          cond do
            op_name in [:setq, :_cl_setq_] ->
              pairs = Enum.chunk_every(args, 2)

              Enum.reduce(pairs, {exprs_acc, cur_map}, fn
                [var_node, val_node], {inner_exprs, inner_map} ->
                  v = extract_symbol_name(var_node)
                  inner_env = make_threaded_env(base_env, inner_map)
                  compiled_val = compile_expr(val_node, inner_env)

                  if MapSet.member?(threaded_set, v) do
                    new_erl_var = :"V_#{v}_#{unique_id()}"
                    match_expr = {:match, 1, {:var, 1, new_erl_var}, compiled_val}
                    {inner_exprs ++ [match_expr], Map.put(inner_map, v, new_erl_var)}
                  else
                    setq_call =
                      {:call, 1,
                       {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
                       [{:atom, 1, v}, compiled_val]}

                    {inner_exprs ++ [setq_call], inner_map}
                  end

                [var_node], {inner_exprs, inner_map} ->
                  v = extract_symbol_name(var_node)

                  if MapSet.member?(threaded_set, v) do
                    new_erl_var = :"V_#{v}_#{unique_id()}"
                    match_expr = {:match, 1, {:var, 1, new_erl_var}, {:atom, 1, nil}}
                    {inner_exprs ++ [match_expr], Map.put(inner_map, v, new_erl_var)}
                  else
                    setq_call =
                      {:call, 1,
                       {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
                       [{:atom, 1, v}, {:atom, 1, nil}]}

                    {inner_exprs ++ [setq_call], inner_map}
                  end
              end)

            op_name in [:incf, :_cl_incf_] ->
              case args do
                [var_node | rest] ->
                  delta_node = Enum.at(rest, 0, {:lit, 1})
                  v = extract_symbol_name(var_node)
                  add_ast = {:list, 1, [{:id, 1, ["+"]}, var_node, delta_node]}
                  compiled_val = compile_expr(add_ast, env)

                  if MapSet.member?(threaded_set, v) do
                    new_erl_var = :"V_#{v}_#{unique_id()}"
                    match_expr = {:match, 1, {:var, 1, new_erl_var}, compiled_val}
                    {exprs_acc ++ [match_expr], Map.put(cur_map, v, new_erl_var)}
                  else
                    setq_call =
                      {:call, 1,
                       {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
                       [{:atom, 1, v}, compiled_val]}

                    {exprs_acc ++ [setq_call], cur_map}
                  end

                _ ->
                  {exprs_acc ++ [compile_expr(expr, env)], cur_map}
              end

            op_name in [:decf, :_cl_decf_] ->
              case args do
                [var_node | rest] ->
                  delta_node = Enum.at(rest, 0, {:lit, 1})
                  v = extract_symbol_name(var_node)
                  sub_ast = {:list, 1, [{:id, 1, ["-"]}, var_node, delta_node]}
                  compiled_val = compile_expr(sub_ast, env)

                  if MapSet.member?(threaded_set, v) do
                    new_erl_var = :"V_#{v}_#{unique_id()}"
                    match_expr = {:match, 1, {:var, 1, new_erl_var}, compiled_val}
                    {exprs_acc ++ [match_expr], Map.put(cur_map, v, new_erl_var)}
                  else
                    setq_call =
                      {:call, 1,
                       {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :set_lexical_var}},
                       [{:atom, 1, v}, compiled_val]}

                    {exprs_acc ++ [setq_call], cur_map}
                  end

                _ ->
                  {exprs_acc ++ [compile_expr(expr, env)], cur_map}
              end

            true ->
              {exprs_acc ++ [compile_expr(expr, env)], cur_map}
          end

        other ->
          {exprs_acc ++ [compile_expr(other, env)], cur_map}
      end
    end)
  end

  defp extract_docstring(node) do
    case node do
      {:lit, doc} when is_binary(doc) -> doc
      doc when is_binary(doc) -> doc
      _ -> nil
    end
  end

  def compile_defparameter([var_node, val_node | rest], local_env) do
    var_name = extract_symbol_name(var_node)
    compiled_val = compile_expr(val_node, local_env)

    doc_str =
      case rest do
        [doc | _] -> extract_docstring(doc)
        _ -> nil
      end

    put_var_call =
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_var}},
       [{:atom, 1, var_name}, compiled_val]}

    if doc_str do
      {:block, 1,
       [
         {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
          [
            {:atom, 1, var_name},
            {:atom, 1, :variable},
            {:bin, 1,
             [
               {:bin_element, 1, {:string, 1, :erlang.binary_to_list(doc_str)}, :default,
                :default}
             ]}
          ]},
         put_var_call
       ]}
    else
      put_var_call
    end
  end

  def compile_defparameter([var_node], _local_env) do
    var_name = extract_symbol_name(var_node)

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_var}},
     [{:atom, 1, var_name}, {:atom, 1, nil}]}
  end

  def compile_defconstant([var_node, val_node | rest], local_env) do
    var_name = extract_symbol_name(var_node)

    put_constant =
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_constant}},
       [{:atom, 1, var_name}, compile_expr(val_node, local_env)]}

    case rest do
      [doc | _] ->
        case extract_docstring(doc) do
          nil ->
            put_constant

          doc_str ->
            {:block, 1,
             [
               {:call, 1,
                {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
                [
                  {:atom, 1, var_name},
                  {:atom, 1, :variable},
                  {:bin, 1,
                   [
                     {:bin_element, 1, {:string, 1, :erlang.binary_to_list(doc_str)}, :default,
                      :default}
                   ]}
                ]},
               put_constant
             ]}
        end

      [] ->
        put_constant
    end
  end

  def compile_defvar([var_node], _local_env) do
    var_name = extract_symbol_name(var_node)
    lazy_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], [{:atom, 1, nil}]}]}}

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :defvar_lazy}},
     [{:atom, 1, var_name}, lazy_fun]}
  end

  def compile_defvar([var_node, val_node | rest], local_env) do
    var_name = extract_symbol_name(var_node)
    compiled_val = compile_expr(val_node, local_env)
    lazy_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], [compiled_val]}]}}

    doc_str =
      case rest do
        [doc | _] -> extract_docstring(doc)
        _ -> nil
      end

    defvar_call =
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :defvar_lazy}},
       [{:atom, 1, var_name}, lazy_fun]}

    if doc_str do
      {:block, 1,
       [
         {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
          [
            {:atom, 1, var_name},
            {:atom, 1, :variable},
            {:bin, 1,
             [
               {:bin_element, 1, {:string, 1, :erlang.binary_to_list(doc_str)}, :default,
                :default}
             ]}
          ]},
         defvar_call
       ]}
    else
      defvar_call
    end
  end

  def compile_defun([name_node, params_node | body_nodes], local_env) do
    fun_name = extract_symbol_name(name_node)

    {doc_str, effective_body_nodes} =
      case body_nodes do
        [doc | rest] when rest != [] ->
          case extract_docstring(doc) do
            str when is_binary(str) -> {str, rest}
            _ -> {nil, body_nodes}
          end

        _ ->
          {nil, body_nodes}
      end

    if has_lambda_list_keywords?(params_node) do
      raw_args_sym = :__fn_args__
      {bindings, _} = ExLisp.Macro.build_bindings(params_node, raw_args_sym, raw_args_sym)

      let_star_body =
        {:list, 1,
         [
           {:id, 1, ["let*"]},
           {:list, 1, bindings}
           | effective_body_nodes
         ]}

      new_local_env = MapSet.union(local_env, MapSet.new([fun_name, raw_args_sym]))
      compiled_body = [compile_block([{:atom, 1, fun_name}, let_star_body], new_local_env)]
      named_fun_name = erl_var_name(fun_name)

      fun_expr =
        {:named_fun, 1, named_fun_name,
         [{:clause, 1, [{:var, 1, erl_var_name(raw_args_sym)}], [], compiled_body}]}

      wrapped_closure =
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Closure}, {:atom, 1, :new}},
         [fun_expr, {:atom, 1, fun_name}, {:atom, 1, true}]}

      put_fun_call =
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, fun_name}, wrapped_closure]}

      if doc_str do
        {:block, 1,
         [
           {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
            [
              {:atom, 1, fun_name},
              {:atom, 1, :function},
              {:bin, 1,
               [
                 {:bin_element, 1, {:string, 1, :erlang.binary_to_list(doc_str)}, :default,
                  :default}
               ]}
            ]},
           put_fun_call
         ]}
      else
        put_fun_call
      end
    else
      param_names = extract_param_names(params_node)
      mutated = find_mutated_vars(effective_body_nodes)

      new_local_env =
        Enum.reduce(param_names, MapSet.put(local_env, {:direct_fn, fun_name}), fn p, acc ->
          acc = acc |> MapSet.delete(p) |> MapSet.delete({:mutated, p})

          if MapSet.member?(mutated, p) do
            MapSet.put(acc, {:mutated, p})
          else
            MapSet.put(acc, p)
          end
        end)

      mutated_params = Enum.filter(param_names, &MapSet.member?(mutated, &1))

      init_erases =
        Enum.map(mutated_params, fn p ->
          {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :erase}}, [{:atom, 1, p}]}
        end)

      compiled_body =
        case effective_body_nodes do
          [] ->
            init_erases ++ [{:atom, 1, nil}]

          _ ->
            init_erases ++
              [compile_block([{:atom, 1, fun_name} | effective_body_nodes], new_local_env)]
        end

      erl_params = Enum.map(param_names, fn p -> {:var, 1, erl_var_name(p)} end)
      named_fun_name = erl_var_name(fun_name)
      fun_expr = {:named_fun, 1, named_fun_name, [{:clause, 1, erl_params, [], compiled_body}]}

      put_fun_call =
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, fun_name}, fun_expr]}

      if doc_str do
        {:block, 1,
         [
           {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :set_documentation}},
            [
              {:atom, 1, fun_name},
              {:atom, 1, :function},
              {:bin, 1,
               [
                 {:bin_element, 1, {:string, 1, :erlang.binary_to_list(doc_str)}, :default,
                  :default}
               ]}
            ]},
           put_fun_call
         ]}
      else
        put_fun_call
      end
    end
  end

  def compile_defstruct([name_spec | slot_specs], local_env) do
    struct_name =
      case name_spec do
        {:list, _pos, [name | _]} -> extract_symbol_name(name)
        _ -> extract_symbol_name(name_spec)
      end

    parsed_slots =
      Enum.map(slot_specs, fn
        {:list, _pos, [slot_name, default_val | _]} ->
          {extract_symbol_name(slot_name), compile_expr(default_val, local_env)}

        slot_name ->
          {extract_symbol_name(slot_name), {:atom, 1, nil}}
      end)

    make_fn_name = :"make_#{struct_name}"

    defaults_cons =
      ast_cons_list(
        Enum.map(parsed_slots, fn {s, def_expr} ->
          {:tuple, 1, [{:atom, 1, s}, def_expr]}
        end)
      )

    make_body = [
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :make_struct}},
       [{:atom, 1, struct_name}, defaults_cons, {:var, 1, :V_args}]}
    ]

    make_fun_expr = {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, :V_args}], [], make_body}]}}

    p_fn_name = :"#{struct_name}_p"

    p_body = [
      {:case, 1, {:var, 1, :V_s},
       [
         {:clause, 1,
          [{:tuple, 1, [{:atom, 1, :struct}, {:atom, 1, struct_name}, {:var, 1, :_}]}], [],
          [{:atom, 1, :t}]},
         {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
       ]}
    ]

    p_fun_expr = {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, :V_s}], [], p_body}]}}

    copy_fn_name = :"copy_#{struct_name}"

    copy_body = [
      {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :copy_struct}},
       [{:var, 1, :V_s}]}
    ]

    copy_fun_expr = {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, :V_s}], [], copy_body}]}}

    accessor_exprs =
      Enum.map(parsed_slots, fn {slot, _} ->
        acc_fn_name = :"#{struct_name}_#{slot}"

        acc_body = [
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :get_struct_slot}},
           [{:var, 1, :V_s}, {:atom, 1, slot}]}
        ]

        acc_fun = {:fun, 1, {:clauses, [{:clause, 1, [{:var, 1, :V_s}], [], acc_body}]}}

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, acc_fn_name}, acc_fun]}
      end)

    exprs =
      [
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, make_fn_name}, make_fun_expr]},
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, p_fn_name}, p_fun_expr]},
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_fun}},
         [{:atom, 1, copy_fn_name}, copy_fun_expr]}
      ] ++ accessor_exprs ++ [{:atom, 1, struct_name}]

    {:block, 1, exprs}
  end

  def compile_defclass([name_node, supers_node | rest_nodes], local_env) do
    class_name = extract_symbol_name(name_node)

    supers =
      case supers_node do
        {:list, _pos, elems} -> Enum.map(elems, &extract_symbol_name/1)
        elems when is_list(elems) -> Enum.map(elems, &extract_symbol_name/1)
        nil -> []
        _ -> []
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
          [extract_symbol_name(s_name_node) | Enum.map(s_opts, &extract_slot_opt_value/1)]

        s_name_node ->
          extract_symbol_name(s_name_node)
      end)

    try do
      ExLisp.CLOS.register_class(class_name, supers, raw_slots)
    rescue
      _ -> :ok
    end

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :register_class}},
     [
       {:atom, 1, class_name},
       ast_cons_list(Enum.map(supers, &{:atom, 1, &1})),
       compile_raw_slots_ast(slot_nodes, local_env)
     ]}
  end

  defp compile_raw_slots_ast(slot_nodes, local_env) do
    slot_asts =
      Enum.map(slot_nodes, fn
        {:list, _pos, [s_name_node | s_opts]} ->
          s_name = extract_symbol_name(s_name_node)
          opts_ast = compile_slot_opts_ast(s_opts, local_env)
          {:cons, 1, {:atom, 1, s_name}, opts_ast}

        s_name_node ->
          s_name = extract_symbol_name(s_name_node)
          {:atom, 1, s_name}
      end)

    ast_cons_list(slot_asts)
  end

  defp compile_slot_opts_ast(opts, local_env) do
    opt_asts =
      Enum.chunk_every(opts, 2)
      |> Enum.flat_map(fn
        [k_node, v_node] ->
          k_atom = extract_symbol_name(k_node)

          case k_atom do
            k when k in [:initform, :_cl_initform_] ->
              initform_fun_ast =
                {:fun, 1, {:clauses, [{:clause, 1, [], [], [compile_expr(v_node, local_env)]}]}}

              [{:atom, 1, :initform_fun}, initform_fun_ast]

            k when k in [:initarg, :_cl_initarg_] ->
              [{:atom, 1, :initarg}, compile_expr(v_node, local_env)]

            k when k in [:accessor, :_cl_accessor_] ->
              [{:atom, 1, :accessor}, {:atom, 1, extract_symbol_name(v_node)}]

            k when k in [:reader, :_cl_reader_] ->
              [{:atom, 1, :reader}, {:atom, 1, extract_symbol_name(v_node)}]

            k when k in [:writer, :_cl_writer_] ->
              [{:atom, 1, :writer}, {:atom, 1, extract_symbol_name(v_node)}]

            _ ->
              [{:atom, 1, k_atom}, compile_expr(v_node, local_env)]
          end

        [single] ->
          [{:atom, 1, extract_symbol_name(single)}]
      end)

    ast_cons_list(opt_asts)
  end

  defp extract_slot_opt_value(node) do
    case node do
      {:keyword, _, kw} -> kw
      {:id, _, [name]} -> String.downcase(name) |> String.to_atom()
      _ -> node
    end
  end

  def compile_defgeneric([name_node | rest], _local_env) do
    gen_name = extract_symbol_name(name_node)

    lambda_list =
      case rest do
        [{:list, _pos, params} | _] -> Enum.map(params, &extract_symbol_name/1)
        [params | _] when is_list(params) -> Enum.map(params, &extract_symbol_name/1)
        _ -> []
      end

    try do
      ExLisp.CLOS.register_generic(gen_name, lambda_list)
    rescue
      _ -> :ok
    end

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :register_generic}},
     [
       {:atom, 1, gen_name},
       ast_cons_list(Enum.map(lambda_list, &{:atom, 1, &1}))
     ]}
  end

  def compile_defmethod(args, local_env) do
    {method_name_node, qualifier, params_node, body_nodes} =
      extract_qualifier_and_rest(args)

    method_name = extract_symbol_name(method_name_node)

    param_list =
      case params_node do
        {:list, _pos, elems} -> elems
        elems when is_list(elems) -> elems
        _ -> []
      end

    {param_names, param_specializers_ast, raw_specializers} =
      parse_method_parameters(param_list, local_env)

    new_local_env = MapSet.union(local_env, MapSet.new(param_names))

    compiled_body =
      case body_nodes do
        [] -> [{:atom, 1, nil}]
        _ -> [compile_block([{:atom, 1, method_name} | body_nodes], new_local_env)]
      end

    erl_params = Enum.map(param_names, fn p -> {:var, 1, erl_var_name(p)} end)
    fun_expr = {:fun, 1, {:clauses, [{:clause, 1, erl_params, [], compiled_body}]}}

    # Try registering at compile-time
    try do
      lambda_ast =
        {:list, 1,
         [
           {:id, 1, ["lambda"]},
           {:list, 1, Enum.map(param_names, &{:id, 1, [Atom.to_string(&1)]})}
           | body_nodes
         ]}

      eval_fun = evaluate_ast(lambda_ast)
      ExLisp.CLOS.register_method(method_name, qualifier, raw_specializers, eval_fun)
    rescue
      _ -> :ok
    end

    qualifier_expr = if qualifier, do: {:atom, 1, qualifier}, else: {:atom, 1, nil}

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.CLOS}, {:atom, 1, :register_method}},
     [
       {:atom, 1, method_name},
       qualifier_expr,
       param_specializers_ast,
       fun_expr
     ]}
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
        if str in ["before", "after", "around"], do: {:ok, String.to_atom(str)}, else: :error

      _ ->
        :error
    end
  end

  defp parse_method_parameters(param_list, local_env) do
    Enum.map(param_list, fn
      {:list, _pos, [p, {:list, _, [{:id, _, [eql_name]}, val_node]} | _]}
      when eql_name in ["eql", "EQL"] ->
        p_name = extract_symbol_name(p)

        val =
          try do
            evaluate_ast(val_node)
          rescue
            _ -> nil
          end

        spec_ast = {:tuple, 1, [{:atom, 1, :eql}, compile_expr(val_node, local_env)]}
        {p_name, spec_ast, {:eql, val}}

      {:list, _pos, [p, type_node | _]} ->
        p_name = extract_symbol_name(p)
        type_name = extract_symbol_name(type_node)
        {p_name, {:atom, 1, type_name}, type_name}

      p ->
        p_name = extract_symbol_name(p)
        {p_name, {:atom, 1, :t}, :t}
    end)
    |> Enum.reduce({[], [], []}, fn {p_name, spec_ast, raw_spec}, {p_acc, spec_acc, raw_acc} ->
      {p_acc ++ [p_name], spec_acc ++ [spec_ast], raw_acc ++ [raw_spec]}
    end)
    |> then(fn {p_names, spec_asts, raw_specs} ->
      {p_names, ast_cons_list(spec_asts), raw_specs}
    end)
  end

  def compile_defmacro([name_node, params_node | body_nodes], local_env) do
    macro_name = extract_symbol_name(name_node)
    lambda_ast = ExLisp.Macro.build_macro_lambda(params_node, body_nodes)

    # Register in compile-time environment immediately
    try do
      macro_fun = evaluate_ast(lambda_ast)
      ExLisp.Env.put_macro(macro_name, macro_fun)
    rescue
      _ -> :ok
    end

    # Generate Form that calls Env.put_macro at runtime as well
    compiled_lambda = compile_expr(lambda_ast, local_env)

    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :put_macro}},
     [{:atom, 1, macro_name}, compiled_lambda]}
  end

  def compile_define_symbol_macro([name_node, expansion]) do
    name = extract_symbol_name(name_node)
    ExLisp.Env.put_symbol_macro(name, expansion)
    {:atom, 1, name}
  end

  def compile_define_symbol_macro(_), do: {:atom, 1, nil}

  def compile_define_compiler_macro([name_node, params_node | body_nodes]) do
    name = extract_symbol_name(name_node)
    lambda_ast = ExLisp.Macro.build_macro_lambda(params_node, body_nodes)
    macro_fun = evaluate_ast(lambda_ast)
    ExLisp.Env.put_compiler_macro(name, macro_fun)
    {:atom, 1, name}
  end

  def compile_define_compiler_macro(_), do: {:atom, 1, nil}

  def compile_macrolet([bindings_node | body_nodes], local_env) do
    macro_defs = extract_fn_bindings(bindings_node)

    local_macros =
      Map.new(macro_defs, fn {name, params, fn_body} ->
        lambda_ast = ExLisp.Macro.build_macro_lambda(params, fn_body)
        macro_fun = evaluate_ast(lambda_ast)
        {name, macro_fun}
      end)

    expanded_body_nodes = Enum.map(body_nodes, &expand_local_macros(&1, local_macros))

    case expanded_body_nodes do
      [] -> {:atom, 1, nil}
      [single] -> compile_expr(single, local_env)
      _ -> {:block, 1, Enum.map(expanded_body_nodes, &compile_expr(&1, local_env))}
    end
  end

  defp expand_local_macros(ast, local_macros) do
    case ast do
      {:list, line, [op | args]} ->
        op_name = extract_symbol_name(op)

        cond do
          is_atom(op_name) and Map.has_key?(local_macros, op_name) ->
            macro_fun = Map.get(local_macros, op_name)
            lisp_args = Enum.map(args, &ExLisp.Macro.ast_to_lisp_data/1)
            lisp_whole = ExLisp.Macro.ast_to_lisp_data(ast)

            expanded_data = invoke_macro_function(macro_fun, lisp_args, lisp_whole)

            expanded_ast = ExLisp.Macro.lisp_data_to_ast(expanded_data, line)
            expand_local_macros(expanded_ast, local_macros)

          is_atom(op_name) and ExLisp.Env.has_macro?(op_name) ->
            macro_fun = ExLisp.Env.get_macro(op_name)
            lisp_args = Enum.map(args, &ExLisp.Macro.ast_to_lisp_data/1)
            lisp_whole = ExLisp.Macro.ast_to_lisp_data(ast)

            expanded_data = invoke_macro_function(macro_fun, lisp_args, lisp_whole)

            expanded_ast = ExLisp.Macro.lisp_data_to_ast(expanded_data, line)
            expand_local_macros(expanded_ast, local_macros)

          op_name in [:tagbody, :_cl_tagbody_] ->
            expanded_args =
              Enum.map(args, fn
                {:list, _, _} = item ->
                  expanded = expand_local_macros(item, local_macros)

                  case expanded do
                    {:list, _, _} -> expanded
                    _non_list -> {:list, line, [{:id, line, ["progn"]}, expanded]}
                  end

                other ->
                  other
              end)

            {:list, line, [op | expanded_args]}

          true ->
            {:list, line,
             [
               expand_local_macros(op, local_macros)
               | Enum.map(args, &expand_local_macros(&1, local_macros))
             ]}
        end

      _ ->
        ast
    end
  end

  def compile_regular_op(op, args, local_env) do
    op_name = extract_symbol_name(op)

    cond do
      is_atom(op_name) and not MapSet.member?(local_env, op_name) and
          ExLisp.Env.has_macro?(op_name) ->
        # Global macro expansion
        macro_fun = ExLisp.Env.get_macro(op_name)
        lisp_args = Enum.map(args, &ExLisp.Macro.ast_to_lisp_data/1)
        lisp_whole = ExLisp.Macro.ast_to_lisp_data({:list, 1, [op | args]})

        expanded_lisp_data = invoke_macro_function(macro_fun, lisp_args, lisp_whole)

        expanded_ast = ExLisp.Macro.lisp_data_to_ast(expanded_lisp_data)
        compile_expr(expanded_ast, local_env)

      match?({:list, _, _}, op) or match?({:quoted, _, _}, op) or is_list(op) ->
        compiled_fn = compile_expr(op, local_env)
        compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))

        args_cons =
          Enum.reduce(Enum.reverse(compiled_args), {nil, 1}, fn elem, acc ->
            {:cons, 1, elem, acc}
          end)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :funcall}},
         [compiled_fn, args_cons]}

      true ->
        cond do
          is_atom(op_name) and
              MapSet.member?(local_env, {:direct_module_fn, op_name, length(args)}) ->
            compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))
            {:call, 1, {:atom, 1, op_name}, compiled_args}

          is_atom(op_name) and MapSet.member?(local_env, {:direct_fn, op_name}) ->
            compiled_args = Enum.map(args, &compile_expr(&1, local_env))
            {:call, 1, {:var, 1, erl_var_name(op_name)}, compiled_args}

          is_atom(op_name) and MapSet.member?(local_env, {:closure_fn, op_name}) ->
            compiled_args = Enum.map(args, &compile_expr(&1, local_env))

            erl_args_cons =
              Enum.reduce(Enum.reverse(compiled_args), {nil, 1}, fn elem, acc ->
                {:cons, 1, elem, acc}
              end)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :invoke_fn}},
             [{:var, 1, erl_var_name(op_name)}, erl_args_cons]}

          match?({:remote, _, _}, normalize_remote_op(op)) ->
            {:remote, mod, fun} = normalize_remote_op(op)

            {:call, 1, {:remote, 1, {:atom, 1, mod}, {:atom, 1, fun}},
             Enum.map(args, &compile_argument_expr(&1, local_env))}

          match?({:ok, _}, BuiltinFunction.lookup(op)) ->
            {:ok, builtin_op} = BuiltinFunction.lookup(op)
            BuiltinFunction.compile(builtin_op, args, &compile_argument_expr(&1, local_env))

          is_atom(op_name) and ExLisp.Env.has_fun?(op_name) ->
            compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))

            erl_args_cons =
              Enum.reduce(Enum.reverse(compiled_args), {nil, 1}, fn elem, acc ->
                {:cons, 1, elem, acc}
              end)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :call_fun}},
             [{:atom, 1, op_name}, erl_args_cons]}

          true ->
            compiled_args = Enum.map(args, &compile_argument_expr(&1, local_env))

            erl_args_cons =
              Enum.reduce(Enum.reverse(compiled_args), {nil, 1}, fn elem, acc ->
                {:cons, 1, elem, acc}
              end)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :call_fun}},
             [{:atom, 1, op_name}, erl_args_cons]}
        end
    end
  end

  defp compile_argument_expr({:id, _pos, [name]} = ast, local_env)
       when is_binary(name) do
    if String.starts_with?(name, "__mv_") do
      compile_expr(ast, local_env)
    else
      unwrap_compiled_argument(ast, local_env)
    end
  end

  defp compile_argument_expr(ast, local_env), do: unwrap_compiled_argument(ast, local_env)

  defp unwrap_compiled_argument(ast, local_env) do
    {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :unwrap_mv_primary}},
     [compile_expr(ast, local_env)]}
  end

  defp invoke_macro_function(%ExLisp.Closure{fun: fun}, args, whole), do: fun.([args, whole])

  defp invoke_macro_function(fun, args, whole) when is_function(fun, 2),
    do: fun.(args, whole)

  defp invoke_macro_function(fun, args, _whole) when is_function(fun, 1),
    do: fun.(args)

  def has_lambda_list_keywords?(params_node) do
    elems =
      case params_node do
        {:list, _pos, es} -> es
        {:quoted, _pos, es} -> es
        es when is_list(es) -> es
        _ -> []
      end

    Enum.any?(elems, fn
      {:id, _, [name]} -> String.starts_with?(name, "&")
      {:list, _, _} -> true
      {:quoted, _, _} -> true
      atom when is_atom(atom) -> String.starts_with?(Atom.to_string(atom), "&")
      name when is_binary(name) -> String.starts_with?(name, "&")
      _ -> false
    end)
  end

  def ast_cons_list(list, tail \\ {nil, 1}) do
    Enum.reduce(Enum.reverse(list), tail, fn elem, acc ->
      {:cons, 1, elem, acc}
    end)
  end

  def extract_param_names({:list, _pos, elements}),
    do: Enum.map(elements, &extract_symbol_name/1)

  def extract_param_names({:quoted, _pos, elements}),
    do: Enum.map(elements, &extract_symbol_name/1)

  def extract_param_names(elements) when is_list(elements),
    do: Enum.map(elements, &extract_symbol_name/1)

  def extract_param_names(_), do: []

  defp clean_uninterned_name(str) do
    case Regex.run(~r/^#:UNINTERNED_\d+_(.*)$/i, str) do
      [_, orig] -> orig
      _ -> str
    end
  end

  def extract_symbol_name({:atom, _pos, val}), do: val
  def extract_symbol_name({:keyword, _pos, val}), do: extract_symbol_name(val)
  def extract_symbol_name({:lit, _pos, val}), do: extract_symbol_name(val)
  def extract_symbol_name(nil), do: nil

  def extract_symbol_name({:id, _pos, [name]}) when is_binary(name) do
    if String.contains?(name, ".") and current_package_qualified?(name) do
      [_package, symbol] = String.split(name, ".", parts: 2)
      extract_symbol_name(symbol)
    else
      if String.starts_with?(name, "|") or String.starts_with?(name, ":|") or
           String.starts_with?(name, "#:") do
        String.to_atom(name)
      else
        ExLisp.Symbol.downcase_atom(name)
      end
    end
  end

  def extract_symbol_name({:id, _pos, parts}) when is_list(parts) do
    case parts do
      ["#", name] ->
        String.downcase(name) |> String.to_atom()

      [sym] when is_atom(sym) ->
        str = Atom.to_string(sym)

        if String.starts_with?(str, "|") or String.starts_with?(str, ":|") or
             String.starts_with?(str, "#:") do
          sym
        else
          ExLisp.Symbol.downcase_atom(str)
        end

      _ ->
        parts |> Enum.join(".") |> ExLisp.Symbol.downcase_atom()
    end
  end

  def extract_symbol_name({:lit, atom}) when is_atom(atom) do
    str = Atom.to_string(atom)

    if String.starts_with?(str, "|") or String.starts_with?(str, ":|") or
         String.starts_with?(str, "#:") do
      atom
    else
      ExLisp.Symbol.downcase_atom(str)
    end
  end

  def extract_symbol_name({:lit, name}) when is_binary(name) do
    extract_symbol_name(name)
  end

  def extract_symbol_name(atom) when is_atom(atom) do
    str = Atom.to_string(atom)

    if String.contains?(str, ".") and current_package_qualified?(str) do
      [_package, name] = String.split(str, ".", parts: 2)
      extract_symbol_name(name)
    else
      if String.starts_with?(str, "|") or String.starts_with?(str, ":|") or
           String.starts_with?(str, "#:") do
        atom
      else
        ExLisp.Symbol.downcase_atom(str)
      end
    end
  end

  def extract_symbol_name(name) when is_binary(name) do
    if String.contains?(name, ".") and current_package_qualified?(name) do
      [_package, symbol] = String.split(name, ".", parts: 2)
      extract_symbol_name(symbol)
    else
      if String.starts_with?(name, "|") or String.starts_with?(name, ":|") or
           String.starts_with?(name, "#:") do
        String.to_atom(name)
      else
        ExLisp.Symbol.downcase_atom(name)
      end
    end
  end

  def extract_symbol_name({:list, _pos, [{:id, _, [s]}, inner]}) when s in ["setf", "SETF"] do
    inner_sym = extract_symbol_name(inner)
    :"setf_#{inner_sym}"
  end

  def extract_symbol_name([:setf, inner]) do
    inner_sym = extract_symbol_name(inner)
    :"setf_#{inner_sym}"
  end

  def extract_symbol_name(other), do: other

  defp current_package_qualified?(qualified) do
    case String.split(qualified, ".", parts: 2) do
      [package, _name] ->
        case ExLisp.Package.find_package(String.upcase(package) |> String.replace("_", "-")) do
          %ExLisp.Package{name: name} ->
            name == "COMMON-LISP" or name == ExLisp.Package.current_package()

          nil ->
            false
        end

      _ ->
        false
    end
  end

  defp eval_when_executes?({:list, _pos, situations}) do
    Enum.any?(situations, &(extract_symbol_name(&1) == :execute))
  end

  defp eval_when_executes?(_), do: false

  def extract_op_name({:id, _pos, parts}) when is_list(parts) do
    case parts do
      [name] ->
        name_string =
          cond do
            is_binary(name) -> name
            is_atom(name) -> Atom.to_string(name)
            true -> to_string(name)
          end

        case BuiltinFunction.canonical_name(name_string) do
          {:ok, canon} ->
            canon

          :error ->
            if String.contains?(name_string, ":") do
              nil
            else
              ExLisp.Symbol.downcase_atom(name_string)
            end
        end

      _ ->
        string_parts = Enum.map(parts, &to_string/1)
        mod = Enum.drop(string_parts, -1) |> build_module_atom()

        if valid_remote_module?(mod) do
          nil
        else
          str = Enum.join(string_parts, ".")

          case BuiltinFunction.canonical_name(str) do
            {:ok, canon} ->
              package = hd(string_parts) |> String.downcase()

              if package in ["cl", "common-lisp", "common_lisp"],
                do: canon,
                else: ExLisp.Symbol.downcase_atom(str)

            :error ->
              ExLisp.Symbol.downcase_atom(str)
          end
        end
    end
  end

  def extract_op_name({:keyword, _pos, kw}) when is_atom(kw) do
    kw |> Atom.to_string() |> String.trim_leading(":") |> ExLisp.Symbol.downcase_atom()
  end

  def extract_op_name({:lit, atom}) when is_atom(atom) do
    atom |> Atom.to_string() |> ExLisp.Symbol.downcase_atom()
  end

  def extract_op_name(atom) when is_atom(atom) do
    atom |> Atom.to_string() |> ExLisp.Symbol.downcase_atom()
  end

  def extract_op_name(name) when is_binary(name) do
    ExLisp.Symbol.downcase_atom(name)
  end

  def extract_op_name(_), do: nil

  def erl_var_name(atom_name) when is_atom(atom_name) do
    String.to_atom("V_" <> Atom.to_string(atom_name))
  end

  def erl_var_name(name) when is_binary(name) do
    clean_name = name |> String.downcase() |> String.replace(~r/[^a-zA-Z0-9_]/, "_")
    String.to_atom("V_" <> clean_name)
  end

  def erl_var_name(%ExLisp.Symbol{name: name}) do
    erl_var_name(name)
  end

  def erl_var_name(other) do
    clean = extract_symbol_name(other)

    if is_atom(clean) and not is_nil(clean) do
      erl_var_name(clean)
    else
      String.to_atom("V_#{unique_id()}")
    end
  end

  defp valid_remote_module?(mod) do
    case mod do
      atom when is_atom(atom) ->
        mod_str = Atom.to_string(atom)

        if String.starts_with?(mod_str, "Elixir.") do
          Code.ensure_loaded?(atom)
        else
          case :code.ensure_loaded(atom) do
            {:module, ^atom} -> true
            _ -> false
          end
        end

      _ ->
        false
    end
  end

  def normalize_remote_op({:id, _pos, parts}) when is_list(parts) and length(parts) >= 2 do
    mod = Enum.drop(parts, -1) |> build_module_atom()
    fun = List.last(parts) |> String.to_atom()

    if valid_remote_module?(mod) do
      {:remote, mod, fun}
    else
      {:unsupported, Enum.join(parts, ".")}
    end
  end

  def normalize_remote_op({:id, _pos, [name]}) when is_binary(name) do
    if String.contains?(name, ".") or String.contains?(name, ":") do
      parts = String.split(name, ~r/[:.]/) |> Enum.reject(&(&1 == ""))

      if length(parts) >= 2 do
        mod = Enum.drop(parts, -1) |> build_module_atom()
        fun = List.last(parts) |> String.to_atom()

        if valid_remote_module?(mod) do
          {:remote, mod, fun}
        else
          {:unsupported, name}
        end
      else
        {:unsupported, name}
      end
    else
      {:unsupported, name}
    end
  end

  def normalize_remote_op({:lit, atom}) when is_atom(atom), do: normalize_atom_remote_op(atom)
  def normalize_remote_op(op) when is_atom(op), do: normalize_atom_remote_op(op)
  def normalize_remote_op(op), do: op

  defp normalize_atom_remote_op(atom) do
    str = Atom.to_string(atom)

    if String.contains?(str, ":") or String.contains?(str, ".") do
      parts = String.split(str, ~r/[:.]/) |> Enum.reject(&(&1 == ""))

      if length(parts) >= 2 do
        fun = List.last(parts) |> String.to_atom()
        mod = Enum.drop(parts, -1) |> build_module_atom()

        if valid_remote_module?(mod) do
          {:remote, mod, fun}
        else
          {:unsupported, atom}
        end
      else
        {:unsupported, atom}
      end
    else
      {:unsupported, atom}
    end
  end

  defp build_module_atom(mod_parts) do
    first = hd(mod_parts)

    if first =~ ~r/^[A-Z]/ do
      Module.concat(mod_parts)
    else
      mod_parts
      |> Enum.map(&String.trim_leading(&1, ":"))
      |> Enum.join(".")
      |> String.to_atom()
    end
  end

  # --- ANSI Common Lisp Control & Data Flow Forms ---

  def compile_catch(args, local_env) do
    case args do
      [tag_node | body_nodes] ->
        compiled_tag = compile_expr(tag_node, local_env)
        tag_var = :"V_tag_#{unique_id()}"
        val_var = :"V_val_#{unique_id()}"
        caught_tag_var = :"V_ctag_#{unique_id()}"

        compiled_body =
          case body_nodes do
            [] -> [{:atom, 1, nil}]
            _ -> Enum.map(body_nodes, &compile_expr(&1, local_env))
          end

        catch_clause1 =
          {:clause, 1,
           [
             {:tuple, 1,
              [
                {:atom, 1, :throw},
                {:tuple, 1, [{:var, 1, caught_tag_var}, {:var, 1, val_var}]},
                {:var, 1, :_}
              ]}
           ], [[{:op, 1, :"=:=", {:var, 1, caught_tag_var}, {:var, 1, tag_var}}]],
           [{:var, 1, val_var}]}

        catch_clause2 =
          {:clause, 1,
           [
             {:tuple, 1,
              [
                {:atom, 1, :throw},
                {:tuple, 1, [{:var, 1, caught_tag_var}, {:var, 1, val_var}]},
                {:var, 1, :_}
              ]}
           ], [],
           [
             {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :throw}},
              [{:tuple, 1, [{:var, 1, caught_tag_var}, {:var, 1, val_var}]}]}
           ]}

        {:block, 1,
         [
           {:match, 1, {:var, 1, tag_var}, compiled_tag},
           {:try, 1, compiled_body, [], [catch_clause1, catch_clause2], []}
         ]}

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_throw(args, local_env) do
    case args do
      [tag_node, val_node | _] ->
        compiled_tag = compile_expr(tag_node, local_env)
        compiled_val = compile_expr(val_node, local_env)

        {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :throw}},
         [{:tuple, 1, [compiled_tag, compiled_val]}]}

      [tag_node] ->
        compiled_tag = compile_expr(tag_node, local_env)

        {:call, 1, {:remote, 1, {:atom, 1, :erlang}, {:atom, 1, :throw}},
         [{:tuple, 1, [compiled_tag, {:atom, 1, nil}]}]}

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_progv(args, local_env) do
    case args do
      [syms_node, vals_node | body_nodes] ->
        syms_compiled = compile_expr(syms_node, local_env)
        vals_compiled = compile_expr(vals_node, local_env)

        compiled_body =
          case body_nodes do
            [] -> [{:atom, 1, nil}]
            _ -> Enum.map(body_nodes, &compile_expr(&1, local_env))
          end

        body_fun = {:fun, 1, {:clauses, [{:clause, 1, [], [], compiled_body}]}}

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Env}, {:atom, 1, :progv}},
         [syms_compiled, vals_compiled, body_fun]}

      _ ->
        {:atom, 1, nil}
    end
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

  def compile_multiple_value_bind(args, local_env) do
    case args do
      [vars_node, values_form | body_nodes] ->
        var_names = extract_symbols(vars_node)
        mv_var = {:id, 1, ["__mv_res_#{unique_id()}"]}
        mv_form = rewrite_mv_form(values_form)

        bindings =
          Enum.with_index(var_names)
          |> Enum.map(fn {v, idx} ->
            v_node = {:id, 1, [Atom.to_string(v)]}

            val_expr =
              {:list, 1,
               [
                 {:id, 1, ["if"]},
                 {:list, 1,
                  [
                    {:id, 1, ["and"]},
                    {:list, 1, [{:id, 1, ["consp"]}, mv_var]},
                    {:list, 1,
                     [
                       {:id, 1, ["eq"]},
                       {:list, 1, [{:id, 1, ["car"]}, mv_var]},
                       {:lit, :_values_}
                     ]}
                  ]},
                 {:list, 1,
                  [
                    {:id, 1, ["nth"]},
                    {:lit, idx},
                    {:list, 1, [{:id, 1, ["cadr"]}, mv_var]}
                  ]},
                 if(idx == 0, do: mv_var, else: {:lit, nil})
               ]}

            {:list, 1, [v_node, val_expr]}
          end)

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, [{:list, 1, [mv_var, mv_form]} | bindings]}
             | body_nodes
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_multiple_value_list(args, local_env) do
    case args do
      [form] ->
        temp = :"V_mv_#{unique_id()}"
        compiled_form = compile_expr(form, local_env)

        {:case, 1, compiled_form,
         [
           {:clause, 1,
            [{:cons, 1, {:atom, 1, :_values_}, {:cons, 1, {:var, 1, temp}, {:var, 1, :_}}}], [],
            [{:var, 1, temp}]},
           {:clause, 1, [{:var, 1, temp}], [], [{:cons, 1, {:var, 1, temp}, {nil, 1}}]}
         ]}

      _ ->
        {nil, 1}
    end
  end

  def compile_multiple_value_call(args, local_env) do
    case args do
      [fn_node | form_nodes] ->
        compiled_fn = compile_expr(fn_node, local_env)

        list_exprs =
          Enum.map(form_nodes, fn form ->
            {:list, 1, [{:id, 1, ["multiple-value-list"]}, form]}
          end)

        combined_list_ast =
          case list_exprs do
            [] ->
              {:lit, nil}

            [single] ->
              single

            [first | rest] ->
              Enum.reduce(rest, first, fn next_expr, acc ->
                {:list, 1, [{:id, 1, ["append"]}, acc, next_expr]}
              end)
          end

        compiled_combined_list = compile_expr(combined_list_ast, local_env)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :apply}},
         [compiled_fn, {:cons, 1, compiled_combined_list, {nil, 1}}]}

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_multiple_value_setq(args, local_env) do
    case args do
      [vars_node, form] ->
        var_nodes =
          case vars_node do
            {:list, _pos, elems} -> elems
            {:quoted, _pos, elems} -> elems
            elems when is_list(elems) -> elems
            _ -> []
          end

        {sub_bindings, rewritten_vars} = decompose_places(var_nodes)
        mv_var = {:id, 1, ["__mv_setq_#{unique_id()}"]}
        mv_form = rewrite_mv_form(form)

        setf_exprs =
          Enum.with_index(rewritten_vars)
          |> Enum.map(fn {v_node, idx} ->
            val_expr =
              {:list, 1,
               [
                 {:id, 1, ["if"]},
                 {:list, 1,
                  [
                    {:id, 1, ["and"]},
                    {:list, 1, [{:id, 1, ["consp"]}, mv_var]},
                    {:list, 1,
                     [
                       {:id, 1, ["eq"]},
                       {:list, 1, [{:id, 1, ["car"]}, mv_var]},
                       {:lit, :_values_}
                     ]}
                  ]},
                 {:list, 1,
                  [
                    {:id, 1, ["nth"]},
                    {:lit, idx},
                    {:list, 1, [{:id, 1, ["cadr"]}, mv_var]}
                  ]},
                 if(idx == 0, do: mv_var, else: {:lit, nil})
               ]}

            {:list, 1, [{:id, 1, ["setf"]}, v_node, val_expr]}
          end)

        primary_val_expr =
          {:list, 1,
           [
             {:id, 1, ["if"]},
             {:list, 1,
              [
                {:id, 1, ["and"]},
                {:list, 1, [{:id, 1, ["consp"]}, mv_var]},
                {:list, 1,
                 [{:id, 1, ["eq"]}, {:list, 1, [{:id, 1, ["car"]}, mv_var]}, {:lit, :_values_}]}
              ]},
             {:list, 1, [{:id, 1, ["car"]}, {:list, 1, [{:id, 1, ["cadr"]}, mv_var]}]},
             mv_var
           ]}

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, sub_bindings ++ [{:list, 1, [mv_var, mv_form]}]}
             | setf_exprs ++ [primary_val_expr]
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_multiple_value_prog1(args, local_env) do
    case args do
      [first_form | body_nodes] ->
        mv_var = {:id, 1, ["__mv_prog1_#{unique_id()}"]}

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, [{:list, 1, [mv_var, first_form]}]}
             | body_nodes ++ [mv_var]
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_nth_value(args, local_env) do
    case args do
      [n_node, form] ->
        ast =
          {:list, 1,
           [
             {:id, 1, ["nth"]},
             n_node,
             {:list, 1, [{:id, 1, ["multiple_value_list"]}, form]}
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_destructuring_bind(args, local_env) do
    case args do
      [pattern, expr_node | body_nodes] ->
        temp_var = {:id, 1, ["__destruct_#{unique_id()}"]}
        temp_sym = extract_symbol_name(temp_var)
        {bindings, _} = ExLisp.Macro.build_bindings(pattern, temp_sym, temp_sym)

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, [{:list, 1, [temp_var, expr_node]} | bindings]}
             | body_nodes
           ]}

        compile_expr(ast, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_psetq(args, local_env) do
    pairs = Enum.chunk_every(args, 2)

    temps =
      Enum.map(pairs, fn [var_node, val_node] ->
        temp_var = {:id, 1, ["__psetq_#{unique_id()}"]}
        {var_node, val_node, temp_var}
      end)

    temp_bindings =
      Enum.map(temps, fn {_var_node, val_node, temp_var} ->
        {:list, 1, [temp_var, val_node]}
      end)

    setq_exprs =
      Enum.map(temps, fn {var_node, _val_node, temp_var} ->
        {:list, 1, [{:id, 1, ["setq"]}, var_node, temp_var]}
      end)

    ast =
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, temp_bindings}
         | setq_exprs ++ [{:lit, nil}]
       ]}

    compile_expr(ast, local_env)
  end

  def compile_psetf(args, local_env) do
    pairs = Enum.chunk_every(args, 2)

    temps =
      Enum.map(pairs, fn [place_node, val_node] ->
        temp_var = {:id, 1, ["__psetf_#{unique_id()}"]}
        {place_node, val_node, temp_var}
      end)

    temp_bindings =
      Enum.map(temps, fn {_place_node, val_node, temp_var} ->
        {:list, 1, [temp_var, val_node]}
      end)

    setf_exprs =
      Enum.map(temps, fn {place_node, _val_node, temp_var} ->
        {:list, 1, [{:id, 1, ["setf"]}, place_node, temp_var]}
      end)

    ast =
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, temp_bindings}
         | setf_exprs ++ [{:lit, nil}]
       ]}

    compile_expr(ast, local_env)
  end

  def compile_rotatef(args, local_env) do
    case args do
      [] ->
        {:atom, 1, nil}

      [single] ->
        compile_expr(single, local_env)

      places ->
        temps =
          Enum.map(places, fn p ->
            temp_var = {:id, 1, ["__rot_#{unique_id()}"]}
            {p, temp_var}
          end)

        temp_bindings =
          Enum.map(temps, fn {p, temp_var} ->
            {:list, 1, [temp_var, p]}
          end)

        # rotate left: p_i receives temp_{i+1}, last p receives temp_1
        temp_vars = Enum.map(temps, &elem(&1, 1))
        rotated_temp_vars = tl(temp_vars) ++ [hd(temp_vars)]

        setf_exprs =
          Enum.zip(places, rotated_temp_vars)
          |> Enum.map(fn {p, t_var} ->
            {:list, 1, [{:id, 1, ["setf"]}, p, t_var]}
          end)

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, temp_bindings}
             | setf_exprs ++ [{:lit, nil}]
           ]}

        compile_expr(ast, local_env)
    end
  end

  def compile_shiftf(args, local_env) do
    case args do
      [] ->
        {:atom, 1, nil}

      [single] ->
        compile_expr(single, local_env)

      [place, newval] ->
        old_temp = {:id, 1, ["__shift_old_#{unique_id()}"]}

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, [{:list, 1, [old_temp, place]}]},
             {:list, 1, [{:id, 1, ["setf"]}, place, newval]},
             old_temp
           ]}

        compile_expr(ast, local_env)

      all ->
        places = Enum.slice(all, 0..-2//1)
        newval = List.last(all)

        temps =
          Enum.map(places, fn p ->
            temp_var = {:id, 1, ["__shift_#{unique_id()}"]}
            {p, temp_var}
          end)

        old_first_temp =
          {:id, 1, ["__shift_old1_#{unique_id()}"]}

        temp_newval = {:id, 1, ["__shift_new_#{unique_id()}"]}

        temp_bindings =
          [{:list, 1, [old_first_temp, hd(places)]}] ++
            Enum.map(tl(temps), fn {p, temp_var} ->
              {:list, 1, [temp_var, p]}
            end) ++
            [{:list, 1, [temp_newval, newval]}]

        temp_vars = Enum.map(tl(temps), &elem(&1, 1)) ++ [temp_newval]

        setf_exprs =
          Enum.zip(places, temp_vars)
          |> Enum.map(fn {p, t_var} ->
            {:list, 1, [{:id, 1, ["setf"]}, p, t_var]}
          end)

        ast =
          {:list, 1,
           [
             {:id, 1, ["let*"]},
             {:list, 1, temp_bindings}
             | setf_exprs ++ [old_first_temp]
           ]}

        compile_expr(ast, local_env)
    end
  end

  # --- ANSI Common Lisp Stream Macros ---

  def compile_with_open_file(args, local_env) do
    case args do
      [{:list, _pos, [stream_var, filespec | options]} | body_nodes] ->
        open_call = {:list, 1, [{:id, 1, ["open"]}, filespec | options]}
        compile_stream_wrapper(stream_var, open_call, body_nodes, local_env)

      [{:quoted, _pos, [stream_var, filespec | options]} | body_nodes] ->
        open_call = {:list, 1, [{:id, 1, ["open"]}, filespec | options]}
        compile_stream_wrapper(stream_var, open_call, body_nodes, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_with_open_stream(args, local_env) do
    case args do
      [{:list, _pos, [stream_var, stream_expr]} | body_nodes] ->
        compile_stream_wrapper(stream_var, stream_expr, body_nodes, local_env)

      [{:quoted, _pos, [stream_var, stream_expr]} | body_nodes] ->
        compile_stream_wrapper(stream_var, stream_expr, body_nodes, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_with_input_from_string(args, local_env) do
    case args do
      [{:list, _pos, [stream_var, string_node | options]} | body_nodes] ->
        open_call = {:list, 1, [{:id, 1, ["make-string-input-stream"]}, string_node | options]}
        compile_stream_wrapper(stream_var, open_call, body_nodes, local_env)

      [{:quoted, _pos, [stream_var, string_node | options]} | body_nodes] ->
        open_call = {:list, 1, [{:id, 1, ["make-string-input-stream"]}, string_node | options]}
        compile_stream_wrapper(stream_var, open_call, body_nodes, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  def compile_with_output_to_string(args, local_env) do
    case args do
      [{:list, _pos, [stream_var | _options]} | body_nodes] ->
        stream_init = {:list, 1, [{:id, 1, ["make-string-output-stream"]}]}
        res_call = {:list, 1, [{:id, 1, ["get-output-stream-string"]}, stream_var]}
        body_with_res = body_nodes ++ [res_call]
        compile_stream_wrapper(stream_var, stream_init, body_with_res, local_env)

      [{:quoted, _pos, [stream_var | _options]} | body_nodes] ->
        stream_init = {:list, 1, [{:id, 1, ["make-string-output-stream"]}]}
        res_call = {:list, 1, [{:id, 1, ["get-output-stream-string"]}, stream_var]}
        body_with_res = body_nodes ++ [res_call]
        compile_stream_wrapper(stream_var, stream_init, body_with_res, local_env)

      _ ->
        {:atom, 1, nil}
    end
  end

  defp compile_stream_wrapper(stream_var, stream_init, body_nodes, local_env) do
    ast =
      {:list, 1,
       [
         {:id, 1, ["let*"]},
         {:list, 1, [{:list, 1, [stream_var, stream_init]}]},
         {:list, 1,
          [
            {:id, 1, ["unwind-protect"]},
            {:list, 1, [{:id, 1, ["progn"]} | body_nodes]},
            {:list, 1,
             [
               {:id, 1, ["when"]},
               stream_var,
               {:list, 1, [{:id, 1, ["close"]}, stream_var]}
             ]}
          ]}
       ]}

    compile_expr(ast, local_env)
  end

  defp extract_symbols({:list, _pos, elems}), do: Enum.map(elems, &extract_symbol_name/1)
  defp extract_symbols({:quoted, _pos, elems}), do: Enum.map(elems, &extract_symbol_name/1)
  defp extract_symbols(elems) when is_list(elems), do: Enum.map(elems, &extract_symbol_name/1)
  defp extract_symbols(_), do: []

  defp compile_defpackage(args, local_env) do
    case args do
      [pkg_node | opt_nodes] ->
        pkg_name =
          extract_symbol_name(pkg_node)
          |> to_string()
          |> clean_uninterned_name()
          |> String.trim_leading(":")

        opts_ast =
          Enum.map(opt_nodes, fn
            {:list, _, opt_elems} ->
              Enum.map(opt_elems, fn
                {:keyword, _, kw} -> kw
                node -> extract_symbol_name(node) |> to_string() |> clean_uninterned_name()
              end)

            {:quoted, _, opt_elems} ->
              Enum.map(opt_elems, fn
                {:keyword, _, kw} -> kw
                node -> extract_symbol_name(node) |> to_string() |> clean_uninterned_name()
              end)

            other ->
              other
          end)

        try do
          ExLisp.Package.defpackage(pkg_name, opts_ast)
        rescue
          _ -> :ok
        end

        pkg_beam = compile_expr({:lit, pkg_name}, local_env)
        opts_beam = compile_quote(ExLisp.Macro.lisp_data_to_ast(opts_ast))

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Package}, {:atom, 1, :defpackage}},
         [pkg_beam, opts_beam]}

      _ ->
        {:atom, 1, :t}
    end
  end

  defp compile_in_package(args, local_env) do
    case args do
      [pkg_node | _] ->
        pkg_name =
          extract_symbol_name(pkg_node)
          |> to_string()
          |> clean_uninterned_name()
          |> String.trim_leading(":")

        try do
          ExLisp.Package.set_current_package(pkg_name)
        rescue
          _ -> :ok
        end

        pkg_beam = compile_expr({:lit, pkg_name}, local_env)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Package}, {:atom, 1, :in_package}}, [pkg_beam]}

      _ ->
        {:atom, 1, :t}
    end
  end

  defp unique_id do
    rem(System.unique_integer([:positive]), 2000)
  end
end
