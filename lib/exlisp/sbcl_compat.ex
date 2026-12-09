defmodule ExLisp.Thread do
  @moduledoc """
  Represents an SB-THREAD thread instance in ExLisp.
  """
  defstruct [:pid, :ref, :name]
end

defmodule ExLisp.Mutex do
  @moduledoc """
  Represents an SB-THREAD mutex instance in ExLisp.
  """
  defstruct [:name, :agent]
end

defmodule ExLisp.Semaphore do
  @moduledoc """
  Represents an SB-THREAD semaphore instance in ExLisp.
  """
  defstruct [:name, :agent]
end

defmodule ExLisp.SBCLProcess do
  @moduledoc """
  Represents an SB-EXT process instance returned by run-program.
  """
  defstruct [
    :pid,
    :port,
    :status,
    :output,
    :program,
    :args,
    :error_path,
    output_stream?: false,
    error_stream?: false
  ]
end

defmodule ExLisp.SBCLCompat do
  @moduledoc """
  Compatibility layer for SBCL-specific packages (SB-THREAD, SB-EXT, SB-POSIX, SB-SYS).
  """

  @threads_table :exlisp_sb_threads_table

  def ensure_tables do
    case :ets.whereis(@threads_table) do
      :undefined ->
        try do
          :ets.new(@threads_table, [:set, :public, :named_table])

          :ets.insert(
            @threads_table,
            {:main, {:running, %ExLisp.Thread{pid: self(), ref: nil, name: "main"}}}
          )
        rescue
          _ -> :ok
        end

      _ ->
        :ok
    end
  end

  # --- SB-THREAD: Threads ---

  def make_thread(args) when is_list(args) do
    ensure_tables()

    case args do
      [f | rest_opts] ->
        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        name = Keyword.get(opts, :name, "thread") |> ExLisp.Builtins.to_string_val()
        arguments = Keyword.get(opts, :arguments, [])
        args_list = if is_list(arguments), do: arguments, else: [arguments]

        ref = make_ref()
        parent_env = ExLisp.Package.current_package()
        mutable_cons_scope = ExLisp.MutableCons.scope()

        pid =
          Kernel.spawn(fn ->
            ExLisp.Package.set_current_package(parent_env)
            ExLisp.MutableCons.set_scope(mutable_cons_scope)
            thread = %ExLisp.Thread{pid: self(), ref: ref, name: name}
            Process.put(:exlisp_current_sb_thread, thread)

            result =
              try do
                cond do
                  match?(%ExLisp.Closure{}, f) ->
                    ExLisp.Builtins.invoke_fn(f, args_list)

                  is_function(f) ->
                    case :erlang.fun_info(f, :arity) do
                      {:arity, arity} when arity == length(args_list) ->
                        apply(f, args_list)

                      _ ->
                        f.(args_list)
                    end

                  is_atom(f) ->
                    fun = ExLisp.Env.get_fun(f)

                    if fun do
                      ExLisp.Builtins.funcall(fun, args_list)
                    else
                      raise ArgumentError, "Undefined function for make-thread: #{inspect(f)}"
                    end

                  true ->
                    raise ArgumentError, "Invalid thread target: #{inspect(f)}"
                end
              catch
                kind, reason ->
                  {:error, {kind, reason}}
              end

            :ets.insert(@threads_table, {ref, {:done, result}})
          end)

        thread = %ExLisp.Thread{pid: pid, ref: ref, name: name}
        :ets.insert(@threads_table, {ref, {:running, thread}})
        thread

      _ ->
        raise ArgumentError, "make-thread requires a function argument"
    end
  end

  def make_thread(f), do: make_thread([f])

  def join_thread(args) when is_list(args) do
    ensure_tables()

    case args do
      [%ExLisp.Thread{ref: ref, pid: pid} = thread | rest_opts] ->
        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        default_val = Keyword.get(opts, :default, nil)
        timeout = Keyword.get(opts, :timeout, nil)

        timeout_ms =
          case timeout do
            nil -> :infinity
            n when is_number(n) -> Kernel.trunc(n * 1000)
            _ -> :infinity
          end

        wait_thread_result(ref, pid, timeout_ms, default_val, thread)

      [pid | rest_opts] when is_pid(pid) ->
        join_thread([%ExLisp.Thread{pid: pid, ref: nil, name: "thread"} | rest_opts])

      _ ->
        raise ArgumentError, "join-thread requires a thread object"
    end
  end

  def join_thread(thread), do: join_thread([thread])

  defp wait_thread_result(ref, pid, timeout_ms, default_val, thread) do
    start_time = :erlang.monotonic_time(:millisecond)

    do_wait_loop(ref, pid, timeout_ms, default_val, start_time, thread)
  end

  defp do_wait_loop(ref, pid, timeout_ms, default_val, start_time, thread) do
    case :ets.lookup(@threads_table, ref) do
      [{^ref, {:done, result}}] ->
        case result do
          {:error, {kind, reason}} ->
            :erlang.raise(kind, reason, [])

          val ->
            val
        end

      _ ->
        if not Process.alive?(pid) do
          case :ets.lookup(@threads_table, ref) do
            [{^ref, {:done, result}}] ->
              case result do
                {:error, {kind, reason}} -> :erlang.raise(kind, reason, [])
                val -> val
              end

            _ ->
              default_val
          end
        else
          elapsed = :erlang.monotonic_time(:millisecond) - start_time

          if timeout_ms != :infinity and elapsed >= timeout_ms do
            default_val
          else
            Process.sleep(5)
            do_wait_loop(ref, pid, timeout_ms, default_val, start_time, thread)
          end
        end
    end
  end

  def thread_alive_p(%ExLisp.Thread{pid: pid}), do: if(Process.alive?(pid), do: :t, else: nil)
  def thread_alive_p(pid) when is_pid(pid), do: if(Process.alive?(pid), do: :t, else: nil)
  def thread_alive_p([t]), do: thread_alive_p(t)
  def thread_alive_p(_), do: nil

  def thread_p(%ExLisp.Thread{}), do: :t
  def thread_p([%ExLisp.Thread{}]), do: :t
  def thread_p(pid) when is_pid(pid), do: :t
  def thread_p([pid]) when is_pid(pid), do: :t
  def thread_p(_), do: nil

  def current_thread do
    ensure_tables()

    case Process.get(:exlisp_current_sb_thread) do
      %ExLisp.Thread{} = thread ->
        thread

      _ ->
        thread =
          :ets.tab2list(@threads_table)
          |> Enum.find_value(fn
            {_ref, {_status, %ExLisp.Thread{pid: pid} = found}} when pid == self() -> found
            _ -> nil
          end) ||
            %ExLisp.Thread{pid: Kernel.self(), ref: nil, name: "main"}

        Process.put(:exlisp_current_sb_thread, thread)
        thread
    end
  end

  def current_thread([]), do: current_thread()

  def thread_name(%ExLisp.Thread{name: name}), do: name
  def thread_name(pid) when is_pid(pid), do: "process_#{inspect(pid)}"
  def thread_name([t]), do: thread_name(t)
  def thread_name(_), do: nil

  def main_thread do
    ensure_tables()

    case :ets.lookup(@threads_table, :main) do
      [{:main, {_status, %ExLisp.Thread{} = thread}}] -> thread
      _ -> current_thread()
    end
  end

  def main_thread([]), do: main_thread()

  def main_thread_p(%ExLisp.Thread{pid: pid}) do
    ExLisp.Builtins.lisp_bool(pid == main_thread().pid)
  end

  def main_thread_p([thread]), do: main_thread_p(thread)
  def main_thread_p(_), do: nil

  def list_all_threads do
    ensure_tables()

    running =
      :ets.tab2list(@threads_table)
      |> Enum.flat_map(fn
        {_ref, {:running, %ExLisp.Thread{pid: pid} = t}} ->
          if Process.alive?(pid), do: [t], else: []

        _ ->
          []
      end)

    [current_thread() | running] |> Enum.uniq_by(& &1.pid)
  end

  def list_all_threads([]), do: list_all_threads()

  def destroy_thread(%ExLisp.Thread{pid: pid}) do
    Process.exit(pid, :kill)
    :t
  end

  def destroy_thread(pid) when is_pid(pid) do
    Process.exit(pid, :kill)
    :t
  end

  def destroy_thread([t]), do: destroy_thread(t)
  def destroy_thread(_), do: nil

  def thread_yield do
    :erlang.yield()
    :t
  end

  def thread_yield([]), do: thread_yield()

  # --- SB-THREAD: Mutexes ---

  def make_mutex(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]
    opts = ExLisp.Builtins.parse_lisp_keywords(args_list)
    name = Keyword.get(opts, :name, "mutex") |> ExLisp.Builtins.to_string_val()

    {:ok, agent} = Agent.start_link(fn -> %{owner: nil, count: 0} end)
    %ExLisp.Mutex{name: name, agent: agent}
  end

  def mutex_p(%ExLisp.Mutex{}), do: :t
  def mutex_p([%ExLisp.Mutex{}]), do: :t
  def mutex_p(_), do: nil

  def grab_mutex(args) when is_list(args) do
    case args do
      [%ExLisp.Mutex{agent: agent} | rest_opts] ->
        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        wait = Keyword.get(opts, :wait, :t) not in [nil, false]
        timeout = Keyword.get(opts, :timeout, nil)

        timeout_ms =
          case timeout do
            nil -> :infinity
            n when is_number(n) -> Kernel.trunc(n * 1000)
            _ -> :infinity
          end

        caller = Kernel.self()
        start_time = :erlang.monotonic_time(:millisecond)

        do_grab_mutex(agent, caller, wait, timeout_ms, start_time)

      _ ->
        nil
    end
  end

  def grab_mutex(%ExLisp.Mutex{} = m), do: grab_mutex([m])

  defp do_grab_mutex(agent, caller, wait, timeout_ms, start_time) do
    acquired =
      try do
        Agent.get_and_update(agent, fn %{owner: owner, count: count} = state ->
          cond do
            owner == caller ->
              {:ok, %{state | count: count + 1}}

            owner == nil ->
              {:ok, %{owner: caller, count: 1}}

            true ->
              {:busy, state}
          end
        end)
      rescue
        _ -> :error
      end

    case acquired do
      :ok ->
        :t

      :busy ->
        if not wait do
          nil
        else
          elapsed = :erlang.monotonic_time(:millisecond) - start_time

          if timeout_ms != :infinity and elapsed >= timeout_ms do
            nil
          else
            Process.sleep(2)
            do_grab_mutex(agent, caller, wait, timeout_ms, start_time)
          end
        end

      _ ->
        nil
    end
  end

  def release_mutex(%ExLisp.Mutex{agent: agent}) do
    caller = Kernel.self()

    try do
      Agent.get_and_update(agent, fn %{owner: owner, count: count} = state ->
        if owner == caller do
          new_count = count - 1

          if new_count <= 0 do
            {:t, %{owner: nil, count: 0}}
          else
            {:t, %{state | count: new_count}}
          end
        else
          {nil, state}
        end
      end)
    rescue
      _ -> nil
    end
  end

  def release_mutex([m]), do: release_mutex(m)
  def release_mutex(_), do: nil

  def mutex_name(%ExLisp.Mutex{name: name}), do: name
  def mutex_name([m]), do: mutex_name(m)
  def mutex_name(_), do: nil

  def mutex_value(%ExLisp.Mutex{agent: agent}) do
    try do
      Agent.get(agent, fn s -> s.owner end)
    rescue
      _ -> nil
    end
  end

  def mutex_value([m]), do: mutex_value(m)
  def mutex_value(_), do: nil

  def mutex_owner(%ExLisp.Mutex{agent: agent}) do
    owner = Agent.get(agent, & &1.owner)

    cond do
      is_nil(owner) ->
        nil

      owner == Kernel.self() ->
        current_thread()

      true ->
        :ets.tab2list(@threads_table)
        |> Enum.find_value(fn
          {_ref, {_status, %ExLisp.Thread{pid: ^owner} = thread}} -> thread
          _ -> nil
        end) || %ExLisp.Thread{pid: owner, ref: nil, name: "thread"}
    end
  end

  def mutex_owner([mutex]), do: mutex_owner(mutex)
  def mutex_owner(_), do: nil

  def holding_mutex_p(%ExLisp.Mutex{agent: agent}) do
    caller = Kernel.self()

    Agent.get(agent, fn state -> state.owner == caller end)
    |> ExLisp.Builtins.lisp_bool()
  end

  def holding_mutex_p([mutex]), do: holding_mutex_p(mutex)
  def holding_mutex_p(_), do: nil

  # --- SB-THREAD: Semaphores ---

  def make_semaphore(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]
    opts = ExLisp.Builtins.parse_lisp_keywords(args_list)
    name = Keyword.get(opts, :name, "semaphore") |> ExLisp.Builtins.to_string_val()
    count = Keyword.get(opts, :count, 0)
    c = if is_integer(count), do: count, else: 0

    {:ok, agent} = Agent.start_link(fn -> c end)
    %ExLisp.Semaphore{name: name, agent: agent}
  end

  def semaphore_p(%ExLisp.Semaphore{}), do: :t
  def semaphore_p([%ExLisp.Semaphore{}]), do: :t
  def semaphore_p(_), do: nil

  def semaphore_name(%ExLisp.Semaphore{name: name}), do: name
  def semaphore_name([semaphore]), do: semaphore_name(semaphore)
  def semaphore_name(_), do: nil

  def semaphore_count(%ExLisp.Semaphore{agent: agent}), do: Agent.get(agent, & &1)
  def semaphore_count([semaphore]), do: semaphore_count(semaphore)
  def semaphore_count(_), do: nil

  def try_semaphore(args) when is_list(args) do
    case args do
      [%ExLisp.Semaphore{agent: agent} | rest_opts] ->
        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        count = Keyword.get(opts, :n, 1)
        count = if is_integer(count) and count > 0, do: count, else: 1

        Agent.get_and_update(agent, fn available ->
          if available >= count do
            {count, available - count}
          else
            {nil, available}
          end
        end)

      _ ->
        nil
    end
  end

  def try_semaphore(%ExLisp.Semaphore{} = semaphore), do: try_semaphore([semaphore])

  def wait_on_semaphore(args) when is_list(args) do
    case args do
      [%ExLisp.Semaphore{agent: agent} | rest_opts] ->
        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        n = Keyword.get(opts, :n, 1)
        req = if is_integer(n) and n > 0, do: n, else: 1
        timeout = Keyword.get(opts, :timeout, nil)

        timeout_ms =
          case timeout do
            nil -> :infinity
            num when is_number(num) -> Kernel.trunc(num * 1000)
            _ -> :infinity
          end

        start_time = :erlang.monotonic_time(:millisecond)
        do_wait_semaphore(agent, req, timeout_ms, start_time)

      _ ->
        nil
    end
  end

  def wait_on_semaphore(%ExLisp.Semaphore{} = s), do: wait_on_semaphore([s])

  defp do_wait_semaphore(agent, req, timeout_ms, start_time) do
    acquired =
      try do
        Agent.get_and_update(agent, fn count ->
          if count >= req do
            {:ok, count - req}
          else
            {:busy, count}
          end
        end)
      rescue
        _ -> :error
      end

    case acquired do
      :ok ->
        :t

      :busy ->
        elapsed = :erlang.monotonic_time(:millisecond) - start_time

        if timeout_ms != :infinity and elapsed >= timeout_ms do
          nil
        else
          Process.sleep(2)
          do_wait_semaphore(agent, req, timeout_ms, start_time)
        end

      _ ->
        nil
    end
  end

  def signal_semaphore(args) when is_list(args) do
    case args do
      [%ExLisp.Semaphore{agent: agent}, n | _] when is_integer(n) ->
        Agent.update(agent, fn c -> c + n end)
        :t

      [%ExLisp.Semaphore{agent: agent} | _] ->
        Agent.update(agent, fn c -> c + 1 end)
        :t

      _ ->
        nil
    end
  end

  def signal_semaphore(%ExLisp.Semaphore{} = s), do: signal_semaphore([s])
  def signal_semaphore(%ExLisp.Semaphore{} = s, n), do: signal_semaphore([s, n])

  # --- SB-EXT: Environment & Process ---

  def posix_getenv([var]), do: posix_getenv(var)

  def posix_getenv(var) do
    var_str = ExLisp.Builtins.to_string_val(var)
    System.get_env(var_str)
  end

  def sb_posix_setenv([var, val | _rest]), do: sb_posix_setenv(var, val)

  def sb_posix_setenv(var, val) do
    System.put_env(ExLisp.Builtins.to_string_val(var), ExLisp.Builtins.to_string_val(val))
    0
  end

  def sb_posix_unsetenv([var]), do: sb_posix_unsetenv(var)

  def sb_posix_unsetenv(var) do
    System.delete_env(ExLisp.Builtins.to_string_val(var))
    0
  end

  def sb_ext_exit(args \\ []) do
    args_list = if is_list(args), do: args, else: [args]
    opts = ExLisp.Builtins.parse_lisp_keywords(args_list)
    code = Keyword.get(opts, :code, 0)
    System.stop(code)
    :t
  end

  def run_program(args) when is_list(args) do
    case args do
      [program, prog_args | rest_opts] ->
        prog_str = ExLisp.Builtins.to_string_val(program)

        args_strs =
          cond do
            is_list(prog_args) -> Enum.map(prog_args, &ExLisp.Builtins.to_string_val/1)
            is_binary(prog_args) -> [prog_args]
            true -> []
          end

        opts = ExLisp.Builtins.parse_lisp_keywords(rest_opts)
        wait = Keyword.get(opts, :wait, :t) not in [nil, false]
        search = Keyword.get(opts, :search, nil) not in [nil, false]

        try do
          executable =
            if search do
              System.find_executable(prog_str) ||
                raise "Could not find executable #{inspect(prog_str)}"
            else
              prog_str
            end

          shell = System.find_executable("sh") || raise "Could not find a POSIX shell"
          error_stream? = Keyword.get(opts, :error) == :stream

          error_path =
            if error_stream? do
              Path.join(
                System.tmp_dir!(),
                "exlisp-process-error-#{System.unique_integer([:positive])}"
              )
            end

          port =
            Port.open({:spawn_executable, String.to_charlist(shell)}, [
              :binary,
              :exit_status,
              {:args,
               Enum.map(
                 [
                   "-c",
                   """
                   error_file=$1; shift
                   printf '%s\n' "$$"
                   if [ -n "$error_file" ]; then
                     exec "$@" 2>"$error_file"
                   else
                     exec "$@"
                   fi
                   """,
                   "exlisp-process",
                   error_path || "",
                   executable | args_strs
                 ],
                 &String.to_charlist/1
               )},
              :stderr_to_stdout
            ])

          {os_pid, initial_output} = receive_process_handshake(port)

          process = %ExLisp.SBCLProcess{
            pid: os_pid,
            port: port,
            status: nil,
            output: "",
            program: prog_str,
            args: args_strs,
            error_path: error_path,
            output_stream?: Keyword.get(opts, :output) == :stream,
            error_stream?: error_stream?
          }

          output = if initial_output == "", do: [], else: [initial_output]
          Process.put({:exlisp_sb_process, port}, %{output: output, status: nil})
          if wait, do: process_wait(process), else: process
        rescue
          e ->
            %ExLisp.SBCLProcess{
              pid: nil,
              port: nil,
              status: -1,
              output: Exception.message(e),
              program: prog_str,
              args: args_strs
            }
        end

      [program] ->
        run_program([program, []])

      _ ->
        raise ArgumentError, "run-program requires at least a program name"
    end
  end

  def run_program(program, args), do: run_program([program, args])

  def process_exit_code(%ExLisp.SBCLProcess{} = process), do: process_state(process).status
  def process_exit_code([%ExLisp.SBCLProcess{} = process]), do: process_exit_code(process)
  def process_exit_code(_), do: nil

  def process_p(%ExLisp.SBCLProcess{}), do: :t
  def process_p([%ExLisp.SBCLProcess{}]), do: :t
  def process_p(_), do: nil

  def process_pid(%ExLisp.SBCLProcess{pid: pid}), do: pid
  def process_pid([%ExLisp.SBCLProcess{} = process]), do: process_pid(process)
  def process_pid(_), do: nil

  def process_status(%ExLisp.SBCLProcess{} = process) do
    if process_alive_p(process), do: :running, else: process_status_from(process)
  end

  def process_status([%ExLisp.SBCLProcess{} = process]), do: process_status(process)
  def process_status(_), do: nil

  def process_output(%ExLisp.SBCLProcess{} = process) do
    if process.output_stream?, do: process_stream(process, :output)
  end

  def process_output([%ExLisp.SBCLProcess{} = process]), do: process_output(process)
  def process_output(_), do: nil

  def process_error(%ExLisp.SBCLProcess{} = process) do
    if process.error_stream?, do: process_stream(process, :error)
  end

  def process_error([%ExLisp.SBCLProcess{} = process]), do: process_error(process)
  def process_error(_), do: nil

  def process_alive_p(%ExLisp.SBCLProcess{port: port, status: status}) do
    state = if port, do: process_state(%ExLisp.SBCLProcess{port: port}), else: %{status: status}
    ExLisp.Builtins.lisp_bool(is_nil(state.status) and port != nil and Port.info(port) != nil)
  end

  def process_alive_p([%ExLisp.SBCLProcess{} = process]), do: process_alive_p(process)
  def process_alive_p(_), do: nil

  def process_kill(%ExLisp.SBCLProcess{port: port} = process) do
    if port && Port.info(port) != nil, do: Port.close(port)
    process_state(process, %{status: -15, output: []})
    process
  end

  def process_kill([%ExLisp.SBCLProcess{} = process]), do: process_kill(process)
  def process_kill(_), do: nil

  def process_wait(%ExLisp.SBCLProcess{port: nil} = process), do: process

  def process_wait(%ExLisp.SBCLProcess{} = process) do
    state = wait_for_process(process.port, process_state(process), :infinity)

    Process.put({:exlisp_sb_process, process.port}, %{
      output: state.output,
      status: state.status
    })

    %{
      process
      | status: state.status,
        output: state.output |> Enum.reverse() |> IO.iodata_to_binary()
    }
  end

  def process_wait([%ExLisp.SBCLProcess{} = process]), do: process_wait(process)
  def process_wait(_), do: nil

  def process_close(%ExLisp.SBCLProcess{port: port, error_path: error_path}) do
    if port && Port.info(port) != nil, do: Port.close(port)
    if error_path, do: File.rm(error_path)
    :t
  end

  def process_close([%ExLisp.SBCLProcess{} = process]), do: process_close(process)
  def process_close(_), do: nil

  defp process_state(%ExLisp.SBCLProcess{port: nil, status: status, output: output}),
    do: %{status: status, output: [output || ""]}

  defp process_state(%ExLisp.SBCLProcess{port: port, status: status}) do
    state = Process.get({:exlisp_sb_process, port}, %{status: status, output: []})
    collected = collect_process_messages(port, state, 0)
    Process.put({:exlisp_sb_process, port}, collected)
    collected
  end

  defp process_state(%ExLisp.SBCLProcess{port: port}, state) do
    Process.put({:exlisp_sb_process, port}, state)
    state
  end

  defp collect_process_messages(port, %{status: nil} = state, timeout) do
    receive do
      {^port, {:data, data}} ->
        collect_process_messages(port, %{state | output: [data | state.output]}, timeout)

      {^port, {:exit_status, status}} ->
        %{state | status: status}
    after
      timeout -> state
    end
  end

  defp collect_process_messages(_port, state, _timeout), do: state

  defp wait_for_process(_port, %{status: status} = state, _timeout) when is_integer(status),
    do: state

  defp wait_for_process(port, state, timeout) do
    collect_process_messages(port, state, timeout)
  end

  defp receive_process_handshake(port, buffer \\ "") do
    case String.split(buffer, "\n", parts: 2) do
      [pid_text, output] ->
        {String.to_integer(pid_text), output}

      [_] ->
        receive do
          {^port, {:data, data}} ->
            receive_process_handshake(port, buffer <> data)

          {^port, {:exit_status, status}} ->
            raise "Process failed before startup (exit status #{status})"
        after
          5_000 ->
            Port.close(port)
            raise "Timed out waiting for process startup"
        end
    end
  end

  defp process_status_from(process) do
    status = process_state(process).status

    cond do
      status == -15 -> :killed
      status == -1 -> :error
      is_integer(status) -> :exited
      true -> :exited
    end
  end

  defp process_stream(process, kind) do
    process = if process_alive_p(process), do: process_wait(process), else: process
    key = {:exlisp_sb_process_stream, kind, process.port}

    case Process.get(key) do
      %ExLisp.Stream{} = stream ->
        stream

      _ ->
        output =
          case kind do
            :error ->
              case process.error_path do
                nil ->
                  ""

                path ->
                  case File.read(path) do
                    {:ok, contents} ->
                      File.rm(path)
                      contents

                    {:error, reason} ->
                      raise "Could not read process stderr: #{inspect(reason)}"
                  end
              end

            :output when process.port != nil ->
              process_state(process).output |> Enum.reverse() |> IO.iodata_to_binary()

            :output ->
              process.output || ""
          end

        stream = ExLisp.Stream.make_string_input_stream(output)
        Process.put(key, stream)
        stream
    end
  end

  def sb_ext_gc(_args \\ []) do
    :erlang.garbage_collect()
    nil
  end

  def bytes_consed_between_gcs, do: 12_582_912
  def bytes_consed_between_gcs([]), do: 12_582_912

  def get_time_of_day do
    usec_total = :os.system_time(:microsecond)
    sec = div(usec_total, 1_000_000)
    usec = rem(usec_total, 1_000_000)
    [:_values_, [sec, usec]]
  end

  def get_time_of_day([]), do: get_time_of_day()

  def native_namestring([pathspec]), do: native_namestring(pathspec)

  def native_namestring(pathspec)
      when is_binary(pathspec) or is_struct(pathspec, ExLisp.Pathname) do
    pathspec
    |> ExLisp.Pathname.pathname()
    |> ExLisp.Pathname.namestring()
  end

  def native_pathname([pathspec]), do: native_pathname(pathspec)

  def native_pathname(pathspec)
      when is_binary(pathspec) or is_struct(pathspec, ExLisp.Pathname) do
    ExLisp.Pathname.pathname(pathspec)
  end

  def posix_environ, do: System.get_env() |> Enum.map(fn {key, value} -> "#{key}=#{value}" end)
  def posix_environ([]), do: posix_environ()

  def posix_getcwd, do: File.cwd!()
  def posix_getcwd([]), do: posix_getcwd()

  def posix_getpid, do: System.pid() |> String.to_integer()
  def posix_getpid([]), do: posix_getpid()

  def posix_getuid, do: posix_identity("-u")
  def posix_getuid([]), do: posix_getuid()

  def posix_getgid, do: posix_identity("-g")
  def posix_getgid([]), do: posix_getgid()

  def posix_chdir([path]), do: posix_chdir(path)

  def posix_chdir(path) do
    path
    |> native_namestring()
    |> File.cd!()

    0
  end

  defp posix_identity(flag) do
    case System.cmd("id", [flag]) do
      {output, 0} -> output |> String.trim() |> String.to_integer()
      {_, status} -> raise "Could not determine process identity (exit status #{status})"
    end
  end
end
