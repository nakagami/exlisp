defmodule ExLisp.CLOS do
  @moduledoc """
  Common Lisp Object System (CLOS) implementation for ExLisp.
  Supports:
  - defclass (inheritance, CPL linearization, slot inheritance, initargs, initforms, accessors, readers, writers)
  - defgeneric and defmethod
  - Method qualifiers: :before, :after, :around, and primary methods
  - Standard Method Combination
  - Multi-argument method dispatch and (eql ...) specializers
  - call-next-method and next-method-p
  - make-instance, slot-value, (setf slot-value), slot-boundp, slot-makunbound, slot-exists-p
  - class-of, find-class, class-name, subclassp, subtypep integration
  """

  def ensure_tables do
    case :persistent_term.get({:exlisp_clos_class, :t}, :__not_found__) do
      :__not_found__ -> init_built_in_classes()
      _ -> :ok
    end

    :ok
  end

  def reset do
    for {{tag, _} = key, _} <- :persistent_term.get(),
        tag in [:exlisp_clos_class, :exlisp_clos_generic, :exlisp_clos_methods] do
      :persistent_term.erase(key)
    end

    init_built_in_classes()
    :ok
  end

  # --- Built-in Class Hierarchy ---

  @built_in_classes [
    {:t, [], [:t]},
    {:standard_object, [:t], [:standard_object, :t]},
    {:structure_object, [:t], [:structure_object, :t]},
    {:number, [:t], [:number, :t]},
    {:integer, [:number], [:integer, :number, :t]},
    {:fixnum, [:integer], [:fixnum, :integer, :number, :t]},
    {:bignum, [:integer], [:bignum, :integer, :number, :t]},
    {:float, [:number], [:float, :number, :t]},
    {:ratio, [:number], [:ratio, :number, :t]},
    {:symbol, [:t], [:symbol, :t]},
    {:keyword, [:symbol], [:keyword, :symbol, :t]},
    {:string, [:vector], [:string, :vector, :array, :t]},
    {:character, [:t], [:character, :t]},
    {:list, [:sequence], [:list, :sequence, :t]},
    {:cons, [:list], [:cons, :list, :sequence, :t]},
    {:null, [:symbol, :list], [:null, :symbol, :list, :sequence, :t]},
    {:hash_table, [:t], [:hash_table, :t]},
    {:function, [:t], [:function, :t]},
    {:sequence, [:t], [:sequence, :t]},
    {:bit_vector, [:vector], [:bit_vector, :vector, :array, :t]},
    {:vector, [:array], [:vector, :array, :t]},
    {:array, [:t], [:array, :t]},
    {:package, [:t], [:package, :t]},
    {:pathname, [:t], [:pathname, :t]},
    {:logical_pathname, [:pathname], [:logical_pathname, :pathname, :t]},
    {:random_state, [:t], [:random_state, :t]},
    {:readtable, [:t], [:readtable, :t]},
    {:stream, [:t], [:stream, :t]},
    {:broadcast_stream, [:stream], [:broadcast_stream, :stream, :t]},
    {:concatenated_stream, [:stream], [:concatenated_stream, :stream, :t]},
    {:echo_stream, [:stream], [:echo_stream, :stream, :t]},
    {:file_stream, [:stream], [:file_stream, :stream, :t]},
    {:string_stream, [:stream], [:string_stream, :stream, :t]},
    {:synonym_stream, [:stream], [:synonym_stream, :stream, :t]},
    {:two_way_stream, [:stream], [:two_way_stream, :stream, :t]},
    {:class, [:standard_object], [:class, :standard_object, :t]},
    {:built_in_class, [:class], [:built_in_class, :class, :standard_object, :t]},
    {:standard_class, [:class], [:standard_class, :class, :standard_object, :t]},
    {:generic_function, [:function], [:generic_function, :function, :t]},
    {:standard_generic_function, [:generic_function],
     [:standard_generic_function, :generic_function, :function, :t]},
    {:standard_method, [:method], [:standard_method, :method, :t]},
    {:method, [:standard_object], [:method, :standard_object, :t]}
  ]

  def init_built_in_classes do
    Enum.each(@built_in_classes, fn {name, supers, cpl} ->
      class_info = %{
        name: name,
        direct_supers: supers,
        cpl: cpl,
        slots: %{},
        options: %{}
      }

      :persistent_term.put({:exlisp_clos_class, name}, class_info)
    end)
  end

  @doc "Returns true when object is a registered CLOS class."
  def classp(%{name: name}), do: lisp_bool(find_class(name) != nil)

  def classp(name) when is_atom(name) or is_binary(name),
    do: lisp_bool(find_class(name) != nil)

  def classp(_), do: nil

  # --- CPL (Class Precedence List) Computation ---

  @doc """
  Computes the Class Precedence List (CPL) for a class using CLOS standard linearization.
  """
  def compute_cpl(class_name, direct_supers) do
    norm_supers =
      case direct_supers do
        [] -> [:standard_object]
        supers -> supers
      end

    super_cpls = Enum.map(norm_supers, &get_cpl/1)
    lists_to_merge = super_cpls ++ [norm_supers]

    merged = merge_cpls(lists_to_merge)
    [class_name | merged] |> Enum.uniq()
  end

  def get_cpl(class_name) do
    ensure_tables()
    norm = normalize_name(class_name)

    case :persistent_term.get({:exlisp_clos_class, norm}, :__not_found__) do
      %{cpl: cpl} -> cpl
      _ -> [norm, :standard_object, :t]
    end
  end

  defp merge_cpls(lists) do
    cleaned_lists = Enum.reject(lists, &Enum.empty?/1)

    if Enum.empty?(cleaned_lists) do
      []
    else
      # Find candidate in head of any list that does not appear in tail of any list
      candidate =
        Enum.find_value(cleaned_lists, fn [head | _] ->
          in_tails? =
            Enum.any?(cleaned_lists, fn
              [_h | tail] -> head in tail
              _ -> false
            end)

          if not in_tails?, do: head, else: nil
        end)

      case candidate do
        nil ->
          # Fallback: pick first head to break cycle
          [fallback_head | _] = hd(cleaned_lists)

          remaining =
            Enum.map(cleaned_lists, fn
              [^fallback_head | rest] -> rest
              other -> other
            end)

          [fallback_head | merge_cpls(remaining)]

        chosen ->
          remaining =
            Enum.map(cleaned_lists, fn
              [^chosen | rest] -> rest
              other -> other
            end)

          [chosen | merge_cpls(remaining)]
      end
    end
  end

  # --- Class Registration ---

  @doc """
  Registers a CLOS class.
  """
  def register_class(name, supers, slots_spec, options \\ []) do
    ensure_tables()
    class_name = normalize_name(name)
    norm_supers = Enum.map(supers, &normalize_name/1)
    cpl = compute_cpl(class_name, norm_supers)

    parsed_slots = parse_slots_spec(slots_spec)
    all_slots = inherit_slots(cpl, parsed_slots)

    class_info = %{
      name: class_name,
      direct_supers: norm_supers,
      cpl: cpl,
      direct_slots: parsed_slots,
      slots: all_slots,
      options: options
    }

    :persistent_term.put({:exlisp_clos_class, class_name}, class_info)
    register_slot_methods(class_name, parsed_slots)
    class_name
  end

  def find_class(name) do
    ensure_tables()
    norm = normalize_name(name)

    case :persistent_term.get({:exlisp_clos_class, norm}, :__not_found__) do
      :__not_found__ -> nil
      info -> info
    end
  end

  def find_class(name, errorp) do
    case find_class(name) do
      nil when errorp in [:t, true] ->
        raise ArgumentError, "No class named #{inspect(name)}"

      class ->
        class
    end
  end

  def set_find_class(name, class) do
    ensure_tables()
    normalized = normalize_name(name)
    :persistent_term.put({:exlisp_clos_class, normalized}, class)
    class
  end

  def class_name(%{name: name}), do: name
  def class_name(name) when is_atom(name), do: name
  def class_name(_), do: nil

  def class_precedence_list(class) do
    class
    |> class_object()
    |> Map.fetch!(:cpl)
    |> Enum.map(&find_class/1)
  end

  def class_direct_superclasses(class) do
    class_object(class).direct_supers
    |> Enum.map(&find_class/1)
  end

  def class_direct_subclasses(class) do
    name = class_name(class_object(class))

    :persistent_term.get()
    |> Enum.flat_map(fn
      {{:exlisp_clos_class, candidate}, %{direct_supers: supers}} ->
        if name in supers, do: [candidate], else: []

      _ ->
        []
    end)
    |> Enum.map(&find_class/1)
  end

  def class_direct_slots(class),
    do: class_object(class) |> Map.get(:direct_slots, %{}) |> Map.values()

  def class_slots(class), do: class_object(class) |> Map.fetch!(:slots) |> Map.values()
  def slot_definition_name(%{name: name}), do: name
  def slot_definition_name(other), do: other
  def slot_definition_initargs(%{initargs: args}), do: Enum.reverse(args)
  def slot_definition_initform(%{initform_ast: form}), do: form
  def slot_definition_readers(%{readers: readers}), do: Enum.reverse(readers)
  def slot_definition_writers(%{writers: writers}), do: Enum.reverse(writers)
  def slot_definition_type(%{type: type}), do: type
  def slot_definition_allocation(%{allocation: allocation}), do: allocation
  def slot_definition_initfunction(%{initform_fun: initfun}), do: initfun

  def class_finalized_p(class), do: lisp_bool(class_object(class).cpl != [])
  def class_prototype(class), do: allocate_instance(class)
  def finalize_inheritance(class), do: class_object(class)

  def ensure_class(name, supers \\ [], slots \\ [], options \\ []) do
    register_class(name, supers, slots, options)
  end

  defp class_object(%{name: name} = class) do
    find_class(name) || class
  end

  defp class_object(name) do
    find_class(name) || raise(ArgumentError, "No class named #{inspect(name)}")
  end

  defp parse_slots_spec(slots_spec) do
    Enum.map(slots_spec, fn
      {:id, _pos, [name]} ->
        norm = normalize_name(name)

        {norm,
         %{
           name: norm,
           initargs: [],
           initform_fun: nil,
           initform_ast: nil,
           accessors: [],
           readers: [],
           writers: [],
           type: :t,
           allocation: :instance
         }}

      {:list, _pos, [name | opts]} ->
        norm = normalize_name(name)
        parsed_opts = parse_slot_opts(opts)
        {norm, Map.put(parsed_opts, :name, norm)}

      slot_name when is_atom(slot_name) or is_binary(slot_name) ->
        norm = normalize_name(slot_name)

        {norm,
         %{
           name: norm,
           initargs: [],
           initform_fun: nil,
           initform_ast: nil,
           accessors: [],
           readers: [],
           writers: [],
           type: :t,
           allocation: :instance
         }}

      slot_def when is_list(slot_def) ->
        [name | opts] = slot_def
        norm = normalize_name(name)
        parsed_opts = parse_slot_opts(opts)
        {norm, Map.put(parsed_opts, :name, norm)}

      {name, opts} ->
        norm = normalize_name(name)
        {norm, Map.put(opts, :name, norm)}
    end)
    |> Map.new()
  end

  defp parse_slot_opts(opts) do
    Enum.chunk_every(opts, 2)
    |> Enum.reduce(
      %{
        initargs: [],
        initform_fun: nil,
        initform_ast: nil,
        accessors: [],
        readers: [],
        writers: [],
        type: :t,
        allocation: :instance
      },
      fn
        [key, val], acc ->
          k_str =
            case key do
              {:lit, k} -> to_string(k)
              {:keyword, _, k} -> to_string(k)
              {:id, _, [k]} -> to_string(k)
              _ -> to_string(key)
            end
            |> String.downcase()
            |> String.trim_leading(":")
            |> String.split(".", parts: 2)
            |> List.last()

          case k_str do
            "initarg" ->
              v_val =
                case val do
                  {:lit, v} -> v
                  {:keyword, _, v} -> v
                  {:id, _, [v]} -> v
                  {:atom, _, v} -> v
                  _ -> val
                end

              norm_kw =
                case v_val do
                  {:keyword, _, v} -> v
                  {:id, _, [v]} -> v
                  {:lit, v} -> v
                  {:atom, _, v} -> v
                  _ -> v_val
                end
                |> to_string()
                |> String.trim_leading(":")
                |> String.downcase()
                |> String.split(".", parts: 2)
                |> List.last()
                |> String.replace("-", "_")
                |> String.to_atom()

              Map.update!(acc, :initargs, &(&1 ++ [norm_kw]))

            k when k in ["initform", "initform_fun"] ->
              if is_function(val, 0) do
                Map.put(acc, :initform_fun, val)
              else
                acc
                |> Map.put(:initform_ast, val)
                |> Map.put(:initform_fun, compile_initform_fun(val))
              end

            "accessor" ->
              acc_name = normalize_name(val)
              Map.update!(acc, :accessors, &[acc_name | &1])

            "reader" ->
              r_name = normalize_name(val)
              Map.update!(acc, :readers, &[r_name | &1])

            "writer" ->
              w_name = normalize_name(val)
              Map.update!(acc, :writers, &[w_name | &1])

            "type" ->
              type_spec =
                case val do
                  {:list, _, _} -> ExLisp.Macro.ast_to_lisp_data(val)
                  {:lit, _} -> normalize_name(val)
                  {:id, _, _} -> normalize_name(val)
                  _ -> val
                end

              Map.put(acc, :type, type_spec)

            "allocation" ->
              Map.put(acc, :allocation, normalize_name(val))

            _ ->
              acc
          end

        _, acc ->
          acc
      end
    )
  end

  defp compile_initform_fun(ast) do
    eval_ast =
      if ast != [] and is_list(ast) and not is_list(hd(ast)) do
        ExLisp.Macro.lisp_data_to_ast(ast)
      else
        ast
      end

    fn ->
      try do
        ExLisp.Evaluator.eval(eval_ast, %{}) |> ExLisp.Builtins.unwrap_mv_primary()
      rescue
        _ -> ast
      end
    end
  end

  defp inherit_slots(cpl, direct_slots) do
    # Traverse CPL in reverse (:t -> supers -> direct) to merge slots
    cpl
    |> Enum.reverse()
    |> Enum.reduce(%{}, fn class, acc ->
      case find_class(class) do
        %{slots: parent_slots} ->
          Map.merge(acc, parent_slots, fn _k, p_slot, c_slot ->
            merge_slot_definition(p_slot, c_slot)
          end)

        _ ->
          acc
      end
    end)
    |> Map.merge(direct_slots, fn _k, p_slot, c_slot ->
      merge_slot_definition(p_slot, c_slot)
    end)
  end

  defp merge_slot_definition(parent_slot, child_slot) do
    %{
      name: child_slot.name,
      initargs: Enum.uniq((child_slot[:initargs] || []) ++ (parent_slot[:initargs] || [])),
      initform_fun: child_slot[:initform_fun] || parent_slot[:initform_fun],
      initform_ast: child_slot[:initform_ast] || parent_slot[:initform_ast],
      accessors: Enum.uniq((child_slot[:accessors] || []) ++ (parent_slot[:accessors] || [])),
      readers: Enum.uniq((child_slot[:readers] || []) ++ (parent_slot[:readers] || [])),
      writers: Enum.uniq((child_slot[:writers] || []) ++ (parent_slot[:writers] || [])),
      type: child_slot[:type] || parent_slot[:type] || :t,
      allocation: child_slot[:allocation] || parent_slot[:allocation] || :instance
    }
  end

  defp register_slot_methods(class_name, slots) do
    Enum.each(slots, fn {_name, slot_def} ->
      slot_sym = slot_def.name

      # Readers
      readers = (slot_def[:readers] || []) ++ (slot_def[:accessors] || [])

      Enum.each(readers, fn r_name ->
        register_method(r_name, nil, [class_name], fn inst ->
          slot_value(inst, slot_sym)
        end)
      end)

      # Accessors setf
      accessors = slot_def[:accessors] || []

      Enum.each(accessors, fn acc_name ->
        setf_name = :"setf_#{acc_name}"

        register_method(setf_name, nil, [:t, class_name], fn val, inst ->
          set_slot_value(inst, slot_sym, val)
        end)
      end)

      # Writers
      writers = slot_def[:writers] || []

      Enum.each(writers, fn w_name ->
        register_method(w_name, nil, [:t, class_name], fn val, inst ->
          set_slot_value(inst, slot_sym, val)
        end)

        setf_name = :"setf_#{w_name}"

        register_method(setf_name, nil, [:t, class_name], fn val, inst ->
          set_slot_value(inst, slot_sym, val)
        end)
      end)
    end)
  end

  # --- Instance Operations ---

  @doc """
  Creates a new CLOS instance.
  """
  def make_instance(class_name_or_obj, initargs \\ []) do
    ensure_tables()

    class_name =
      case class_name_or_obj do
        %{name: n} -> n
        n when is_atom(n) or is_binary(n) -> normalize_name(n)
        _ -> :standard_object
      end

    class_info = find_class(class_name)
    slots = if class_info, do: class_info.slots, else: %{}

    ordered_initargs = normalize_initarg_pairs(initargs)
    init_map = parse_initargs_kv(initargs) |> add_default_initargs(class_info)

    tid = :ets.new(:lisp_instance, [:set, :public])
    :ets.insert(tid, {:"$clos_class", class_name})

    Enum.each(slots, fn {slot_name, slot_def} ->
      # Check if any initarg matches
      init_val =
        Enum.find_value(ordered_initargs, fn {initarg, val} ->
          if initarg in (slot_def[:initargs] || []) do
            {:ok, val}
          end
        end) ||
          Enum.find_value(slot_def[:initargs] || [], fn initarg ->
            case Map.fetch(init_map, initarg) do
              {:ok, val} -> {:ok, val}
              :error -> nil
            end
          end)

      case init_val do
        {:ok, val} ->
          :ets.insert(tid, {slot_name, val})

        nil ->
          # Check initform
          if is_function(slot_def[:initform_fun], 0) do
            val = slot_def[:initform_fun].()
            :ets.insert(tid, {slot_name, val})
          end
      end
    end)

    # Also insert any leftover explicit initargs as slots (e.g. dynamic slots)
    Enum.each(init_map, fn {k, v} ->
      if not :ets.member(tid, k) do
        :ets.insert(tid, {k, v})
      end
    end)

    inst = {:instance, class_name, tid}

    # Call initialize-instance if defined
    try do
      if generic_defined?(:initialize_instance) or generic_defined?(:"initialize-instance") do
        init_gen_name =
          if generic_defined?(:initialize_instance),
            do: :initialize_instance,
            else: :"initialize-instance"

        apply_generic(init_gen_name, [inst, initargs])
      end
    rescue
      _ -> :ok
    end

    inst
  end

  @doc """
  Allocates an instance without performing initialization.
  """
  def allocate_instance(class) do
    class_name =
      case class_object(class) do
        %{name: name} -> name
      end

    tid = :ets.new(:lisp_instance, [:set, :public])
    :ets.insert(tid, {:"$clos_class", class_name})
    {:instance, class_name, tid}
  end

  def initialize_instance(instance, initargs \\ []) do
    shared_initialize(instance, :t, initargs)
    maybe_call_initialization_generic(:initialize_instance, instance, initargs)
    instance
  end

  def reinitialize_instance(instance, initargs \\ []) do
    shared_initialize(instance, nil, initargs)
    maybe_call_initialization_generic(:reinitialize_instance, instance, initargs)
    instance
  end

  @doc """
  Initializes the named slots from initargs and, when requested, their initforms.
  `slot_names` is `:t` for all slots, nil for no initforms, or a list of slot names.
  """
  def shared_initialize(instance, slot_names \\ :t, initargs \\ [])

  def shared_initialize({:instance, _class, tid} = instance, slot_names, initargs) do
    class_info = find_class(instance_class(instance))
    init_map = parse_initargs_kv(initargs)

    if class_info do
      Enum.each(class_info.slots, fn {slot_name, slot_def} ->
        explicit =
          Enum.find_value(slot_def[:initargs] || [], fn initarg ->
            case Map.fetch(init_map, initarg) do
              {:ok, value} -> {:ok, value}
              :error -> nil
            end
          end)

        should_initform? =
          slot_names == :t or
            (is_list(slot_names) and
               normalize_slot_name(slot_name) in Enum.map(slot_names, &normalize_slot_name/1))

        case {explicit, should_initform?, slot_def[:initform_fun]} do
          {{:ok, value}, _, _} ->
            :ets.insert(tid, {slot_name, value})

          {nil, true, initfun} when is_function(initfun, 0) ->
            unless :ets.member(tid, slot_name) do
              :ets.insert(tid, {slot_name, initfun.()})
            end

          _ ->
            :ok
        end
      end)
    end

    Enum.each(init_map, fn {key, value} ->
      if not :ets.member(tid, key), do: :ets.insert(tid, {key, value})
    end)

    instance
  end

  def shared_initialize(other, _slot_names, _initargs), do: other

  def update_instance_for_different_class(previous, instance, initargs \\ []) do
    shared_values =
      case {previous, instance} do
        {{:instance, _, previous_tid}, {:instance, _, tid}} ->
          old_slots = instance_slot_values(previous)
          new_slots = (find_class(instance_class(instance)) || %{slots: %{}}).slots

          Enum.each(old_slots, fn {name, value} ->
            if Map.has_key?(new_slots, name), do: :ets.insert(tid, {name, value})
          end)

          :ets.insert(tid, {:"$clos_class", instance_class(instance)})
          previous_tid

        _ ->
          nil
      end

    _ = shared_values
    shared_initialize(instance, :t, initargs)

    maybe_call_update_generic(:update_instance_for_different_class, [previous, instance, initargs])

    instance
  end

  def update_instance_for_redefined_class(
        instance,
        added_slots \\ [],
        discarded_slots \\ [],
        property_list \\ []
      ) do
    class_info = find_class(instance_class(instance))

    if class_info do
      Enum.each(added_slots, fn slot ->
        name =
          case slot do
            %{name: n} -> n
            n -> normalize_slot_name(n)
          end

        with %{^name => definition} <- class_info.slots,
             true <- is_function(definition[:initform_fun], 0),
             false <- slot_boundp(instance, name) == :t do
          set_slot_value(instance, name, definition.initform_fun.())
        else
          _ -> :ok
        end
      end)

      Enum.each(discarded_slots, &set_slot_value(instance, &1, nil))
    end

    maybe_call_update_generic(:update_instance_for_redefined_class, [
      instance,
      added_slots,
      discarded_slots,
      property_list
    ])

    instance
  end

  def change_class({:instance, _old_class, tid} = instance, new_class, initargs \\ []) do
    previous_values = instance_slot_values(instance)
    class_name = class_object(new_class).name
    old_class = instance_class(instance)
    new_slots = class_object(new_class).slots

    :ets.delete_all_objects(tid)
    :ets.insert(tid, {:"$clos_class", class_name})

    Enum.each(previous_values, fn {name, value} ->
      if Map.has_key?(new_slots, name), do: :ets.insert(tid, {name, value})
    end)

    previous =
      previous_values
      |> Enum.reduce(allocate_instance(old_class), fn {name, value}, acc ->
        set_slot_value(acc, name, value)
      end)

    update_instance_for_different_class(previous, instance, initargs)
    instance
  end

  def make_instances_obsolete(class) do
    normalized = class_name(class)

    if normalized do
      :persistent_term.put(
        {:exlisp_clos_obsolete, normalized},
        System.unique_integer([:positive])
      )

      normalized
    else
      nil
    end
  end

  def make_load_form(object, environment \\ nil) do
    case maybe_load_form_generic(object, environment) do
      {:ok, result} ->
        result

      :error ->
        case object do
          {:instance, _class, _tid} ->
            class = instance_class(object)
            initargs = load_form_initargs(object)
            [:_values_, [[:make_instance, class | initargs], nil]]

          _ ->
            [:_values_, [object, nil]]
        end
    end
  end

  def make_load_form_saving_slots(
        object,
        environment \\ nil,
        slot_names \\ nil
      ) do
    _ = environment
    class = instance_class(object)

    names =
      cond do
        slot_names in [nil, :t] -> nil
        true -> Enum.map(slot_names, &normalize_slot_name/1)
      end

    initargs = load_form_initargs(object, names)
    creation = [:make_instance, class | initargs]
    [:_values_, [creation, nil]]
  end

  defp maybe_load_form_generic(object, environment) do
    if generic_defined?(:make_load_form) do
      {:ok, apply_generic(:make_load_form, [object, environment])}
    else
      :error
    end
  rescue
    _ -> :error
  end

  defp load_form_initargs(instance, selected_names \\ nil) do
    slots = instance_slot_values(instance)

    class_slots =
      case find_class(instance_class(instance)) do
        %{slots: map} -> map
        _ -> %{}
      end

    slots
    |> Enum.filter(fn {name, _value} ->
      selected_names == nil or name in selected_names
    end)
    |> Enum.flat_map(fn {name, value} ->
      case Map.get(class_slots, name) do
        %{initargs: [initarg | _]} -> [initarg, value]
        _ -> [name, value]
      end
    end)
  end

  defp instance_slot_values({:instance, _class, tid}) do
    :ets.tab2list(tid)
    |> Enum.reject(fn {name, _value} -> name == :"$clos_class" end)
  end

  defp instance_slot_values(_), do: []

  defp instance_class({:instance, class, tid}) do
    case :ets.lookup(tid, :"$clos_class") do
      [{:"$clos_class", value}] -> value
      _ -> class
    end
  end

  defp instance_class(%{name: name}), do: name
  defp instance_class(other), do: normalize_name(other)

  defp maybe_call_initialization_generic(kind, instance, initargs) do
    if generic_defined?(kind) do
      apply_generic(kind, [instance, initargs])
    end

    instance
  rescue
    _ -> instance
  end

  defp maybe_call_update_generic(kind, args) do
    if generic_defined?(kind), do: apply_generic(kind, args)
  rescue
    _ -> nil
  end

  defp parse_initargs_kv(initargs) when is_map(initargs) do
    Enum.reduce(initargs, %{}, fn {k, v}, acc ->
      norm_k =
        k
        |> to_string()
        |> String.trim_leading(":")
        |> String.downcase()
        |> String.replace("-", "_")
        |> String.to_atom()

      Map.put_new(acc, norm_k, v)
    end)
  end

  defp parse_initargs_kv(initargs) when is_list(initargs) do
    cond do
      Keyword.keyword?(initargs) or match?([head | _] when is_tuple(head), initargs) ->
        Enum.reduce(initargs, %{}, fn
          {k, v}, acc ->
            norm_k =
              k
              |> to_string()
              |> String.trim_leading(":")
              |> String.downcase()
              |> String.replace("-", "_")
              |> String.to_atom()

            Map.put_new(acc, norm_k, v)

          _, acc ->
            acc
        end)

      true ->
        Enum.chunk_every(initargs, 2)
        |> Enum.reduce(%{}, fn
          [k, v], acc ->
            norm_k =
              k
              |> to_string()
              |> String.trim_leading(":")
              |> String.downcase()
              |> String.replace("-", "_")
              |> String.to_atom()

            Map.put_new(acc, norm_k, v)

          _, acc ->
            acc
        end)
    end
  end

  defp parse_initargs_kv(_), do: %{}

  defp normalize_initarg_pairs(initargs) when is_list(initargs) do
    cond do
      Keyword.keyword?(initargs) or match?([head | _] when is_tuple(head), initargs) ->
        Enum.flat_map(initargs, fn
          {key, val} -> [{normalize_initarg_name(key), val}]
          _ -> []
        end)

      true ->
        initargs
        |> Enum.chunk_every(2)
        |> Enum.flat_map(fn
          [key, val] -> [{normalize_initarg_name(key), val}]
          _ -> []
        end)
    end
  end

  defp normalize_initarg_pairs(initargs) when is_map(initargs) do
    Enum.map(initargs, fn {key, val} -> {normalize_initarg_name(key), val} end)
  end

  defp normalize_initarg_pairs(_), do: []

  defp add_default_initargs(init_map, %{options: options}) do
    defaults =
      Enum.find_value(options, fn
        [key | values] ->
          key_name =
            key
            |> to_string()
            |> String.downcase()
            |> String.trim_leading(":")
            |> String.split(".", parts: 2)
            |> List.last()

          if key_name == "default_initargs", do: values

        _ ->
          nil
      end) || []

    defaults
    |> Enum.chunk_every(2)
    |> Enum.reduce(init_map, fn
      [key, form], acc ->
        normalized = normalize_initarg_name(key)

        if Map.has_key?(acc, normalized) do
          acc
        else
          Map.put(acc, normalized, eval_initform(form))
        end

      _, acc ->
        acc
    end)
  end

  defp add_default_initargs(init_map, _), do: init_map

  defp normalize_initarg_name(name) do
    name
    |> to_string()
    |> String.trim_leading(":")
    |> String.downcase()
    |> String.split(".", parts: 2)
    |> List.last()
    |> String.replace("-", "_")
    |> String.to_atom()
  end

  defp eval_initform(form) do
    compile_initform_fun(form).()
  end

  def slot_value({:instance, _class, tid}, slot_name) do
    norm = normalize_slot_name(slot_name)

    case :ets.lookup(tid, norm) do
      [{^norm, val}] -> val
      [] -> nil
    end
  end

  def slot_value({:struct, name, tid}, slot_name),
    do: ExLisp.Builtins.get_struct_slot({:struct, name, tid}, slot_name)

  def slot_value(_other, _slot), do: nil

  def set_slot_value({:instance, _class, tid}, slot_name, val) do
    norm = normalize_slot_name(slot_name)
    :ets.insert(tid, {norm, val})
    val
  end

  def set_slot_value({:struct, name, tid}, slot_name, val),
    do: ExLisp.Builtins.set_struct_slot({:struct, name, tid}, slot_name, val)

  def set_slot_value(_other, _slot, val), do: val

  def slot_boundp({:instance, _class, tid}, slot_name) do
    norm = normalize_slot_name(slot_name)
    if :ets.member(tid, norm), do: :t, else: nil
  end

  def slot_boundp(_other, _slot), do: nil

  def slot_makunbound({:instance, _class, tid} = inst, slot_name) do
    norm = normalize_slot_name(slot_name)
    :ets.delete(tid, norm)
    inst
  end

  def slot_makunbound(other, _slot), do: other

  def slot_exists_p({:instance, _class_name, _tid} = instance, slot_name) do
    norm = normalize_slot_name(slot_name)
    class_info = find_class(instance_class(instance))
    if class_info != nil and Map.has_key?(class_info.slots, norm), do: :t, else: nil
  end

  def slot_exists_p(_other, _slot), do: nil

  def class_of({:instance, _class_name, _tid} = instance), do: instance_class(instance)
  def class_of({:struct, struct_name, _tid}), do: struct_name
  def class_of(%ExLisp.Character{}), do: :character
  def class_of(%ExLisp.Package{}), do: :package
  def class_of(%ExLisp.Pathname{}), do: :pathname

  def class_of(%ExLisp.Stream{type: type}) do
    case type do
      :broadcast -> :broadcast_stream
      :concatenated -> :concatenated_stream
      :echo -> :echo_stream
      :file -> :file_stream
      type when type in [:string_input, :string_output] -> :string_stream
      :synonym -> :synonym_stream
      :two_way -> :two_way_stream
      _ -> :stream
    end
  end

  def class_of(%ExLisp.Closure{name: name}) do
    if generic_function_p(name) == :t, do: :standard_generic_function, else: :function
  end

  def class_of(%{generic: generic, qualifier: _qualifier, specializers: _specializers}),
    do: if(find_generic(generic), do: :standard_method, else: :t)

  def class_of(%{name: name, cpl: _cpl}) do
    if name in [
         :t,
         :standard_object,
         :structure_object,
         :number,
         :integer,
         :fixnum,
         :bignum,
         :float,
         :ratio,
         :symbol,
         :keyword,
         :string,
         :character,
         :list,
         :cons,
         :null,
         :hash_table,
         :function,
         :bit_vector,
         :vector,
         :array,
         :sequence,
         :package,
         :pathname,
         :random_state,
         :readtable,
         :stream
       ],
       do: :built_in_class,
       else: :standard_class
  end

  def class_of(val) when is_integer(val), do: :integer
  def class_of(val) when is_float(val), do: :float
  def class_of(%ExLisp.Ratio{}), do: :ratio
  def class_of(val) when is_binary(val), do: :string

  def class_of(val) when is_atom(val) do
    cond do
      val in [nil, nil, []] -> :null
      BuiltinFunction.builtin?(val) or ExLisp.Env.has_fun?(val) -> :function
      ExLisp.Env.keyword?(val) -> :keyword
      true -> :symbol
    end
  end

  def class_of(val) when is_list(val), do: :cons
  def class_of({:array, _, _}), do: :array
  def class_of({:bit_vector, _}), do: :bit_vector
  def class_of({:hash_table, _, _}), do: :hash_table
  def class_of({:random_state, _}), do: :random_state
  def class_of({:readtable, _}), do: :readtable
  def class_of(val) when is_map(val), do: :hash_table
  def class_of(val) when is_function(val), do: :function
  def class_of(_), do: :t

  def subclassp(sub, super) do
    sub_norm = normalize_name(sub)
    super_norm = normalize_name(super)

    if sub_norm == super_norm do
      :t
    else
      cpl = get_cpl(sub_norm)
      if super_norm in cpl, do: :t, else: nil
    end
  end

  def type_matches_clos?(expected_type, arg) do
    exp_norm = normalize_name(expected_type)

    if exp_norm in [:t, :_] do
      true
    else
      actual_class = class_of(arg)

      if actual_class == exp_norm do
        true
      else
        cpl = get_cpl(actual_class)
        exp_norm in cpl or ExLisp.Type.typep(arg, exp_norm)
      end
    end
  end

  # --- Generic Functions and Method Dispatch ---

  @doc """
  Registers a generic function definition.
  """
  def register_generic(name, lambda_list \\ [], options \\ []) do
    ensure_tables()
    gen_name = normalize_name(name)

    info = %{
      name: gen_name,
      lambda_list: lambda_list,
      options: options
    }

    :persistent_term.put({:exlisp_clos_generic, gen_name}, info)
    ensure_generic_dispatcher(gen_name)
    gen_name
  end

  def generic_defined?(name) do
    ensure_tables()
    gen_name = normalize_name(name)
    :persistent_term.get({:exlisp_clos_generic, gen_name}, :__not_found__) != :__not_found__
  end

  @doc """
  Registers a method on a generic function.
  qualifier can be nil (primary), :before, :after, :around.
  specializers is a list of type names or {:eql, value}.
  fun is (args -> result).
  """
  def register_method(name, qualifier, specializers, fun)
      when is_atom(name) and is_list(specializers) and
             (is_function(fun) or is_struct(fun, ExLisp.Closure)) do
    ensure_tables()
    gen_name = normalize_name(name)
    norm_qualifier = normalize_qualifier(qualifier)
    norm_specializers = Enum.map(specializers, &normalize_specializer/1)

    unless generic_defined?(gen_name) do
      register_generic(gen_name, List.duplicate(:t, length(norm_specializers)))
    end

    key = {:exlisp_clos_methods, gen_name}
    current_methods = :persistent_term.get(key, [])

    method_entry = %{
      qualifier: norm_qualifier,
      specializers: norm_specializers,
      fun: fun,
      generic: gen_name
    }

    updated_methods =
      [
        method_entry
        | Enum.reject(current_methods, fn m ->
            m.qualifier == norm_qualifier and m.specializers == norm_specializers
          end)
      ]

    :persistent_term.put(key, updated_methods)
    ensure_generic_dispatcher(gen_name)
    gen_name
  end

  defp normalize_qualifier(nil), do: :primary
  defp normalize_qualifier(:primary), do: :primary

  defp normalize_qualifier(q) when is_atom(q) do
    case q |> Atom.to_string() |> String.downcase() |> String.trim_leading(":") do
      "before" -> :before
      "after" -> :after
      "around" -> :around
      _ -> :primary
    end
  end

  defp normalize_qualifier(_), do: :primary

  defp normalize_specializer({:eql, val}), do: {:eql, val}
  defp normalize_specializer(%{name: name}), do: normalize_name(name)
  defp normalize_specializer(s) when is_atom(s) or is_binary(s), do: normalize_name(s)
  defp normalize_specializer(other), do: other

  defp ensure_generic_dispatcher(gen_name) do
    dispatcher = fn args ->
      apply_generic(gen_name, args)
    end

    closure = %ExLisp.Closure{
      fun: dispatcher,
      name: gen_name,
      variadic: true
    }

    ExLisp.Env.put_fun(gen_name, closure)
  end

  @doc """
  Applies a generic function using the Standard Method Combination.
  """
  def apply_generic(gen_name, args) do
    ensure_tables()
    key = {:exlisp_clos_methods, normalize_name(gen_name)}
    methods = :persistent_term.get(key, [])

    applicable = find_applicable_methods(methods, args)

    if Enum.empty?(applicable) do
      raise RuntimeError,
            "No applicable method for #{inspect(gen_name)} with arguments #{inspect(args)}"
    end

    if method_combination_type(generic_function_method_combination(gen_name)) == :list do
      selected =
        case Enum.filter(applicable, &(&1.qualifier == :list)) do
          [] -> Enum.filter(applicable, &(&1.qualifier == :primary))
          methods -> methods
        end

      Enum.map(selected, &invoke_method(&1, args, []))
    else
      apply_standard_method_combination(gen_name, applicable, args)
    end
  end

  defp apply_standard_method_combination(gen_name, applicable, args) do
    # Group sorted applicable methods by qualifier
    around_methods = Enum.filter(applicable, &(&1.qualifier == :around))
    before_methods = Enum.filter(applicable, &(&1.qualifier == :before))
    primary_methods = Enum.filter(applicable, &(&1.qualifier == :primary))
    after_methods = Enum.filter(applicable, &(&1.qualifier == :after)) |> Enum.reverse()

    if Enum.empty?(primary_methods) and Enum.empty?(around_methods) do
      raise RuntimeError,
            "No primary or around method for #{inspect(gen_name)} with arguments #{inspect(args)}"
    end

    # Execution builder:
    # 1. Main core: run all :before, then primary chain, then all :after, return primary result.
    run_main_core = fn current_args ->
      Enum.each(before_methods, fn m -> invoke_method(m, current_args, []) end)
      primary_result = execute_primary_chain(primary_methods, current_args)
      Enum.each(after_methods, fn m -> invoke_method(m, current_args, []) end)
      primary_result
    end

    # If around methods exist, wrap main core in around chain
    if Enum.empty?(around_methods) do
      run_main_core.(args)
    else
      execute_around_chain(around_methods, run_main_core, args)
    end
  end

  defp execute_primary_chain([], _args) do
    raise RuntimeError, "No more next methods in primary chain"
  end

  defp execute_primary_chain([head | rest], args) do
    invoke_method(head, args, rest)
  end

  defp execute_around_chain([], main_core, args) do
    main_core.(args)
  end

  defp execute_around_chain([head | rest], main_core, args) do
    next_around_fn = fn next_args ->
      execute_around_chain(rest, main_core, next_args)
    end

    pseudo_next = %{
      qualifier: :around,
      specializers: [],
      fun: fn
        next_args when is_list(next_args) ->
          next_around_fn.(next_args)

        single_arg ->
          next_around_fn.([single_arg])
      end
    }

    invoke_method(head, args, [pseudo_next])
  end

  defp invoke_method(method, args, next_methods) do
    # Store next_methods in process dictionary for call-next-method / next-method-p
    prev_next = Process.get(:exlisp_clos_next_methods, :none)
    prev_args = Process.get(:exlisp_clos_current_args, :none)

    Process.put(:exlisp_clos_next_methods, next_methods)
    Process.put(:exlisp_clos_current_args, args)

    try do
      fun = method.fun

      cond do
        match?(%ExLisp.Closure{}, fun) ->
          ExLisp.Builtins.invoke_fn(fun, args)

        is_function(fun, length(args)) ->
          apply(fun, args)

        is_function(fun, 1) ->
          fun.(args)

        true ->
          apply(fun, args)
      end
    after
      if prev_next == :none do
        Process.delete(:exlisp_clos_next_methods)
      else
        Process.put(:exlisp_clos_next_methods, prev_next)
      end

      if prev_args == :none do
        Process.delete(:exlisp_clos_current_args)
      else
        Process.put(:exlisp_clos_current_args, prev_args)
      end
    end
  end

  @doc """
  Invokes the next method in the current method combination chain.
  """
  def call_next_method(custom_args \\ nil) do
    case Process.get(:exlisp_clos_next_methods, []) do
      [] ->
        raise RuntimeError, "No next method available for call-next-method"

      [next_method | remaining] ->
        args =
          if custom_args != nil and custom_args != [],
            do: custom_args,
            else: Process.get(:exlisp_clos_current_args, [])

        invoke_method(next_method, args, remaining)
    end
  end

  def call_method(method, args \\ []) do
    invoke_method(method, List.wrap(args), [])
  end

  @doc """
  Returns :t if a next method is available, nil otherwise.
  """
  def next_method_p do
    case Process.get(:exlisp_clos_next_methods, []) do
      [] -> nil
      [_ | _] -> :t
      _ -> nil
    end
  end

  @doc "Returns a generic function's method objects."
  def generic_function_methods(generic) do
    :persistent_term.get({:exlisp_clos_methods, generic_name(generic)}, [])
  end

  def find_method(generic, qualifiers \\ [], specializers \\ [], errorp \\ :t) do
    wanted_qualifiers =
      case qualifiers do
        nil -> []
        :primary -> []
        [] -> []
        list when is_list(list) -> Enum.map(list, &normalize_qualifier/1)
        one -> [normalize_qualifier(one)]
      end

    wanted_specializers =
      Enum.map(List.wrap(specializers), &normalize_specializer/1)

    method =
      generic_function_methods(generic)
      |> Enum.find(fn m ->
        method_qualifiers(m) == wanted_qualifiers and m.specializers == wanted_specializers
      end)

    if method == nil and errorp in [:t, true] do
      raise ArgumentError, "No matching method on #{inspect(generic)}"
    else
      method
    end
  end

  def remove_method(generic, method) do
    name = generic_name(generic)
    key = {:exlisp_clos_methods, name}
    methods = :persistent_term.get(key, [])

    case Enum.find(methods, fn candidate ->
           candidate == method or method_identity(candidate) == method_identity(method)
         end) do
      nil ->
        nil

      found ->
        :persistent_term.put(key, List.delete(methods, found))
        if generic_defined?(name), do: ensure_generic_dispatcher(name)
        generic
    end
  end

  def add_method(generic, method) do
    name = generic_name(generic)
    key = {:exlisp_clos_methods, name}
    methods = :persistent_term.get(key, [])
    normalized = Map.merge(method, %{generic: name})
    :persistent_term.put(key, [normalized | Enum.reject(methods, &(&1 == normalized))])
    unless generic_defined?(name), do: register_generic(name)
    ensure_generic_dispatcher(name)
    generic
  end

  def methodp(%{qualifier: qualifier, specializers: specializers, fun: fun})
      when is_list(specializers) and
             (is_function(fun) or is_struct(fun, ExLisp.Closure)),
      do: if(is_atom(qualifier), do: :t, else: nil)

  def methodp(_), do: nil

  def generic_function_p(generic) do
    lisp_bool(find_generic(generic) != nil)
  end

  def ensure_generic_function(name, lambda_list \\ [], options \\ []) do
    normalized = generic_name(name)

    case find_generic(normalized) do
      nil ->
        register_generic(normalized, lambda_list, options)
        find_generic(normalized)

      generic ->
        generic
    end
  end

  def method_qualifiers(%{qualifier: :primary}), do: []
  def method_qualifiers(%{qualifier: qualifier}), do: [qualifier]
  def method_qualifiers(_), do: []
  def method_specializers(%{specializers: specializers}), do: specializers
  def method_specializers(_), do: []
  def method_generic_function(%{generic: generic}), do: find_generic(generic)
  def method_generic_function(_), do: nil
  def method_function(%{fun: fun}), do: fun
  def method_function(_), do: nil

  def function_keywords(method) do
    key_args =
      case method do
        %{lambda_list: lambda_list} -> lambda_list
        %{ast: ast} -> ast
        _ -> []
      end

    [:_values_, [extract_keyword_names(key_args), nil]]
  end

  def function_lambda_expression(function) do
    case function do
      %ExLisp.Closure{ast: ast, fun: fun, env: env} ->
        [:_values_, [ast, fun != nil, env != %{}]]

      fun when is_function(fun) ->
        module = :erlang.fun_info(fun, :module) |> elem(1)
        name = :erlang.fun_info(fun, :name) |> elem(1)
        [:_values_, [nil, module != nil or name != nil, nil]]

      symbol ->
        [:_values_, [ExLisp.Env.get_fun_ast(normalize_name(symbol)), nil, nil]]
    end
  end

  defp extract_keyword_names({:list, _, elements}),
    do:
      elements
      |> Enum.drop_while(&(LispBeam.extract_symbol_name(&1) not in [:&, :"&key"]))
      |> extract_keyword_names()

  defp extract_keyword_names(elements) when is_list(elements) do
    elements
    |> Enum.drop_while(&(LispBeam.extract_symbol_name(&1) != :"&key"))
    |> Enum.drop(1)
    |> Enum.map(fn
      {:list, _, [name | _]} -> LispBeam.extract_symbol_name(name)
      name -> LispBeam.extract_symbol_name(name)
    end)
    |> Enum.take_while(&(&1 not in [:"&allow-other-keys", :"&aux", :"&rest"]))
  end

  defp extract_keyword_names(_), do: []

  def generic_function_name(generic) do
    case find_generic(generic) do
      %{name: name} -> name
      _ -> generic_name(generic)
    end
  end

  def generic_function_lambda_list(generic) do
    case find_generic(generic) do
      %{lambda_list: lambda_list} -> lambda_list
      _ -> nil
    end
  end

  def generic_function_method_combination(generic) do
    options =
      case find_generic(generic) do
        %{options: options} -> options
        _ -> []
      end

    case option_value(options, :method_combination) do
      nil -> :standard
      combination -> combination
    end
  end

  def compute_applicable_methods(generic, args) do
    generic_function_methods(generic)
    |> find_applicable_methods(args)
  end

  def compute_applicable_methods(generic, args, next_method_context)
      when is_boolean(next_method_context) or is_atom(next_method_context) do
    _ = next_method_context
    compute_applicable_methods(generic, args)
  end

  def no_applicable_method(generic, args) do
    raise RuntimeError,
          "No applicable method for #{inspect(generic_function_name(generic))} with arguments #{inspect(args)}"
  end

  def method_combination_type(combination) when is_atom(combination), do: combination
  def method_combination_type(%{type: type}), do: type
  def method_combination_type(%{name: name}), do: name
  def method_combination_type(_), do: :standard
  def method_combination_options(%{options: options}), do: options
  def method_combination_options(options) when is_list(options), do: options
  def method_combination_options(_), do: []

  def standard_method_combination, do: %{type: :standard, options: []}

  def find_generic(name) do
    normalized = generic_name(name)
    :persistent_term.get({:exlisp_clos_generic, normalized}, nil)
  end

  defp generic_name(%{name: name}), do: normalize_name(name)
  defp generic_name(name), do: normalize_name(name)

  defp method_identity(method) do
    case method do
      %{qualifier: qualifier, specializers: specializers} ->
        {normalize_qualifier(qualifier), Enum.map(specializers, &normalize_specializer/1)}

      _ ->
        nil
    end
  end

  defp option_value(options, key) do
    cond do
      is_map(options) ->
        Map.get(options, key)

      Keyword.keyword?(options) ->
        Keyword.get(options, key)

      is_list(options) ->
        Enum.find_value(options, fn
          [k, value] ->
            if normalize_name(k) == key, do: value

          {k, value} ->
            if normalize_name(k) == key, do: value

          _ ->
            nil
        end)

      true ->
        nil
    end
  end

  # --- Method Applicability and Specificity Sorting ---

  defp find_applicable_methods(methods, args) do
    methods
    |> Enum.filter(fn m -> method_applicable?(m.specializers, args) end)
    |> Enum.sort(fn m1, m2 -> method_more_specific?(m1.specializers, m2.specializers, args) end)
  end

  defp method_applicable?(specializers, args) do
    length(specializers) <= length(args) and
      Enum.zip(specializers, args)
      |> Enum.all?(fn {spec, arg} -> specializer_matches?(spec, arg) end)
  end

  defp specializer_matches?({:eql, val}, arg), do: val == arg
  defp specializer_matches?(spec, arg), do: type_matches_clos?(spec, arg)

  defp method_more_specific?([], [], _args), do: true
  defp method_more_specific?([], _s2, _args), do: false
  defp method_more_specific?(_s1, [], _args), do: true

  defp method_more_specific?([spec1 | rest1], [spec2 | rest2], [arg | rest_args]) do
    case compare_specializer(spec1, spec2, arg) do
      :greater -> true
      :lesser -> false
      :equal -> method_more_specific?(rest1, rest2, rest_args)
    end
  end

  defp method_more_specific?([_ | rest1], [_ | rest2], []) do
    method_more_specific?(rest1, rest2, [])
  end

  defp compare_specializer(s, s, _arg), do: :equal
  defp compare_specializer({:eql, _}, _other, _arg), do: :greater
  defp compare_specializer(_other, {:eql, _}, _arg), do: :lesser
  defp compare_specializer(s, :t, _arg) when s != :t, do: :greater
  defp compare_specializer(:t, s, _arg) when s != :t, do: :lesser

  defp compare_specializer(s1, s2, arg) do
    cpl = get_cpl(class_of(arg))
    idx1 = Enum.find_index(cpl, &(&1 == s1)) || 999_999
    idx2 = Enum.find_index(cpl, &(&1 == s2)) || 999_999

    cond do
      idx1 < idx2 -> :greater
      idx1 > idx2 -> :lesser
      true -> :equal
    end
  end

  # --- Helper functions ---

  defp normalize_name({:id, _pos, parts}) when is_list(parts) do
    Enum.join(parts, ".") |> normalize_name()
  end

  defp normalize_name({:lit, val}), do: normalize_name(val)
  defp normalize_name({:keyword, _pos, val}), do: normalize_name(val)
  defp normalize_name({:atom, _pos, val}), do: normalize_name(val)

  defp normalize_name(name) do
    normalized = ExLisp.Symbol.normalize_name(name)
    symbol_text = Atom.to_string(normalized)

    case longest_package_qualified_parts(symbol_text) do
      {package, local} ->
        case ExLisp.Package.find_symbol(String.upcase(local) |> String.replace("_", "-"), package) do
          [:_values_, [resolved | _]] when not is_nil(resolved) ->
            ExLisp.Symbol.normalize_name(ExLisp.Builtins.symbol_name(resolved))

          _ ->
            normalized
        end

      nil ->
        normalized
    end
  end

  defp longest_package_qualified_parts(symbol_text) do
    parts = String.split(symbol_text, ".")

    if length(parts) < 2 do
      nil
    else
      1..(length(parts) - 1)
      |> Enum.reverse()
      |> Enum.find_value(fn split_at ->
        package =
          parts
          |> Enum.take(split_at)
          |> Enum.join(".")
          |> String.upcase()
          |> String.replace("_", "-")

        if ExLisp.Package.find_package(package) do
          {package, Enum.drop(parts, split_at) |> Enum.join(".")}
        end
      end)
    end
  end

  defp normalize_slot_name({:id, _pos, parts}) when is_list(parts) do
    Enum.join(parts, ".") |> normalize_slot_name()
  end

  defp normalize_slot_name({:lit, val}), do: normalize_slot_name(val)
  defp normalize_slot_name({:keyword, _pos, val}), do: normalize_slot_name(val)
  defp normalize_slot_name({:atom, _pos, val}), do: normalize_slot_name(val)

  defp normalize_slot_name(name), do: normalize_name(name)

  defp lisp_bool(true), do: :t
  defp lisp_bool(false), do: nil
end
