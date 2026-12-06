defmodule ExLisp.MutableCons do
  @moduledoc false

  @table :exlisp_mutable_cons_table
  @owner :exlisp_mutable_cons_owner
  @active_key :exlisp_mutable_cons_active
  @mapping_key :exlisp_mutable_cons_mapping_index
  @small_list_identity_limit 64

  def ensure_table do
    case :ets.whereis(@table) do
      :undefined -> start_table_owner()
      _ -> :ok
    end
  end

  defp start_table_owner do
    :global.trans({__MODULE__, @table}, fn ->
      if :ets.whereis(@table) == :undefined do
        parent = self()

        pid =
          spawn(fn ->
            try do
              Process.register(self(), @owner)
            rescue
              ArgumentError -> :ok
            end

            :ets.new(@table, [:set, :public, :named_table])
            send(parent, {:exlisp_mutable_cons_table, self()})
            table_owner_loop()
          end)

        receive do
          {:exlisp_mutable_cons_table, ^pid} -> :ok
        end
      end
    end)

    :ok
  end

  defp table_owner_loop do
    receive do
      :stop -> :ok
    end
  end

  def reset do
    ensure_table()
    scope = scope()
    Process.delete({@active_key, scope})
    Process.delete({@mapping_key, scope})

    try do
      :ets.select_delete(@table, [{{{scope, :_}, :_}, [], [true]}])
    rescue
      ArgumentError -> reset()
    end

    :ok
  end

  def resolve([]), do: []

  def resolve([_ | _] = value) do
    if mutable_cons_active?(), do: resolve(value, []), else: value
  end

  def resolve(value), do: value

  def resolve_cell(value) when is_list(value) do
    if mutable_cons_active?(), do: resolve_root(value, []), else: value
  end

  def resolve_cell(value), do: value

  def replace(original, replacement) do
    register(original, resolve(original), replacement)
  end

  defp resolve(value, seen) do
    ensure_table()

    if Enum.any?(seen, &:erts_debug.same(&1, value)) do
      value
    else
      seen = [value | seen]

      current =
        case find_replacement(scope(), value) do
          {:ok, replacement} -> resolve(replacement, seen)
          :error -> value
        end

      case current do
        [head | tail] ->
          resolved_head = if is_list(head) and head != [], do: resolve(head, seen), else: head
          resolved_tail = if is_list(tail) and tail != [], do: resolve(tail, seen), else: tail

          if :erts_debug.same(head, resolved_head) and :erts_debug.same(tail, resolved_tail) do
            current
          else
            [resolved_head | resolved_tail]
          end

        _ ->
          current
      end
    end
  end

  defp find_replacement(scope, value) do
    index = Process.get({@mapping_key, scope}, %{})
    mappings = Map.get(index, identity_bucket(value), [])

    case Enum.find(mappings, fn {original, _replacement} ->
           :erts_debug.same(original, value)
         end) do
      {_original, replacement} ->
        {:ok, replacement}

      nil ->
        structurally_mapped_locally? =
          Enum.any?(mappings, fn {original, _replacement} -> original == value end)

        if structurally_mapped_locally? do
          :error
        else
          case :ets.lookup(@table, {scope, value}) do
            [{{^scope, ^value}, replacement}] ->
              cache_mapping(scope, value, replacement)
              {:ok, replacement}

            [] ->
              :error
          end
        end
    end
  end

  def rplaca(cons, object) do
    current = resolve(cons)

    case current do
      [_head | tail] ->
        replacement = [object | tail]
        register(cons, current, replacement)
        replacement

      _ ->
        raise ArgumentError, "rplaca requires a cons, got: #{inspect(cons)}"
    end
  end

  def rplacd(cons, object) do
    current = resolve(cons)

    case current do
      [head | _tail] ->
        replacement = [head | object]
        register(cons, current, replacement)
        replacement

      _ ->
        raise ArgumentError, "rplacd requires a cons, got: #{inspect(cons)}"
    end
  end

  def set_nth(index, cons, object) when is_integer(index) and index >= 0 do
    current = resolve(cons)

    if index > @small_list_identity_limit do
      target = nth_tail(current, index)
      rplaca(target, object)
      resolve(cons)
    else
      {replacement, mappings} = replace_nth(current, index, object)

      scope = scope()
      mark_active(scope)
      Enum.each(mappings, fn {original, mapped} -> register_pair(scope, original, mapped) end)
      register_pair(scope, cons, replacement)
      replacement
    end
  end

  defp nth_tail(list, 0), do: list
  defp nth_tail([_ | tail], index), do: nth_tail(tail, index - 1)
  defp nth_tail(_non_list, _index), do: raise(ArgumentError, "index is outside the list")

  defp replace_nth([], _index, object),
    do: raise(ArgumentError, "index is outside the list while setting #{inspect(object)}")

  defp replace_nth([_head | tail] = original, 0, object) do
    replacement = [object | tail]
    {replacement, [{original, replacement}]}
  end

  defp replace_nth([head | tail] = original, index, object) when index > 0 do
    {new_tail, mappings} = replace_nth(tail, index - 1, object)
    replacement = [head | new_tail]
    {replacement, [{original, replacement} | mappings]}
  end

  defp replace_nth(_dotted, _index, _object),
    do: raise(ArgumentError, "index is outside the list")

  def list_length(list) do
    list_length(resolve_root(list, []), [])
  end

  defp list_length(nil, _seen), do: 0
  defp list_length([], _seen), do: 0

  defp list_length(list, seen) when is_list(list) do
    if Enum.any?(seen, &:erts_debug.same(&1, list)) do
      nil
    else
      [_head | tail] = list
      next = resolve_root(tail, [])

      case list_length(next, [list | seen]) do
        nil -> nil
        length -> length + 1
      end
    end
  end

  defp list_length(dotted, _seen),
    do: ExLisp.Condition.error(:type_error, datum: dotted, expected_type: :list)

  defp resolve_root(value, seen) do
    ensure_table()

    if Enum.any?(seen, &:erts_debug.same(&1, value)) do
      value
    else
      case find_replacement(scope(), value) do
        {:ok, replacement} -> resolve_root(replacement, [value | seen])
        :error -> value
      end
    end
  end

  defp register(original, current, replacement) do
    ensure_table()
    scope = scope()
    mark_active(scope)

    register_pair(scope, original, replacement)
    register_pair(scope, current, replacement)

    replacement
  end

  defp register_pair(scope, original, replacement) do
    :ets.insert(@table, {{scope, original}, replacement})
    cache_mapping(scope, original, replacement)
  end

  defp cache_mapping(scope, original, replacement) do
    key = {@mapping_key, scope}
    index = Process.get(key, %{})
    bucket = identity_bucket(original)

    mappings =
      Map.get(index, bucket, [])
      |> Enum.reject(fn {candidate, _existing} ->
        :erts_debug.same(candidate, original)
      end)

    Process.put(key, Map.put(index, bucket, [{original, replacement} | mappings]))
  end

  defp identity_bucket(value), do: :erlang.phash2(value)

  defp mark_active(scope) do
    Process.put({@active_key, scope}, true)
    ensure_table()
    :ets.insert(@table, {{scope, :__mutable_cons_active__}, true})
  end

  defp mutable_cons_active? do
    scope = scope()

    case Process.get({@active_key, scope}, false) do
      true ->
        true

      false ->
        ensure_table()

        if :ets.member(@table, {scope, :__mutable_cons_active__}) do
          Process.put({@active_key, scope}, true)
          true
        else
          false
        end
    end
  end

  def scope, do: Process.get(:exlisp_mutable_cons_scope, self())

  def set_scope(scope) do
    Process.put(:exlisp_mutable_cons_scope, scope)

    ensure_table()

    if :ets.member(@table, {scope, :__mutable_cons_active__}) do
      Process.put({@active_key, scope}, true)
    end

    :ok
  end
end
