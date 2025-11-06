#!/usr/bin/env elixir

defmodule UrbanFleet.Client do
  def start do
    IO.puts("""
    ╔════════════════════════════════════════╗
    ║       🚗 URBANFLEET CLIENT v1.0        ║
    ╚════════════════════════════════════════╝

    Conectando al servidor...
    """)

    # Conectar al servidor
    if Node.connect(:server@localhost) do
      IO.puts("✅ Conectado al servidor UrbanFleet\n")
      command_loop(nil)
    else
      IO.puts("❌ No se pudo conectar al servidor")
      IO.puts("Asegúrate de que el servidor esté corriendo con:")
      IO.puts("  elixir --sname server -S run_server.exs\n")
    end
  end

  # ============================================================
  # CLI LOOP
  # ============================================================

  defp command_loop(user) do
    prompt = get_prompt(user)
    input = IO.gets(prompt)

    case input do
      nil ->
        IO.puts("\n👋 Desconectando...")
        :ok

      raw ->
        cmd = String.trim(raw)
        handle_command(cmd, user)
    end
  end

  defp get_prompt(nil) do
    IO.ANSI.cyan() <> "[Invitado] > " <> IO.ANSI.reset()
  end

  defp get_prompt(%{role: :client, username: u}) do
    IO.ANSI.green() <> "[#{u}@cliente] > " <> IO.ANSI.reset()
  end

  defp get_prompt(%{role: :driver, username: u}) do
    IO.ANSI.yellow() <> "[#{u}@conductor] > " <> IO.ANSI.reset()
  end

  # ============================================================
  # MANEJO DE COMANDOS
  # ============================================================

  defp handle_command("", user), do: command_loop(user)

  defp handle_command("exit", _user) do
    IO.puts("👋 Hasta luego!")
    :ok
  end

  defp handle_command("help", user) do
    show_help(user)
    command_loop(user)
  end

  # Comando: login <usuario> <password> <client|driver>
  defp handle_command("login " <> args, nil) do
    case String.split(args) do
      [username, password, role] when role in ["client", "driver"] ->
        response = call_server({:login, username, password, String.to_atom(role)})
        IO.puts(response.message)

        if response.success do
          command_loop(%{username: username, role: String.to_atom(role)})
        else
          command_loop(nil)
        end

      _ ->
        IO.puts("❌ Uso: login <usuario> <password> <client|driver>")
        command_loop(nil)
    end
  end

  defp handle_command("login " <> _, user) when not is_nil(user) do
    IO.puts("❌ Ya tienes sesión activa como #{user.username}. Usa 'logout' primero.")
    command_loop(user)
  end

  # Comando: logout
  defp handle_command("logout", user) when not is_nil(user) do
    IO.puts("👋 Sesión cerrada. Hasta luego #{user.username}!")
    command_loop(nil)
  end

  defp handle_command("logout", nil) do
    IO.puts("❌ No tienes sesión activa")
    command_loop(nil)
  end

  # Comando: trip <origen> <destino> (solo clientes)
  defp handle_command("trip " <> args, %{role: :client} = user) do
    case String.split(args) do
      [origin, destination] ->
        response = call_server({:request_trip, user.username, origin, destination})
        IO.puts(response.message)

      _ ->
        IO.puts("❌ Uso: trip <origen> <destino>")
    end
    command_loop(user)
  end

  defp handle_command("trip " <> _, %{role: :driver} = user) do
    IO.puts("❌ Los conductores no pueden solicitar viajes")
    command_loop(user)
  end

  defp handle_command("trip " <> _, nil) do
    IO.puts("❌ Debes iniciar sesión como cliente para solicitar viajes")
    command_loop(nil)
  end

  # Comando: cancel <trip_id> (solo clientes)
  defp handle_command("cancel " <> trip_id, %{role: :client} = user) do
    response = call_server({:cancel_trip, String.trim(trip_id), user.username})
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command("cancel " <> _, %{role: :driver} = user) do
    IO.puts("❌ Los conductores no pueden cancelar viajes")
    command_loop(user)
  end

  defp handle_command("cancel " <> _, nil) do
    IO.puts("❌ Debes iniciar sesión como cliente para cancelar viajes")
    command_loop(nil)
  end

  # Comando: trips (solo conductores)
  defp handle_command("trips", %{role: :driver} = user) do
    response = call_server(:list_trips)
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command("trips", %{role: :client} = user) do
    IO.puts("❌ Los clientes no pueden ver viajes disponibles")
    command_loop(user)
  end

  defp handle_command("trips", nil) do
    IO.puts("❌ Debes iniciar sesión como conductor para ver viajes")
    command_loop(nil)
  end

  # Comando: accept <trip_id> (solo conductores)
  defp handle_command("accept " <> trip_id, %{role: :driver} = user) do
    response = call_server({:accept_trip, String.trim(trip_id), user.username})
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command("accept " <> _, %{role: :client} = user) do
    IO.puts("❌ Los clientes no pueden aceptar viajes")
    command_loop(user)
  end

  defp handle_command("accept " <> _, nil) do
    IO.puts("❌ Debes iniciar sesión como conductor para aceptar viajes")
    command_loop(nil)
  end

  # Comando: score
  defp handle_command("score", user) when not is_nil(user) do
    response = call_server({:get_score, user.username})
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command("score", nil) do
    IO.puts("❌ Debes iniciar sesión para ver tu puntuación")
    command_loop(nil)
  end

  # Comando: ranking [client|driver]
  defp handle_command("ranking", user) do
    response = call_server({:ranking, nil})
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command("ranking " <> role, user) when role in ["client", "driver"] do
    response = call_server({:ranking, String.to_atom(role)})
    IO.puts(response.message)
    command_loop(user)
  end

  # Comando: zones
  defp handle_command("zones", user) do
    response = call_server(:list_zones)
    IO.puts(response.message)
    command_loop(user)
  end

  defp handle_command(cmd, user) do
    IO.puts("❌ Comando desconocido: '#{cmd}'. Escribe 'help' para ver los comandos.")
    command_loop(user)
  end

  # ============================================================
  # COMUNICACIÓN CON EL SERVIDOR
  # ============================================================

  defp call_server(command) do
    case :rpc.call(:server@localhost, GenServer, :call, [:server, {:client_request, command}], 10000) do
      {:badrpc, :nodedown} ->
        IO.puts("\n⚠️  Conexión perdida con el servidor. Intentando reconectar...")
        if Node.connect(:server@localhost) do
          IO.puts("✅ Reconectado al servidor\n")
          # Reintentar el comando
          case :rpc.call(:server@localhost, GenServer, :call, [:server, {:client_request, command}], 10000) do
            {:badrpc, reason} ->
              %{success: false, message: "❌ Error de comunicación: #{inspect(reason)}"}
            response ->
              response
          end
        else
          %{success: false, message: "❌ No se pudo reconectar al servidor. Verifica que esté corriendo."}
        end

      {:badrpc, reason} ->
        %{success: false, message: "❌ Error de comunicación: #{inspect(reason)}"}

      response ->
        response
    end
  end

  # ============================================================
  # HELP MENUS
  # ============================================================

  defp show_help(nil) do
    IO.puts("""

    Comandos Disponibles (Invitado)
    ════════════════════════════════
    login <user> <pass> <client|driver>  - Iniciar sesión
    zones                                 - Ver zonas disponibles
    ranking                               - Ver ranking global
    help                                  - Mostrar esta ayuda
    exit                                  - Salir

    Ejemplo: login juan 1234 client
    """)
  end

  defp show_help(%{role: :client}) do
    IO.puts("""

    Comandos Disponibles (Cliente)
    ══════════════════════════════
    trip <origen> <destino>  - Solicitar un viaje
    cancel <trip_id>         - Cancelar viaje aceptado (-5 pts)
    score                    - Ver tu puntuación
    ranking                  - Ver ranking global
    ranking client           - Ver ranking de clientes
    zones                    - Ver zonas disponibles
    logout                   - Cerrar sesión
    help                     - Mostrar esta ayuda
    exit                     - Salir

    Ejemplo: trip Parque Centro
    Ejemplo: cancel trip_1234567890_5678

    ⚠️  Solo puedes cancelar viajes que ya fueron aceptados
    """)
  end

  defp show_help(%{role: :driver}) do
    IO.puts("""

    Comandos Disponibles (Conductor)
    ════════════════════════════════
    trips              - Ver viajes disponibles
    accept <trip_id>   - Aceptar un viaje
    score              - Ver tu puntuación
    ranking            - Ver ranking global
    ranking driver     - Ver ranking de conductores
    zones              - Ver zonas disponibles
    logout             - Cerrar sesión
    help               - Mostrar esta ayuda
    exit               - Salir

    Ejemplo: accept trip_1234567890_5678
    """)
  end
end

# Iniciar cliente
UrbanFleet.Client.start()
