defmodule ExLisp.Runtime do
  @moduledoc false

  def unwrap_mv_primary([:_values_, [first | _]]), do: first
  def unwrap_mv_primary([:_values_, []]), do: nil
  def unwrap_mv_primary([:_values_ | _]), do: nil
  def unwrap_mv_primary(other), do: other

  def normalize_raw_args(nil), do: []
  def normalize_raw_args([]), do: []
  def normalize_raw_args([head | tail]), do: [head | normalize_raw_args(tail)]
  def normalize_raw_args(_other), do: []

  def invoke_fn(fn_val, [arg]) when is_function(fn_val, 1) do
    fn_val.(unwrap_mv_primary(arg))
  end

  def invoke_fn(fn_val, [a, b]) when is_function(fn_val, 2) do
    fn_val.(unwrap_mv_primary(a), unwrap_mv_primary(b))
  end

  def invoke_fn(fn_val, [a, b, c]) when is_function(fn_val, 3) do
    fn_val.(unwrap_mv_primary(a), unwrap_mv_primary(b), unwrap_mv_primary(c))
  end

  def invoke_fn(%ExLisp.Closure{fun: fun, package: package}, args) do
    norm_args = args |> normalize_raw_args() |> Enum.map(&unwrap_mv_primary/1)

    if package && ExLisp.Package.current_package() != package do
      previous_package = ExLisp.Package.current_package()
      previous_cache = Process.get(:exlisp_current_package, :undefined)
      target_package = ExLisp.Package.find_package!(package)

      try do
        ExLisp.Env.with_special_bindings([{:"*package*", target_package}], fn ->
          Process.put(:exlisp_current_package, target_package.name)
          fun.(norm_args)
        end)
      after
        case previous_cache do
          :undefined -> Process.delete(:exlisp_current_package)
          value -> Process.put(:exlisp_current_package, value)
        end

        unless ExLisp.Package.find_package(previous_package) do
          ExLisp.Package.set_current_package(target_package)
        end
      end
    else
      fun.(norm_args)
    end
  end

  def invoke_fn(fn_val, args) when is_function(fn_val) do
    norm_args = args |> normalize_raw_args() |> Enum.map(&unwrap_mv_primary/1)

    if is_function(fn_val, length(norm_args)) do
      Kernel.apply(fn_val, norm_args)
    else
      ExLisp.Condition.error(
        :program_error,
        format_control:
          "Invalid arity for function #{inspect(fn_val)} with #{length(norm_args)} arguments"
      )
    end
  end

  def invoke_fn(sym, args) when is_atom(sym) and sym not in [nil, nil] do
    down_sym = sym |> Atom.to_string() |> String.downcase() |> String.to_atom()
    norm_args = normalize_raw_args(args)

    case BuiltinFunction.canonical_name(down_sym) do
      {:ok, canonical} ->
        ExLisp.Builtins.dispatch_builtin(canonical, norm_args)

      :error ->
        mapped_args = Enum.map(norm_args, &unwrap_mv_primary/1)

        cond do
          function_exported?(ExLisp.Builtins, down_sym, length(mapped_args)) ->
            Kernel.apply(ExLisp.Builtins, down_sym, mapped_args)

          ExLisp.Env.has_fun?(down_sym) ->
            ExLisp.Env.call_fun(down_sym, mapped_args)

          macro_callsite = Process.get(:exlisp_macro_callsite_package) ->
            callsite_name =
              macro_callsite
              |> to_string()
              |> String.downcase()
              |> String.replace("_", "-")

            qualified_name = :"#{callsite_name}.#{down_sym}"

            if ExLisp.Env.has_fun?(qualified_name) do
              ExLisp.Env.call_fun(qualified_name, mapped_args)
            else
              ExLisp.Condition.error(
                :undefined_function,
                name: sym,
                format_control: "Undefined function: #{inspect(sym)}"
              )
            end

          true ->
            ExLisp.Condition.error(
              :undefined_function,
              name: sym,
              format_control: "Undefined function: #{inspect(sym)}"
            )
        end
    end
  end

  def invoke_fn(other, _args) do
    raise RuntimeError, "Invalid function: #{inspect(other)}"
  end

  def funcall(fn_val, args) when is_list(args), do: invoke_fn(fn_val, args)
  def funcall(fn_val, a), do: invoke_fn(fn_val, [a])
  def funcall(fn_val, a, b), do: invoke_fn(fn_val, [a, b])
  def funcall(fn_val, a, b, c), do: invoke_fn(fn_val, [a, b, c])

  def apply(fn_val, args) when is_list(args) do
    flat_args =
      case args do
        [] ->
          []

        _ ->
          [last | rev_leading] = Enum.reverse(args)
          leading = Enum.reverse(rev_leading)

          trailing =
            cond do
              last in [nil, []] ->
                []

              is_list(last) ->
                unless proper_list?(last) do
                  ExLisp.Condition.error(:type_error, datum: last, expected_type: :list)
                end

                last

              true ->
                ExLisp.Condition.error(:type_error, datum: last, expected_type: :list)
            end

          leading ++ trailing
      end

    invoke_fn(fn_val, flat_args)
  end

  defp proper_list?([]), do: true
  defp proper_list?([_ | nil]), do: true
  defp proper_list?([_ | tail]), do: proper_list?(tail)
  defp proper_list?(_), do: false
end
