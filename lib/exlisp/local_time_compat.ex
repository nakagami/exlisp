defmodule ExLisp.LocalTimeCompat do
  @moduledoc false

  @epoch 62_167_219_200

  def install do
    ExLisp.Package.ensure_tables()
    package = ExLisp.Package.find_package!("LOCAL-TIME")

    %{
      now: &now/1,
      today: &today/1,
      timestamp_year: &timestamp_year/1,
      timestamp_century: &timestamp_century/1,
      timestamp_month: &timestamp_month/1,
      timestamp_day: &timestamp_day/1,
      timestamp_hour: &timestamp_hour/1,
      timestamp_minute: &timestamp_minute/1,
      timestamp_second: &timestamp_second/1,
      timestamp_millisecond: &timestamp_millisecond/1,
      timestamp_microsecond: &timestamp_microsecond/1,
      timestamp_day_of_week: &timestamp_day_of_week/1,
      timestamp_plus: &timestamp_plus/1,
      timestamp_minus: &timestamp_minus/1,
      timestamp_difference: &timestamp_difference/1,
      timestamp_lt: &timestamp_compare(&1, :lt),
      timestamp_le: &timestamp_compare(&1, :le),
      timestamp_eq: &timestamp_compare(&1, :eq),
      timestamp_ge: &timestamp_compare(&1, :ge),
      timestamp_gt: &timestamp_compare(&1, :gt),
      timestamp_to_universal: &timestamp_to_universal/1,
      universal_to_timestamp: &universal_to_timestamp/1,
      encode_timestamp: &encode_timestamp/1,
      format_timestring: &format_timestring/1
    }
    |> Enum.each(fn {name, function} ->
      closure = ExLisp.Closure.new(function, name, package: package.name)

      for package_name <- [package.name | package.nicknames],
          separator <- [".", ":"] do
        ExLisp.Env.put_fun(:"#{String.downcase(package_name)}#{separator}#{name}", closure)
      end
    end)

    aliases = %{
      timestamp_plus: ["timestamp+"],
      timestamp_minus: ["timestamp-"],
      timestamp_lt: ["timestamp<"],
      timestamp_le: ["timestamp<="],
      timestamp_eq: ["timestamp="],
      timestamp_ge: ["timestamp>="],
      timestamp_gt: ["timestamp>"]
    }

    Enum.each(aliases, fn {source, names} ->
      closure = ExLisp.Env.get_fun(:"local-time.#{source}")

      if closure do
        for separator <- [".", ":"], name <- names do
          ExLisp.Env.put_fun(:"local-time#{separator}#{name}", closure)
        end
      end
    end)

    rfc3339_format = [
      [:year, 4],
      "-",
      [:month, 2],
      "-",
      [:day, 2],
      "T",
      [:hour, 2],
      ":",
      [:min, 2],
      ":",
      [:sec, 2],
      :timezone
    ]

    for separator <- [".", ":"] do
      ExLisp.Env.put_var(:"local-time#{separator}+rfc-3339-format+", rfc3339_format)
      ExLisp.Env.put_var(:"local-time#{separator}+iso-8601-format+", rfc3339_format)
      ExLisp.Env.put_var(:"local-time#{separator}+utc-zone+", 0)
    end

    :t
  end

  def now(_args), do: {:local_time_timestamp, DateTime.utc_now()}

  def today(_args) do
    {:local_time_timestamp, Date.utc_today() |> DateTime.new!(~T[00:00:00], "Etc/UTC")}
  end

  def timestamp_year([timestamp | _]), do: datetime(timestamp).year
  def timestamp_month([timestamp | _]), do: datetime(timestamp).month
  def timestamp_day([timestamp | _]), do: datetime(timestamp).day
  def timestamp_hour([timestamp | _]), do: datetime(timestamp).hour
  def timestamp_minute([timestamp | _]), do: datetime(timestamp).minute
  def timestamp_second([timestamp | _]), do: datetime(timestamp).second
  def timestamp_millisecond([timestamp | _]), do: datetime(timestamp).microsecond |> div(1_000)
  def timestamp_microsecond([timestamp | _]), do: datetime(timestamp).microsecond

  def timestamp_day_of_week([timestamp | _]) do
    timestamp |> datetime() |> DateTime.to_date() |> Date.day_of_week() |> rem(7)
  end

  def timestamp_century([timestamp | _]) do
    year = datetime(timestamp).year
    sign = if year < 0, do: -1, else: 1
    sign + sign * div(abs(year) - 1, 100)
  end

  def timestamp_plus([timestamp, amount, unit | _opts]) do
    seconds = to_seconds(amount, unit)
    {:local_time_timestamp, DateTime.add(datetime(timestamp), seconds, :second)}
  end

  def timestamp_minus([timestamp, amount, unit | _opts]) do
    {:local_time_timestamp, DateTime.add(datetime(timestamp), -to_seconds(amount, unit), :second)}
  end

  def timestamp_difference([left, right]) do
    DateTime.diff(datetime(left), datetime(right), :microsecond) / 1_000_000
  end

  def timestamp_compare(args, relation) do
    comparisons =
      args
      |> Enum.map(fn value -> datetime(value) |> DateTime.to_unix(:microsecond) end)
      |> Enum.chunk_every(2, 1, :discard)

    Enum.all?(comparisons, fn [left, right] ->
      case relation do
        :lt -> left < right
        :le -> left <= right
        :eq -> left == right
        :ge -> left >= right
        :gt -> left > right
      end
    end)
    |> ExLisp.Builtins.lisp_bool()
  end

  def timestamp_to_universal([timestamp | _]) do
    DateTime.to_unix(datetime(timestamp)) + @epoch
  end

  def universal_to_timestamp([universal | opts]) do
    nsec = ExLisp.Builtins.parse_lisp_keywords(opts)[:nsec] || 0
    unix = universal - @epoch

    {:local_time_timestamp,
     DateTime.from_unix!(unix) |> DateTime.add(div(nsec, 1_000), :microsecond)}
  end

  def encode_timestamp([nsec, second, minute, hour, day, month, year | _]) do
    {:ok, datetime} =
      DateTime.new(Date.new!(year, month, day), Time.new!(hour, minute, second), "Etc/UTC")

    {:local_time_timestamp, DateTime.add(datetime, div(nsec, 1_000), :microsecond)}
  end

  def format_timestring([destination | args]) do
    {timestamp, options} = format_timestring_args(args)
    format = Keyword.get(options, :format, :iso)

    {display_datetime, timezone} =
      local_datetime(datetime(timestamp), Keyword.get(options, :timezone))

    rendered = format_datetime(display_datetime, timezone, format)

    case destination do
      nil ->
        rendered

      true ->
        ExLisp.Stream.write_string(rendered)
        nil

      stream ->
        ExLisp.Stream.write_string(rendered, stream)
        nil
    end
  end

  defp format_timestring_args(args) do
    first_option =
      Enum.find_index(args, fn
        value when is_atom(value) -> value in [:format, :timezone]
        _ -> false
      end)

    case first_option do
      nil ->
        {List.first(args) || today([]), []}

      index ->
        {leading, option_args} = Enum.split(args, index)
        timestamp = List.first(leading) || today([])
        {timestamp, ExLisp.Builtins.parse_lisp_keywords(option_args, [:format, :timezone])}
    end
  end

  defp local_datetime(datetime, timezone) do
    offset =
      cond do
        timezone in [nil, 0, :utc, :"+utc-zone+"] -> 0
        is_integer(timezone) -> timezone
        is_binary(timezone) -> timezone_offset(timezone)
        true -> 0
      end

    {DateTime.add(datetime, offset, :second), offset}
  end

  defp timezone_offset("UTC"), do: 0

  defp timezone_offset(<<sign, hour1, hour2, ?:, minute1, minute2>>)
       when sign in [?+, ?-] and hour1 in ?0..?9 and hour2 in ?0..?9 and
              minute1 in ?0..?9 and minute2 in ?0..?9 do
    seconds =
      ((hour1 - ?0) * 10 + hour2 - ?0) * 3_600 +
        ((minute1 - ?0) * 10 + minute2 - ?0) * 60

    if sign == ?-, do: -seconds, else: seconds
  end

  defp timezone_offset(_), do: 0

  defp format_datetime(datetime, timezone, format) when format in [:iso, nil, false],
    do: DateTime.to_iso8601(datetime) |> replace_iso_timezone(timezone)

  defp format_datetime(datetime, timezone, format) when is_binary(format) do
    format
    |> String.replace("%Y", pad(datetime.year, 4))
    |> String.replace("%m", pad(datetime.month, 2))
    |> String.replace("%d", pad(datetime.day, 2))
    |> String.replace("%H", pad(datetime.hour, 2))
    |> String.replace("%M", pad(datetime.minute, 2))
    |> String.replace("%S", pad(datetime.second, 2))
    |> String.replace("%f", datetime.microsecond |> elem(0) |> pad(6))
    |> String.replace("%N", pad(datetime.microsecond |> elem(0), 6))
    |> String.replace("%z", timezone_string(timezone))
  end

  defp format_datetime(datetime, timezone, tokens) when is_list(tokens) do
    Enum.map_join(tokens, "", &format_datetime_token(&1, datetime, timezone))
  end

  defp format_datetime(_datetime, _timezone, other),
    do: ExLisp.Builtins.to_string_val(other)

  defp format_datetime_token(token, datetime, timezone) when is_list(token) do
    case token do
      [name, width] when is_atom(name) and is_integer(width) ->
        format_datetime_field(name, datetime, timezone, width)

      [name] ->
        format_datetime_token(name, datetime, timezone)

      _ ->
        format_datetime(datetime, timezone, token)
    end
  end

  defp format_datetime_token(:timezone, _datetime, timezone),
    do: timezone_string(timezone)

  defp format_datetime_token(field, datetime, timezone) when is_atom(field),
    do: format_datetime_field(field, datetime, timezone, nil)

  defp format_datetime_token(token, _datetime, _timezone),
    do: ExLisp.Builtins.to_string_val(token)

  defp format_datetime_field(:year, datetime, _timezone, width),
    do: pad(datetime.year, width || 4)

  defp format_datetime_field(:month, datetime, _timezone, width),
    do: pad(datetime.month, width || 2)

  defp format_datetime_field(:day, datetime, _timezone, width),
    do: pad(datetime.day, width || 2)

  defp format_datetime_field(field, datetime, _timezone, width)
       when field in [:hour, :hours] do
    pad(datetime.hour, width || 2)
  end

  defp format_datetime_field(field, datetime, _timezone, width)
       when field in [:minute, :min, :minutes] do
    pad(datetime.minute, width || 2)
  end

  defp format_datetime_field(field, datetime, _timezone, width)
       when field in [:second, :sec, :seconds] do
    pad(datetime.second, width || 2)
  end

  defp format_datetime_field(:millisecond, datetime, _timezone, width),
    do: pad(div(elem(datetime.microsecond, 0), 1_000), width || 3)

  defp format_datetime_field(:microsecond, datetime, _timezone, width),
    do: pad(elem(datetime.microsecond, 0), width || 6)

  defp format_datetime_field(:timezone, _datetime, timezone, _width),
    do: timezone_string(timezone)

  defp format_datetime_field(field, _datetime, _timezone, _width),
    do: ExLisp.Builtins.to_string_val(field)

  defp pad(value, width), do: value |> Integer.to_string() |> String.pad_leading(width, "0")

  defp timezone_string(0), do: "Z"

  defp timezone_string(offset) when is_integer(offset) do
    sign = if offset < 0, do: "-", else: "+"
    absolute = abs(offset)
    "#{sign}#{pad(div(absolute, 3_600), 2)}:#{pad(div(rem(absolute, 3_600), 60), 2)}"
  end

  defp timezone_string(_), do: "Z"

  defp replace_iso_timezone(rendered, 0), do: rendered

  defp replace_iso_timezone(rendered, timezone),
    do: String.replace(rendered, "Z", timezone_string(timezone))

  defp datetime({:local_time_timestamp, %DateTime{} = value}), do: value
  defp datetime(%DateTime{} = value), do: value

  defp datetime({:instance, :timestamp, tid}) do
    day = ExLisp.CLOS.slot_value({:instance, :timestamp, tid}, :day) || 0
    sec = ExLisp.CLOS.slot_value({:instance, :timestamp, tid}, :sec) || 0
    DateTime.from_unix!(day * 86400 + sec)
  end

  defp to_seconds(value, unit) when is_number(value) do
    case unit do
      :second -> value
      :seconds -> value
      :minute -> value * 60
      :minutes -> value * 60
      :hour -> value * 3_600
      :hours -> value * 3_600
      :day -> value * 86_400
      :days -> value * 86_400
      :week -> value * 604_800
      :weeks -> value * 604_800
      _ -> value
    end
  end
end
