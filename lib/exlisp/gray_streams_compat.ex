defmodule ExLisp.GrayStreamsCompat do
  @moduledoc false

  @generic_names [
    :stream_read_byte,
    :stream_read_sequence,
    :stream_read_char,
    :stream_read_char_no_hang,
    :stream_unread_char,
    :stream_peek_char,
    :stream_read_line,
    :stream_listen,
    :stream_clear_input,
    :stream_write_byte,
    :stream_write_sequence,
    :stream_write_char,
    :stream_write_string,
    :stream_element_type,
    :stream_finish_output,
    :stream_file_position,
    :open_stream_p
  ]

  def install do
    ExLisp.Package.ensure_tables()

    ExLisp.CLOS.register_class(:fundamental_stream, [], [], [])
    ExLisp.CLOS.register_class(:fundamental_input_stream, [:fundamental_stream], [], [])
    ExLisp.CLOS.register_class(:fundamental_output_stream, [:fundamental_stream], [], [])
    ExLisp.CLOS.register_class(:fundamental_character_stream, [:fundamental_stream], [], [])
    ExLisp.CLOS.register_class(:fundamental_binary_stream, [:fundamental_stream], [], [])

    ExLisp.CLOS.register_class(
      :fundamental_character_input_stream,
      [:fundamental_input_stream, :fundamental_character_stream],
      [],
      []
    )

    ExLisp.CLOS.register_class(
      :fundamental_character_output_stream,
      [:fundamental_output_stream, :fundamental_character_stream],
      [],
      []
    )

    ExLisp.CLOS.register_class(
      :fundamental_binary_input_stream,
      [:fundamental_input_stream, :fundamental_binary_stream],
      [],
      []
    )

    ExLisp.CLOS.register_class(
      :fundamental_binary_output_stream,
      [:fundamental_output_stream, :fundamental_binary_stream],
      [],
      []
    )

    Enum.each(
      [
        :fundamental_stream,
        :fundamental_input_stream,
        :fundamental_output_stream,
        :fundamental_character_stream,
        :fundamental_binary_stream,
        :fundamental_character_input_stream,
        :fundamental_character_output_stream,
        :fundamental_binary_input_stream,
        :fundamental_binary_output_stream
      ],
      fn class ->
        info = ExLisp.CLOS.find_class(class)

        for separator <- [".", ":"],
            class_name <- [to_string(class), to_string(class) |> String.replace("_", "-")] do
          ExLisp.CLOS.set_find_class(
            :"trivial-gray-streams#{separator}#{class_name}",
            info
          )
        end
      end
    )

    Enum.each(@generic_names, fn name ->
      generic_args =
        case name do
          n when n in [:stream_read_sequence, :stream_write_sequence, :stream_write_string] ->
            List.duplicate(:t, 4)

          :stream_write_byte ->
            [:t, :t]

          n when n in [:stream_write_char, :stream_unread_char, :stream_peek_char] ->
            [:t, :t]

          _ ->
            [:t]
        end

      ExLisp.CLOS.register_generic(name, generic_args)
    end)

    ExLisp.CLOS.register_method(
      :stream_element_type,
      nil,
      [:t],
      &ExLisp.Stream.stream_element_type/1
    )

    ExLisp.CLOS.register_method(:open_stream_p, nil, [:t], &ExLisp.Stream.open_stream_p/1)

    ExLisp.CLOS.register_method(
      :stream_element_type,
      nil,
      [:fundamental_character_stream],
      fn _ ->
        :character
      end
    )

    ExLisp.CLOS.register_method(:stream_element_type, nil, [:fundamental_binary_stream], fn _ ->
      [:unsigned_byte, 8]
    end)

    ExLisp.CLOS.register_method(:open_stream_p, nil, [:fundamental_stream], fn _ -> :t end)

    Enum.each(@generic_names, fn name ->
      closure = ExLisp.Env.get_fun(name)

      for separator <- [".", ":"],
          function_name <- [to_string(name), to_string(name) |> String.replace("_", "-")] do
        ExLisp.Env.put_fun(
          :"trivial-gray-streams#{separator}#{function_name}",
          closure
        )
      end
    end)

    :t
  end
end
