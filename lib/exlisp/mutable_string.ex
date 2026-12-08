defmodule ExLisp.MutableString do
  @moduledoc false

  @key :exlisp_mutable_strings

  def reset, do: Process.delete(@key)

  def resolve(value) when is_binary(value), do: resolve(value, Process.get(@key, []))
  def resolve(value), do: value

  def replace(original, replacement) when is_binary(original) and is_binary(replacement) do
    Process.put(@key, [{original, replacement} | Process.get(@key, [])])
    replacement
  end

  defp resolve(value, entries) do
    case Enum.find(entries, fn {original, _replacement} ->
           :erts_debug.same(original, value)
         end) do
      {_original, replacement} ->
        resolve(replacement, Enum.reject(entries, &(&1 == {value, replacement})))

      nil ->
        value
    end
  end
end
