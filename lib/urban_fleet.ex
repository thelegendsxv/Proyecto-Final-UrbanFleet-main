defmodule UrbanFleet do
  @moduledoc """
  UrbanFleet - Sistema multiplayer de gestión de taxis.

  Sistema en tiempo real que simula una flota de taxis urbanos donde:
  - Clientes pueden solicitar viajes
  - Conductores pueden aceptar y completar viajes
  - Se otorgan puntos por viajes exitosos
  - Todas las operaciones corren concurrentemente usando OTP

  ## Sistema de Puntuación
  - Cliente completa viaje: +10 puntos
  - Conductor completa viaje: +15 puntos
  - Viaje expira sin conductor: Cliente pierde -5 puntos
  """

  @doc """
  Retorna la versión de la aplicación
  """
  def version do
    "1.0.0"
  end

  @doc """
  Verifica si la aplicación está corriendo
  """
  def running? do
    Process.whereis(:server) != nil
  end

  @doc """
  Obtiene estadísticas actuales del sistema
  """
  def stats do
    trip_stats = UrbanFleet.TripSupervisor.count_trips()
    persistence_stats = UrbanFleet.Persistence.get_statistics()

    %{
      active_trips: trip_stats.active,
      total_trips_completed: persistence_stats.completed,
      completion_rate: persistence_stats.completion_rate,
      trips_expired: persistence_stats.expired
    }
  end

  @doc """
  Muestra estadísticas del sistema
  """
  def show_stats do
    stats = stats()

    IO.puts("""

    📊 Estadísticas del Sistema
    ═══════════════════════════
    Viajes activos: #{stats.active_trips}
    Viajes completados: #{stats.total_trips_completed}
    Tasa de completado: #{stats.completion_rate}%
    Viajes expirados: #{stats.trips_expired}
    """)
  end

  @doc """
  Lista todas las zonas válidas
  """
  def locations do
    UrbanFleet.Location.list_locations()
  end

  @doc """
  Muestra todas las zonas válidas
  """
  def show_locations do
    locations = locations()

    IO.puts("\n📍 Zonas Disponibles")
    IO.puts(String.duplicate("═", 40))
    Enum.each(locations, fn loc ->
      IO.puts("  • #{loc}")
    end)
    IO.puts("")
  end
end
