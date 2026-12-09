defmodule ExLisp.FlexiStreamsCompat do
  @moduledoc false

  def install do
    ExLisp.Package.ensure_tables()
    package = ExLisp.Package.find_package!("FLEXI-STREAMS")

    %{
      make_in_memory_input_stream: &make_in_memory_input_stream/1,
      make_in_memory_output_stream: &make_in_memory_output_stream/1,
      make_flexi_stream: &make_flexi_stream/1,
      get_output_stream_sequence: &get_output_stream_sequence/1,
      vector_stream_vector: &vector_stream_vector/1
    }
    |> Enum.each(fn {name, function} ->
      closure = ExLisp.Closure.new(function, name, package: package.name)

      for package_name <- [package.name | package.nicknames],
          separator <- [".", ":"],
          function_name <- [to_string(name), to_string(name) |> String.replace("_", "-")] do
        ExLisp.Env.put_fun(
          :"#{String.downcase(package_name)}#{separator}#{function_name}",
          closure
        )
      end
    end)

    :t
  end

  defp make_in_memory_input_stream([vector | opts]) do
    options = ExLisp.Builtins.parse_lisp_keywords(opts, [:element_type, :end])
    element_type = Keyword.get(options, :element_type, [:unsigned_byte, 8])
    end_position = Keyword.get(options, :end)
    values = ExLisp.Builtins.seq_to_list(vector)
    bounded = if is_integer(end_position), do: Enum.take(values, end_position), else: values
    ExLisp.Stream.make_memory_input_stream(bounded, element_type)
  end

  defp make_in_memory_output_stream(opts) do
    options = ExLisp.Builtins.parse_lisp_keywords(opts, [:element_type])

    ExLisp.Stream.make_memory_output_stream(
      Keyword.get(options, :element_type, [:unsigned_byte, 8])
    )
  end

  defp make_flexi_stream([stream | _options]), do: stream

  defp get_output_stream_sequence([stream | _]) do
    bytes = ExLisp.Stream.memory_stream_bytes(stream)
    values = :binary.bin_to_list(bytes)

    ExLisp.Builtins.make_array([
      length(values),
      :element_type,
      [:unsigned_byte, 8],
      :initial_contents,
      values
    ])
  end

  defp vector_stream_vector([stream]), do: get_output_stream_sequence([stream])
end
