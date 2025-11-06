#!/usr/bin/env elixir

IO.puts("🚖 Iniciando UrbanFleet SERVER...\n")

# =======================================
# CARGA DE MÓDULOS
# =======================================
Code.compile_file("lib/urban_fleet/location.ex")
Code.compile_file("lib/urban_fleet/persistence.ex")
Code.compile_file("lib/urban_fleet/user_manager.ex")
Code.compile_file("lib/urban_fleet/trip.ex")
Code.compile_file("lib/urban_fleet/trip_supervisor.ex")
Code.compile_file("lib/urban_fleet.ex")
Code.compile_file("lib/urban_fleet/server.ex")

# =======================================
# DATOS INICIALES
# =======================================
File.mkdir_p!("data")

unless File.exists?("data/locations.dat") do
  File.write!("data/locations.dat", """
  Parque
  Centro
  Aeropuerto
  Universidad
  Hospital
  Plaza
  Estadio
  Biblioteca
  Mercado
  Terminal
  """)
end

# =======================================
# INICIALIZACIÓN DE PROCESOS
# =======================================
{:ok, _registry} = Registry.start_link(keys: :unique, name: UrbanFleet.TripRegistry)
{:ok, _user_manager} = UrbanFleet.UserManager.start_link([])
{:ok, _trip_supervisor} = UrbanFleet.TripSupervisor.start_link([])
{:ok, _server} = UrbanFleet.Server.start_link([])

IO.puts("""
╔════════════════════════════════════════╗
║       🖥️  URBANFLEET SERVER v1.0        ║
╚════════════════════════════════════════╝

Estado: ✓ Ejecutando
Esperando conexiones de clientes...

Comandos del servidor:
  stats    - Ver estadísticas
  users    - Ver usuarios conectados
  zones    - Ver zonas disponibles
  addzone <nombre> - Agregar nueva zona
  help     - Ver ayuda
  exit     - Detener servidor

""")

# =======================================
# CLI DEL SERVIDOR
# =======================================
defmodule ServerCLI do
  def loop do
    input = IO.gets(IO.ANSI.cyan() <> "[SERVER] > " <> IO.ANSI.reset())

    case input do
      nil ->
        IO.puts("\n👋 Cerrando servidor...")
        System.halt(0)

      raw ->
        cmd = String.trim(raw)
        process_command(cmd)
        loop()
    end
  end

  defp process_command(""), do: :ok

  defp process_command("stats") do
    stats = UrbanFleet.stats()
    IO.puts("""

    📊 Estadísticas del Sistema
    ═══════════════════════════
    Viajes activos: #{stats.active_trips}
    Viajes completados: #{stats.total_trips_completed}
    Tasa de completado: #{stats.completion_rate}%
    Viajes expirados: #{stats.trips_expired}
    """)
  end

  defp process_command("users") do
    users = :sys.get_state(UrbanFleet.UserManager)
    IO.puts("\n👥 Usuarios Registrados\n" <> String.duplicate("═", 40))

    users
    |> Map.values()
    |> Enum.sort_by(& &1.score, :desc)
    |> Enum.each(fn u ->
      role = if u.role == :client, do: "Cliente", else: "Conductor"
      IO.puts("  #{u.username} (#{role}) - #{u.score} pts")
    end)
    IO.puts("")
  end

  defp process_command("zones") do
    UrbanFleet.show_locations()
  end

  defp process_command("addzone " <> zone) do
    UrbanFleet.Location.add_location(String.trim(zone))
    IO.puts("✅ Zona '#{String.trim(zone)}' agregada")
  end

  defp process_command("help") do
    IO.puts("""

    Comandos Disponibles
    ════════════════════
    stats             - Ver estadísticas del sistema
    users             - Ver usuarios registrados
    zones             - Ver zonas disponibles
    addzone <nombre>  - Agregar nueva zona
    help              - Mostrar esta ayuda
    exit              - Detener servidor
    """)
  end

  defp process_command("exit") do
    IO.puts("\n👋 Deteniendo servidor...")
    System.halt(0)
  end

  defp process_command(cmd) do
    IO.puts("❌ Comando desconocido: '#{cmd}'. Escribe 'help' para ver los comandos.")
  end
end

# Iniciar CLI del servidor
spawn(fn -> ServerCLI.loop() end)

# Mantener vivo
Process.sleep(:infinity)
