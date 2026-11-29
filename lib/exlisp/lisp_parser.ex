defmodule ExLisp.LispParser do
  @escaped_marker 0xE000
  @reader_labels_key :exlisp_reader_labels

  @moduledoc """
  Custom S-expression parser for ExLisp.
  Performs lexical analysis and parsing (S-expression generation) of Lisp
  without external dependencies or regular expressions.
  """

  @doc """
  Parses a Lisp code string and returns an AST.
  Returns `{:ok, ast}` on success, or `{:error, reason}` on failure.
  """
  def parse(input) when is_binary(input) do
    trimmed = String.trim(input)

    if trimmed == "" do
      {:ok, {:lit, nil}}
    else
      case tokenize(trimmed) do
        {:ok, []} ->
          {:ok, {:lit, nil}}

        {:ok, tokens} ->
          with_reader_labels(fn -> parse_tokens(tokens) end)

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Parses a Lisp code string and returns an AST. Raises an exception on failure.
  """
  def parse!(input) when is_binary(input) do
    case parse(input) do
      {:ok, ast} ->
        ast

      {:error, reason} ->
        raise SyntaxError, description: reason, file: "nofile", line: 1
    end
  end

  @doc """
  Parses a Lisp code string containing multiple expressions and returns an AST list.
  Returns `{:ok, [ast, ...]}` on success, or `{:error, reason}` on failure.
  """
  def parse_multiple(input) when is_binary(input) do
    trimmed = String.trim(input)

    if trimmed == "" do
      {:ok, []}
    else
      case tokenize(trimmed) do
        {:ok, []} ->
          {:ok, []}

        {:ok, tokens} ->
          with_reader_labels(fn -> parse_all_top_level(tokens, []) end)

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Parses a Lisp code string containing multiple expressions and returns an AST list. Raises an exception on failure.
  """
  def parse_multiple!(input) when is_binary(input) do
    case parse_multiple(input) do
      {:ok, asts} ->
        asts

      {:error, reason} ->
        raise SyntaxError, description: reason, file: "nofile", line: 1
    end
  end

  # =========================================================================
  # Lexical Analysis (Tokenizer)
  # =========================================================================

  @doc """
  Tokenizes a Lisp code string into a token list.
  """
  def tokenize(input) when is_binary(input) do
    tokenize_chars(String.to_charlist(input), 1, [])
  end

  defp tokenize_chars([], _line, acc) do
    {:ok, Enum.reverse(acc)}
  end

  # Newline
  defp tokenize_chars([?\n | rest], line, acc) do
    tokenize_chars(rest, line + 1, acc)
  end

  # Whitespace characters
  defp tokenize_chars([c | rest], line, acc) when c in [?\s, ?\t, ?\r, ?\f] do
    tokenize_chars(rest, line, acc)
  end

  # Comment (skip from ; to end of line)
  defp tokenize_chars([?; | rest], line, acc) do
    skip_comment(rest, line, acc)
  end

  # String literal
  defp tokenize_chars([?\" | rest], line, acc) do
    read_string(rest, line, [], acc)
  end

  # Block comment (#| ... |# with nesting support)
  defp tokenize_chars([?#, ?| | rest], line, acc) do
    skip_block_comment(rest, line, 1, acc)
  end

  # Vector (#(...) -> {:vec_lparen, line})
  defp tokenize_chars([?#, ?( | rest], line, acc) do
    tokenize_chars(rest, line, [{:vec_lparen, line} | acc])
  end

  # Read-time eval (#.form)
  defp tokenize_chars([?#, ?. | rest], line, acc) do
    tokenize_chars(rest, line, [{:read_eval, line} | acc])
  end

  # Pathname literal (#P"..." / #p"...")
  defp tokenize_chars([?#, p, ?\" | rest], line, acc) when p in [?p, ?P] do
    read_pathname(rest, line, [], acc)
  end

  # Complex number literal (#c(...) / #C(...))
  defp tokenize_chars([?#, c, ?( | rest], line, acc) when c in [?c, ?C] do
    tokenize_chars(rest, line, [{:complex_lparen, line} | acc])
  end

  # Bit vector literal (#*0101...)
  defp tokenize_chars([?#, ?* | rest], line, acc) do
    {bit_chars, rem} = read_token_chars(rest, [])
    bit_str = List.to_string(bit_chars)

    bits =
      if bit_str == "" do
        []
      else
        String.graphemes(bit_str)
        |> Enum.map(fn
          "1" -> 1
          _ -> 0
        end)
      end

    tokenize_chars(rem, line, [{:bit_vector, line, bits} | acc])
  end

  # Reader conditionals (#+ / #-)
  defp tokenize_chars([?#, ?+ | rest], line, acc) do
    tokenize_chars(rest, line, [{:feature_plus, line} | acc])
  end

  defp tokenize_chars([?#, ?- | rest], line, acc) do
    tokenize_chars(rest, line, [{:feature_minus, line} | acc])
  end

  # Uninterned symbols (#:name, #|...|)
  defp tokenize_chars([?#, ?:, ?| | rest], line, acc) do
    {sym_str, rem} = read_pipe_symbol_chars(rest, [])
    uninterned = :"#:UNINTERNED_#{rem(System.unique_integer([:positive]), 2000)}_|#{sym_str}|"
    tokenize_chars(rem, line, [{:symbol, line, uninterned} | acc])
  end

  defp tokenize_chars([?#, ?: | rest], line, acc) do
    {tok_chars, rem} = read_token_chars(rest, [])
    tok_str = List.to_string(tok_chars)
    normalized = normalize_symbol_name(tok_str)
    uninterned = :"#:UNINTERNED_#{rem(System.unique_integer([:positive]), 2000)}_#{normalized}"
    tokenize_chars(rem, line, [{:symbol, line, uninterned} | acc])
  end

  # Keyword pipe-escaped symbol (:|...|)
  defp tokenize_chars([?:, ?| | rest], line, acc) do
    {sym_str, rem} = read_pipe_symbol_chars(rest, [])

    atom =
      if sym_str == String.upcase(sym_str) do
        sym_str |> String.downcase() |> String.to_atom()
      else
        String.to_atom(":|#{sym_str}|")
      end

    ExLisp.Env.register_keyword(atom)
    tokenize_chars(rem, line, [{:keyword, line, atom} | acc])
  end

  # Pipe-escaped symbol (|...|)
  defp tokenize_chars([?| | rest], line, acc) do
    {sym_str, rem} = read_pipe_symbol_chars(rest, [])

    numeric_symbol? =
      case Integer.parse(sym_str) do
        {_value, ""} -> true
        _ -> false
      end

    sym_atom =
      if numeric_symbol? do
        String.to_atom("|#{sym_str}|")
      else
        if sym_str == String.upcase(sym_str) do
          sym_str |> String.downcase() |> String.replace("-", "_") |> String.to_atom()
        else
          String.to_atom("|#{sym_str}|")
        end
      end

    tokenize_chars(rem, line, [{:symbol, line, sym_atom} | acc])
  end

  # Function quote (#'form)
  defp tokenize_chars([?#, ?' | rest], line, acc) do
    tokenize_chars(rest, line, [{:func_quote, line} | acc])
  end

  # Character literal (#\...)
  defp tokenize_chars([?#, ?\\ | rest], line, acc) do
    read_char_literal(rest, line, acc)
  end

  # Radix notation (#b, #o, #x)
  defp tokenize_chars([?#, b | rest], line, acc) when b in [?b, ?B, ?o, ?O, ?x, ?X] do
    read_radix_number(rest, b, line, acc, 1)
  end

  # Signed radix notation (+#b, -#b, etc.)
  defp tokenize_chars([?+, ?#, b | rest], line, acc) when b in [?b, ?B, ?o, ?O, ?x, ?X] do
    read_radix_number(rest, b, line, acc, 1)
  end

  defp tokenize_chars([?-, ?#, b | rest], line, acc) when b in [?b, ?B, ?o, ?O, ?x, ?X] do
    read_radix_number(rest, b, line, acc, -1)
  end

  # Array literal (#A(...) / #a(...))
  defp tokenize_chars([?#, a | rest], line, acc) when a in [?a, ?A] do
    tokenize_chars(rest, line, [{:array_rank, line, nil} | acc])
  end

  # Number-prefixed dispatch macros (#nA, #nR, #n*)
  defp tokenize_chars([?#, d | rest], line, acc) when d >= ?0 and d <= ?9 do
    {num_digits, after_num} = read_digits([d | rest], [])
    n = List.to_string(num_digits) |> String.to_integer()

    case after_num do
      [?= | after_equals] ->
        tokenize_chars(after_equals, line, [{:label_define, line, n} | acc])

      [?# | after_hash] ->
        tokenize_chars(after_hash, line, [{:label_ref, line, n} | acc])

      [a | after_a] when a in [?a, ?A] ->
        tokenize_chars(after_a, line, [{:array_rank, line, n} | acc])

      [r | after_r] when r in [?r, ?R] ->
        read_explicit_radix_number(after_r, n, line, acc, 1)

      [?* | after_star] ->
        read_sized_bit_vector(after_star, n, line, acc)

      [?@ | after_array] ->
        case custom_dispatch_value(?@, n, after_array) do
          {:ok, value, remaining} ->
            tokenize_chars(remaining, line, [{:custom_dispatch, line, value} | acc])

          :error ->
            tokenize_chars(after_array, line, [{:sized_array_elements, line, n} | acc])
        end

      [sub_char | after_dispatch] ->
        case custom_dispatch_value(sub_char, n, after_dispatch) do
          {:ok, value, remaining} ->
            tokenize_chars(remaining, line, [{:custom_dispatch, line, value} | acc])

          :error ->
            {:error, "invalid dispatch macro ##{n} at line #{line}"}
        end

      _ ->
        {:error, "invalid dispatch macro ##{n} at line #{line}"}
    end
  end

  # Quote ('form)
  defp tokenize_chars([?' | rest], line, acc) do
    tokenize_chars(rest, line, [{:quote, line} | acc])
  end

  # Backquote (`form)
  defp tokenize_chars([?` | rest], line, acc) do
    tokenize_chars(rest, line, [{:backquote, line} | acc])
  end

  # Comma-at (,@form)
  defp tokenize_chars([?,, ?@ | rest], line, acc) do
    tokenize_chars(rest, line, [{:comma_at, line} | acc])
  end

  # Comma-dot (,.form)
  defp tokenize_chars([?,, ?. | rest], line, acc) do
    tokenize_chars(rest, line, [{:comma_at, line} | acc])
  end

  # Comma (,form)
  defp tokenize_chars([?, | rest], line, acc) do
    tokenize_chars(rest, line, [{:comma, line} | acc])
  end

  # Parentheses and brackets
  defp tokenize_chars([?( | rest], line, acc) do
    tokenize_chars(rest, line, [{:lparen, line} | acc])
  end

  defp tokenize_chars([?) | rest], line, acc) do
    tokenize_chars(rest, line, [{:rparen, line} | acc])
  end

  defp tokenize_chars([?[ | rest], line, acc) do
    tokenize_chars(rest, line, [{:lbracket, line} | acc])
  end

  defp tokenize_chars([?] | rest], line, acc) do
    tokenize_chars(rest, line, [{:rbracket, line} | acc])
  end

  defp tokenize_chars([?{ | rest], line, acc) do
    tokenize_chars(rest, line, [{:lbrace, line} | acc])
  end

  defp tokenize_chars([?} | rest], line, acc) do
    tokenize_chars(rest, line, [{:rbrace, line} | acc])
  end

  # Other tokens (numbers, symbols, identifiers, atoms)
  defp tokenize_chars(chars, line, acc) do
    {tok_chars, rest} = read_token_chars(chars, [])
    tok_str = List.to_string(tok_chars)
    token = parse_token_string(tok_str, line)
    tokenize_chars(rest, line, [token | acc])
  end

  # Skip comment
  defp skip_comment([], _line, acc) do
    {:ok, Enum.reverse(acc)}
  end

  defp skip_comment([?\n | rest], line, acc) do
    tokenize_chars(rest, line + 1, acc)
  end

  defp skip_comment([_ | rest], line, acc) do
    skip_comment(rest, line, acc)
  end

  # Skip block comment (#| ... |# with nesting support)
  defp skip_block_comment([], line, _depth, _acc) do
    {:error, "unclosed block comment #| starting before line #{line}"}
  end

  defp skip_block_comment([?#, ?| | rest], line, depth, acc) do
    skip_block_comment(rest, line, depth + 1, acc)
  end

  defp skip_block_comment([?|, ?# | rest], line, 1, acc) do
    tokenize_chars(rest, line, acc)
  end

  defp skip_block_comment([?|, ?# | rest], line, depth, acc) when depth > 1 do
    skip_block_comment(rest, line, depth - 1, acc)
  end

  defp skip_block_comment([?\n | rest], line, depth, acc) do
    skip_block_comment(rest, line + 1, depth, acc)
  end

  defp skip_block_comment([_ | rest], line, depth, acc) do
    skip_block_comment(rest, line, depth, acc)
  end

  # Read string
  defp read_string([], line, _curr, _acc) do
    {:error, "unclosed string literal at line #{line}"}
  end

  defp read_string([?\\, ?\" | rest], line, curr, acc) do
    read_string(rest, line, [?\" | curr], acc)
  end

  defp read_string([?\\, ?\\ | rest], line, curr, acc) do
    read_string(rest, line, [?\\ | curr], acc)
  end

  defp read_string([?\\, ?n | rest], line, curr, acc) do
    read_string(rest, line, [?\n | curr], acc)
  end

  defp read_string([?\\, ?t | rest], line, curr, acc) do
    read_string(rest, line, [?\t | curr], acc)
  end

  defp read_string([?\\, ?r | rest], line, curr, acc) do
    read_string(rest, line, [?\r | curr], acc)
  end

  defp read_string([?\\, c | rest], line, curr, acc) do
    read_string(rest, line, [c | curr], acc)
  end

  defp read_string([?\" | rest], line, curr, acc) do
    str_val = curr |> Enum.reverse() |> List.to_string()
    tokenize_chars(rest, line, [{:string, line, str_val} | acc])
  end

  defp read_string([?\n | rest], line, curr, acc) do
    read_string(rest, line + 1, [?\n | curr], acc)
  end

  defp read_string([c | rest], line, curr, acc) do
    read_string(rest, line, [c | curr], acc)
  end

  defp read_pathname([], line, _curr, _acc), do: {:error, "unclosed pathname at line #{line}"}

  defp read_pathname([?\\, ?\" | rest], line, curr, acc),
    do: read_pathname(rest, line, [?\" | curr], acc)

  defp read_pathname([?\\, c | rest], line, curr, acc),
    do: read_pathname(rest, line, [c | curr], acc)

  defp read_pathname([?\" | rest], line, curr, acc) do
    value = curr |> Enum.reverse() |> List.to_string()
    tokenize_chars(rest, line, [{:pathname, line, value} | acc])
  end

  defp read_pathname([c | rest], line, curr, acc),
    do: read_pathname(rest, line, [c | curr], acc)

  # Read character literal (#\...)
  defp read_char_literal([], line, _acc) do
    {:error, "unexpected EOF after #\\ at line #{line}"}
  end

  defp read_char_literal([c | rest], line, acc)
       when c in [?(, ?), ?[, ?], ?{, ?}, ?\", ?;, ?\s, ?\t, ?\n, ?\r, ?\f, ?', ?`, ?,] do
    tokenize_chars(rest, line, [{:char, line, c} | acc])
  end

  defp read_char_literal([?\\ | rest], line, acc) do
    tokenize_chars(rest, line, [{:char, line, ?\\} | acc])
  end

  defp read_char_literal(chars, line, acc) do
    {name_chars, rest} = read_token_chars(chars, [])
    name = List.to_string(name_chars)

    case ExLisp.Character.name_to_code(name) do
      code when is_integer(code) ->
        tokenize_chars(rest, line, [{:char, line, code} | acc])

      nil ->
        if String.length(name) == 1 do
          <<c::utf8>> = name
          tokenize_chars(rest, line, [{:char, line, c} | acc])
        else
          {:error, "unknown character literal #\\#{name} at line #{line}"}
        end
    end
  end

  defp read_digits([d | rest], acc) when d >= ?0 and d <= ?9 do
    read_digits(rest, [d | acc])
  end

  defp read_digits(rest, acc), do: {Enum.reverse(acc), rest}

  defp read_explicit_radix_number(chars, radix, line, acc, sign) do
    if radix < 2 or radix > 36 do
      {:error, "illegal radix ##{radix}r at line #{line}"}
    else
      {digits_chars, rest} = read_token_chars(chars, [])
      digits = List.to_string(digits_chars)

      case Integer.parse(digits, radix) do
        {val, ""} ->
          tokenize_chars(rest, line, [{:int, line, val * sign} | acc])

        _ ->
          {:error, "invalid radix integer ##{radix}r#{digits} at line #{line}"}
      end
    end
  end

  defp read_sized_bit_vector(chars, size, line, acc) do
    {bit_chars, rem} = read_token_chars(chars, [])
    bit_str = List.to_string(bit_chars)

    parsed_bits =
      if bit_str == "" do
        []
      else
        String.graphemes(bit_str)
        |> Enum.map(fn
          "1" -> 1
          _ -> 0
        end)
      end

    padded_bits =
      cond do
        size == 0 ->
          []

        length(parsed_bits) == 0 ->
          List.duplicate(0, size)

        length(parsed_bits) >= size ->
          Enum.take(parsed_bits, size)

        true ->
          last_bit = List.last(parsed_bits)
          pad_count = size - length(parsed_bits)
          parsed_bits ++ List.duplicate(last_bit, pad_count)
      end

    tokenize_chars(rem, line, [{:bit_vector, line, padded_bits} | acc])
  end

  # Read radix number (#b, #o, #x)
  defp read_radix_number(chars, radix_char, line, acc, sign) do
    radix =
      case radix_char do
        b when b in [?b, ?B] -> 2
        o when o in [?o, ?O] -> 8
        x when x in [?x, ?X] -> 16
      end

    {digits_chars, rest} = read_token_chars(chars, [])
    digits = List.to_string(digits_chars)

    case Integer.parse(digits, radix) do
      {val, ""} ->
        tokenize_chars(rest, line, [{:int, line, val * sign} | acc])

      _ ->
        {:error, "invalid radix integer ##{<<radix_char>>}#{digits} at line #{line}"}
    end
  end

  defp read_token_chars([], acc), do: {Enum.reverse(acc), []}

  defp read_token_chars([?\\, c | rest], acc) do
    read_token_chars(rest, [c, @escaped_marker | acc])
  end

  defp read_token_chars([c | _] = chars, acc)
       when c in [?\s, ?\t, ?\n, ?\r, ?\f, ?(, ?), ?[, ?], ?{, ?}, ?\", ?;, ?`, ?,] do
    {Enum.reverse(acc), chars}
  end

  defp read_token_chars([c | rest], acc), do: read_token_chars(rest, [c | acc])

  defp read_pipe_symbol_chars([], acc), do: {acc |> Enum.reverse() |> List.to_string(), []}
  defp read_pipe_symbol_chars([?\\, c | rest], acc), do: read_pipe_symbol_chars(rest, [c | acc])

  defp read_pipe_symbol_chars([?| | rest], acc),
    do: {acc |> Enum.reverse() |> List.to_string(), rest}

  defp read_pipe_symbol_chars([c | rest], acc), do: read_pipe_symbol_chars(rest, [c | acc])

  # Parse token string (number, keyword, identifier, symbol)
  defp parse_token_string(str, line) do
    case parse_number(str, line) do
      {:ok, num_tok} ->
        num_tok

      :not_number ->
        parse_symbol_or_keyword(str, line)
    end
  end

  # Parse number
  defp parse_number(str, line) do
    # Standalone punctuation is not a number
    if str in ["+", "-", ".", "..", "..."] do
      :not_number
    else
      case parse_ratio(str, line) do
        {:ok, ratio_tok} ->
          {:ok, ratio_tok}

        :not_ratio ->
          case Integer.parse(str) do
            {int_val, ""} ->
              {:ok, {:int, line, int_val}}

            _ ->
              case Float.parse(str) do
                {float_val, ""} ->
                  {:ok, {:float, line, float_val}}

                _ ->
                  case normalize_exponent_number(str) do
                    {:ok, norm_str} ->
                      case Float.parse(norm_str) do
                        {float_val, ""} ->
                          {:ok, {:float, line, float_val}}

                        _ ->
                          :not_number
                      end

                    :error ->
                      :not_number
                  end
              end
          end
      end
    end
  end

  defp normalize_exponent_number(str) do
    Enum.find_value(["d", "D", "s", "S", "f", "F", "l", "L"], :error, fn marker ->
      case :binary.match(str, marker) do
        {index, 1} when index > 0 ->
          mantissa = :binary.part(str, 0, index)
          exponent = :binary.part(str, index + 1, byte_size(str) - index - 1)

          normalized_mantissa =
            if String.ends_with?(mantissa, "."), do: mantissa <> "0", else: mantissa

          mantissa_number? =
            case Float.parse(normalized_mantissa) do
              {_, ""} -> true
              _ -> match?({_, ""}, Integer.parse(normalized_mantissa))
            end

          exponent_number? =
            case Integer.parse(exponent) do
              {_, ""} -> true
              _ -> false
            end

          if mantissa_number? and exponent_number? do
            normalized = normalized_mantissa <> "e" <> exponent

            {:ok,
             if(String.contains?(normalized, ".e"),
               do: String.replace(normalized, ".e", ".0e"),
               else: normalized
             )}
          end

        _ ->
          nil
      end
    end)
  end

  defp parse_ratio(str, line) do
    if :binary.match(str, "/") != :nomatch do
      case String.split(str, "/") do
        [num_str, den_str] when num_str != "" and den_str != "" ->
          with {num, ""} <- parse_signed_int(num_str),
               {den, ""} <- Integer.parse(den_str),
               true <-
                 den > 0 and not String.starts_with?(den_str, "+") and
                   not String.starts_with?(den_str, "-") do
            case ExLisp.Ratio.new(num, den) do
              %ExLisp.Ratio{} = ratio ->
                {:ok, {:ratio, line, ratio}}

              int_val when is_integer(int_val) ->
                {:ok, {:int, line, int_val}}
            end
          else
            _ -> :not_ratio
          end

        _ ->
          :not_ratio
      end
    else
      :not_ratio
    end
  end

  defp parse_signed_int("+" <> rest), do: Integer.parse(rest)
  defp parse_signed_int(str), do: Integer.parse(str)

  # Parse keyword / identifier / symbol
  defp parse_symbol_or_keyword(str, line) do
    if Process.get(:exlisp_reader_mode, false) and
         ExLisp.Readtable.readtable_case() != :upcase do
      parse_preserved_symbol_or_keyword(str, line)
    else
      case str do
        "nil" ->
          {nil, line}

        "NIL" ->
          {nil, line}

        "t" ->
          {:t, line}

        "T" ->
          {:t, line}

        _ ->
          cond do
            # 1. nil / NIL / n.i.l
            String.downcase(str) in ["nil", "n.i.l"] ->
              {nil, line}

            # 2. t / T
            String.downcase(str) == "t" ->
              {:t, line}

            # 3. Module function remote call (e.g., :math:sqrt, :io:read, math:sqrt, IO.puts, String.upcase)
            is_remote_call?(str) ->
              parts = split_remote_parts(str)
              {:id, line, parts}

            # 4. Single keyword (e.g., :foo, :bar, :my-key, :nil, :t)
            String.starts_with?(str, ":") ->
              keyword_name = String.slice(str, 1..-1//1) |> normalize_symbol_name()

              atom =
                case keyword_name do
                  "nil" -> :":nil"
                  "t" -> :":t"
                  _ -> String.to_atom(keyword_name)
                end

              ExLisp.Env.register_keyword(atom)
              {:keyword, line, atom}

            # 5. Regular symbol
            true ->
              normalized =
                if Process.get(:exlisp_reader_mode, false),
                  do: normalize_reader_symbol_name(str),
                  else: normalize_symbol_name(str)

              {:symbol, line, normalized}
          end
      end
    end
  end

  defp parse_preserved_symbol_or_keyword(str, line) do
    cond do
      is_remote_call?(str) ->
        {:id, line, split_remote_parts(str)}

      String.starts_with?(str, ":") ->
        keyword_name = String.slice(str, 1..-1//1)
        atom = String.to_atom(keyword_name)
        ExLisp.Env.register_keyword(atom)
        {:keyword, line, atom}

      true ->
        {:symbol, line, normalize_reader_symbol_name(str)}
    end
  end

  defp normalize_reader_symbol_name(str) do
    case ExLisp.Readtable.readtable_case() do
      :preserve -> normalize_escaped_case(str, & &1)
      :downcase -> normalize_escaped_case(str, &String.downcase/1)
      :invert -> normalize_escaped_case(str, &ExLisp.Readtable.invert_case/1)
      _ -> normalize_escaped_case(str, &String.upcase/1)
    end
  end

  defp normalize_escaped_case(str, transform) do
    normalize_escaped_chunks(String.to_charlist(str), [], [], transform)
  end

  defp normalize_escaped_chunks([], current, output, transform) do
    transformed = transform.(List.to_string(current)) |> String.to_charlist()
    List.to_string(output ++ transformed)
  end

  defp normalize_escaped_chunks([@escaped_marker, char | rest], current, output, transform) do
    transformed = transform.(List.to_string(current)) |> String.to_charlist()
    normalize_escaped_chunks(rest, [], output ++ transformed ++ [char], transform)
  end

  defp normalize_escaped_chunks([char | rest], current, output, transform) do
    normalize_escaped_chunks(rest, current ++ [char], output, transform)
  end

  defp is_remote_call?(str) do
    if :binary.match(str, [":", "."]) == :nomatch or str in [":", "."] do
      false
    else
      cond do
        String.starts_with?(str, ":") ->
          cleaned = String.slice(str, 1..-1//1)

          cond do
            String.contains?(cleaned, ":") ->
              true

            String.contains?(cleaned, ".") ->
              [mod_str | _] = String.split(cleaned, ".")
              is_beam_module?(mod_str)

            true ->
              false
          end

        String.contains?(str, ":") or String.contains?(str, ".") ->
          true

        true ->
          false
      end
    end
  end

  defp is_beam_module?(mod_str) do
    mod_atom =
      try do
        String.to_existing_atom(String.downcase(mod_str))
      rescue
        _ -> nil
      end

    if mod_atom != nil and
         (:code.is_loaded(mod_atom) != false or :code.which(mod_atom) != :non_existing) do
      true
    else
      false
    end
  end

  defp split_remote_parts(str) do
    cleaned = if String.starts_with?(str, ":"), do: String.slice(str, 1..-1//1), else: str

    cleaned
    |> String.split([":", "."])
    |> Enum.reject(&(&1 == ""))
  end

  # Symbol operators and special symbols (not undergoing hyphen conversion)
  @preserved_symbols MapSet.new([
                       "+",
                       "-",
                       "*",
                       "/",
                       "1+",
                       "1-",
                       "=",
                       "/=",
                       "<",
                       "<=",
                       ">",
                       ">=",
                       "**",
                       "***",
                       "++",
                       "+++",
                       "string=",
                       "string/=",
                       "string<",
                       "string<=",
                       "string>",
                       "string>=",
                       "char=",
                       "char/=",
                       "char<",
                       "char<=",
                       "char>",
                       "char>=",
                       "list*",
                       "let*"
                     ])

  @doc """
  Normalizes a symbol string to ExLisp's standard symbol representation.
  Converts to lower case and replaces hyphens `-` with underscores `_` for general symbols.
  """
  def normalize_symbol_name(str) do
    if String.contains?(str, <<@escaped_marker::utf8>>) do
      normalize_escaped_case(str, &String.upcase/1)
    else
      down = String.downcase(str)

      cond do
        MapSet.member?(@preserved_symbols, down) ->
          down

        byte_size(down) > 2 and String.starts_with?(down, "+") and
            String.ends_with?(down, "+") ->
          inner = binary_part(down, 1, byte_size(down) - 2)
          "+#{String.replace(inner, "-", "_")}+"

        byte_size(down) > 2 and String.starts_with?(down, "*") and
            String.ends_with?(down, "*") ->
          inner = binary_part(down, 1, byte_size(down) - 2)
          "*#{String.replace(inner, "-", "_")}*"

        not String.contains?(down, "-") ->
          down

        true ->
          String.replace(down, "-", "_")
      end
    end
  end

  # =========================================================================
  # Syntax Analysis (S-expression Parser)
  # =========================================================================

  defp parse_tokens(tokens) do
    case parse_all_top_level(tokens, []) do
      {:ok, []} ->
        {:ok, {:lit, nil}}

      {:ok, [single_expr]} ->
        {:ok, single_expr}

      {:ok, exprs} when is_list(exprs) and exprs != [] ->
        # When multiple expressions are written at top-level (unparenthesized function calls, etc.)
        # Group them into a list expression {:list, 1, exprs}
        {:ok, {:list, 1, exprs}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_all_top_level([], acc), do: {:ok, Enum.reverse(acc)}

  defp parse_all_top_level([{:feature_plus, _line} | rest], acc) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if feature_matches?(feature_expr) do
          parse_all_top_level(rem1, acc)
        else
          case skip_next_expr(rem1) do
            {:ok, rem2} -> parse_all_top_level(rem2, acc)
            err -> err
          end
        end

      err ->
        err
    end
  end

  defp parse_all_top_level([{:feature_minus, _line} | rest], acc) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if not feature_matches?(feature_expr) do
          parse_all_top_level(rem1, acc)
        else
          case skip_next_expr(rem1) do
            {:ok, rem2} -> parse_all_top_level(rem2, acc)
            err -> err
          end
        end

      err ->
        err
    end
  end

  defp parse_all_top_level(tokens, acc) do
    case parse_expr(tokens) do
      {:ok, expr, rest} ->
        parse_all_top_level(rest, [expr | acc])

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_expr([{:int, _line, val} | rest]), do: {:ok, {:lit, val}, rest}
  defp parse_expr([{:float, _line, val} | rest]), do: {:ok, {:lit, val}, rest}
  defp parse_expr([{:ratio, _line, val} | rest]), do: {:ok, {:lit, val}, rest}
  defp parse_expr([{:string, _line, val} | rest]), do: {:ok, {:lit, val}, rest}

  defp parse_expr([{:pathname, _line, val} | rest]),
    do: {:ok, {:lit, ExLisp.Pathname.pathname(val)}, rest}

  defp parse_expr([{:char, _line, val} | rest]) do
    char_val = if match?(%ExLisp.Character{}, val), do: val, else: ExLisp.Character.new(val)
    {:ok, {:lit, char_val}, rest}
  end

  defp parse_expr([{:keyword, line, nil} | rest]), do: {:ok, {:keyword, line, nil}, rest}
  defp parse_expr([{:keyword, _line, val} | rest]), do: {:ok, {:lit, val}, rest}
  defp parse_expr([{nil, _line} | rest]), do: {:ok, {:lit, nil}, rest}
  defp parse_expr([{:t, _line} | rest]), do: {:ok, {:lit, :t}, rest}
  defp parse_expr([{:id, line, parts} | rest]), do: {:ok, {:id, line, parts}, rest}
  defp parse_expr([{:symbol, line, name} | rest]), do: {:ok, {:id, line, [name]}, rest}

  defp parse_expr([{:bit_vector, line, bits} | rest]) do
    elem_nodes = Enum.map(bits, fn b -> {:lit, b} end)

    ast =
      {:list, line,
       [
         {:id, line, ["make_array"]},
         {:lit, length(bits)},
         {:keyword, line, :element_type},
         {:list, line, [{:id, line, ["quote"]}, {:id, line, ["bit"]}]},
         {:keyword, line, :initial_contents},
         {:list, line, [{:id, line, ["quote"]}, {:list, line, elem_nodes}]}
       ]}

    {:ok, {:reader_macro, line, ast}, rest}
  end

  defp parse_expr([{:sized_array_elements, line, bits} | rest]) do
    case parse_expr(rest) do
      {:ok, contents_expr, rem} ->
        contents =
          case contents_expr do
            {:list, _, [{:id, _, ["quote"]}, value]} -> value
            {:list, _, _} -> contents_expr
            _ -> {:list, line, [contents_expr]}
          end

        dimensions =
          case contents do
            {:list, _, elements} -> length(elements)
            _ -> 1
          end

        ast =
          {:list, line,
           [
             {:id, line, ["make_array"]},
             {:lit, dimensions},
             {:keyword, line, :element_type},
             {:list, line,
              [
                {:id, line, ["quote"]},
                {:list, line, [{:id, line, ["unsigned_byte"]}, {:lit, bits}]}
              ]},
             {:keyword, line, :initial_contents},
             {:list, line, [{:id, line, ["quote"]}, contents]}
           ]}

        {:ok, {:reader_macro, line, ast}, rem}

      err ->
        err
    end
  end

  # Array literal (#nA(...) or #A(...))
  defp parse_expr([{:custom_dispatch, _line, value} | rest]) do
    {:ok, value |> mark_reader_keywords() |> ExLisp.Macro.lisp_data_to_ast(), rest}
  end

  defp parse_expr([{:array_rank, line, rank} | rest]) do
    case parse_expr(rest) do
      {:ok, contents_expr, rem} ->
        rank_node = if rank != nil, do: {:lit, rank}, else: {:lit, nil}

        quoted_contents =
          case contents_expr do
            {:list, _, [{:id, _, ["quote"]}, _]} -> contents_expr
            {:lit, _} -> contents_expr
            _ -> {:list, line, [{:id, line, ["quote"]}, contents_expr]}
          end

        ast =
          {:list, line,
           [
             {:id, line, ["make_array_from_contents"]},
             quoted_contents,
             rank_node
           ]}

        {:ok, {:reader_macro, line, ast}, rem}

      err ->
        err
    end
  end

  # Read-time eval (#.form)
  defp parse_expr([{:read_eval, _line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        try do
          val = LispBeam.evaluate_ast(form)
          {:ok, {:lit, val}, rem}
        rescue
          _ ->
            {:ok, form, rem}
        end

      err ->
        err
    end
  end

  defp parse_expr([{:label_define, line, label} | rest]) do
    labels = Process.get(@reader_labels_key, %{})

    if Map.has_key?(labels, label) do
      {:error, "reader label ##{label} is already defined at line #{line}"}
    else
      id = System.unique_integer([:positive, :monotonic])
      Process.put(@reader_labels_key, Map.put(labels, label, {id, :pending}))

      case parse_expr(rest) do
        {:ok, inner, rem} ->
          Process.put(
            @reader_labels_key,
            Map.put(Process.get(@reader_labels_key), label, {id, inner})
          )

          {:ok, {:reader_object, id, inner}, rem}

        error ->
          error
      end
    end
  end

  defp parse_expr([{:label_ref, line, label} | rest]) do
    case Process.get(@reader_labels_key, %{}) |> Map.get(label) do
      {_id, :pending} ->
        {:error,
         "reader label ##{label} is referenced before its object is complete at line #{line}"}

      {id, inner} ->
        {:ok, {:reader_object, id, inner}, rest}

      nil ->
        {:error, "undefined reader label ##{label} at line #{line}"}
    end
  end

  # Complex number (#c(real imag))
  defp parse_expr([{:complex_lparen, line} | rest]) do
    case parse_list(rest, line, :rparen, []) do
      {:ok, {:list, l, [real, imag]}, rem} ->
        {:ok, {:reader_macro, l, {:list, l, [{:id, l, ["complex"]}, real, imag]}}, rem}

      {:ok, {:list, l, elems}, rem} ->
        {:ok, {:reader_macro, l, {:list, l, [{:id, l, ["complex"]} | elems]}}, rem}

      err ->
        err
    end
  end

  # Reader conditionals (#+ / #-)
  defp parse_expr([{:feature_plus, _line} | rest]) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if feature_matches?(feature_expr) do
          parse_expr(rem1)
        else
          case skip_next_expr(rem1) do
            {:ok, []} -> {:ok, {:lit, nil}, []}
            {:ok, rem2} -> parse_expr(rem2)
            err -> err
          end
        end

      err ->
        err
    end
  end

  defp parse_expr([{:feature_minus, _line} | rest]) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if not feature_matches?(feature_expr) do
          parse_expr(rem1)
        else
          case skip_next_expr(rem1) do
            {:ok, []} -> {:ok, {:lit, nil}, []}
            {:ok, rem2} -> parse_expr(rem2)
            err -> err
          end
        end

      err ->
        err
    end
  end

  # Vector literal: #( ... ) -> {:vector, line, elems}
  defp parse_expr([{:vec_lparen, line} | rest]) do
    case parse_list(rest, line, :rparen, []) do
      {:ok, {:list, l, elems}, rem} ->
        {:ok, {:vector, l, elems}, rem}

      err ->
        err
    end
  end

  # Quote: 'expr -> (quote expr)
  defp parse_expr([{:quote, line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        {:ok, {:list, line, [{:id, line, ["quote"]}, form]}, rem}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Function quote: #'expr -> (function expr)
  defp parse_expr([{:func_quote, line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        {:ok, {:list, line, [{:id, line, ["function"]}, form]}, rem}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Backquote: `expr -> {:backquote, line, form}
  defp parse_expr([{:backquote, line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        {:ok, {:backquote, line, form}, rem}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Comma-at: ,@expr -> {:comma_at, line, form}
  defp parse_expr([{:comma_at, line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        {:ok, {:comma_at, line, form}, rem}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Comma: ,expr -> {:comma, line, form}
  defp parse_expr([{:comma, line} | rest]) do
    case parse_expr(rest) do
      {:ok, form, rem} ->
        {:ok, {:comma, line, form}, rem}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # List: ( ... )
  defp parse_expr([{:lparen, line} | rest]) do
    parse_list(rest, line, :rparen, [])
  end

  # Quoted list / vector: [ ... ]
  defp parse_expr([{:lbracket, line} | rest]) do
    case parse_list(rest, line, :rbracket, []) do
      {:ok, {:list, l, elems}, rem} ->
        {:ok, {:quoted, l, elems}, rem}

      {:ok, {:dotted_list, l, elems, tail}, rem} ->
        {:ok, {:dotted_list, l, elems, tail}, rem}

      err ->
        err
    end
  end

  # Braces: { ... }
  defp parse_expr([{:lbrace, line} | rest]) do
    parse_list(rest, line, :rbrace, [])
  end

  # Unexpected delimiter
  defp parse_expr([{unexpected, line} | _rest])
       when unexpected in [:rparen, :rbracket, :rbrace] do
    {:error, "unexpected delimiter #{token_to_delimiter(unexpected)} at line #{line}"}
  end

  defp parse_expr([]), do: {:error, "unexpected EOF"}

  defp parse_list([], line, _expected_close, _acc) do
    {:error, "unclosed delimiter starting at line #{line}"}
  end

  defp parse_list([{close_tok, _} | rest], line, close_tok, acc) do
    {:ok, {:list, line, Enum.reverse(acc)}, rest}
  end

  defp parse_list([{unexpected, l} | _rest], _line, expected_close, _acc)
       when unexpected in [:rparen, :rbracket, :rbrace] and unexpected != expected_close do
    {:error, "unexpected delimiter #{token_to_delimiter(unexpected)} at line #{l}"}
  end

  defp parse_list([{:feature_plus, _line} | rest], line, close_tok, acc) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if feature_matches?(feature_expr) do
          parse_list(rem1, line, close_tok, acc)
        else
          case skip_next_expr(rem1) do
            {:ok, rem2} -> parse_list(rem2, line, close_tok, acc)
            err -> err
          end
        end

      err ->
        err
    end
  end

  defp parse_list([{:feature_minus, _line} | rest], line, close_tok, acc) do
    case parse_expr(rest) do
      {:ok, feature_expr, rem1} ->
        if not feature_matches?(feature_expr) do
          parse_list(rem1, line, close_tok, acc)
        else
          case skip_next_expr(rem1) do
            {:ok, rem2} -> parse_list(rem2, line, close_tok, acc)
            err -> err
          end
        end

      err ->
        err
    end
  end

  # Dotted pair (a . b) or (a b . c)
  defp parse_list([{tok_type, dot_line, "."} | rest], line, close_tok, acc)
       when tok_type in [:symbol, :id] do
    if acc == [] do
      {:error, "unexpected dot at beginning of list at line #{dot_line}"}
    else
      case parse_expr(rest) do
        {:ok, tail_expr, after_tail} ->
          case after_tail do
            [{^close_tok, _} | remaining] ->
              {:ok, build_dotted_list(line, Enum.reverse(acc), tail_expr), remaining}

            [{_unexpected, err_line} | _] ->
              {:error,
               "expected #{token_to_delimiter(close_tok)} after dotted tail at line #{err_line}"}

            [] ->
              {:error, "unclosed delimiter after dotted tail starting at line #{line}"}
          end

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp parse_list(tokens, line, close_tok, acc) do
    case parse_expr(tokens) do
      {:ok, expr, rest} ->
        parse_list(rest, line, close_tok, [expr | acc])

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp build_dotted_list(line, elements, tail_expr) do
    case tail_expr do
      {:lit, nil} ->
        {:list, line, elements}

      {:list, _l, tail_elems} ->
        {:list, line, elements ++ tail_elems}

      {:dotted_list, _l, tail_elems, final_tail} ->
        {:dotted_list, line, elements ++ tail_elems, final_tail}

      other ->
        {:dotted_list, line, elements, other}
    end
  end

  defp custom_dispatch_value(sub_char, arg, remaining_chars) do
    function = ExLisp.Readtable.get_dispatch_macro_character(?#, sub_char)

    if function do
      remaining = List.to_string(remaining_chars)
      stream = ExLisp.Stream.make_string_input_stream(remaining)

      value =
        ExLisp.Builtins.invoke_fn(function, [
          stream,
          ExLisp.Character.new(sub_char),
          arg
        ])

      position = ExLisp.Stream.file_position(stream)
      rest = remaining |> String.slice(position..-1//1) |> String.to_charlist()
      {:ok, value, rest}
    else
      :error
    end
  end

  defp mark_reader_keywords(data) when is_list(data), do: Enum.map(data, &mark_reader_keywords/1)

  defp mark_reader_keywords(value) when is_atom(value) do
    if ExLisp.Env.keyword?(value), do: {:__keyword__, value}, else: value
  end

  defp mark_reader_keywords(value), do: value

  defp skip_next_expr(tokens) do
    case parse_expr(tokens) do
      {:ok, _ast, rest} -> {:ok, rest}
      err -> err
    end
  end

  defp with_reader_labels(fun) do
    previous = Process.get(@reader_labels_key, :undefined)
    Process.put(@reader_labels_key, %{})

    try do
      fun.()
    after
      case previous do
        :undefined -> Process.delete(@reader_labels_key)
        value -> Process.put(@reader_labels_key, value)
      end
    end
  end

  @doc """
  Determines whether a reader conditional (#+ / #-) matches the current ExLisp environment.
  """
  def feature_matches?(feature_expr) do
    case feature_expr do
      {:list, _pos, [op | subs]} ->
        case LispBeam.extract_symbol_name(op) |> to_string() |> String.downcase() do
          "or" -> Enum.any?(subs, &feature_matches?/1)
          "and" -> Enum.all?(subs, &feature_matches?/1)
          "not" -> subs |> List.first() |> feature_matches?() |> Kernel.not()
          _ -> false
        end

      {:id, _pos, [name]} ->
        check_feature_name(name)

      {:id, _pos, parts} when is_list(parts) ->
        check_feature_name(List.last(parts))

      {:lit, atom} when is_atom(atom) ->
        check_feature_name(Atom.to_string(atom))

      atom when is_atom(atom) ->
        check_feature_name(Atom.to_string(atom))

      name when is_binary(name) ->
        check_feature_name(name)

      _ ->
        false
    end
  end

  defp check_feature_name(name) do
    down = String.downcase(to_string(name)) |> String.trim_leading(":")

    known_features = [
      "exlisp",
      "cl",
      "common_lisp",
      "common-lisp",
      "ansi_cl",
      "ansi-cl",
      "beam",
      "erlang",
      "elixir"
    ]

    if down in known_features do
      true
    else
      try do
        cond do
          ExLisp.Env.has_var?(:_cl_features_) ->
            env_feats = ExLisp.Env.get_var(:_cl_features_)
            match_env_feature?(down, env_feats)

          ExLisp.Env.has_var?(:features) ->
            env_feats = ExLisp.Env.get_var(:features)
            match_env_feature?(down, env_feats)

          true ->
            false
        end
      rescue
        _ -> false
      end
    end
  end

  defp match_env_feature?(name, feats) when is_list(feats) do
    Enum.any?(feats, fn f ->
      f_str = f |> to_string() |> String.downcase() |> String.trim_leading(":")
      f_str == name
    end)
  end

  defp match_env_feature?(_, _), do: false

  defp token_to_delimiter(:rparen), do: ")"
  defp token_to_delimiter(:rbracket), do: "]"
  defp token_to_delimiter(:rbrace), do: "}"
  defp token_to_delimiter(other), do: to_string(other)
end
