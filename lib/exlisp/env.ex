defmodule ExLisp.Env do
  @moduledoc """
  Module managing global environments (variables and functions) for ExLisp.
  Uses `:persistent_term` to hold and reference values and functions across sessions with extreme speed.
  """

  @history_table :exlisp_history
  @keywords_table :exlisp_keywords
  @fun_revision_key :exlisp_fun_revision
  @fun_cache_key :exlisp_fun_resolution_cache
  @macro_revision_key :exlisp_macro_revision
  @macro_cache_key :exlisp_macro_resolution_cache

  @doc """
  Prepares the ETS history table and verifies code paths for compiled BEAM modules (initial run only).
  """
  def ensure_env do
    ensure_table(@history_table)
    ensure_table(@keywords_table)
    ExLisp.CLOS.ensure_tables()
    ExLisp.Type.ensure_tables()

    if not :persistent_term.get(:exlisp_code_paths_initialized, false) do
      ensure_code_paths()
      :persistent_term.put(:exlisp_code_paths_initialized, true)
    end

    :ok
  end

  def register_keyword(atom) when is_atom(atom) do
    ensure_table(@keywords_table)
    :ets.insert(@keywords_table, {atom, true})
    atom
  end

  def unregister_keywords(names) do
    ensure_table(@keywords_table)

    Enum.each(names, fn name ->
      :ets.delete(@keywords_table, normalize_name(name))
    end)

    :ok
  end

  def keyword?(atom) when is_atom(atom) do
    if atom in [nil, true, false, :t] do
      false
    else
      ensure_table(@keywords_table)

      case :ets.lookup(@keywords_table, atom) do
        [{^atom, true}] -> true
        _ -> false
      end
    end
  end

  def keyword?(_), do: false

  defp ensure_code_paths do
    paths = [
      "ebin",
      "_build/dev/lib/exlisp/ebin",
      "_build/test/lib/exlisp/ebin",
      "_build/prod/lib/exlisp/ebin"
    ]

    for p <- paths, File.dir?(p) do
      char_p = String.to_charlist(Path.expand(p))

      if char_p not in :code.get_path() do
        :code.add_pathz(char_p)
      end
    end

    :ok
  end

  defp ensure_table(table) do
    case :ets.info(table) do
      :undefined ->
        try do
          :ets.new(table, [:set, :public, :named_table, read_concurrency: true])
        rescue
          ArgumentError -> :ok
        end

      _ ->
        :ok
    end
  end

  @doc """
  Initializes and clears the environment (variables, functions, and history).
  """
  def reset do
    ensure_env()
    ExLisp.MutableCons.reset()
    ExLisp.MutableString.reset()

    for {{tag, _} = key, _} <- :persistent_term.get(),
        tag in [
          :exlisp_var,
          :exlisp_constant,
          :exlisp_fun,
          :exlisp_macro,
          :exlisp_fun_ast,
          :exlisp_fun_ast_owner,
          :exlisp_symbol_macro,
          :exlisp_compiler_macro,
          :exlisp_setf_expander,
          :exlisp_special,
          :exlisp_trace_original,
          :exlisp_trace_traced,
          :exlisp_jit_compiled,
          :exlisp_jit_failed
        ] do
      :persistent_term.erase(key)
    end

    try do
      :ets.delete_all_objects(@history_table)
    rescue
      _ -> :ok
    end

    ExLisp.CLOS.reset()
    ExLisp.Quicklisp.reset_loaded_systems()
    bump_fun_revision()
    bump_macro_revision()

    :ok
  end

  # --- Variable management ---

  @doc """
  Sets a variable and returns the assigned value (for setq / setf).
  """
  def set_var(name, value) do
    ensure_env()
    var_name = normalize_name(name)

    case :erlang.get({:"$special$", var_name}) do
      :__exlisp_unbound__ ->
        :erlang.put({:"$special$", var_name}, value)
        value

      :undefined ->
        key = {:exlisp_var, var_name}
        :persistent_term.put(key, value)
        value

      _ ->
        :erlang.put({:"$special$", var_name}, value)
        value
    end
  end

  def proclaim_special(name) do
    :persistent_term.put({:exlisp_special, normalize_name(name)}, true)
    name
  end

  def specialp(name) do
    normalized = normalize_name(name)
    atom_text = Atom.to_string(normalized)

    predefined_specials =
      [
        :standard_input,
        :standard_output,
        :"*standard-input*",
        :"*standard_input*",
        :"*standard-output*",
        :"*standard_output*",
        :"*package*",
        :"*error-output*",
        :"*error_output*",
        :"*debugger-hook*",
        :"*debugger_hook*",
        :"*trace-output*",
        :"*trace_output*",
        :"*debug-io*",
        :"*debug_io*",
        :"*query-io*",
        :"*query_io*",
        :"*readtable*",
        :"*terminal-io*",
        :"*terminal_io*",
        :"*read-suppress*",
        :"*read_suppress*"
      ]

    :persistent_term.get({:exlisp_special, normalized}, false) or
      (String.starts_with?(atom_text, "*") and String.ends_with?(atom_text, "*") and
         (normalized in predefined_specials or
            :persistent_term.get({:exlisp_var, normalized}, :__not_found__) != :__not_found__))
  end

  @doc """
  Sets a lexical variable in the process dictionary and returns the assigned value (for setq / setf).
  """
  def set_lexical_var(name, value) do
    :erlang.put(name, value)
    value
  end

  @doc """
  Sets a variable (for defparameter). Always overwrites with the new value.
  Returns the symbol name.
  """
  def put_var(name, value) do
    ensure_env()
    var_name = normalize_name(name)
    key = {:exlisp_var, var_name}
    :persistent_term.put(key, value)
    var_name
  end

  @doc """
  Sets a variable and records it as a named constant.
  """
  def put_constant(name, value) do
    var_name = put_var(name, value)
    :persistent_term.put({:exlisp_constant, var_name}, true)
    var_name
  end

  @doc """
  Sets a variable only if unbound (for defvar).
  Takes a value-computing function and evaluates it only when unbound.
  Returns the symbol name.
  """
  def defvar_lazy(name, val_fn) when is_function(val_fn, 0) do
    ensure_env()
    var_name = normalize_name(name)

    if has_var?(var_name) do
      var_name
    else
      val = val_fn.()
      put_var(var_name, val)
      var_name
    end
  end

  @doc """
  Sets a variable only if unbound (for defvar).
  Returns the symbol name.
  """
  def put_var_if_unbound(name, value) do
    ensure_env()
    var_name = normalize_name(name)

    if has_var?(var_name) do
      var_name
    else
      put_var(var_name, value)
      var_name
    end
  end

  @doc """
  Returns the process dictionary value (after setq modification) or default value for a lexical variable.
  """
  def get_lexical_or_default(var_name, default_val) do
    case :erlang.get(var_name) do
      :undefined -> default_val
      val -> val
    end
  end

  @predefined_vars %{
    :"*standard-input*" => :standard_io,
    :"*standard_input*" => :standard_io,
    :"*standard-output*" => :standard_io,
    :"*standard_output*" => :standard_io,
    :"*error-output*" => :standard_io,
    :"*error_output*" => :standard_io,
    :"*trace-output*" => :standard_io,
    :"*trace_output*" => :standard_io,
    :"*debug-io*" => :standard_io,
    :"*debug_io*" => :standard_io,
    :"*query-io*" => :standard_io,
    :"*query_io*" => :standard_io,
    :"*terminal-io*" => :standard_io,
    :"*terminal_io*" => :standard_io,
    :"*read-suppress*" => nil,
    :"*read_suppress*" => nil,
    :"*read-default-float-format*" => :single_float,
    :"*read_default_float_format*" => :single_float,
    :"*read-base*" => 10,
    :"*read_base*" => 10,
    :"*read-eval*" => :t,
    :"*read_eval*" => :t,
    :"*compile-verbose*" => nil,
    :"*compile_verbose*" => nil,
    :"*compile-print*" => nil,
    :"*compile_print*" => nil,
    :"*load-verbose*" => nil,
    :"*load_verbose*" => nil,
    :"*load-print*" => nil,
    :"*load_print*" => nil,
    :"*compile-file-pathname*" => nil,
    :"*compile_file_pathname*" => nil,
    :"*compile-file-truename*" => nil,
    :"*compile_file_truename*" => nil,
    :"*print-array*" => :t,
    :"*print_array*" => :t,
    :"*print-base*" => 10,
    :"*print_base*" => 10,
    :"*print-case*" => :upcase,
    :"*print_case*" => :upcase,
    :"*print-circle*" => nil,
    :"*print_circle*" => nil,
    :"*print-escape*" => :t,
    :"*print_escape*" => :t,
    :"*print-gensym*" => :t,
    :"*print_gensym*" => :t,
    :"*print-length*" => nil,
    :"*print_length*" => nil,
    :"*print-level*" => nil,
    :"*print_level*" => nil,
    :"*print-lines*" => nil,
    :"*print_lines*" => nil,
    :"*print-miser-width*" => nil,
    :"*print_miser_width*" => nil,
    :"*print-pprint-dispatch*" => nil,
    :"*print_pprint_dispatch*" => nil,
    :"*print-pretty*" => nil,
    :"*print_pretty*" => nil,
    :"*print-radix*" => nil,
    :"*print_radix*" => nil,
    :"*print-readably*" => nil,
    :"*print_readably*" => nil,
    :"*print-right-margin*" => nil,
    :"*print_right_margin*" => nil,
    :"*break-on-signals*" => nil,
    :"*break_on_signals*" => nil,
    :"*debugger-hook*" => nil,
    :"*debugger_hook*" => nil,
    :"*macroexpand-hook*" => :funcall,
    :"*macroexpand_hook*" => :funcall,
    :"*gensym-counter*" => 0,
    :"*gensym_counter*" => 0,
    :"*modules*" => [],
    :char_code_limit => 0x110000,
    :"char-code-limit" => 0x110000,
    :call_arguments_limit => 1_048_576,
    :"call-arguments-limit" => 1_048_576,
    :lambda_parameters_limit => 1_048_576,
    :"lambda-parameters-limit" => 1_048_576,
    :features => [
      :exlisp,
      :cl,
      :common_lisp,
      :ansi_cl,
      :beam,
      :erlang,
      :elixir,
      :threads
    ],
    :"*features*" => [
      :exlisp,
      :cl,
      :common_lisp,
      :ansi_cl,
      :beam,
      :erlang,
      :elixir,
      :threads
    ],
    :pi => :math.pi(),
    :least_positive_single_float => 5.0e-324,
    :least_positive_short_float => 5.0e-324,
    :least_positive_normalized_single_float => 2.2250738585072014e-308,
    :least_positive_normalized_short_float => 2.2250738585072014e-308,
    :least_positive_double_float => 4.9e-324,
    :least_positive_long_float => 4.9e-324,
    :least_positive_normalized_double_float => 2.2250738585072014e-308,
    :least_positive_normalized_long_float => 2.2250738585072014e-308,
    :least_negative_single_float => -4.9e-45,
    :least_negative_short_float => -4.9e-45,
    :least_negative_normalized_single_float => -1.17549435e-38,
    :least_negative_normalized_short_float => -1.17549435e-38,
    :least_negative_double_float => -4.9e-324,
    :least_negative_long_float => -4.9e-324,
    :least_negative_normalized_double_float => -2.2250738585072014e-308,
    :least_negative_normalized_long_float => -2.2250738585072014e-308,
    :most_positive_single_float => 1.7976931348623157e308,
    :most_positive_short_float => 1.7976931348623157e308,
    :most_positive_double_float => 1.7976931348623157e308,
    :most_positive_long_float => 1.7976931348623157e308,
    :most_negative_single_float => -3.40282347e38,
    :most_negative_short_float => -3.40282347e38,
    :most_negative_double_float => -1.7976931348623157e308,
    :most_negative_long_float => -1.7976931348623157e308,
    :single_float_epsilon => 1.1102230246251568e-16,
    :short_float_epsilon => 1.1102230246251568e-16,
    :single_float_negative_epsilon => 5.551115123125784e-17,
    :short_float_negative_epsilon => 5.551115123125784e-17,
    :double_float_epsilon => 1.1102230246251568e-16,
    :long_float_epsilon => 1.1102230246251568e-16,
    :double_float_negative_epsilon => 5.551115123125784e-17,
    :long_float_negative_epsilon => 5.551115123125784e-17,
    :most_positive_fixnum => 4_611_686_018_427_387_903,
    :"most-positive-fixnum" => 4_611_686_018_427_387_903,
    :most_negative_fixnum => -4_611_686_018_427_387_904,
    :"most-negative-fixnum" => -4_611_686_018_427_387_904,
    :array_rank_limit => 128,
    :"array-rank-limit" => 128,
    :array_dimension_limit => 1_073_741_824,
    :"array-dimension-limit" => 1_073_741_824,
    :array_total_size_limit => 4_611_686_018_427_387_903,
    :"array-total-size-limit" => 4_611_686_018_427_387_903,
    :boole_clr => 0,
    :"boole-clr" => 0,
    :boole_set => 1,
    :"boole-set" => 1,
    :boole_1 => 2,
    :"boole-1" => 2,
    :boole_2 => 3,
    :"boole-2" => 3,
    :boole_c1 => 4,
    :"boole-c1" => 4,
    :boole_c2 => 5,
    :"boole-c2" => 5,
    :boole_and => 6,
    :"boole-and" => 6,
    :boole_ior => 7,
    :"boole-ior" => 7,
    :boole_xor => 8,
    :"boole-xor" => 8,
    :boole_eqv => 9,
    :"boole-eqv" => 9,
    :boole_nand => 10,
    :"boole-nand" => 10,
    :boole_nor => 11,
    :"boole-nor" => 11,
    :boole_andc1 => 12,
    :"boole-andc1" => 12,
    :boole_andc2 => 13,
    :"boole-andc2" => 13,
    :boole_orc1 => 14,
    :"boole-orc1" => 14,
    :boole_orc2 => 15,
    :"boole-orc2" => 15,
    :"*random-state*" => :":*random_state*:",
    :random_state => :":*random_state*:",
    :internal_time_units_per_second => 1_000_000,
    :"internal-time-units-per-second" => 1_000_000
  }

  @doc """
  Gets the value of a variable. Raises RuntimeError when unbound.
  """
  def get_var(name) do
    get_var_normalized(normalize_name(name))
  end

  @doc false
  def get_var_normalized(var_name) when is_atom(var_name) do
    if Process.get(:exlisp_debugger_hook_active) == true and
         var_name in [:"*debugger-hook*", :"*debugger_hook*"] do
      nil
    else
      case :erlang.get({:"$special$", var_name}) do
        :__exlisp_unbound__ ->
          ExLisp.Condition.error(
            :unbound_variable,
            name: var_name,
            format_control: "Unbound variable: #{var_name}"
          )

        :undefined ->
          case :persistent_term.get({:exlisp_var, var_name}, :__not_found__) do
            :__not_found__ ->
              cands = symbol_lookup_candidates(var_name)

              posix_argv_names = [
                :"*posix-argv*",
                :posix_argv,
                :"*posix_argv*",
                :"sb-ext:*posix-argv*",
                :"sb_ext:*posix_argv*",
                :"sb-ext:*posix_argv*",
                :"sb-ext.*posix-argv*",
                :"sb_ext.*posix_argv*",
                :"sb-ext.*posix_argv*"
              ]

              current_thread_names = [
                :"sb-thread:*current-thread*",
                :"sb-thread.*current-thread*",
                :"sb_thread:*current_thread*",
                :"sb_thread.*current_thread*"
              ]

              cond do
                var_name == :"*readtable*" or var_name == :readtable or
                    Enum.any?(cands, &(&1 == :"*readtable*")) ->
                  ExLisp.Readtable.current_readtable()

                var_name in posix_argv_names or Enum.any?(cands, &(&1 in posix_argv_names)) ->
                  ["exlisp" | System.argv()]

                var_name in current_thread_names or
                    Enum.any?(cands, &(&1 in current_thread_names)) ->
                  ExLisp.SBCLCompat.current_thread()

                var_name in [:"*random-state*", :"*random_state*"] ->
                  ExLisp.Builtins.make_random_state()

                Map.has_key?(@predefined_vars, var_name) ->
                  Map.fetch!(@predefined_vars, var_name)

                Enum.find_value(cands, fn c -> Map.get(@predefined_vars, c) end) != nil ->
                  Enum.find_value(cands, fn c -> Map.get(@predefined_vars, c) end)

                keyword?(var_name) ->
                  var_name

                true ->
                  case lookup_global_module_var(var_name) do
                    {:ok, value} ->
                      value

                    :error ->
                      ExLisp.Condition.error(
                        :unbound_variable,
                        name: var_name,
                        format_control: "Unbound variable: #{var_name}"
                      )
                  end
              end

            value ->
              value
          end

        val ->
          val
      end
    end
  end

  @doc """
  Temporarily binds special (dynamically scoped) variables, executes function, and restores previous state upon exit.
  """
  def with_special_bindings(bindings_list, fun)
      when is_list(bindings_list) and is_function(fun, 0) do
    bindings =
      Enum.flat_map(bindings_list, fn {var, value} ->
        normalized = normalize_name(var)
        text = Atom.to_string(normalized)
        aliases = [normalized, text |> String.replace("_", "-") |> String.to_atom()]
        aliases |> Enum.uniq() |> Enum.map(&{&1, value})
      end)

    saved = Enum.map(bindings, fn {var, _val} -> {var, :erlang.get({:"$special$", var})} end)

    try do
      Enum.each(bindings, fn {var, val} -> :erlang.put({:"$special$", var}, val) end)
      fun.()
    after
      Enum.each(saved, fn
        {var, :undefined} -> :erlang.erase({:"$special$", var})
        {var, old_val} -> :erlang.put({:"$special$", var}, old_val)
      end)
    end
  end

  @doc """
  Dynamically binds variables (for progv).
  """
  def progv(symbols, values, fun) when is_function(fun, 0) do
    sym_list =
      case symbols do
        list when is_list(list) ->
          Enum.map(list, fn
            sym when is_atom(sym) -> normalize_name(sym)
            %ExLisp.Symbol{name: name} -> normalize_name(name)
            str when is_binary(str) -> normalize_name(str)
            other -> normalize_name(other)
          end)

        _ ->
          []
      end

    val_list =
      case values do
        list when is_list(list) -> list
        _ -> []
      end

    bindings =
      sym_list
      |> Enum.with_index()
      |> Enum.map(fn {symbol, index} ->
        {symbol, Enum.at(val_list, index, :__exlisp_unbound__)}
      end)

    with_special_bindings(bindings, fun)
  end

  defp lookup_global_module_var(var_name) do
    mod = ExLisp.Global

    if global_module_loaded?(mod) and function_exported?(mod, :has_var, 1) and
         apply(mod, :has_var, [var_name]) do
      {:ok, apply(mod, :get_var, [var_name])}
    else
      :error
    end
  end

  @doc """
  Checks whether a variable is bound.
  """
  def has_var?(name) do
    var_name = normalize_name(name)
    special_value = :erlang.get({:"$special$", var_name})

    if special_value == :__exlisp_unbound__ do
      false
    else
      special_bound? = special_value != :undefined

      persistent_bound? =
        :persistent_term.get({:exlisp_var, var_name}, :__not_found__) != :__not_found__

      if special_bound? or persistent_bound? do
        true
      else
        cands = symbol_lookup_candidates(var_name)

        posix_argv_names = [
          :"*posix-argv*",
          :posix_argv,
          :"*posix_argv*",
          :"sb-ext:*posix-argv*",
          :"sb_ext:*posix_argv*",
          :"sb-ext:*posix_argv*",
          :"sb-ext.*posix-argv*",
          :"sb_ext.*posix_argv*",
          :"sb-ext.*posix_argv*"
        ]

        current_thread_names = [
          :"sb-thread:*current-thread*",
          :"sb-thread.*current-thread*",
          :"sb_thread:*current_thread*",
          :"sb_thread.*current_thread*"
        ]

        cond do
          var_name in posix_argv_names or Enum.any?(cands, &(&1 in posix_argv_names)) ->
            true

          var_name in current_thread_names or
              Enum.any?(cands, &(&1 in current_thread_names)) ->
            true

          Map.has_key?(@predefined_vars, var_name) or
              Enum.any?(cands, &Map.has_key?(@predefined_vars, &1)) ->
            true

          Enum.any?(cands, fn c ->
            :persistent_term.get({:exlisp_var, c}, :__not_found__) != :__not_found__
          end) ->
            true

          true ->
            mod = ExLisp.Global

            global_module_loaded?(mod) and function_exported?(mod, :has_var, 1) and
              apply(mod, :has_var, [var_name])
        end
      end
    end
  end

  @doc """
  Deletes a variable.
  """
  def delete_var(name) do
    var_name = normalize_name(name)
    key = {:exlisp_var, var_name}

    try do
      :persistent_term.erase(key)
    rescue
      _ -> :ok
    end

    :ok
  end

  # --- Function management ---

  @doc """
  Registers a function (for defun).
  Returns the function name.
  """
  def put_fun(name, fun) when is_function(fun) or is_struct(fun, ExLisp.Closure) do
    ensure_env()
    fun_name = normalize_name(name)
    key = {:exlisp_fun, fun_name}
    fun = attach_definition_package(fun, fun_name)

    name_str = Atom.to_string(fun_name)
    h_name = String.replace(name_str, "_", "-") |> String.to_atom()
    u_name = String.replace(name_str, "-", "_") |> String.to_atom()

    try do
      curr_pkg = ExLisp.Package.current_package()
      unqualified? = not String.contains?(name_str, ".") and not String.contains?(name_str, ":")

      if not unqualified? or curr_pkg in ["COMMON-LISP", "COMMON-LISP-USER"] do
        :persistent_term.put(key, fun)
        :persistent_term.put({:exlisp_fun, h_name}, fun)
        :persistent_term.put({:exlisp_fun, u_name}, fun)
      end

      if curr_pkg != nil and unqualified? do
        package_names =
          case ExLisp.Package.find_package(curr_pkg) do
            %ExLisp.Package{name: name, nicknames: nicknames} -> [name | nicknames]
            nil -> [curr_pkg]
          end

        Enum.each(package_names, fn package_name ->
          pkg_name = to_string(package_name) |> String.downcase()
          pkg_h = String.replace(pkg_name, "_", "-")
          :persistent_term.put({:exlisp_fun, :"#{pkg_name}.#{fun_name}"}, fun)
          :persistent_term.put({:exlisp_fun, :"#{pkg_name}:#{fun_name}"}, fun)
          :persistent_term.put({:exlisp_fun, :"#{pkg_h}.#{h_name}"}, fun)
          :persistent_term.put({:exlisp_fun, :"#{pkg_h}:#{h_name}"}, fun)
        end)
      end
    rescue
      _ ->
        :persistent_term.put(key, fun)
        :persistent_term.put({:exlisp_fun, h_name}, fun)
        :persistent_term.put({:exlisp_fun, u_name}, fun)
    end

    bump_fun_revision()
    fun_name
  end

  defp attach_definition_package(fun, name) do
    package = ExLisp.Package.current_package()

    if package in ["COMMON-LISP", "COMMON-LISP-USER"] do
      fun
    else
      case fun do
        %ExLisp.Closure{package: nil} = closure ->
          %{closure | package: package}

        %ExLisp.Closure{} ->
          fun

        raw_fun when is_function(raw_fun) ->
          ExLisp.Closure.new(
            fn args -> ExLisp.Builtins.invoke_fn(raw_fun, args) end,
            name,
            package: package
          )
      end
    end
  end

  @doc """
  Gets a registered function.
  """
  def get_fun(name) do
    fun_name = normalize_name(name)

    case find_fun(fun_name) do
      nil -> raise RuntimeError, "Undefined function: #{fun_name}"
      fun -> fun
    end
  end

  @doc false
  def get_fun_or_nil_normalized(name) when is_atom(name) do
    find_fun(name)
  end

  defp lookup_global_module_fun(fun_name) do
    mod = ExLisp.Global

    if global_module_loaded?(mod) and function_exported?(mod, :__funs__, 0) do
      funs = apply(mod, :__funs__, [])

      case Enum.find(funs, fn {name, _arity} -> name == fun_name end) do
        {^fun_name, arity} ->
          {:ok, Function.capture(mod, fun_name, arity)}

        nil ->
          :error
      end
    else
      :error
    end
  end

  def invalidate_global_module_cache(mod \\ ExLisp.Global) do
    Process.delete({:exlisp_global_module_loaded, mod})
    bump_fun_revision()
    :ok
  end

  def invalidate_resolution_cache do
    bump_fun_revision()
    bump_macro_revision()
    :ok
  end

  defp global_module_loaded?(mod) do
    cache_key = {:exlisp_global_module_loaded, mod}
    revision = :persistent_term.get(@fun_revision_key, 0)

    case Process.get(cache_key) do
      {^revision, loaded?} ->
        loaded?

      _ ->
        loaded? = match?({:file, _}, :code.is_loaded(mod))
        Process.put(cache_key, {revision, loaded?})
        loaded?
    end
  end

  @doc """
  Stores the AST source of a function for compilation or inspection.
  """
  def put_fun_ast(name, ast) do
    ensure_env()
    fun_name = normalize_name(name)
    key = {:exlisp_fun_ast, fun_name}
    owner = :persistent_term.get({:exlisp_fun, fun_name}, nil)
    :persistent_term.put(key, ast)
    :persistent_term.put({:exlisp_fun_ast_owner, fun_name}, owner)

    name_str = Atom.to_string(fun_name)
    h_name = String.replace(name_str, "_", "-") |> String.to_atom()
    u_name = String.replace(name_str, "-", "_") |> String.to_atom()
    :persistent_term.put({:exlisp_fun_ast, h_name}, ast)
    :persistent_term.put({:exlisp_fun_ast, u_name}, ast)
    :persistent_term.put({:exlisp_fun_ast_owner, h_name}, owner)
    :persistent_term.put({:exlisp_fun_ast_owner, u_name}, owner)

    ast
  end

  @doc """
  Retrieves the AST source of a function.
  """
  def get_fun_ast(name) do
    fun_name = normalize_name(name)

    case :persistent_term.get({:exlisp_fun_ast, fun_name}, :__not_found__) do
      :__not_found__ ->
        candidates = namespaced_lookup_candidates(fun_name)

        Enum.find_value(candidates, fn cand ->
          case :persistent_term.get({:exlisp_fun_ast, cand}, :__not_found__) do
            :__not_found__ -> nil
            ast -> ast
          end
        end)

      ast ->
        ast
    end
  end

  @doc false
  def get_fun_ast_for(name, fun) do
    fun_name = normalize_name(name)

    case :persistent_term.get({:exlisp_fun_ast_owner, fun_name}, :__not_found__) do
      :__not_found__ ->
        namespaced_lookup_candidates(fun_name)
        |> Enum.find_value(fn candidate ->
          owner = :persistent_term.get({:exlisp_fun_ast_owner, candidate}, :__not_found__)

          if owner !== :__not_found__ and owner === fun do
            :persistent_term.get({:exlisp_fun_ast, candidate}, nil)
          end
        end)

      owner when owner === fun ->
        :persistent_term.get({:exlisp_fun_ast, fun_name}, nil)

      _ ->
        nil
    end
  end

  @doc """
  Checks whether a function is defined.
  """
  def has_fun?(name) do
    fun_name = normalize_name(name)
    find_fun(fun_name) != nil
  end

  defp find_fun(fun_name) do
    case :persistent_term.get({:exlisp_fun, fun_name}, :__not_found__) do
      :__not_found__ -> find_fun_cached(fun_name)
      fun -> fun
    end
  end

  defp find_fun_cached(fun_name) do
    revision = :persistent_term.get(@fun_revision_key, 0)
    package = ExLisp.Package.current_package()
    callsite = Process.get(:exlisp_macro_callsite_package)
    cache_key = {fun_name, package, callsite}
    cache = current_revision_cache(@fun_cache_key, revision)

    case Map.fetch(cache, cache_key) do
      {:ok, found} ->
        found

      :error ->
        candidates = [fun_name | namespaced_lookup_candidates(fun_name)] |> Enum.uniq()

        found =
          Enum.find_value(candidates, fn cand ->
            case :persistent_term.get({:exlisp_fun, cand}, :__not_found__) do
              :__not_found__ -> nil
              fun -> fun
            end
          end) ||
            Enum.find_value(candidates, fn cand ->
              case lookup_global_module_fun(cand) do
                {:ok, fun} -> fun
                :error -> nil
              end
            end) ||
            Enum.find_value(candidates, fn cand ->
              case BuiltinFunction.visible_canonical_name(cand) do
                {:ok, canonical} ->
                  ExLisp.Closure.new(
                    fn args -> ExLisp.Builtins.dispatch_builtin(canonical, args) end,
                    canonical
                  )

                :error ->
                  nil
              end
            end)

        Process.put(@fun_cache_key, {revision, Map.put(cache, cache_key, found)})
        found
    end
  end

  defp bump_fun_revision do
    :persistent_term.put(
      @fun_revision_key,
      :persistent_term.get(@fun_revision_key, 0) + 1
    )
  end

  @doc """
  Executes a registered function.
  """
  def call_fun(name, args) when is_list(args) do
    fun_name = normalize_name(name)
    fun = get_fun(fun_name)
    ExLisp.JIT.invoke_normalized(fun_name, fun, args)
  end

  @doc """
  Registers a method for a generic function. Dispatches according to argument type list.
  """
  def register_method(name, types, fun)
      when is_atom(name) and is_list(types) and is_function(fun) do
    register_method(name, nil, types, fun)
  end

  def register_method(name, qualifier, types, fun)
      when is_atom(name) and is_list(types) and is_function(fun) do
    ensure_env()
    fun_name = normalize_name(name)
    ExLisp.CLOS.register_method(fun_name, qualifier, types, fun)
    fun_name
  end

  @doc """
  Deletes a function (for fmakunbound).
  """
  def delete_fun(name) do
    fun_name = normalize_name(name)
    candidates = namespaced_lookup_candidates(fun_name)

    Enum.each(candidates, fn cand ->
      try do
        :persistent_term.erase({:exlisp_fun, cand})
      rescue
        _ -> :ok
      end
    end)

    try do
      curr_pkg = ExLisp.Package.current_package()

      if curr_pkg != nil do
        name_str = Atom.to_string(fun_name)
        pkg_name = to_string(curr_pkg) |> String.downcase()
        pkg_h = String.replace(pkg_name, "_", "-")
        h_name = String.replace(name_str, "_", "-")
        :persistent_term.erase({:exlisp_fun, :"#{pkg_name}.#{fun_name}"})
        :persistent_term.erase({:exlisp_fun, :"#{pkg_name}:#{fun_name}"})
        :persistent_term.erase({:exlisp_fun, :"#{pkg_h}.#{h_name}"})
        :persistent_term.erase({:exlisp_fun, :"#{pkg_h}:#{h_name}"})
      end
    rescue
      _ -> :ok
    end

    bump_fun_revision()
    :ok
  end

  # --- Macro management ---

  @doc """
  Registers a macro function (for defmacro).
  Returns the macro name.
  """
  def put_macro(name, macro_fun)
      when is_function(macro_fun) or is_struct(macro_fun, ExLisp.Closure) do
    ensure_env()
    macro_name = normalize_name(name)
    key = {:exlisp_macro, macro_name}
    macro_fun = attach_definition_package(macro_fun, macro_name)

    name_str = Atom.to_string(macro_name)
    h_name = String.replace(name_str, "_", "-") |> String.to_atom()
    u_name = String.replace(name_str, "-", "_") |> String.to_atom()

    try do
      curr_pkg = ExLisp.Package.current_package()
      unqualified? = not String.contains?(name_str, ".") and not String.contains?(name_str, ":")

      if not unqualified? or curr_pkg in ["COMMON-LISP", "COMMON-LISP-USER"] do
        :persistent_term.put(key, macro_fun)
        :persistent_term.put({:exlisp_macro, h_name}, macro_fun)
        :persistent_term.put({:exlisp_macro, u_name}, macro_fun)
      end

      if curr_pkg != nil and unqualified? do
        package_names =
          case ExLisp.Package.find_package(curr_pkg) do
            %ExLisp.Package{name: name, nicknames: nicknames} -> [name | nicknames]
            nil -> [curr_pkg]
          end

        Enum.each(package_names, fn package_name ->
          pkg_name = to_string(package_name) |> String.downcase()
          pkg_h = String.replace(pkg_name, "_", "-")
          :persistent_term.put({:exlisp_macro, :"#{pkg_name}.#{macro_name}"}, macro_fun)
          :persistent_term.put({:exlisp_macro, :"#{pkg_name}:#{macro_name}"}, macro_fun)
          :persistent_term.put({:exlisp_macro, :"#{pkg_h}.#{h_name}"}, macro_fun)
          :persistent_term.put({:exlisp_macro, :"#{pkg_h}:#{h_name}"}, macro_fun)
        end)
      end
    rescue
      _ ->
        :persistent_term.put(key, macro_fun)
        :persistent_term.put({:exlisp_macro, h_name}, macro_fun)
        :persistent_term.put({:exlisp_macro, u_name}, macro_fun)
    end

    bump_macro_revision()
    macro_name
  end

  @doc """
  Gets a registered macro function.
  """
  def get_macro(name) do
    macro_name = normalize_name(name)

    case find_macro(macro_name) do
      nil -> raise RuntimeError, "Undefined macro: #{macro_name}"
      macro_fun -> macro_fun
    end
  end

  @doc """
  Checks whether a macro is defined.
  """
  def has_macro?(name) do
    macro_name = normalize_name(name)
    find_macro(macro_name) != nil
  end

  defp find_macro(macro_name) do
    revision = :persistent_term.get(@macro_revision_key, 0)
    package = ExLisp.Package.current_package()
    callsite = Process.get(:exlisp_macro_callsite_package)
    cache_key = {macro_name, package, callsite}
    cache = current_revision_cache(@macro_cache_key, revision)

    case Map.fetch(cache, cache_key) do
      {:ok, found} ->
        found

      :error ->
        found =
          case :persistent_term.get({:exlisp_macro, macro_name}, nil) do
            nil ->
              namespaced_lookup_candidates(macro_name)
              |> Enum.find_value(fn cand ->
                case :persistent_term.get({:exlisp_macro, cand}, :__not_found__) do
                  :__not_found__ -> nil
                  macro_fun -> macro_fun
                end
              end)

            macro_fun ->
              macro_fun
          end

        Process.put(@macro_cache_key, {revision, Map.put(cache, cache_key, found)})
        found
    end
  end

  defp bump_macro_revision do
    :persistent_term.put(
      @macro_revision_key,
      :persistent_term.get(@macro_revision_key, 0) + 1
    )
  end

  defp current_revision_cache(cache_key, revision) do
    case Process.get(cache_key) do
      {^revision, cache} -> cache
      _ -> %{}
    end
  end

  defp symbol_lookup_candidates(sym) when is_atom(sym) do
    str = Atom.to_string(sym)

    if :binary.match(str, ["_", "-", ".", ":"]) == :nomatch do
      [sym]
    else
      str_h = String.replace(str, "_", "-")
      str_u = String.replace(str, "-", "_")

      cands =
        cond do
          String.contains?(str, ".") ->
            [pkg, name] = String.split(str, ".", parts: 2)
            pkg_h = String.replace(pkg, "_", "-")
            pkg_u = String.replace(pkg, "-", "_")
            name_h = String.replace(name, "_", "-")
            name_u = String.replace(name, "-", "_")

            [
              sym,
              String.to_atom(str_h),
              String.to_atom(str_u),
              String.to_atom("#{pkg}:#{name}"),
              String.to_atom("#{pkg_h}:#{name_h}"),
              String.to_atom("#{pkg_u}:#{name_u}")
            ]

          String.contains?(str, ":") ->
            [pkg, name] = String.split(str, ":", parts: 2)
            pkg_h = String.replace(pkg, "_", "-")
            pkg_u = String.replace(pkg, "-", "_")
            name_h = String.replace(name, "_", "-")
            name_u = String.replace(name, "-", "_")

            [
              sym,
              String.to_atom(str_h),
              String.to_atom(str_u),
              String.to_atom("#{pkg}.#{name}"),
              String.to_atom("#{pkg_h}.#{name_h}"),
              String.to_atom("#{pkg_u}.#{name_u}")
            ]

          true ->
            [sym, String.to_atom(str_h), String.to_atom(str_u)]
        end

      cands |> Enum.uniq()
    end
  end

  defp namespaced_lookup_candidates(sym) do
    str = Atom.to_string(sym)

    if String.contains?(str, ".") or String.contains?(str, ":") do
      symbol_lookup_candidates(sym)
    else
      package_scope =
        try do
          package = ExLisp.Package.find_package!(ExLisp.Package.current_package())
          callsite = Process.get(:exlisp_macro_callsite_package)
          extra = if callsite && callsite != package.name, do: [callsite], else: []
          {package.name, extra ++ package.use_list}
        rescue
          _ -> {nil, []}
        end

      cache_key = {:"$exlisp_lookup_candidates$", sym, package_scope}

      case Process.get(cache_key, :undefined) do
        :undefined ->
          candidates = symbol_lookup_candidates(sym)
          {package_name, use_list} = package_scope

          symbol_source =
            if package_name do
              package = ExLisp.Package.find_package(package_name)
              symbol_name = str |> String.upcase() |> String.replace("_", "-")
              package && Map.get(package.symbol_packages || %{}, symbol_name)
            end

          package_candidates =
            if package_name do
              Enum.flat_map(
                Enum.uniq([symbol_source, package_name | use_list] |> Enum.reject(&is_nil/1)),
                fn name ->
                  pkg_h = String.downcase(name) |> String.replace("_", "-")
                  pkg_u = String.downcase(name) |> String.replace("-", "_")

                  [
                    :"#{pkg_h}.#{str}",
                    :"#{pkg_h}:#{str}",
                    :"#{pkg_u}.#{str}",
                    :"#{pkg_u}:#{str}"
                  ]
                end
              )
            else
              []
            end

          result = Enum.uniq(candidates ++ package_candidates)
          Process.put(cache_key, result)
          result

        result ->
          result
      end
    end
  end

  @doc """
  Deletes a macro.
  """
  def delete_macro(name) do
    macro_name = normalize_name(name)
    candidates = namespaced_lookup_candidates(macro_name)

    Enum.each(candidates, fn candidate ->
      try do
        :persistent_term.erase({:exlisp_macro, candidate})
      rescue
        _ -> :ok
      end
    end)

    bump_macro_revision()
    :ok
  end

  @doc """
  Registers a setf expansion function.
  """
  def put_setf_expander(name, fun) do
    normalized = normalize_name(name)
    :persistent_term.put({:exlisp_setf_expander, normalized}, fun)
    normalized
  end

  def get_setf_expander(name) do
    normalized = normalize_name(name)
    :persistent_term.get({:exlisp_setf_expander, normalized}, nil)
  end

  def has_setf_expander?(name) do
    get_setf_expander(name) != nil
  end

  @doc """
  Defines or removes a global symbol macro.
  """
  def put_symbol_macro(name, expansion) do
    normalized = normalize_name(name)
    :persistent_term.put({:exlisp_symbol_macro, normalized}, expansion)
    normalized
  end

  def get_symbol_macro(name) do
    :persistent_term.get({:exlisp_symbol_macro, normalize_name(name)}, nil)
  end

  @doc false
  def get_symbol_macro_normalized(name) when is_atom(name) do
    :persistent_term.get({:exlisp_symbol_macro, name}, :__not_found__)
  end

  def has_symbol_macro?(name) do
    :persistent_term.get({:exlisp_symbol_macro, normalize_name(name)}, :__not_found__) !=
      :__not_found__
  end

  @doc """
  Defines a compiler macro.
  """
  def put_compiler_macro(name, fun) do
    normalized = normalize_name(name)
    :persistent_term.put({:exlisp_compiler_macro, normalized}, fun)
    normalized
  end

  def get_compiler_macro(name) do
    :persistent_term.get({:exlisp_compiler_macro, normalize_name(name)}, nil)
  end

  def has_compiler_macro?(name) do
    :persistent_term.get({:exlisp_compiler_macro, normalize_name(name)}, :__not_found__) !=
      :__not_found__
  end

  # --- Environment and implementation introspection ---

  def lisp_implementation_type, do: "ExLisp"

  def lisp_implementation_version do
    case Application.spec(:exlisp, :vsn) do
      nil -> Mix.Project.config()[:version]
      version -> to_string(version)
    end
  rescue
    _ -> "0.1.4"
  end

  def short_site_name, do: System.get_env("HOSTNAME") || machine_instance()
  def long_site_name, do: short_site_name()

  def machine_type do
    arch =
      :erlang.system_info(:system_architecture)
      |> to_string()

    case String.split(arch, "-", parts: 2) do
      [machine | _] -> machine
      _ -> arch
    end
  end

  def machine_version, do: nil

  def machine_instance do
    case :inet.gethostname() do
      {:ok, hostname} -> to_string(hostname)
      _ -> ""
    end
  end

  def software_type, do: elem(:os.type(), 1) |> Atom.to_string()

  def software_version do
    case :os.version() do
      {major, minor, patch} -> "#{major}.#{minor}.#{patch}"
      tuple when is_tuple(tuple) -> tuple |> Tuple.to_list() |> Enum.join(".")
      other -> to_string(other)
    end
  end

  def compile_file_pathname(input_file, output_file \\ nil) do
    input = pathname_namestring(input_file)
    parsed = ExLisp.Pathname.pathname(input)
    basename = parsed.name || Path.rootname(Path.basename(input))

    target =
      cond do
        output_file != nil ->
          pathname_namestring(output_file)

        true ->
          directory =
            case parsed.directory do
              nil -> ""
              directory -> ExLisp.Pathname.directory_namestring(%{parsed | directory: directory})
            end

          Path.join(directory, "#{basename}.beam")
      end

    ExLisp.Pathname.pathname(target)
  end

  def type_of(value) do
    cond do
      value == nil or value == [] ->
        :null

      value == :t ->
        :symbol

      match?({:_values_, _}, value) ->
        :values

      match?({:instance, _, _}, value) ->
        ExLisp.CLOS.class_of(value)

      match?(%ExLisp.Pathname{}, value) ->
        :pathname

      match?(%ExLisp.Character{}, value) ->
        :character

      match?(%ExLisp.Ratio{}, value) ->
        :ratio

      match?(%ExLisp.Stream{}, value) ->
        :stream

      match?(%ExLisp.Symbol{}, value) ->
        :symbol

      match?(%ExLisp.Closure{compiled: true}, value) ->
        :compiled_function

      match?(%ExLisp.Closure{}, value) ->
        :function

      match?({:hash_table, _, _}, value) ->
        :hash_table

      match?({:array, _, _}, value) ->
        :array

      match?({:vector, _}, value) ->
        :vector

      match?({:complex, _, _}, value) ->
        :complex

      is_boolean(value) ->
        :boolean

      is_integer(value) ->
        ExLisp.CLOS.class_of(value)

      is_float(value) ->
        :single_float

      is_binary(value) ->
        :simple_string

      is_atom(value) ->
        if keyword?(value), do: :keyword, else: :symbol

      is_map(value) ->
        :hash_table

      is_list(value) ->
        :cons

      is_function(value) ->
        :function

      true ->
        :t
    end
  end

  @doc """
  Determines whether a Lisp value is a constant expression. An optional
  environment may provide a map with `:constants` and `:variables`.
  """
  def constantp(value, environment \\ nil) do
    boolean =
      cond do
        value in [nil, :t, true, false] ->
          true

        is_number(value) or is_binary(value) ->
          true

        keyword?(value) ->
          true

        match?(%ExLisp.Character{}, value) ->
          true

        match?({:lit, _}, value) ->
          true

        match?({:keyword, _, _}, value) ->
          true

        match?({:atom, _, _}, value) ->
          true

        ExLisp.Stream.streamp(value) == :t ->
          true

        quoted_form?(value) ->
          true

        is_atom(value) ->
          environment_constant?(environment, value) or
            has_constant_var?(value)

        match?({:id, _, _}, value) ->
          normalized = normalize_name(value)
          environment_constant?(environment, normalized) or has_constant_var?(normalized)

        not is_list(value) ->
          true

        true ->
          false
      end

    if boolean, do: :t, else: nil
  end

  def variable_information(name, environment \\ nil) do
    normalized = normalize_name(name)

    cond do
      environment_constant?(environment, normalized) ->
        :constant

      is_map(environment) and normalized in Map.get(environment, :specials, []) ->
        :special

      is_map(environment) and normalized in Map.keys(Map.get(environment, :lexical, %{})) ->
        :lexical

      has_var?(normalized) ->
        :special

      true ->
        nil
    end
  end

  def function_information(name, environment \\ nil) do
    normalized = normalize_name(name)

    cond do
      is_map(environment) and Map.has_key?(Map.get(environment, :functions, %{}), normalized) ->
        :function

      has_macro?(normalized) ->
        :macro

      has_fun?(normalized) ->
        :function

      true ->
        nil
    end
  end

  def declaration_information(name, environment \\ nil) do
    if is_map(environment),
      do: Map.get(environment, :declarations, %{}) |> Map.get(normalize_name(name)),
      else: nil
  end

  defp pathname_namestring(%ExLisp.Pathname{} = path), do: ExLisp.Pathname.namestring(path)
  defp pathname_namestring(path) when is_binary(path), do: path
  defp pathname_namestring(path), do: ExLisp.Pathname.namestring(ExLisp.Pathname.pathname(path))

  defp quoted_form?({:list, _pos, [head, _value]}), do: normalize_name(head) == :quote
  defp quoted_form?([head, _value]) when is_atom(head), do: normalize_name(head) == :quote
  defp quoted_form?(_), do: false

  defp environment_constant?(environment, name) when is_map(environment) do
    name in Map.get(environment, :constants, []) or
      Map.has_key?(Map.get(environment, :constant_bindings, %{}), name)
  end

  defp environment_constant?(_, _), do: false

  defp has_constant_var?(name) do
    normalized = normalize_name(name)
    text = Atom.to_string(normalized)
    registered? = :persistent_term.get({:exlisp_constant, normalized}, false)

    case normalized do
      _ when registered? ->
        true

      n when n in [:pi, :t, nil, :internal_time_units_per_second] ->
        true

      _ ->
        String.starts_with?(text, "most-") or
          String.starts_with?(text, "most_") or
          String.starts_with?(text, "least-") or
          String.starts_with?(text, "least_") or
          String.starts_with?(text, "single-float-") or
          String.starts_with?(text, "single_float_") or
          String.starts_with?(text, "double-float-") or
          String.starts_with?(text, "double_float_") or
          String.starts_with?(text, "long-float-") or
          String.starts_with?(text, "long_float_") or
          String.starts_with?(text, "short-float-") or
          String.starts_with?(text, "short_float_") or
          String.starts_with?(text, "boole-") or
          String.starts_with?(text, "boole_")
    end
  end

  @doc """
  Normalizes symbol names to lowercase atoms.
  """
  def normalize_name(name) when is_atom(name) do
    cache_key = {:"$exlisp_env_normalized_name$", name}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        normalized =
          case name do
            :_cl_star_star_ -> :*
            :_cl_star_star_star_star_ -> :**
            :_cl_star_star_star_star_star_star_ -> :"***"
            :_cl_plus_plus_ -> :+
            :_cl_plus_plus_plus_plus_ -> :++
            :_cl_plus_plus_plus_plus_plus_plus_ -> :+++
            _ -> ExLisp.Symbol.downcase_atom(Atom.to_string(name))
          end

        Process.put(cache_key, normalized)
        normalized

      normalized ->
        normalized
    end
  end

  def normalize_name(name) when is_binary(name) do
    cache_key = {:"$exlisp_env_normalized_name$", name}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        normalized =
          case name do
            "_cl_star_star_" -> :*
            "_cl_star_star_star_star_" -> :**
            "_cl_star_star_star_star_star_star_" -> :"***"
            "_cl_plus_plus_" -> :+
            "_cl_plus_plus_plus_plus_" -> :++
            "_cl_plus_plus_plus_plus_plus_plus_" -> :+++
            _ -> ExLisp.Symbol.downcase_atom(name)
          end

        Process.put(cache_key, normalized)
        normalized

      normalized ->
        normalized
    end
  end

  def normalize_name(%ExLisp.Symbol{id: id, name: name}) do
    if id != nil do
      :"$uninterned_#{id}$"
    else
      normalize_name(name)
    end
  end

  def normalize_name({:id, _pos, parts}) when is_list(parts) do
    parts |> Enum.join(".") |> normalize_name()
  end

  def normalize_name({:list, _pos, [{:id, _, [s]}, inner]}) when s in ["setf", "SETF"] do
    inner_sym = normalize_name(inner)
    :"setf_#{inner_sym}"
  end

  def normalize_name([:setf, inner]) do
    inner_sym = normalize_name(inner)
    :"setf_#{inner_sym}"
  end

  def normalize_name({:lit, val}), do: normalize_name(val)

  def normalize_name(other) do
    other |> to_string() |> normalize_name()
  end

  # --- History management (REPL counter / re-execution) ---

  @doc """
  Records REPL input expression and evaluation result in history table.
  Also updates Common Lisp special variables (*, **, ***, +, ++, +++).
  """
  def record_history(code, result) do
    ensure_env()
    counter = :ets.update_counter(@history_table, :__counter__, {2, 1}, {:__counter__, 0})
    :ets.insert(@history_table, {counter, code, result})

    # Update Common Lisp history variables
    # *** = **, ** = *, * = result
    v_star = get_var_or_nil(:*)
    v_star2 = get_var_or_nil(:**)
    put_var(:"***", v_star2)
    put_var(:**, v_star)
    put_var(:*, result)

    # +++ = ++, ++ = +, + = code
    c_plus = get_var_or_nil(:+)
    c_plus2 = get_var_or_nil(:++)
    put_var(:+++, c_plus2)
    put_var(:++, c_plus)
    put_var(:+, code)

    counter
  end

  defp get_var_or_nil(name) do
    var_name = normalize_name(name)
    :persistent_term.get({:exlisp_var, var_name}, nil)
  end

  @doc """
  Gets history code string for the specified index (or negative relative index).
  """
  def get_history_code(n \\ -1) when is_integer(n) do
    ensure_env()
    target_idx = resolve_history_index(n)

    case :ets.lookup(@history_table, target_idx) do
      [{^target_idx, code, _result}] -> code
      [] -> nil
    end
  end

  @doc """
  Gets evaluation result for the specified index (or negative relative index).
  """
  def get_history_result(n \\ -1) when is_integer(n) do
    ensure_env()
    target_idx = resolve_history_index(n)

    case :ets.lookup(@history_table, target_idx) do
      [{^target_idx, _code, result}] -> result
      [] -> nil
    end
  end

  defp resolve_history_index(n) when n > 0, do: n

  defp resolve_history_index(n) when n <= 0 do
    current =
      case :ets.lookup(@history_table, :__counter__) do
        [{:__counter__, count}] -> count
        [] -> 0
      end

    if n == 0 or n == -1 do
      current
    else
      current + n + 1
    end
  end
end
