defmodule ExLisp.JIT do
  @moduledoc false

  require Logger

  @default_threshold 32
  @default_loop_threshold 5_000
  @counter_tag :exlisp_jit_counter
  @compiled_tag :exlisp_jit_compiled
  @failed_tag :exlisp_jit_failed

  def invoke(name, fun, args) do
    invoke_normalized(ExLisp.Env.normalize_name(name), fun, args)
  end

  @doc false
  def invoke_normalized(normalized, fun, args) do
    if enabled?() and eligible?(fun) do
      case :persistent_term.get({@compiled_tag, normalized}, nil) do
        {_ast, ^fun} ->
          ExLisp.Runtime.invoke_fn(fun, args)

        _ ->
          maybe_compile_and_invoke(normalized, fun, args)
      end
    else
      ExLisp.Runtime.invoke_fn(fun, args)
    end
  end

  def compiled?(name) do
    case :persistent_term.get({@compiled_tag, ExLisp.Env.normalize_name(name)}, nil) do
      {_ast, fun} -> ExLisp.Env.get_fun(name) == fun
      nil -> false
    end
  end

  def with_disabled(fun) when is_function(fun, 0) do
    previous = Process.get(:exlisp_jit_disabled, false)
    Process.put(:exlisp_jit_disabled, true)

    try do
      fun.()
    after
      Process.put(:exlisp_jit_disabled, previous)
    end
  end

  defp maybe_compile_and_invoke(normalized, fun, args) do
    ast = ExLisp.Env.get_fun_ast_for(normalized, fun)

    cond do
      ast == nil ->
        ExLisp.Runtime.invoke_fn(fun, args)

      not safely_compilable?(ast) ->
        ExLisp.Runtime.invoke_fn(fun, args)

      failed?(normalized, ast, fun) ->
        ExLisp.Runtime.invoke_fn(fun, args)

      compiled_fun = cached_compiled_fun(normalized, ast, fun) ->
        ExLisp.Runtime.invoke_fn(compiled_fun, args)

      true ->
        counter_key = {@counter_tag, normalized, ast, fun}
        count = Process.get(counter_key, 0) + 1
        Process.put(counter_key, count)

        if count >= threshold() or hot_loop?(ast, args) do
          compile_and_invoke(normalized, ast, fun, args)
        else
          ExLisp.Runtime.invoke_fn(fun, args)
        end
    end
  end

  defp compile_and_invoke(name, ast, original_fun, args) do
    package = package_for(original_fun)
    previous_package = ExLisp.Package.current_package()

    compile_result =
      try do
        if package, do: ExLisp.Package.set_current_package(package)
        LispBeam.compile_and_eval_asts([ast])
        compiled_fun = ExLisp.Env.get_fun(name)
        :persistent_term.put({@compiled_tag, name}, {ast, compiled_fun})
        {:ok, compiled_fun}
      rescue
        error in [ArgumentError, RuntimeError, CompileError] ->
          :persistent_term.put({@failed_tag, {name, ast, original_fun}}, true)
          Logger.warning("ExLisp JIT disabled for #{name}: #{Exception.message(error)}")
          :error
      after
        if package do
          ExLisp.Package.set_current_package(previous_package)
        end
      end

    case compile_result do
      {:ok, compiled_fun} -> ExLisp.Runtime.invoke_fn(compiled_fun, args)
      :error -> ExLisp.Runtime.invoke_fn(original_fun, args)
    end
  end

  defp cached_compiled_fun(name, ast, current_fun) do
    case :persistent_term.get({@compiled_tag, name}, nil) do
      {^ast, ^current_fun} ->
        current_fun

      nil ->
        nil

      {_old_ast, compiled_fun} ->
        if ExLisp.Env.get_fun(name) == compiled_fun, do: compiled_fun, else: nil
    end
  end

  defp failed?(name, ast, fun) do
    :persistent_term.get({@failed_tag, {name, ast, fun}}, false)
  end

  defp package_for(%ExLisp.Closure{package: package}), do: package
  defp package_for(_), do: nil

  defp safely_compilable?({:list, _, [{:id, _, [op]}, _name, params_node | body_nodes]})
       when op in ["defun", "DEFUN"] do
    param_names = LispBeam.extract_param_names(params_node)
    mutated = LispBeam.mutated_vars(body_nodes)

    Enum.all?(param_names, &(not MapSet.member?(mutated, &1))) and
      (MapSet.size(mutated) == 0 or not contains_closure_form?(body_nodes))
  end

  defp safely_compilable?(_), do: false

  defp contains_closure_form?(ast) when is_list(ast),
    do: Enum.any?(ast, &contains_closure_form?/1)

  defp contains_closure_form?({:list, _, [{:id, _, [op]} | args]}) do
    normalized = op |> String.downcase() |> String.replace("-", "_")
    normalized in ["lambda", "flet", "labels", "macrolet"] or contains_closure_form?(args)
  end

  defp contains_closure_form?(tuple) when is_tuple(tuple) do
    tuple |> Tuple.to_list() |> contains_closure_form?()
  end

  defp contains_closure_form?(_), do: false

  defp hot_loop?(ast, args) do
    bindings =
      case ast do
        {:list, _, [{:id, _, [op]}, _name, params_node | _]}
        when op in ["defun", "DEFUN"] ->
          params_node
          |> LispBeam.extract_param_names()
          |> Enum.zip(args)
          |> Map.new()

        _ ->
          %{}
      end

    loop_work(ast, bindings) >= loop_threshold()
  end

  defp loop_work(
         {:list, _, [{:id, _, [op]}, {:list, _, [_variable | header]} | body]},
         bindings
       )
       when op in ["dotimes", "DOTIMES"] do
    iterations =
      header
      |> List.first()
      |> iteration_count(bindings)

    iterations * max(1, sum_loop_work(body, bindings))
  end

  defp loop_work(
         {:list, _, [{:id, _, [op]}, {:list, _, binding_nodes} | body]},
         bindings
       )
       when op in ["let", "LET", "let*", "LET*", "let_star", "_cl_let_", "_cl_let_star_"] do
    {body_bindings, binding_work} =
      extend_loop_bindings(
        binding_nodes,
        bindings,
        op in ["let*", "LET*", "let_star", "_cl_let_star_"]
      )

    binding_work + sum_loop_work(body, body_bindings)
  end

  defp loop_work(
         {:list, _, [{:id, _, [op]}, {:list, _, [_variable, list_node | _]} | body]},
         bindings
       )
       when op in ["dolist", "DOLIST"] do
    iterations =
      case resolve_loop_value(list_node, bindings) do
        {:ok, value} when is_list(value) -> length(value)
        _ -> 0
      end

    iterations * max(1, sum_loop_work(body, bindings))
  end

  defp loop_work(
         {:list, _, [{:id, _, [op]} | _quoted]},
         _bindings
       )
       when op in ["quote", "QUOTE"] or op in ["function", "FUNCTION"],
       do: 0

  defp loop_work({:quoted, _, _elements}, _bindings), do: 0
  defp loop_work({:list, _, elements}, bindings), do: sum_loop_work(elements, bindings)

  defp loop_work(tuple, bindings) when is_tuple(tuple),
    do: sum_loop_work(Tuple.to_list(tuple), bindings)

  defp loop_work(list, bindings) when is_list(list), do: sum_loop_work(list, bindings)
  defp loop_work(_node, _bindings), do: 0

  defp sum_loop_work(nodes, bindings) do
    Enum.reduce(nodes, 0, fn node, total -> total + loop_work(node, bindings) end)
  end

  defp extend_loop_bindings(binding_nodes, bindings, sequential?) do
    Enum.reduce(binding_nodes, {bindings, 0}, fn
      {:list, _, [name_node | init_nodes]}, {acc, work} ->
        source_bindings = if sequential?, do: acc, else: bindings
        init_node = List.first(init_nodes)
        value_bindings = bind_static_value(acc, name_node, init_node, source_bindings)
        {value_bindings, work + loop_work(init_node, source_bindings)}

      _binding, acc ->
        acc
    end)
  end

  defp bind_static_value(bindings, name_node, init_node, source_bindings) do
    case resolve_loop_value(init_node, source_bindings) do
      {:ok, value} -> Map.put(bindings, LispBeam.extract_symbol_name(name_node), value)
      :unknown -> bindings
    end
  end

  defp iteration_count(node, bindings) do
    case resolve_loop_value(node, bindings) do
      {:ok, value} when is_integer(value) and value > 0 -> value
      _ -> 0
    end
  end

  defp resolve_loop_value({:lit, value}, _bindings), do: {:ok, value}
  defp resolve_loop_value({:lit, _, value}, _bindings), do: {:ok, value}
  defp resolve_loop_value({:integer, _, value}, _bindings), do: {:ok, value}

  defp resolve_loop_value({:id, _, [name]}, bindings) do
    symbol = LispBeam.extract_symbol_name({:id, 1, [name]})

    case Map.fetch(bindings, symbol) do
      {:ok, value} -> {:ok, value}
      :error -> :unknown
    end
  end

  defp resolve_loop_value({:quoted, _, node}, bindings),
    do: resolve_quoted_loop_value(node, bindings)

  defp resolve_loop_value({:list, _, [{:id, _, [op]} | args]}, bindings) do
    with {:ok, values} <- resolve_loop_values(args, bindings) do
      static_loop_operation(op, values)
    end
  end

  defp resolve_loop_value(value, _bindings)
       when is_integer(value) or is_float(value) or is_binary(value) or is_atom(value),
       do: {:ok, value}

  defp resolve_loop_value(_value, _bindings), do: :unknown

  defp resolve_loop_values(nodes, bindings) do
    Enum.reduce_while(nodes, {:ok, []}, fn node, {:ok, values} ->
      case resolve_loop_value(node, bindings) do
        {:ok, value} -> {:cont, {:ok, [value | values]}}
        :unknown -> {:halt, :unknown}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      :unknown -> :unknown
    end
  end

  defp resolve_quoted_loop_value({:quoted, _, node}, bindings),
    do: resolve_quoted_loop_value(node, bindings)

  defp resolve_quoted_loop_value({:list, _, elements}, bindings),
    do: resolve_loop_values(elements, bindings)

  defp resolve_quoted_loop_value({:id, _, _} = node, _bindings),
    do: {:ok, LispBeam.extract_symbol_name(node)}

  defp resolve_quoted_loop_value(node, bindings), do: resolve_loop_value(node, bindings)

  defp static_loop_operation(op, values) do
    normalized = op |> String.downcase() |> String.replace("-", "_")

    case {normalized, values} do
      {operation, [left, right]} when operation in ["+", "_cl_+_"] ->
        static_number_operation(left, right, &Kernel.+/2)

      {operation, [left, right]} when operation in ["-", "_cl_-_"] ->
        static_number_operation(left, right, &Kernel.-/2)

      {operation, [left, right]} when operation in ["*", "_cl_*_"] ->
        static_number_operation(left, right, &Kernel.*/2)

      {"list", values} ->
        {:ok, values}

      {"length", [value]} when is_list(value) ->
        {:ok, length(value)}

      _ ->
        :unknown
    end
  end

  defp static_number_operation(left, right, operation)
       when is_number(left) and is_number(right) do
    {:ok, operation.(left, right)}
  end

  defp static_number_operation(_left, _right, _operation), do: :unknown

  defp eligible?(fun) do
    is_function(fun) or match?(%ExLisp.Closure{compiled: false}, fun)
  end

  defp enabled?, do: not Process.get(:exlisp_jit_disabled, false)

  defp threshold do
    case Process.get(:exlisp_jit_threshold) do
      value when is_integer(value) and value > 0 ->
        value

      nil ->
        case Integer.parse(System.get_env("EXLISP_JIT_THRESHOLD", "")) do
          {value, ""} when value > 0 -> value
          _ -> @default_threshold
        end
    end
  end

  defp loop_threshold do
    case Process.get(:exlisp_jit_loop_threshold) do
      value when is_integer(value) and value > 0 ->
        value

      nil ->
        case Integer.parse(System.get_env("EXLISP_JIT_LOOP_THRESHOLD", "")) do
          {value, ""} when value > 0 -> value
          _ -> @default_loop_threshold
        end
    end
  end
end
