defmodule ExLisp.Reader do
  @moduledoc """
  Module to split Lisp source code into top-level S-expressions (per expression).
  """

  @incomplete_prefixes MapSet.new(["'", "#'", "`", ",", ",@", "#.", "#+", "#-"])
  @shared_objects_key :exlisp_shared_reader_objects

  @doc """
  Splits a Lisp string containing multiple expressions into a list of expression strings.
  """
  def split_expressions(input) do
    chars = String.to_charlist(input)
    scan(chars, [], false, false, 0, [], [])
  end

  @doc """
  Reads objects up to the specified terminating character.
  """
  def read_delimited_list(char, stream \\ nil, recursive_p \\ nil) do
    delimiter = normalize_delimiter(char)
    resolved = stream

    do_read_delimited(resolved, delimiter, recursive_p, [])
  end

  @doc """
  Reads one expression without consuming trailing whitespace.
  """
  def read_preserving_whitespace(
        stream \\ nil,
        eof_error_p \\ :t,
        eof_value \\ nil,
        _recursive_p \\ nil
      ) do
    Process.put(:exlisp_preserve_whitespace, true)

    try do
      ExLisp.Builtins.read([stream, eof_error_p, eof_value])
    after
      Process.delete(:exlisp_preserve_whitespace)
    end
  end

  @doc false
  def shared_object(id, value) do
    objects = Process.get(@shared_objects_key, %{})

    case Map.fetch(objects, id) do
      {:ok, existing} ->
        existing

      :error ->
        Process.put(@shared_objects_key, Map.put(objects, id, value))
        value
    end
  end

  defp do_read_delimited(stream, delimiter, recursive_p, acc) do
    case ExLisp.Stream.peek_char(nil, stream, nil, :eof, recursive_p) do
      %ExLisp.Character{code: ^delimiter} ->
        ExLisp.Stream.read_char(stream, nil, nil, recursive_p)
        Enum.reverse(acc)

      ^delimiter ->
        ExLisp.Stream.read_char(stream, nil, nil, recursive_p)
        Enum.reverse(acc)

      %ExLisp.Character{code: whitespace} when whitespace in [?\s, ?\t, ?\n, ?\r] ->
        ExLisp.Stream.read_char(stream, nil, nil, recursive_p)
        do_read_delimited(stream, delimiter, recursive_p, acc)

      whitespace when whitespace in [?\s, ?\t, ?\n, ?\r] ->
        ExLisp.Stream.read_char(stream, nil, nil, recursive_p)
        do_read_delimited(stream, delimiter, recursive_p, acc)

      :eof ->
        raise RuntimeError, "Unterminated delimited read"

      _ ->
        value = ExLisp.Builtins.read([stream, nil, :eof])
        do_read_delimited(stream, delimiter, recursive_p, [value | acc])
    end
  end

  defp normalize_delimiter(%ExLisp.Character{code: code}), do: code
  defp normalize_delimiter(code) when is_integer(code), do: code
  defp normalize_delimiter(<<code::utf8>>), do: code

  defp scan([], _stack, _in_str, _in_cmt, _block_cmt_depth, current, acc) do
    chunk = current |> Enum.reverse() |> List.to_string() |> String.trim()
    if chunk != "", do: Enum.reverse([chunk | acc]), else: Enum.reverse(acc)
  end

  defp scan([?#, ?\\, char | rest], stack, false, false, 0, current, acc) do
    scan(rest, stack, false, false, 0, [char, ?\\, ?# | current], acc)
  end

  defp scan([?\\, char | rest], stack, false, false, 0, current, acc) do
    scan(rest, stack, false, false, 0, [char, ?\\ | current], acc)
  end

  # Block comment handling (supports nested #| ... |#)
  defp scan([?#, ?| | rest], stack, false, false, block_cmt_depth, current, acc) do
    scan(rest, stack, false, false, block_cmt_depth + 1, current, acc)
  end

  defp scan([?|, ?# | rest], stack, false, false, 1, current, acc) do
    scan(rest, stack, false, false, 0, current, acc)
  end

  defp scan([?|, ?# | rest], stack, false, false, block_cmt_depth, current, acc)
       when block_cmt_depth > 1 do
    scan(rest, stack, false, false, block_cmt_depth - 1, current, acc)
  end

  defp scan([_c | rest], stack, false, false, block_cmt_depth, current, acc)
       when block_cmt_depth > 0 do
    scan(rest, stack, false, false, block_cmt_depth, current, acc)
  end

  # End comment on newline
  defp scan([?\n | rest], [], false, true, 0, current, acc) do
    chunk = current |> Enum.reverse() |> List.to_string() |> String.trim()

    if incomplete_prefix?(chunk) do
      next_current =
        case current do
          [ws | _] when ws in [?\s, ?\t, ?\n, ?\r] -> current
          _ -> [?\s | current]
        end

      scan(rest, [], false, false, 0, next_current, acc)
    else
      scan(rest, [], false, false, 0, [], acc)
    end
  end

  defp scan([?\n | rest], stack, false, true, 0, current, acc) do
    scan(rest, stack, false, false, 0, [?\n | current], acc)
  end

  # Skip chars inside comment
  defp scan([c | rest], stack, false, true, 0, current, acc) do
    chunk = current |> Enum.reverse() |> List.to_string() |> String.trim()

    if stack == [] and incomplete_prefix?(chunk) do
      scan(rest, stack, false, true, 0, current, acc)
    else
      scan(rest, stack, false, true, 0, [c | current], acc)
    end
  end

  # String escape
  defp scan([?\\, c | rest], stack, true, false, 0, current, acc) do
    scan(rest, stack, true, false, 0, [c, ?\\ | current], acc)
  end

  # End string
  defp scan([?\" | rest], stack, true, false, 0, current, acc) do
    scan(rest, stack, false, false, 0, [?\" | current], acc)
  end

  # Chars inside string
  defp scan([c | rest], stack, true, false, 0, current, acc) do
    scan(rest, stack, true, false, 0, [c | current], acc)
  end

  # Start comment
  defp scan([?; | rest], [], false, false, 0, current, acc) do
    chunk = current |> Enum.reverse() |> List.to_string() |> String.trim()

    cond do
      chunk == "" ->
        scan(rest, [], false, true, 0, [], acc)

      incomplete_prefix?(chunk) ->
        scan(rest, [], false, true, 0, current, acc)

      true ->
        scan(rest, [], false, true, 0, [], [chunk | acc])
    end
  end

  defp scan([?; | rest], stack, false, false, 0, current, acc) do
    scan(rest, stack, false, true, 0, [?; | current], acc)
  end

  # Start string
  defp scan([?\" | rest], stack, false, false, 0, current, acc) do
    scan(rest, stack, true, false, 0, [?\" | current], acc)
  end

  # Opening delimiter
  defp scan([open | rest], stack, false, false, 0, current, acc) when open in [?(, ?[, ?{] do
    close =
      case open do
        ?( -> ?)
        ?[ -> ?]
        ?{ -> ?}
      end

    scan(rest, [close | stack], false, false, 0, [open | current], acc)
  end

  # Closing delimiter
  defp scan([close | rest], [expected | stack], false, false, 0, current, acc)
       when close == expected do
    new_current = [close | current]

    if stack == [] do
      chunk = new_current |> Enum.reverse() |> List.to_string() |> String.trim()

      if incomplete_prefix?(chunk) do
        scan(rest, [], false, false, 0, new_current, acc)
      else
        scan(rest, [], false, false, 0, [], [chunk | acc])
      end
    else
      scan(rest, stack, false, false, 0, new_current, acc)
    end
  end

  # Delimit whitespace when stack is empty
  defp scan([ws | rest], [], false, false, 0, current, acc) when ws in [?\s, ?\t, ?\n, ?\r] do
    chunk = current |> Enum.reverse() |> List.to_string() |> String.trim()

    cond do
      chunk == "" ->
        scan(rest, [], false, false, 0, [], acc)

      incomplete_prefix?(chunk) ->
        scan(rest, [], false, false, 0, [ws | current], acc)

      true ->
        scan(rest, [], false, false, 0, [], [chunk | acc])
    end
  end

  # Normal char
  defp scan([c | rest], stack, false, false, 0, current, acc) do
    scan(rest, stack, false, false, 0, [c | current], acc)
  end

  defp incomplete_prefix?(str) do
    cond do
      MapSet.member?(@incomplete_prefixes, str) ->
        true

      String.starts_with?(str, "#+") or String.starts_with?(str, "#-") ->
        str
        |> String.slice(2..-1//1)
        |> split_expressions()
        |> length()
        |> Kernel.<(2)

      Regex.match?(~r/^#\d+=$/, str) ->
        true

      true ->
        false
    end
  end
end
